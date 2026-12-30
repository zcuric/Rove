import CoreServices
import Foundation
import RoveCore
import os

@MainActor protocol SpotlightSearching: AnyObject {
    func cancel()
    func search(
        _ text: String, hidden: Bool, limit: Int, deliver: @escaping @MainActor (SearchSnapshot?, Bool) -> Void
    )
}

/// One explicit Quick Open search. Never keep a live Spotlight subscription.
@MainActor final class SpotlightFiles: SpotlightSearching {
    private var request: SpotlightRequest?

    deinit { request?.cancel() }

    func cancel() {
        request?.cancel()
        request = nil
    }

    func search(
        _ text: String, hidden: Bool, limit: Int, deliver: @escaping @MainActor (SearchSnapshot?, Bool) -> Void
    ) {
        cancel()
        guard let filter = SpotlightFilename(text, hidden: hidden, limit: limit) else {
            deliver(SearchSnapshot(entries: [], scanned: 0, matched: 0, skipped: 0), true)
            return
        }
        let next = SpotlightRequest(filter) { [weak self] sender, snapshot, done in
            guard let self, self.request === sender else { return }
            if done { self.request = nil }
            deliver(snapshot, done)
        }
        request = next
        next.start()
    }
}

/// Read at most one progress batch per phase. A filtered prefix batch
/// must not suppress the first useful page of the wider search.
struct SpotlightSamples {
    private(set) var leading = [Entry]()
    private var sampled = false

    mutating func shouldRead(done: Bool, count: @autoclosure () -> Int) -> Bool {
        if done { return true }
        guard !sampled, count() > 0 else { return false }
        sampled = true
        return true
    }

    mutating func finishPrefix(_ snapshot: SearchSnapshot?) {
        leading = snapshot?.entries ?? []
        sampled = !leading.isEmpty
    }
}

/// NSMetadataQuery requires start() on its operation queue. Its notifications,
/// result access and stop() stay on that same serial queue. Only the cancellation
/// flag crosses queues so a new keystroke can interrupt a large result batch.
private final class SpotlightRequest: NSObject, @unchecked Sendable {
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Rove Spotlight"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    private let cancelled = OSAllocatedUnfairLock(initialState: false)
    private let filter: SpotlightFilename
    private let report: @MainActor @Sendable (SpotlightRequest, SearchSnapshot?, Bool) -> Void
    private var query: NSMetadataQuery?
    private var lookingForPrefixes = false
    private var samples = SpotlightSamples()

    init(
        _ filter: SpotlightFilename,
        report: @escaping @MainActor @Sendable (SpotlightRequest, SearchSnapshot?, Bool) -> Void
    ) {
        self.filter = filter
        self.report = report
    }

    func start() {
        // A filename prefix is cheap to locate in the system index. Avoid a
        // broad substring search for each key in a burst of typing.
        let prefix = filter.hasUsefulPrefix
        schedule(prefix: prefix, after: prefix ? 0.005 : 0.035)
    }

    private func schedule(prefix: Bool, after delay: Double) {
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.cancelled.withLock({ $0 }) else { return }
            Self.queue.addOperation { self.begin(prefix: prefix) }
        }
    }

    func cancel() {
        cancelled.withLock { $0 = true }
        Self.queue.addOperation { self.stop() }
    }

    private func begin(prefix: Bool) {
        guard !cancelled.withLock({ $0 }) else { return }
        lookingForPrefixes = prefix
        let query = NSMetadataQuery()
        self.query = query
        query.operationQueue = Self.queue
        query.searchScopes = [NSMetadataQueryLocalComputerScope]
        query.predicate = prefix ? filter.prefixPredicate : filter.predicate
        query.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemLastUsedDateKey, ascending: false)]
        query.notificationBatchingInterval = 0.012
        for name in [Notification.Name.NSMetadataQueryGatheringProgress, .NSMetadataQueryDidFinishGathering] {
            NotificationCenter.default.addObserver(self, selector: #selector(receive), name: name, object: query)
        }
        guard query.start() else { return completePhase(nil) }
        DispatchQueue.global().asyncAfter(deadline: .now() + (prefix ? 0.12 : 12)) { [weak self] in
            guard let self else { return }
            Self.queue.addOperation {
                guard self.query != nil, self.lookingForPrefixes == prefix else { return }
                self.completePhase(nil)
            }
        }
    }

    private func stop() {
        guard let query else { return }
        self.query = nil
        NotificationCenter.default.removeObserver(self)
        query.stop()
    }

    private func completePhase(_ snapshot: SearchSnapshot?) {
        stop()
        guard !cancelled.withLock({ $0 }) else { return }
        if lookingForPrefixes {
            samples.finishPrefix(snapshot)
            if let snapshot, !snapshot.entries.isEmpty {
                DispatchQueue.main.async { self.report(self, snapshot, false) }
            }
            // Let the next keystroke cancel the broader pass. With no
            // prefix hits, proceed straight to substring matches.
            schedule(prefix: false, after: samples.leading.isEmpty ? 0 : 0.045)
        } else {
            DispatchQueue.main.async { self.report(self, snapshot, true) }
        }
    }

    @objc private func receive(_ notification: Notification) {
        let done = notification.name == .NSMetadataQueryDidFinishGathering
        guard let query, (notification.object as? NSMetadataQuery) === query,
            !cancelled.withLock({ $0 }), samples.shouldRead(done: done, count: query.resultCount)
        else { return }
        query.disableUpdates()
        let snapshot = filter.snapshot(
            count: query.resultCount, partial: lookingForPrefixes || !done, leading: samples.leading,
            cancelled: { self.cancelled.withLock { $0 } },
            read: { index in
                let item = query.result(at: index) as? NSMetadataItem
                return item?.values(forAttributes: SpotlightFilename.attributes)
            })
        query.enableUpdates()
        guard let snapshot else { return }
        if done || (lookingForPrefixes && !snapshot.entries.isEmpty) {
            completePhase(snapshot)
        } else if !snapshot.entries.isEmpty {
            DispatchQueue.main.async { self.report(self, snapshot, false) }
        }
    }
}

struct SpotlightFilename: Sendable {
    private let terms: [String]
    private let phrase: String
    private let hidden: Bool
    private let limit: Int

    init?(_ text: String, hidden: Bool, limit: Int) {
        guard limit > 0, text.utf8.count <= 1024, !text.contains("/"), !text.contains("\0") else { return nil }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty, words.count <= 32 else { return nil }
        terms = words
        phrase = words.joined(separator: " ")
        self.hidden = hidden
        self.limit = min(200, limit)
    }

    // Spotlight drops matches for terms ending in a bare dot, including
    // "TextEdit." immediately before typing "app". Broaden only the lookup.
    // The ranker below always verifies the original literal characters.
    private func needle(_ term: String) -> String {
        guard term.hasSuffix(".") else { return term }
        var trimmed = term[...]
        while trimmed.last == "." { trimmed.removeLast() }
        return trimmed.isEmpty ? term : String(trimmed)
    }

    var hasUsefulPrefix: Bool { terms[0].prefix(3).count == 3 }

    var prefixPredicate: NSPredicate {
        NSPredicate(format: "%K BEGINSWITH[cd] %@", NSMetadataItemFSNameKey, needle(terms[0]))
    }

    // CONTAINS with argument substitution keeps *, ?, backslashes and quotes
    // literal. Never feed user input to the metadata query language as syntax.
    var predicate: NSPredicate {
        // NSMetadataQuery requires two operands for every compound AND.
        // A single filename must be passed as a plain comparison.
        func comparison(_ term: String) -> NSPredicate {
            NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, needle(term))
        }
        return terms.dropFirst().reduce(comparison(terms[0])) { accumulated, term in
            NSCompoundPredicate(andPredicateWithSubpredicates: [accumulated, comparison(term)])
        }
    }

    static let attributes = [
        NSMetadataItemPathKey, NSMetadataItemContentTypeTreeKey, NSMetadataItemFSSizeKey,
        NSMetadataItemFSContentChangeDateKey, kMDItemFSInvisible as String,
        NSMetadataUbiquitousItemDownloadingStatusKey,
    ]

    /// Spotlight orders by recency. Re-rank just the leading candidates, leaving
    /// the rest in Spotlight even if a common substring matched millions of names.
    func snapshot(
        count: Int, partial: Bool = false, leading: [Entry] = [],
        cancelled: () -> Bool = { false }, read: (Int) -> [String: Any]?
    ) -> SearchSnapshot? {
        let inspected = min(count, partial ? 64 : max(64, limit * 3))
        var matches: [(entry: Entry, rank: Int)] = []
        var seen = Set<String>()
        var outsideSample = count > inspected ? Set(leading.map(\.id)) : []
        for index in 0..<inspected {
            if cancelled() { return nil }
            guard let metadata = read(index), let path = Self.userPath(metadata) else { continue }
            // New visibility data wins even if it filters the item out.
            if !outsideSample.isEmpty { outsideSample.remove(path) }
            guard let entry = entry(metadata, path: path), seen.insert(entry.id).inserted,
                let rank = rank(entry.name)
            else { continue }
            matches.append((entry, rank))
        }
        // A broad result can have more recent substring hits than our read
        // budget. Keep verified prefix hits outside that bounded sample.
        for entry in leading where outsideSample.contains(entry.id) && seen.insert(entry.id).inserted {
            if let rank = rank(entry.name) { matches.append((entry, rank)) }
        }
        matches.sort { $0.rank < $1.rank }
        return SearchSnapshot(
            entries: matches.prefix(limit).map(\.entry), scanned: inspected, matched: count, skipped: 0)
    }

    private func rank(_ name: String) -> Int? {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        // Verify even punctuation literally against the final path component.
        guard terms.allSatisfy({ name.range(of: $0, options: options) != nil }) else { return nil }
        if name.compare(phrase, options: options) == .orderedSame { return 0 }
        if (name as NSString).deletingPathExtension.compare(phrase, options: options) == .orderedSame { return 1 }
        if let match = name.range(of: phrase, options: options) { return match.lowerBound == name.startIndex ? 2 : 3 }
        return name.range(of: terms[0], options: options.union(.anchored)) == nil ? 5 : 4
    }

    private static let packages: Set<String> = [
        "app", "bundle", "framework", "plugin", "appex", "xpc", "kext", "photoslibrary", "rtfd", "pages", "numbers",
        "key", "xcodeproj", "xcworkspace", "pkg", "saver", "playground", "musiclibrary",
    ]

    // Spotlight can return the APFS Data volume spelling of a user file.
    // Map known firmlinks before comparing identities or filtering system paths.
    // Avoid file-system lookups (including on offline iCloud items) while typing.
    private static let dataVolume = "/System/Volumes/Data"
    private static let userRoots = ["/Users/", "/Applications/", "/Volumes/", "/Library/", "/opt/", "/usr/local/"]

    private static func userPath(_ metadata: [String: Any]) -> String? {
        guard let path = metadata[NSMetadataItemPathKey] as? String, path.hasPrefix("/") else { return nil }
        guard path.hasPrefix("/System/Volumes/") else { return path }
        guard path.hasPrefix(dataVolume) else { return nil }
        let suffix = path.dropFirst(dataVolume.count)
        guard userRoots.contains(where: { suffix.hasPrefix($0) }),
            !suffix.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
        else { return nil }
        return String(suffix)
    }

    private func entry(_ metadata: [String: Any], path: String) -> Entry? {
        guard !path.hasPrefix("/System/Library/"),
            !path.contains("/Library/Caches/"), !path.contains("/Library/Mail/"), !path.contains("/Library/Messages/")
        else { return nil }
        let parts = path.split(separator: "/")
        let invisible = metadata[kMDItemFSInvisible as String] as? Bool == true || parts.contains { $0.hasPrefix(".") }
        guard hidden || !invisible, !parts.isEmpty else { return nil }
        for parent in parts.dropLast() {
            if let dot = parent.lastIndex(of: "."),
                Self.packages.contains(parent[parent.index(after: dot)...].lowercased())
            {
                return nil
            }
        }
        let types = metadata[NSMetadataItemContentTypeTreeKey] as? [String] ?? []
        let package =
            types.contains("com.apple.package") || types.contains("com.apple.bundle")
            || (path as NSString).pathExtension.lowercased() == "app"
        let folder = !package && (types.contains("public.directory") || types.contains("public.folder"))
        let offline =
            metadata[NSMetadataUbiquitousItemDownloadingStatusKey] as? String
            == NSMetadataUbiquitousItemDownloadingStatusNotDownloaded
        return Entry(
            url: URL(fileURLWithPath: path, isDirectory: folder), isDirectory: folder,
            isLink: types.contains("public.symlink"),
            size: (metadata[NSMetadataItemFSSizeKey] as? NSNumber)?.int64Value ?? 0,
            modified: metadata[NSMetadataItemFSContentChangeDateKey] as? Date ?? .distantPast,
            isPackage: package, dataless: offline, hidden: invisible)
    }
}
