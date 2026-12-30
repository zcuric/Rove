import CRove
import Foundation

public struct FolderPreview: Sendable {
    public let count: Int
    public let directBytes: Int64
    public let sample: [Entry]

    public init(count: Int, directBytes: Int64, sample: [Entry]) {
        self.count = count
        self.directBytes = directBytes
        self.sample = sample
    }
}

public struct SearchSnapshot: Sendable {
    public let entries: [Entry]
    public let scanned: Int
    public let matched: Int
    public let skipped: Int
    public let excerpts: [String: String]

    public init(entries: [Entry], scanned: Int, matched: Int, skipped: Int, excerpts: [String: String] = [:]) {
        self.excerpts = excerpts
        self.entries = entries
        self.scanned = scanned
        self.matched = matched
        self.skipped = skipped
    }
}

/// One cache per pane. The short cache lock is separate from the cursor's
/// scan lock so invalidating on the UI thread never waits for a directory read.
public final class FileIndex: @unchecked Sendable {
    public typealias NameOrder = (ascending: Bool, foldersFirst: Bool)
    public static let resultLimit = 10_000
    private let cacheLock = NSLock()
    private var cache: Folder?

    public init() {}

    /// An event matters if its path or its immediate parent could be a result.
    /// Compare logical paths without stat calls, resolving aliases or guessing
    /// volume case sensitivity. Unknown spellings conservatively trigger a scan.
    public static func canAffectRecursiveSearch(_ path: String, root: String, hidden: Bool) -> Bool {
        guard !path.utf8.contains(0), !root.utf8.contains(0) else { return true }
        return rove_can_affect_recursive_search(path, root, hidden)
    }

    /// Only small directories need a full sort for the eight inspector links.
    /// In large ones we count everything and materialize just the visible names.
    public static func preview(_ root: URL, hidden: Bool) throws -> FolderPreview {
        try Task.checkCancellation()
        let cursor = try Cursor(root: root, hidden: hidden, recursive: false)
        let threshold: UInt32 = 1_500
        rove_limit_preview(cursor.handle, threshold)
        while try cursor.step() { try Task.checkCancellation() }
        let result = rove_preview(cursor.handle)
        let small = result.count <= threshold
        let sample = try cursor.entries(count: small ? cursor.count : min(cursor.count, 8)) { $0 }
        let sorted = small ? NameSort.sorted(sample, ascending: true, foldersFirst: true) : sample
        return FolderPreview(count: Int(result.count), directBytes: result.bytes, sample: Array(sorted.prefix(8)))
    }

    /// The inspector needs only eight names. On a local disk it can hand the
    /// same scan to the browser. Cap retained metadata even if a directory
    /// grows during enumeration. A truncated cursor is never searchable.
    public func preparePreview(
        _ root: URL, hidden: Bool, limit: Int, nameOrder: NameOrder? = nil,
        opening: @Sendable () -> Bool = { false }
    ) throws -> (preview: FolderPreview, listing: [Entry]?) {
        try Task.checkCancellation()
        let cursor = try Cursor(root: root, hidden: hidden, recursive: false)
        rove_limit_preview(cursor.handle, UInt32(clamping: max(8, limit)))
        var promoted = false
        repeat {
            try Task.checkCancellation()
            if !promoted, opening() {
                guard rove_promote_preview(cursor.handle) else { throw CancellationError() }
                promoted = true
            }
        } while try cursor.step()
        let info = rove_preview(cursor.handle)
        let count = Int(info.count)
        guard promoted || count <= limit, cursor.count == info.count else {
            let sample = try cursor.entries(count: min(cursor.count, 8)) { $0 }
            return (FolderPreview(count: count, directBytes: info.bytes, sample: sample), nil)
        }
        let entries = try cursor.makeListing(nameOrder)
        let slot = folder(root, hidden: hidden, refresh: true).direct
        slot.scanLock.withLock {
            slot.cursor = cursor
            slot.finished = true
        }
        return (FolderPreview(count: count, directBytes: info.bytes, sample: Array(entries.prefix(8))), entries)
    }

    /// A single file event may leave the directory names intact. Retain
    /// only a complete tree, with a mandatory check before its next use.
    /// Never wait on a worker or carry an earlier, unverified edit forward.
    public func invalidate(recheckingFile path: String? = nil) {
        let old = cacheLock.withLock {
            let previous = cache
            cache = nil
            if let path, let previous, let tree = previous.tree, tree.scanLock.try() {
                defer { tree.scanLock.unlock() }
                if tree.finished, tree.use == .shared, tree.pendingFile == nil {
                    let fresh = Folder(root: previous.root, hidden: previous.hidden)
                    tree.pendingFile = path
                    fresh.tree = tree
                    cache = fresh
                }
            }
            return previous
        }
        if let old {
            // Releasing thousands of URL objects can stall keyboard input.
            DispatchQueue.global(qos: .utility).async { withExtendedLifetime(old) {} }
        }
    }

    /// A deep edit doesn't change the list currently on screen. Drop just the
    /// recursive snapshot so the next "Subfolders" search sees that edit.
    public func invalidateSubfolders() {
        let old = cacheLock.withLock {
            defer { cache?.tree = nil }
            return cache?.tree
        }
        if let old {
            DispatchQueue.global(qos: .utility).async { withExtendedLifetime(old) {} }
        }
    }

    /// Keep a completed, bounded local name index for another picker in the
    /// same pane. Closing a picker never waits for a directory read. A normal
    /// recursive search needs fresh metadata, even when the names still match.
    @discardableResult
    public func finishQuickOpen() -> Bool {
        guard let slot = cacheLock.withLock({ cache?.tree }) else { return false }
        if slot.parkForPicker() { return true }
        cacheLock.withLock { if cache?.tree === slot { cache?.tree = nil } }
        DispatchQueue.global(qos: .utility).async { withExtendedLifetime(slot) {} }
        return false
    }

    private func folder(_ root: URL, hidden: Bool, refresh: Bool = false) -> Folder {
        cacheLock.withLock {
            if !refresh, let cache, cache.root == root, cache.hidden == hidden { return cache }
            let next = Folder(root: root, hidden: hidden)
            cache = next
            return next
        }
    }

    /// Browsing builds the search index. Name ordering lets us construct each
    /// entry directly in display order while retaining the original search ranks.
    public func list(_ root: URL, hidden: Bool, nameOrder: NameOrder? = nil) throws -> [Entry] {
        try Task.checkCancellation()
        let slot = folder(root, hidden: hidden, refresh: true).direct
        return try slot.scanLock.withLock {
            try Task.checkCancellation()
            let cursor = try Cursor(root: root, hidden: hidden, recursive: false)
            slot.cursor = cursor
            do {
                while try cursor.step() { try Task.checkCancellation() }
            } catch {
                if !(error is CancellationError) { slot.cursor = nil }
                throw error
            }
            slot.finished = true
            return try cursor.makeListing(nameOrder)
        }
    }

    /// A single file event in a directory whose identity and timestamps are
    /// unchanged. The caller must relist on nil. Keep the table, name index
    /// and file predicates on the same version under the existing scan lock.
    public func refreshFile(
        _ path: String, in root: URL, hidden: Bool, rows: [Entry]
    ) -> (entries: [Entry], row: Int)? {
        let direct: Cache? = cacheLock.withLock {
            guard let cache, cache.root == root, cache.hidden == hidden else { return nil }
            return cache.direct
        }
        guard let direct, direct.scanLock.try() else { return nil }
        defer { direct.scanLock.unlock() }
        guard !Task.isCancelled, direct.finished, direct.use == .shared,
            let cursor = direct.cursor, let listing = cursor.listing, listing.entries == rows,
            let source = cursor.refreshFile(path)
        else { return nil }
        let row = Int(listing.positions?[Int(source)] ?? source)
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let info = rove_read(cursor.handle, source, &buffer)
        let next = Entry(path: rows[row].id, metadata: info)
        var entries = rows
        if entries[row] != next {
            entries[row] = next
            cursor.listing = Cursor.Listing(entries: entries, positions: listing.positions)
        }
        return (entries, row)
    }

    /// Call from a background task. Progress is delivered synchronously on that
    /// task. A cancelled cursor is resumable by a later query of the same scope.
    public func search(
        _ root: URL, query: String, hidden: Bool, recursive: Bool, limit: Int = FileIndex.resultLimit,
        reportProgress: Bool = true, progress: @escaping @Sendable (SearchSnapshot) -> Void
    ) throws -> SearchSnapshot {
        try Task.checkCancellation()
        let limit = min(Self.resultLimit, max(1, limit))
        return try scan(
            root, compiled: SearchQuery(query, limit: limit), hidden: hidden, recursive: recursive,
            paths: false, limit: limit, reportProgress: reportProgress, progress: progress)
    }

    /// Answer a bounded plain name edit before the keyboard event returns.
    /// Leave contended locks, broad searches and all I/O to the worker.
    public func cachedNameSearch(
        _ root: URL, query: String, hidden: Bool, allowFullScan: Bool = true
    ) -> SearchSnapshot? {
        guard !Task.isCancelled, !query.isEmpty, query.utf8.count <= 64,
            !query.contains(":"), cacheLock.try()
        else { return nil }
        let current = cache
        cacheLock.unlock()
        guard let current, current.root == root, current.hidden == hidden else { return nil }
        let slot = current.direct
        guard slot.scanLock.try() else { return nil }
        defer { slot.scanLock.unlock() }
        guard slot.finished, slot.use == .shared, slot.expires >= .now,
            let cursor = slot.cursor, cursor.listing != nil
        else { return nil }
        let canScan = allowFullScan && cursor.count <= 1024
        // A complete, sparse ranking bounds the work independently of the
        // directory size. Only a folded extension may use those candidates.
        let limit: Int
        if canScan {
            limit = max(1, Int(cursor.count))
        } else {
            guard let prior = cursor.previousName, prior.hits.count <= 128 else { return nil }
            limit = max(1, prior.hits.count)
        }
        guard let compiled = try? SearchQuery(query, limit: limit),
            compiled.contents.isEmpty, compiled.tags.isEmpty, let raw = rove_plain_name(compiled.handle)
        else { return nil }
        let name = String(cString: raw)
        if !cursor.refine(compiled, name: name, paths: false) {
            guard canScan else { return nil }
            rove_evaluate(compiled.handle, cursor.handle, 0, cursor.count)
        }
        return try? cursor.snapshot(compiled, scanned: cursor.count, limit: limit, capacity: limit, remember: name)
    }

    /// Share the pane's directory cursor, cancellation and top-k ranking.
    /// Only a subfolder lookup can match the path above a filename.
    public func quickOpen(
        _ root: URL, query: QuickOpenQuery, hidden: Bool, recursive: Bool = false, limit: Int = 200,
        reportProgress: Bool = true, progress: @escaping @Sendable (SearchSnapshot) -> Void = { _ in }
    ) throws -> SearchSnapshot {
        try Task.checkCancellation()
        let limit = min(Self.resultLimit, max(1, limit))
        return try scan(
            root, compiled: SearchQuery(query, limit: limit, recursive: recursive), hidden: hidden,
            recursive: recursive, paths: recursive, limit: limit, reportProgress: reportProgress, progress: progress)
    }

    private func scan(
        _ root: URL, compiled: SearchQuery, hidden: Bool, recursive: Bool, paths: Bool, limit: Int,
        reportProgress: Bool = true, progress: @escaping @Sendable (SearchSnapshot) -> Void
    ) throws -> SearchSnapshot {
        try Task.checkCancellation()
        let current = folder(root, hidden: hidden)
        let slot: Cache =
            recursive
            ? cacheLock.withLock {
                if let tree = current.tree { return tree }
                let tree = Cache()
                current.tree = tree
                return tree
            } : current.direct
        return try slot.scanLock.withLock {
            try Task.checkCancellation()
            // Browser watches catch direct changes. Also bound staleness when a
            // different app modifies a deeply nested item outside that watch.
            var scan = slot.cursor == nil || slot.expires < .now || (!paths && slot.use != .shared)
            let pending = slot.pendingFile
            slot.pendingFile = nil
            if !scan, let path = pending, let cursor = slot.cursor {
                do {
                    scan = try !cursor.foldersUnchanged() || cursor.refreshFile(path) == nil
                } catch {
                    // A cancelled validation cannot leave a stale cursor
                    // available to a concurrent picker or a later query.
                    slot.cursor = nil
                    throw error
                }
            }
            if !scan, slot.use == .parked, let cursor = slot.cursor {
                scan = try !cursor.foldersUnchanged()
                slot.use = .namesOnly
            }
            if scan {
                slot.cursor = nil
                let fresh = try Cursor(root: root, hidden: hidden, recursive: recursive)
                // Collect stamps only for Quick Open or after the first
                // live edit. An ordinary cold search does no extra work.
                if paths || pending != nil { rove_track_picker(fresh.handle) }
                slot.cursor = fresh
            }
            guard let cursor = slot.cursor else { throw POSIXError(.ENOMEM) }
            let needsFilter = !compiled.contents.isEmpty || !compiled.tags.isEmpty
            let filter = needsFilter ? FilePredicate(cursor, query: compiled) : nil
            let batch: UInt32 = !compiled.contents.isEmpty ? 8 : needsFilter ? 96 : 8192
            let name = needsFilter ? nil : rove_plain_name(compiled.handle).map { String(cString: $0) }
            var evaluated: UInt32 = 0
            if let name, cursor.refine(compiled, name: name, paths: paths) {
                evaluated = cursor.count
            }
            var nextReport = ContinuousClock.now.advanced(by: .milliseconds(36))
            do {
                repeat {
                    try Task.checkCancellation()
                    let high = min(cursor.count, evaluated + batch)
                    if evaluated < high {
                        if let filter {
                            filter.evaluate(from: evaluated, to: high)
                        } else {
                            rove_evaluate(compiled.handle, cursor.handle, evaluated, high)
                        }
                        evaluated = high
                    }
                    if reportProgress && ContinuousClock.now >= nextReport {
                        progress(
                            try cursor.snapshot(compiled, scanned: evaluated, limit: min(limit, 256), capacity: limit))
                        try Task.checkCancellation()
                        nextReport = .now.advanced(by: .milliseconds(150))
                    }
                    if evaluated == cursor.count, try !cursor.step() { break }
                } while true
                if recursive && !slot.finished {
                    slot.expires = .now.addingTimeInterval(30)
                }
                slot.finished = true
                return try cursor.snapshot(
                    compiled, scanned: evaluated, limit: limit, capacity: limit, remember: name, paths: paths)
            } catch {
                if error is CancellationError {
                    if recursive && !slot.finished { slot.expires = .now.addingTimeInterval(30) }
                } else {
                    slot.cursor = nil
                }
                throw error
            }
        }
    }

    // Independent locks let a direct search start even while a cancelled
    // recursive scan is finishing a slow filesystem call in a subfolder.
    private final class Folder: @unchecked Sendable {
        let root: URL
        let hidden: Bool
        let direct = Cache()
        var tree: Cache?  // Only read or swapped under cacheLock.
        init(root: URL, hidden: Bool) {
            self.root = root
            self.hidden = hidden
        }
    }

    private final class Cache: @unchecked Sendable {
        let scanLock = NSLock()
        // Rechecking the directories validates names. Only a fresh scan
        // can also supply file metadata to the main search field.
        enum Use { case shared, parked, namesOnly }
        var use = Use.shared
        var cursor: Cursor? {
            didSet {
                finished = false
                use = .shared
            }
        }
        var finished = false
        var pendingFile: String?
        var expires = Date.distantFuture

        func parkForPicker() -> Bool {
            guard scanLock.try() else { return false }
            defer { scanLock.unlock() }
            guard finished, pendingFile == nil, let cursor, rove_picker_folders(cursor.handle) > 0, expires > .now,
                cursor.textIndex == nil, cursor.tagsByRow.isEmpty, cursor.untagged.isEmpty
            else { return false }

            // Reopening never renews the original 30-second deadline.
            if use == .shared {
                let end = expires
                let deadline = DispatchTime.now() + end.timeIntervalSinceNow
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: deadline) { [weak self] in
                    guard let self else { return }
                    self.scanLock.withLock {
                        if self.use == .parked && self.expires == end { self.cursor = nil }
                    }
                }
            }
            use = .parked
            return true
        }
    }
}

private final class Cursor {
    let handle: OpaquePointer
    let root: URL
    // Search hits always refer to scan rows. A sorted listing needs only one
    // inverse permutation to serve those hits from the same array of entries.
    struct Listing {
        let entries: [Entry]
        let positions: [UInt32]?

        subscript(row: Int) -> Entry {
            guard let positions else { return entries[row] }
            return entries[Int(positions[row])]
        }
    }

    var listing: Listing?
    // Shared only under this cursor's scan lock. Replacing the cursor on
    // invalidation discards both the index and its candidate row numbers.
    var previousName: (term: String, paths: Bool, hits: [RoveHit])?
    var untagged = IndexSet()
    var textIndex: TextSearch?
    var tagsByRow = [UInt32: [String]]()
    var count: UInt32 { rove_count(handle) }

    init(root: URL, hidden: Bool, recursive: Bool) throws {
        self.root = root
        guard let index = rove_create(root.path, hidden, recursive) else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: root.path])
        }
        handle = index
    }

    deinit { rove_destroy(handle) }

    func refreshFile(_ path: String) -> UInt32? {
        guard !path.utf8.contains(0) else { return nil }
        let source = rove_refresh_file(handle, path)
        guard source < count else { return nil }
        textIndex = nil
        tagsByRow[source] = nil
        untagged.remove(Int(source))
        return source
    }

    func foldersUnchanged() throws -> Bool {
        let total = rove_picker_folders(handle)
        var first: UInt32 = 0
        while first < total {
            try Task.checkCancellation()
            let end = min(first + 32, total)
            guard rove_picker_unchanged(handle, first, end) else { return false }
            first = end
        }
        return total > 0
    }

    func step() throws -> Bool {
        let result = rove_step(handle)
        if result < 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(-result), userInfo: [NSFilePathErrorKey: root.path])
        }
        return result != 0
    }

    /// The caller holds the scan lock over the fully built index. During
    /// concurrentPerform the index and order are immutable, each lane
    /// initializes a disjoint range, and no buffer escapes the join.
    private struct ListingWriter: @unchecked Sendable {
        let handle: OpaquePointer
        let keys: [RoveNameRow]?
        let start: UnsafeMutablePointer<Entry>
        func fill(_ range: Range<Int>) {
            var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            for i in range {
                let info = rove_read(handle, keys?[i].index ?? UInt32(i), &path)
                start.advanced(by: i).initialize(to: Entry(path: String(cString: path), metadata: info))
            }
        }
    }

    private func decodeListing(count n: UInt32, keys: [RoveNameRow]? = nil) throws -> [Entry] {
        let workers = min(4, Int(n) / 8_192)
        guard workers > 1, !ProcessInfo.processInfo.isLowPowerModeEnabled else {
            return try entries(count: n) { keys?[Int($0)].index ?? $0 }
        }
        // Keep cancellation bounded even for folders with millions of files.
        return try [Entry](unsafeUninitializedCapacity: Int(n)) { buffer, initialized in
            let writer = ListingWriter(handle: handle, keys: keys, start: buffer.baseAddress!)
            while initialized < buffer.count {
                try Task.checkCancellation()
                let base = initialized
                let length = min(buffer.count - base, workers * 8192)
                DispatchQueue.concurrentPerform(iterations: workers) { i in
                    let range = (base + length * i / workers)..<(base + length * (i + 1) / workers)
                    writer.fill(range)
                }
                initialized += length
            }
            try Task.checkCancellation()
        }
    }

    func makeListing(_ order: FileIndex.NameOrder?) throws -> [Entry] {
        try Task.checkCancellation()
        let n = count
        if let order, n > 1 {
            var keys = [RoveNameRow](repeating: RoveNameRow(), count: Int(n))
            if let bytes = rove_name_keys(handle, &keys, n) {
                try Task.checkCancellation()
                rove_name_order(&keys, Int(n), bytes, order.ascending, order.foldersFirst)
                try Task.checkCancellation()
                var positions = [UInt32](repeating: 0, count: Int(n))
                for i in keys.indices {
                    if i & 0x7fff == 0 { try Task.checkCancellation() }
                    positions[Int(keys[i].index)] = UInt32(i)
                }
                let sorted = try decodeListing(count: n, keys: keys)
                listing = Listing(entries: sorted, positions: positions)
                return sorted
            }
        }
        let raw = try decodeListing(count: n)
        listing = Listing(entries: raw, positions: nil)
        guard let order else { return raw }
        return NameSort.sorted(raw, ascending: order.ascending, foldersFirst: order.foldersFirst)
    }

    func entries(count: UInt32, row: (UInt32) -> UInt32) throws -> [Entry] {
        var result = [Entry]()
        result.reserveCapacity(Int(count))
        if let listing {
            for i in 0..<count {
                if i % 256 == 0 { try Task.checkCancellation() }
                result.append(listing[Int(row(i))])
            }
            return result
        }
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        for i in 0..<count {
            if i % 256 == 0 { try Task.checkCancellation() }
            let info = rove_read(handle, row(i), &path)
            result.append(Entry(path: String(cString: path), metadata: info))
        }
        return result
    }

    // A longer fuzzy term can only lose matches. Use the actual folded
    // bytes so a change in Unicode normalization falls back to a scan.
    func refine(_ query: SearchQuery, name: String, paths: Bool) -> Bool {
        guard let prior = previousName, prior.paths == paths, name.utf8.starts(with: prior.term.utf8)
        else { return false }
        rove_evaluate_hits(query.handle, handle, prior.hits, UInt32(prior.hits.count))
        return true
    }

    func snapshot(
        _ query: SearchQuery, scanned: UInt32, limit: Int, capacity: Int, remember term: String? = nil,
        paths: Bool = false
    ) throws -> SearchSnapshot {
        try Task.checkCancellation()
        let matched = Int(rove_match_count(query.handle))
        var ranked = [RoveHit](repeating: RoveHit(), count: min(matched, capacity))
        rove_ranked(query.handle, &ranked)
        let hits = try entries(count: UInt32(min(limit, ranked.count))) { ranked[Int($0)].row }
        // Never narrow from a progress snapshot or truncated top-k result.
        // Reuse the ranking buffer for sparse hits only (at most 16 KiB).
        if let term, term.utf8.count <= MAXPATHLEN, matched == ranked.count,
            matched <= 2048, matched <= Int(scanned) / 8
        {
            previousName = (term, paths, ranked)
        } else {
            previousName = nil
        }
        var excerpts = [String: String]()
        if !query.contents.isEmpty, let textIndex {
            for i in hits.indices {
                if let snippet = textIndex.excerpts[ranked[i].row] { excerpts[hits[i].id] = snippet }
            }
        }
        return SearchSnapshot(
            entries: hits, scanned: Int(scanned), matched: matched,
            skipped: Int(rove_skipped(handle)) + query.skipped, excerpts: excerpts)
    }
}

/// Runs only for explicit tag or text predicates, under the same cursor lock as
/// normal matching. Read metadata after the cheap filters and before the
/// top-k cutoff so a tagged item beyond the first 10,000 rows is discoverable.
private final class FilePredicate {
    let cursor: Cursor
    let query: SearchQuery
    private var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    init(_ cursor: Cursor, query: SearchQuery) {
        self.cursor = cursor
        self.query = query
        if !query.contents.isEmpty {
            if cursor.textIndex == nil { cursor.textIndex = TextSearch() }
            cursor.textIndex?.prepare(query.contents)
        }
    }
    func evaluate(from start: UInt32, to end: UInt32) {
        let context = Unmanaged.passUnretained(self).toOpaque()
        withExtendedLifetime(self) {
            rove_evaluate_filtered(
                query.handle, cursor.handle, start, end,
                { row, context in
                    guard let context, !Task.isCancelled else { return false }
                    return Unmanaged<FilePredicate>.fromOpaque(context).takeUnretainedValue().matches(row)
                }, context)
        }
    }

    private func matches(_ row: UInt32) -> Bool {
        if !query.tags.isEmpty && !matchTags(row) { return false }
        if query.contents.isEmpty { return true }
        return cursor.textIndex?.matches(row, query: query) {
            if let listing = cursor.listing { return listing[Int(row)] }
            let metadata = rove_read(cursor.handle, row, &path)
            return Entry(path: String(cString: path), metadata: metadata)
        } == true
    }

    private func matchTags(_ row: UInt32) -> Bool {
        let tags: [String]
        if cursor.untagged.contains(Int(row)) {
            tags = []
        } else if let cached = cursor.tagsByRow[row] {
            tags = cached
        } else {
            let url: URL
            if let listing = cursor.listing {
                let item = listing[Int(row)]
                guard !item.isLink else { return false }
                url = item.url
            } else {
                let metadata = rove_read(cursor.handle, row, &path)
                guard !metadata.link else { return false }
                url = URL(fileURLWithPath: String(cString: path), isDirectory: metadata.directory)
            }
            do {
                tags = try (url.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []).map(FinderTag.key)
                if tags.isEmpty {
                    cursor.untagged.insert(Int(row))
                } else if cursor.tagsByRow.count < 50_000 {
                    cursor.tagsByRow[row] = tags
                }
            } catch {
                query.skipped += 1
                return false
            }
        }
        return query.tags.allSatisfy { term in
            let includes = term.any ? !tags.isEmpty : tags.contains(term.name)
            return includes != term.excluding
        }
    }
}
