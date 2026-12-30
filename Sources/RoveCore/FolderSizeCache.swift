import Foundation
import Observation

/// A live, inspectable handle. A table row never needs to allocate one.
@MainActor @Observable public final class FolderMeter {
    public let root: URL
    public private(set) var version = 0
    public fileprivate(set) var result: FolderSize?
    public fileprivate(set) var progress: FolderSize?
    /// An early estimate while the visible child folders are being measured.
    /// It never substitutes for the final walk's mount and permission checks.
    public fileprivate(set) var completedChildBytes: Int64 = 0
    public fileprivate(set) var error: String?
    @ObservationIgnored private let cache: FolderSizeCache

    fileprivate init(_ root: URL, cache: FolderSizeCache) {
        self.root = root
        self.cache = cache
    }

    public func invalidate() { cache.invalidate(root.path) }
    fileprivate func expire() {
        version &+= 1
        result = nil
        progress = nil
        error = nil
    }

    public func update() async {
        guard result == nil, !Task.isCancelled else { return }
        // Avoid opening a folder for every row passed during key repeat.
        // The shared queue handles the backoff for repeated changes.
        if version == 0 { try? await Task.sleep(for: .milliseconds(55)) }
        guard !Task.isCancelled, result == nil else { return }
        await cache.inspect(self)
    }
}

/// Constructed off the UI thread alongside a listing. Membership is constant time,
/// including during a stream of events in a directory with many thousands of rows.
public struct FolderInventory: Sendable {
    let paths: [String]
    let membership: Set<String>
    public private(set) var directBytes: Int64
    public var isEmpty: Bool { paths.isEmpty }
    public var count: Int { paths.count }

    public init(paths: [String]) {
        self.paths = paths
        membership = Set(paths)
        directBytes = 0
    }

    /// For an unexpanded listing whose only edit is one direct file.
    /// Keep the set of child folders and adjust just the byte count.
    /// A saturated total cannot be decremented safely, so rebuild instead.
    public func replacingDirectFile(_ old: Entry, with new: Entry) -> Self? {
        guard old.id == new.id, !old.needsTotal, !new.needsTotal, !old.isLink, !new.isLink,
            old.size >= 0, new.size >= 0, old.size <= directBytes, directBytes < Int64.max
        else { return nil }
        let otherBytes = directBytes - old.size
        var result = self
        result.directBytes = otherBytes + min(new.size, Int64.max - otherBytes)
        return result
    }

    public init(entries: [Entry], depths: [UInt16] = [], include: (String) -> Bool = { _ in true }) {
        var directories = [String]()
        var bytes: Int64 = 0
        for (index, entry) in entries.enumerated() {
            if entry.needsTotal {
                if include(entry.id) { directories.append(entry.id) }
            } else if !entry.isLink, entry.size > 0,
                depths.isEmpty || (depths.indices.contains(index) && depths[index] == 0)
            {
                // In an expanded list, children already contribute to the
                // measured folder. Counting their bytes again overstates it.
                bytes += min(entry.size, Int64.max - bytes)
            }
        }
        paths = directories
        membership = Set(directories)
        directBytes = bytes
    }
}

/// Built on the operations actor. Thousands of files in one directory share
/// one ancestor chain. Names of individual files are never sent to the UI.
struct FolderSizeChanges: Sendable {
    private(set) var ancestors = Set<String>()
    private(set) var trees = Set<String>()

    mutating func record(_ url: URL, directory: Bool) {
        var path = url.path
        if directory { trees.insert(path) }
        while path != "/", let slash = path.utf8.lastIndex(of: 47) {
            path = slash == path.startIndex ? "/" : String(path[..<slash])
            if !ancestors.insert(path).inserted { break }
        }
    }

    func coversTree(_ path: String) -> Bool {
        var current = path
        while true {
            if trees.contains(current) { return true }
            guard current != "/", let slash = current.utf8.lastIndex(of: 47) else { return false }
            current = slash == current.startIndex ? "/" : String(current[..<slash])
        }
    }
}

/// Both panes and the inspector use the same bounded queue. Each open listing
/// contributes one event stream and a cursor, independent of the number of rows.
@MainActor public final class FolderSizeCache {
    private final class Listing {
        let root: String
        let inventory: FolderInventory
        let background: Bool
        let notify: (String) -> Void
        var visible: [String]
        var cursor = 0

        init(
            _ root: String, _ inventory: FolderInventory, _ visible: [String], _ background: Bool,
            _ notify: @escaping (String) -> Void
        ) {
            self.root = root
            self.inventory = inventory
            self.visible = visible
            self.background = background
            self.notify = notify
        }

        func wants(_ path: String) -> Bool {
            background ? inventory.membership.contains(path) : visible.contains(path)
        }
    }

    private final class Scope {
        var watch: TreeWatch?
        var touched = 0
        var keys = Set<String>()
        var includesNestedRows = false
    }

    private final class Record {
        weak var meter: FolderMeter?
        var scope: String
        var progress: FolderSize?
        var error: String?
        var waiters = [UUID: CheckedContinuation<Void, Never>]()
        var lastChange: ContinuousClock.Instant?
        var retry: ContinuousClock.Instant?
        var delay = 300
        init(_ scope: String) { self.scope = scope }
    }

    private struct Job {
        let id: UUID
        let started: ContinuousClock.Instant
        let task: Task<Void, Never>
    }

    private var scopes = [String: Scope]()
    private var records = [String: Record]()
    private struct Subtotal {
        var bytes: Int64 = 0
        var count = 0
    }
    private var children = [String: Subtotal]()
    private var listings = [UUID: Listing]()
    private var jobs = [String: Job]()
    private var inspectors = Set<String>()
    private var retries = Set<String>()
    private var observers = [UUID: (String) -> Void]()
    private var retryTimer: Task<Void, Never>?
    private var retryDeadline: ContinuousClock.Instant?
    private var scheduled = false
    private var stamp = 0
    private let capacity: Int
    private let parallelism: Int
    public private(set) var totals = [String: FolderSize]()

    public init(capacity: Int = 12, parallelism: Int = 2) {
        self.capacity = max(1, capacity)
        self.parallelism = max(1, min(4, parallelism))
    }

    deinit {
        for job in jobs.values { job.task.cancel() }
        retryTimer?.cancel()
    }

    public func progress(for path: String) -> FolderSize? { records[path]?.progress }
    public func error(for path: String) -> String? { records[path]?.error }
    public func observe(_ client: UUID, _ callback: ((String) -> Void)?) { observers[client] = callback }

    public func meter(for root: URL) -> FolderMeter {
        let key = root.path
        if let meter = records[key]?.meter { return meter }
        let parent = root.deletingLastPathComponent().path
        let scope = records[key]?.scope ?? (scopes[parent] == nil ? key : parent)
        ensureWatch(scope)
        let record = record(for: key, scope: scope)
        let meter = FolderMeter(root, cache: self)
        meter.result = totals[key]
        meter.completedChildBytes = children[key]?.bytes ?? 0
        meter.progress = record.progress
        meter.error = record.error
        record.meter = meter
        trim()
        return meter
    }

    /// The caller passes only the current viewport on scroll, never the full list.
    public func track(
        _ client: UUID, root: URL, inventory: FolderInventory, visible: [String],
        background: Bool = true, onChange: @escaping (String) -> Void
    ) {
        if inventory.isEmpty {
            untrack(client)
            return
        }
        let key = root.path
        ensureWatch(key)
        listings[client] = Listing(key, inventory, visible, background, onChange)
        rebalance()
        trim()
    }

    public func setVisible(_ paths: [String], for client: UUID) {
        guard let list = listings[client], list.visible != paths else { return }
        list.visible = paths
        rebalance()
    }

    public func untrack(_ client: UUID) {
        guard listings.removeValue(forKey: client) != nil else { return }
        rebalance()
        trim()
    }

    private func record(for path: String, scope: String) -> Record {
        if let existing = records[path] { return existing }
        let result = Record(scope)
        records[path] = result
        if let listing = scopes[scope] {
            listing.keys.insert(path)
            if !listing.includesNestedRows, path != scope, let end = path.utf8.lastIndex(of: 47) {
                listing.includesNestedRows = end != path.startIndex && path[..<end] != scope
            }
        }
        return result
    }

    private func ensureWatch(_ key: String) {
        stamp &+= 1
        let scope = scopes[key] ?? Scope()
        scope.touched = stamp
        scopes[key] = scope
        guard scope.watch?.isValid != true else { return }
        // Don't reuse an unmonitored answer across visits.
        invalidateBatch(scope.keys)
        let url = URL(fileURLWithPath: key, isDirectory: true)
        scope.watch = TreeWatch(url) { [weak self] changes in
            self?.changed(root: key, paths: changes)
        }
    }

    private func trim() {
        // Keep every active listing intact, including a very large size sort.
        // Old listings are evicted as units so a warm visit is all-or-nothing.
        guard scopes.count > capacity || records.count > 16_384 else { return }
        let active = Set(listings.values.map(\.root))
        for (root, scope) in scopes.sorted(by: { $0.value.touched < $1.value.touched }) {
            if scopes.count <= capacity && records.count <= 16_384 { break }
            if active.contains(root) { continue }
            if scope.keys.contains(where: { key in
                records[key]?.meter != nil || jobs[key] != nil || listings.values.contains { $0.wants(key) }
            }) {
                continue
            }
            for path in scope.keys {
                records[path] = nil
                store(nil, for: path)
                retries.remove(path)
            }
            scopes[root] = nil
        }
    }

    private func changed(root: String, paths: [String]?) {
        guard let scope = scopes[root], !scope.keys.isEmpty else { return }
        guard let paths, paths.count < 4096 else {
            invalidateBatch(scope.keys)
            return
        }
        var affected = Set<String>()
        // FSEvents can report the physical path for these macOS aliases.
        let prefix = root + "/"
        let alias = prefix.hasPrefix("/tmp/") || prefix.hasPrefix("/var/") || prefix.hasPrefix("/etc/")
        for path in paths {
            var current = path
            if alias && current.hasPrefix("/private/") { current.removeFirst(8) }
            if current == root {
                affected.formUnion(scope.keys)
                break
            }
            // Shared ancestors were already handled for an earlier event
            // in this batch. Avoid reconstructing the path through NSString.
            while true {
                if scope.keys.contains(current), !affected.insert(current).inserted { break }
                guard current != root, current != "/", let slash = current.utf8.lastIndex(of: 47) else { break }
                current = slash == current.startIndex ? "/" : String(current[..<slash])
            }
            if affected.count == scope.keys.count { break }
        }
        invalidateBatch(affected)
    }

    /// An incremental sum avoids folding a very large directory on each
    /// inspector redraw. Count only immediate children to prevent double counting.
    @discardableResult private func store(_ result: FolderSize?, for path: String) -> String? {
        let prior = totals[path]
        totals[path] = result
        guard prior != nil || result != nil, path != "/", let slash = path.utf8.lastIndex(of: 47) else { return nil }
        let parent = slash == path.startIndex ? "/" : String(path[..<slash])
        var sum = children[parent] ?? Subtotal()
        if let prior {
            sum.count -= 1
            sum.bytes = max(0, sum.bytes - prior.bytes)
        }
        if let result {
            sum.count += 1
            sum.bytes += min(result.bytes, Int64.max - sum.bytes)
        }
        children[parent] = sum.count == 0 ? nil : sum
        if let meter = records[parent]?.meter, meter.completedChildBytes != sum.bytes {
            meter.completedChildBytes = sum.bytes
        }
        return parent
    }

    private func invalidateBatch(_ paths: Set<String>) {
        for path in paths { invalidate(path, alongside: paths) }
    }

    /// A successful Rove operation can refresh immediately, even when macOS
    /// is still delivering an earlier batch of events from a large transfer.
    public func didCommit(_ outcome: FileOperations.Outcome) {
        let changes = outcome.sizeChanges
        guard !records.isEmpty, !changes.ancestors.isEmpty else { return }
        var affected = changes.ancestors.filter { records[$0] != nil }
        if !changes.trees.isEmpty {
            // A flat listing needs only direct dictionary lookups, even for
            // a single rename in a folder with tens of thousands of rows.
            affected.formUnion(changes.trees.filter { records[$0] != nil })
            for (root, scope) in scopes {
                if changes.coversTree(root) {
                    affected.formUnion(scope.keys)
                } else if scope.includesNestedRows && changes.ancestors.contains(root) {
                    // A recursive search or an expanded folder can have
                    // cached descendants in a higher listing's watch.
                    affected.formUnion(scope.keys.filter(changes.coversTree))
                }
            }
        }
        guard !affected.isEmpty else { return }
        for path in affected { invalidate(path, alongside: affected, committed: true) }
        // A visible total may now need a worker held by an offscreen walk.
        rebalance()
    }

    public func invalidate(_ path: String) {
        invalidate(path, alongside: [])
    }

    private func invalidate(_ path: String, alongside batch: Set<String>, committed: Bool = false) {
        guard let item = records[path] else { return }
        let wasBusy = jobs[path] != nil
        jobs.removeValue(forKey: path)?.task.cancel()
        let parent = store(nil, for: path)
        item.progress = nil
        item.error = nil
        item.meter?.expire()
        // A parent may have reused this total from a different pane's
        // watch. Expire that result or in-flight walk too. A single event
        // batch must only advance each meter and its retry delay once.
        if let parent, !batch.contains(parent), totals[parent] != nil || jobs[parent] != nil {
            invalidate(parent, alongside: batch, committed: committed)
        }
        notify(path)
        // An isolated save can refresh on the next queue turn. Debounce
        // repeated writes and back off if they interrupt an active walk.
        let now = ContinuousClock.now
        let waiting = item.retry.map { $0 > now } ?? false
        let burst =
            !committed && (waiting || (item.lastChange.map { wasBusy || now - $0 < .milliseconds(300) } ?? false))
        item.lastChange = committed ? nil : now
        if committed { item.delay = 300 }
        if burst && wasBusy { item.delay = min(max(300, item.delay) * 2, 8_000) }
        if burst {
            let foreground = item.meter != nil || visible(path)
            let delay = foreground ? item.delay : max(300, item.delay)
            item.retry = now.advanced(by: .milliseconds(delay))
        } else {
            item.retry = nil
        }
        if wanted(path) { retries.insert(path) }
        schedule()
    }

    // Wake once for the earliest pending retry instead of polling
    // every directory throughout a backoff period.
    private func scheduleRetry(at deadline: ContinuousClock.Instant) {
        if let retryDeadline, retryDeadline <= deadline { return }
        retryTimer?.cancel()
        retryDeadline = deadline
        retryTimer = Task { [weak self] in
            try? await Task.sleep(until: deadline, tolerance: .milliseconds(10), clock: .continuous)
            guard let self, !Task.isCancelled else { return }
            self.retryTimer = nil
            self.retryDeadline = nil
            self.schedule()
        }
    }

    fileprivate func inspect(_ meter: FolderMeter) async {
        let path = meter.root.path
        guard let item = records[path], totals[path] == nil, item.error == nil else { return }
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { wait in
                item.waiters[id] = wait
                inspectors.insert(path)
                rebalance()
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.stopWaiting(path, id) }
        }
    }

    private func stopWaiting(_ path: String, _ id: UUID) {
        guard let item = records[path] else { return }
        item.waiters.removeValue(forKey: id)?.resume()
        if item.waiters.isEmpty { inspectors.remove(path) }
        rebalance()
    }

    private func wanted(_ path: String) -> Bool {
        inspectors.contains(path) || listings.values.contains { $0.wants(path) }
    }

    private func visible(_ path: String) -> Bool {
        listings.values.contains { $0.visible.contains(path) }
    }

    private func available(_ path: String) -> Bool {
        guard totals[path] == nil, jobs[path] == nil, records[path]?.error == nil else { return false }
        if let until = records[path]?.retry, until > .now {
            retries.insert(path)
            scheduleRetry(at: until)
            return false
        }
        // A background cursor can pass a row that was just invalidated.
        // Wait for that retry as well as running jobs so the parent's walk
        // can reuse every child and the inspector agrees with the table.
        for list in listings.values where list.root == path && list.background {
            let folders = list.inventory.membership
            if list.cursor < list.inventory.count || jobs.keys.contains(where: folders.contains)
                || !retries.isDisjoint(with: folders)
            {
                return false
            }
        }
        return true
    }

    private func rebalance() {
        let inspect = inspectors.contains(where: available)
        let foreground = inspect || listings.values.contains { $0.visible.contains(where: available) }
        var preempt = jobs.count >= parallelism && foreground
        for (path, job) in jobs where !inspectors.contains(path) {
            let needed = wanted(path)
            if !needed || (preempt && (inspect || !visible(path))) {
                job.task.cancel()
                jobs[path] = nil
                if needed { retries.insert(path) }
                preempt = false
            }
        }
        schedule()
    }

    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        // Coalesce both panes and let AppKit finish laying out the viewport.
        Task { @MainActor [weak self] in
            self?.scheduled = false
            self?.pump()
        }
    }

    private func next() -> String? {
        for path in inspectors where available(path) { return path }
        for list in listings.values {
            for path in list.visible where list.inventory.membership.contains(path) && available(path) {
                _ = record(for: path, scope: list.root)
                return path
            }
        }
        for path in retries {
            if !wanted(path) || totals[path] != nil || records[path]?.error != nil {
                retries.remove(path)
            } else if available(path) {
                return path
            }
        }
        var advanced = false
        for list in listings.values where list.background {
            var budget = 512
            while list.cursor < list.inventory.count {
                advanced = true
                let key = list.inventory.paths[list.cursor]
                list.cursor += 1
                if available(key) {
                    _ = record(for: key, scope: list.root)
                    return key
                }
                // A folder also displayed as a root in another pane may have
                // been deferred while that pane was counting its children.
                if totals[key] == nil, jobs[key] == nil, records[key]?.error == nil {
                    _ = record(for: key, scope: list.root)
                    retries.insert(key)
                }
                budget -= 1
                if budget == 0 {
                    schedule()
                    return nil
                }
            }
        }
        if advanced { schedule() }
        return nil
    }

    private func pump() {
        while jobs.count < parallelism, let path = next() {
            retries.remove(path)
            let id = UUID()
            let started = ContinuousClock.now
            let reusable = children[path] == nil ? [:] : totals
            let task = Task.detached(priority: .utility) { [weak self] in
                do {
                    let url = URL(fileURLWithPath: path, isDirectory: true)
                    let value = try FolderSizer.measure(url, reusing: reusable) { [weak self] partial in
                        guard partial.bytes > 0 else { return }
                        Task { @MainActor [weak self] in self?.report(path, id, partial) }
                    }
                    await self?.finish(path, id, value, nil)
                } catch {
                    await self?.finish(path, id, nil, error.localizedDescription)
                }
            }
            jobs[path] = Job(id: id, started: started, task: task)
        }
    }

    private func report(_ path: String, _ id: UUID, _ value: FolderSize) {
        guard jobs[path]?.id == id, let item = records[path] else { return }
        item.progress = value
        item.meter?.progress = value
        if visible(path) { notify(path) }
    }

    private func finish(_ path: String, _ id: UUID, _ value: FolderSize?, _ error: String?) {
        guard let job = jobs[path], job.id == id, let item = records[path] else { return }
        jobs[path] = nil
        // A quick visible recount needn't wait 300 ms after a burst. Leave
        // 20 times the previous walk's cost between attempts, with a 50 ms
        // floor. Expensive, failed and interrupted walks keep the long delay.
        let cost = job.started.duration(to: .now) / .milliseconds(1)
        item.delay = value == nil ? 300 : Int(min(300, max(50, (20 * cost).rounded(.up))))
        item.retry = nil
        item.error = error
        item.progress = nil
        store(value, for: path)
        item.meter?.result = value
        item.meter?.progress = nil
        item.meter?.error = error
        inspectors.remove(path)
        let waiting = item.waiters
        item.waiters.removeAll()
        for wait in waiting.values { wait.resume() }
        notify(path)
        schedule()
    }

    private func notify(_ path: String) {
        for callback in observers.values { callback(path) }
        for list in listings.values where list.inventory.membership.contains(path) { list.notify(path) }
    }
}
