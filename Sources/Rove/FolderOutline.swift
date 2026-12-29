import AppKit
import RoveCore

/// Only created for lists with at least one disclosure arrow open. The
/// underlying directory index remains scoped to the current folder.
struct FolderOutline: Sendable {
    private(set) var roots: [Entry]
    private(set) var children = [String: [Entry]]()
    private(set) var visible = [Entry]()
    private(set) var depths = [UInt16]()
    private(set) var failure: String?

    private init(roots: [Entry]) {
        self.roots = roots
        visible.reserveCapacity(roots.count)
        depths.reserveCapacity(roots.count)
    }

    /// The caller supplies already sorted top-level rows. Unchanged child
    /// lists are reused during expansion. A filesystem refresh re-reads only
    /// folders that are still open and reachable from the new root listing.
    static func read(
        roots: [Entry], expanded: Set<String>, previous: FolderOutline?, hidden: Bool,
        sort: ([Entry]) -> [Entry]
    ) throws -> FolderOutline {
        var result = FolderOutline(roots: roots)
        try result.flatten(roots, depth: 0) { entry in
            guard expanded.contains(entry.id) else { return nil }
            if let cached = previous?.children[entry.id] { return cached }
            return try sort(FileIndex().list(entry.url, hidden: hidden))
        }
        return result
    }

    func sorted(by sort: ([Entry]) -> [Entry]) throws -> FolderOutline {
        let ordered = sort(roots)
        var result = FolderOutline(roots: ordered)
        try result.flatten(ordered, depth: 0) { entry in
            children[entry.id].map(sort)
        }
        return result
    }

    private mutating func flatten(
        _ entries: [Entry], depth: UInt16,
        load: (Entry) throws -> [Entry]?
    ) throws {
        for (i, entry) in entries.enumerated() {
            if i & 0x7ff == 0 { try Task.checkCancellation() }
            visible.append(entry)
            depths.append(depth)
            guard entry.isDirectory else { continue }
            do {
                guard let next = try load(entry) else { continue }
                children[entry.id] = next
                try flatten(next, depth: depth + 1, load: load)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if failure == nil { failure = "Couldn’t expand “\(entry.name)”. " + error.localizedDescription }
            }
        }
    }
}

@MainActor extension Pane {
    var visibleOutline: FolderOutline? {
        !searching && mode == .list && rows.count == outline?.depths.count ? outline : nil
    }
    var topLevelRows: [Entry] { visibleOutline?.roots ?? rows }

    func setExpanded(_ item: Entry, _ expand: Bool) {
        guard mode == .list, !searching, item.isDirectory, expanded.contains(item.id) != expand else { return }
        if expand {
            expanded.insert(item.id)
        } else {
            let prefix = item.id + "/"
            expanded = expanded.filter { $0 != item.id && !$0.hasPrefix(prefix) }
            if selection.contains(where: { rows.indices.contains($0) && rows[$0].id.hasPrefix(prefix) }),
                let parent = rows.firstIndex(where: { $0.id == item.id })
            {
                selection = IndexSet(integer: parent)
            }
        }
        reload(disclosure: true)
    }

    func collapseAll() {
        guard !expanded.isEmpty || outline != nil else { return }
        expanded.removeAll()
        if searching {
            unfiltered = nil
            outline = nil
        } else {
            reload(disclosure: true)
        }
    }

    func disclosureKey(right: Bool) -> Bool {
        guard mode == .list, !searching, selection.count == 1, let row = selection.first,
            rows.indices.contains(row)
        else { return false }
        let item = rows[row]
        if right {
            guard item.isDirectory else { return false }
            if !expanded.contains(item.id) {
                setExpanded(item, true)
            } else if let outline, outline.depths.indices.contains(row + 1),
                outline.depths[row + 1] > outline.depths[row]
            {
                selection = IndexSet(integer: row + 1)
                reveal &+= 1
            }
        } else if expanded.contains(item.id) {
            setExpanded(item, false)
        } else if let outline, outline.depths.indices.contains(row), outline.depths[row] > 0,
            let parent = (0..<row).last(where: { outline.depths[$0] < outline.depths[row] })
        {
            selection = IndexSet(integer: parent)
            reveal &+= 1
        } else {
            return false
        }
        return true
    }
}
