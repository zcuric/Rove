import Darwin
import Foundation
import RoveCore

/// A change to a name normally reaches the directory descriptor first. A
/// write to the contents of an existing file only reaches the tree stream.
/// Keep both subscriptions live when a listing changes hands.
@MainActor final class DirectoryMonitor {
    let path: String
    private var descriptor: DirectoryWatch?
    private var events: TreeWatch?
    private var stamp: Stamp?
    var onChange: (([String]?) -> Void)?

    private struct Stamp: Equatable {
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

    init(_ url: URL) {
        path = url.path
        descriptor = DirectoryWatch(url) { [weak self] in self?.onChange?(nil) }
        events = TreeWatch(url) { [weak self] paths in self?.onChange?(paths) }
    }
    /// Mounted volumes and network providers can block on a synchronous
    /// stat. Leave their navigation to the normal background reader.
    nonisolated static func canCache(_ path: String) -> Bool {
        !path.hasPrefix("/Volumes/") && !path.hasPrefix("/Network/")
            && !path.hasPrefix("/System/Volumes/") && !path.hasPrefix("/net/")
            && !path.contains("/Library/CloudStorage/") && !path.contains("/Library/Mobile Documents/")
    }

    func beginScan() {
        stamp = Self.canCache(path) ? Stamp(path) : nil
    }
    var reusable: Bool {
        guard descriptor != nil, events?.isValid == true, let stamp else { return false }
        return Stamp(path) == stamp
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
    private var preparation: DirectoryMonitor?
    private var cancelPreparation: ((_ changed: Bool) -> Void)?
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
        @Sendable (FileIndex, URL, Bool, Int) async throws -> (preview: FolderPreview, listing: [Entry]?)

    /// Reuse a single direct scan for the inspector and a subsequent open.
    /// Any change during the read disqualifies it from history.
    func preview(
        _ entry: Entry, pane: Pane, retry: Bool = true,
        using load: @escaping ReadPreview = { try $0.preparePreview($1, hidden: $2, limit: $3) }
    ) async -> FolderPreview? {
        let url = entry.url
        let key = Key(pane, destination: url)
        guard !entry.dataless, entry.isDirectory else { return nil }
        if let match = snapshots.first(where: { $0.key == key }), match.monitor.reusable {
            return FolderPreview(
                count: match.rows.count, directBytes: match.inventory.directBytes,
                sample: Array(match.rows.prefix(8)))
        }
        let eligible =
            Preferences.shared.preloadFolders && !Preferences.shared.rememberFolderViews
            && !entry.isLink && !entry.isPackage && !key.order.usesTotals
            && SizePolicy.automatic(entry.id) && DirectoryMonitor.canCache(entry.id)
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
        let monitor = DirectoryMonitor(url)
        monitor.beginScan()
        preparation = monitor
        let limit = min(rowLimit, 60_000)
        let index = FileIndex()
        let read = Task.detached(priority: .utility) { () throws -> (FolderPreview, [Entry]?, FolderInventory?) in
            let result = try await load(index, url, key.hidden, limit)
            guard let entries = result.listing else { return (result.preview, nil, nil) }
            try Task.checkCancellation()
            let sorted = key.order.sorted(entries, ascending: key.ascending, foldersFirst: key.foldersFirst)
            try Task.checkCancellation()
            let inventory = FolderInventory(entries: sorted, include: SizePolicy.automatic)
            let preview = FolderPreview(
                count: sorted.count, directBytes: result.preview.directBytes, sample: Array(sorted.prefix(8)))
            return (preview, sorted, inventory)
        }
        var changed = false
        cancelPreparation = { invalidated in
            changed = invalidated
            read.cancel()
        }
        monitor.onChange = { [weak self, weak monitor] _ in
            if let self, self.preparation === monitor { self.stopPreparation(changed: true) }
        }
        defer {
            if preparation === monitor { stopPreparation() }
        }
        let result = await withTaskCancellationHandler(
            operation: { try? await read.value }, onCancel: { read.cancel() })
        guard !Task.isCancelled else { return nil }
        if changed {
            // A write can arrive between reading the last row and returning
            // to the main actor. Only restart for the same selected folder.
            // Under steady edits, fall back to a single uncached sample.
            guard pane.firstSelected?.id == entry.id, key == Key(pane, destination: url) else { return nil }
            if retry { return await preview(entry, pane: pane, retry: false, using: load) }
            return await sample()
        }
        guard preparation === monitor, let (preview, rows, inventory) = result else { return nil }
        if let rows, let inventory, pane.firstSelected?.id == entry.id,
            Preferences.shared.preloadFolders
        {
            preparation = nil
            cancelPreparation = nil
            _ = store(
                Snapshot(key: key, rows: rows, index: index, inventory: inventory, monitor: monitor, selection: []))
        }
        return preview
    }

    private func stopPreparation(changed: Bool = false) {
        cancelPreparation?(changed)
        cancelPreparation = nil
        preparation?.onChange = nil
        preparation = nil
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
        if preparation?.path == key.path { stopPreparation() }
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
        if preparation?.path == path { stopPreparation(changed: true) }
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
