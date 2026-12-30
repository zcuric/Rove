import Darwin
import Foundation
import RoveCore

/// Only the immutable dispatch source crosses queues. macOS can hold open()
/// until a folder permission prompt is answered. Use a concurrent I/O queue
/// so neither the main actor nor a second pane waits for that decision.
final class DirectoryWatch: @unchecked Sendable {
    typealias Connection = (watch: DirectoryWatch?, stamp: Stamp?)
    private let source: DispatchSourceFileSystemObject
    private let descriptor: Int32

    private init?(
        _ path: String, onReplacement: (@MainActor @Sendable () -> Void)?,
        onChange: @escaping @MainActor @Sendable () -> Void
    ) {
        let fd = open(path, O_EVTONLY | O_CLOEXEC | O_DIRECTORY)
        guard fd >= 0 else { return nil }
        descriptor = fd
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete, .revoke], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let replaced = !self.source.data.isDisjoint(with: [.rename, .delete, .revoke])
            MainActor.assumeIsolated {
                if replaced, let onReplacement { onReplacement() } else { onChange() }
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    deinit { source.cancel() }

    // A rename followed by a replacement at the same path leaves the old
    // descriptor live. Never commit the replacement's stamp to that watch.
    private func verifiedStamp(_ path: String) -> Stamp? {
        var info = stat()
        guard let stamp = Stamp(path), fstat(descriptor, &info) == 0,
            info.st_dev == stamp.device, info.st_ino == stamp.inode
        else { return nil }
        return stamp
    }

    static func connect(
        _ path: String, using current: DirectoryWatch? = nil, stamp: Bool = false,
        on queue: DispatchQueue = .global(qos: .userInitiated),
        onReplacement: (@MainActor @Sendable () -> Void)? = nil,
        onChange: @escaping @MainActor @Sendable () -> Void
    ) async -> Connection {
        if current != nil && !stamp { return (current, nil) }
        return await withCheckedContinuation { result in
            queue.async {
                if let current, let match = current.verifiedStamp(path) {
                    result.resume(returning: (current, match))
                    return
                }
                let watch = DirectoryWatch(path, onReplacement: onReplacement, onChange: onChange)
                result.resume(returning: (watch, stamp ? watch?.verifiedStamp(path) : nil))
            }
        }
    }

    struct Stamp: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t
        let modified: Int
        let nanoseconds: Int
        let changed: Int
        let fraction: Int

        init?(_ path: String) {
            var s = stat()
            guard stat(path, &s) == 0, (s.st_mode & S_IFMT) == S_IFDIR else { return nil }
            device = s.st_dev
            inode = s.st_ino
            modified = s.st_mtimespec.tv_sec
            nanoseconds = s.st_mtimespec.tv_nsec
            changed = s.st_ctimespec.tv_sec
            fraction = s.st_ctimespec.tv_nsec
        }
    }
}

/// A change to a name normally reaches the directory descriptor first. A
/// write to the contents of an existing file only reaches the tree stream.
/// Keep both subscriptions live when a listing changes hands.
@MainActor final class DirectoryMonitor {
    let path: String
    private var descriptor: DirectoryWatch?
    private var events: TreeWatch?
    private var stamp: DirectoryWatch.Stamp?
    private var generation = 0
    private var pending: Task<DirectoryWatch.Connection, Never>?
    private let queue: DispatchQueue
    var needsWatch: Bool { descriptor == nil }
    var tracking: Bool { descriptor != nil && events?.isValid == true }
    var listingStamp: DirectoryWatch.Stamp? { tracking ? stamp : nil }
    var onChange: (([String]?) -> Void)?

    init(_ url: URL, queue: DispatchQueue = .global(qos: .userInitiated)) {
        self.queue = queue
        path = url.path
        watchTree(url)
    }

    private func watchTree(_ url: URL) {
        events = TreeWatch(url) { [weak self] paths in self?.onChange?(paths) }
    }

    private func rootReplaced() {
        // A descriptor follows the original inode, even if a different
        // directory already occupies its path. Reject late scan completions.
        generation &+= 1
        pending = nil
        descriptor = nil
        stamp = nil
        watchTree(URL(fileURLWithPath: path, isDirectory: true))
        onChange?(nil)
    }

    /// Mounted volumes and network providers can block on a synchronous
    /// stat. Leave their navigation to the normal background reader.
    nonisolated static func canCache(_ path: String) -> Bool {
        !path.hasPrefix("/Volumes/") && !path.hasPrefix("/Network/")
            && !path.hasPrefix("/System/Volumes/") && !path.hasPrefix("/net/")
            && !path.contains("/Library/CloudStorage/") && !path.contains("/Library/Mobile Documents/")
    }

    /// Open on the I/O queue immediately, even while AppKit is building a
    /// new window. A reader can wait for the watch without waiting for the
    /// main actor. Only the current request can publish the resulting stamp.
    struct Scan: Sendable {
        let connection: Task<DirectoryWatch.Connection, Never>
        let accept: @MainActor @Sendable (DirectoryWatch.Connection) -> Void
    }

    func prepareScan() -> Scan {
        generation &+= 1
        let current = generation
        stamp = nil
        // A refresh or a keystroke during a permission prompt can supersede
        // a scan. Share the open and let only the latest scan publish it.
        let opening =
            pending
            ?? Task.detached(priority: .userInitiated) { [path, descriptor, queue, weak self] in
                await DirectoryWatch.connect(
                    path, using: descriptor, stamp: Self.canCache(path), on: queue,
                    onReplacement: { [weak self] in self?.rootReplaced() }
                ) { [weak self] in self?.onChange?([path]) }
            }
        pending = opening
        return Scan(connection: opening) { [weak self] ready in
            guard let self, self.generation == current else { return }
            self.pending = nil
            guard !Task.isCancelled else { return }
            self.descriptor = ready.watch
            self.stamp = ready.stamp
        }
    }

    func beginScan() async {
        guard !Task.isCancelled else { return }
        let scan = prepareScan()
        scan.accept(await scan.connection.value)
    }
    var reusable: Bool {
        guard tracking, let stamp else { return false }
        return DirectoryWatch.Stamp(path) == stamp
    }
}

/// A short history of real sorted listings and their name indexes. Only one
/// pane can take a given listing. Dormant snapshots drop recursive indexes and
/// relinquish the whole listing on the first direct or descendant change.
@MainActor final class DirectoryHistory {
    struct Key: Equatable {
        let path: String
        let hidden: Bool
        let order: Order
        let ascending: Bool
        let foldersFirst: Bool

        @MainActor init(_ pane: Pane, destination: URL? = nil) {
            path = destination?.path ?? pane.root.path
            hidden = pane.hidden
            order = pane.order
            ascending = pane.ascending
            foldersFirst = pane.foldersFirst
        }
    }

    // Identity belongs to one validated visit. A dormant list can recognize
    // that exact visit without keeping its rows or file descriptors alive.
    final class Snapshot {
        let key: Key
        let rows: [Entry]
        let index: FileIndex
        let inventory: FolderInventory
        let monitor: DirectoryMonitor
        let selection: IndexSet
        let captured = Date()

        init(
            key: Key, rows: [Entry], index: FileIndex, inventory: FolderInventory,
            monitor: DirectoryMonitor, selection: IndexSet
        ) {
            self.key = key
            self.rows = rows
            self.index = index
            self.inventory = inventory
            self.monitor = monitor
            self.selection = selection
        }
    }

    private var snapshots = [Snapshot]()
    /// The inspector can disappear as soon as the user opens a folder.
    /// Transfer the single reader on the main actor. Only a flag checked
    /// between batches needs to cross to the worker.
    @MainActor final class Preparation {
        final class Intent: @unchecked Sendable {
            private let lock = NSLock()
            private var claimed = false
            func claim() { lock.withLock { claimed = true } }
            var opening: Bool { lock.withLock { claimed } }
        }

        typealias Result = (FolderPreview, [Entry]?, FolderInventory?)
        let monitor: DirectoryMonitor
        let key: Key
        let index = FileIndex()
        let intent = Intent()
        var task: Task<Result, Error>?
        var changed = false

        init(_ url: URL, key: Key) {
            monitor = DirectoryMonitor(url)
            self.key = key
        }

        func invalidate() {
            changed = true
            task?.cancel()
        }

        func finishOpening() async -> Snapshot? {
            guard let task else { return nil }
            let result = await withTaskCancellationHandler(
                operation: { try? await task.value }, onCancel: { task.cancel() })
            guard !Task.isCancelled, !changed, !task.isCancelled,
                let (_, listing, stats) = result, let rows = listing, let inventory = stats, monitor.reusable
            else { return nil }
            return Snapshot(
                key: key, rows: rows, index: index, inventory: inventory, monitor: monitor, selection: [])
        }
    }

    private var preparation: Preparation?
    private var pressure: DispatchSourceMemoryPressure?
    private let itemLimit: Int
    private let rowLimit: Int
    var count: Int { snapshots.count }

    init(itemLimit: Int = 6, rowLimit: Int = 96_000) {
        self.itemLimit = itemLimit
        self.rowLimit = rowLimit
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.purge() }
        }
        pressure.resume()
        self.pressure = pressure
    }
    deinit { pressure?.cancel() }

    typealias ReadPreview =
        @Sendable (FileIndex, URL, Bool, Int, FileIndex.NameOrder?) async throws
        -> (preview: FolderPreview, listing: [Entry]?)

    /// Reuse a single direct scan for the inspector and a subsequent open.
    /// Any change during the read disqualifies it from history.
    func preview(
        _ entry: Entry, pane: Pane, retry: Bool = true,
        using load: ReadPreview? = nil
    ) async -> FolderPreview? {
        let url = entry.url
        let key = Key(pane, destination: url)
        guard !entry.dataless, entry.isDirectory else { return nil }
        if let match = snapshots.first(where: { $0.key == key }), match.monitor.reusable {
            return FolderPreview(
                count: match.rows.count, directBytes: match.inventory.directBytes,
                sample: Array(match.rows.prefix(8)))
        }
        // Even the uncached sample opens the directory. Reuse an existing
        // listing above, but leave the first read to explicit navigation.
        guard SizePolicy.automatic(entry.id) else { return nil }
        let eligible =
            Preferences.shared.preloadFolders && !Preferences.shared.rememberFolderViews
            && !entry.isLink && !entry.isPackage && !key.order.usesTotals
            && DirectoryMonitor.canCache(entry.id)
            && itemLimit > 0 && rowLimit > 0
        let local = Task.detached(priority: .utility) {
            guard eligible else { return false }
            let values = try? url.resourceValues(forKeys: [.volumeIsLocalKey, .isUbiquitousItemKey])
            return values?.volumeIsLocal == true && values?.isUbiquitousItem != true
        }
        let isLocal = await local.value
        guard !Task.isCancelled else { return nil }
        func sample() async -> FolderPreview? {
            let read = Task.detached(priority: .utility) { try FileIndex.preview(url, hidden: key.hidden) }
            return await withTaskCancellationHandler(operation: { try? await read.value }, onCancel: { read.cancel() })
        }
        if !isLocal || preparation != nil { return await sample() }
        let pending = Preparation(url, key: key)
        let monitor = pending.monitor
        preparation = pending
        defer { if preparation === pending { stopPreparation() } }
        // A parent watcher can invalidate this folder while the descriptor
        // is opening, before a read task exists. Treat it exactly like a
        // change during the read, without reviving an abandoned selection.
        func updatedPreview() async -> FolderPreview? {
            guard !Task.isCancelled, pending.changed, pane.firstSelected?.id == entry.id,
                key == Key(pane, destination: url)
            else { return nil }
            if retry { return await preview(entry, pane: pane, retry: false, using: load) }
            return await sample()
        }
        await monitor.beginScan()
        guard !Task.isCancelled, preparation === pending else { return await updatedPreview() }
        let limit = min(rowLimit, 60_000)
        let index = pending.index
        let intent = pending.intent
        let read = Task.detached(priority: .utility) { () throws -> Preparation.Result in
            let nameOrder: FileIndex.NameOrder? = key.order == .name ? (key.ascending, key.foldersFirst) : nil
            let result: (preview: FolderPreview, listing: [Entry]?)
            if let load {
                result = try await load(index, url, key.hidden, limit, nameOrder)
            } else {
                result = try index.preparePreview(
                    url, hidden: key.hidden, limit: limit, nameOrder: nameOrder, opening: { intent.opening })
            }
            guard let entries = result.listing else { return (result.preview, nil, nil) }
            try Task.checkCancellation()
            let sorted =
                nameOrder != nil
                ? entries : key.order.sorted(entries, ascending: key.ascending, foldersFirst: key.foldersFirst)
            try Task.checkCancellation()
            let inventory = FolderInventory(entries: sorted, include: SizePolicy.automatic)
            let preview = FolderPreview(
                count: sorted.count, directBytes: result.preview.directBytes, sample: Array(sorted.prefix(8)))
            return (preview, sorted, inventory)
        }
        pending.task = read
        monitor.onChange = { [weak self, weak pending] _ in
            if let self, let pending, self.preparation === pending { self.stopPreparation(changed: true) }
        }
        let result = await withTaskCancellationHandler(
            operation: { try? await read.value },
            onCancel: { [weak self, weak pending] in
                Task { @MainActor in
                    guard let self, let pending, self.preparation === pending else { return }
                    self.stopPreparation()
                }
            })
        guard !Task.isCancelled else { return nil }
        if pending.changed { return await updatedPreview() }
        guard preparation === pending, let (preview, rows, inventory) = result else { return nil }
        if let rows, let inventory, pane.firstSelected?.id == entry.id,
            Preferences.shared.preloadFolders
        {
            preparation = nil
            _ = store(
                Snapshot(key: key, rows: rows, index: index, inventory: inventory, monitor: monitor, selection: []))
        }
        return preview
    }

    func claim(_ key: Key) -> Preparation? {
        guard let pending = preparation, pending.key == key, Preferences.shared.preloadFolders,
            pending.task?.isCancelled == false, pending.monitor.reusable
        else { return nil }
        preparation = nil
        pending.intent.claim()
        return pending
    }

    private func stopPreparation(changed: Bool = false) {
        guard let pending = preparation else { return }
        preparation = nil
        pending.monitor.onChange = nil
        if changed { pending.invalidate() } else { pending.task?.cancel() }
    }

    func store(_ snapshot: Snapshot) -> Bool {
        let key = snapshot.key
        guard itemLimit > 0, snapshot.rows.count <= rowLimit, snapshot.monitor.reusable else { return false }
        invalidate(key.path)
        while snapshots.count >= itemLimit || snapshots.reduce(snapshot.rows.count, { $0 + $1.rows.count }) > rowLimit {
            discard(at: 0)
        }
        snapshot.index.invalidateSubfolders()
        snapshot.monitor.onChange = { [weak self] _ in self?.invalidate(key.path) }
        snapshots.append(snapshot)
        return true
    }

    func take(_ key: Key) -> Snapshot? {
        if preparation?.key.path == key.path { stopPreparation() }
        guard let i = snapshots.firstIndex(where: { $0.key.path == key.path }) else { return nil }
        guard snapshots[i].key == key, snapshots[i].monitor.reusable else {
            discard(at: i)
            return nil
        }
        let snapshot = snapshots.remove(at: i)
        snapshot.monitor.onChange = nil
        return snapshot
    }

    func invalidate(_ path: String) {
        if preparation?.key.path == path { stopPreparation(changed: true) }
        if let i = snapshots.firstIndex(where: { $0.key.path == path }) { discard(at: i) }
    }
    func purge() {
        stopPreparation()
        while !snapshots.isEmpty { discard(at: snapshots.count - 1) }
    }
    private func discard(at i: Int) {
        let old = snapshots.remove(at: i)
        old.monitor.onChange = nil
        old.index.invalidate()
        let rows = old.rows
        let inventory = old.inventory
        DispatchQueue.global(qos: .utility).async { withExtendedLifetime((rows, inventory)) {} }
    }
}
