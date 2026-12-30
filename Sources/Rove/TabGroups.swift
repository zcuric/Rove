import Foundation

struct TabGroup: Codable, Equatable, Identifiable {
    enum Tint: String, Codable, CaseIterable {
        case blue, purple, green, orange, pink, teal, red, gray
    }

    let id: UUID
    var name: String
    var tint: Tint
    var collapsed = false

    static func title(_ text: String) -> String {
        String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(48))
    }
}

/// A tab is either in a contiguous group, pinned at the start, or free.
/// These are tab positions, independent of sidebar bookmarks and file tags.
enum TabPlacement: Equatable, Codable {
    case pinned
    case group(TabGroup)

    var group: TabGroup? {
        guard case .group(let value) = self else { return nil }
        return value
    }
}

/// Remember where to put the second tab back, including across relaunch.
struct SplitOrigin: Codable, Equatable {
    let index: Int
    var placement: TabPlacement?
    var onLeft: Bool
}

struct TabGroupEdit: Identifiable {
    enum Target {
        case tab(UUID)
        case folders([URL])
        case group(UUID)
    }

    let id = UUID()
    let target: Target
    let name: String
    let tint: TabGroup.Tint
}

@MainActor enum TabBarItem: Identifiable {
    case tab(Page, index: Int)
    case group(TabGroup, count: Int)

    nonisolated var id: UUID {
        switch self {
        case .tab(let tab, _): tab.id
        case .group(let group, _): group.id
        }
    }
}

extension Page {
    var group: TabGroup? { placement?.group }
    var isPinned: Bool { placement == .pinned }
}

enum TabCloseScope {
    case one(Page)
    case others(Page)
    case after(Page)
    case group(UUID)

    @MainActor func resolve(in tabs: [Page]) -> [Page] {
        switch self {
        case .one(let tab):
            return tabs.contains(where: { $0 === tab }) ? [tab] : []
        case .others(let keep):
            guard tabs.contains(where: { $0 === keep }) else { return [] }
            return tabs.filter { !$0.isPinned && $0 !== keep }
        case .after(let anchor):
            guard let index = tabs.firstIndex(where: { $0 === anchor }) else { return [] }
            return tabs[(index + 1)...].filter { !$0.isPinned }
        case .group(let id):
            return tabs.filter { $0.group?.id == id }
        }
    }
}

extension Workspace {
    /// Normalize saved layouts once, off the view update path. Older
    /// snapshots without placements retain their original ordering.
    func normalizeTabOrder() {
        var ordered = tabs.filter(\.isPinned)
        var members: [UUID: [Page]] = [:]
        for tab in tabs {
            if let group = tab.group { members[group.id, default: []].append(tab) }
        }
        // Capture the original membership before sanitizing group names.
        // Removing a blank group must never append a member twice.
        let original = tabs.compactMap { tab in tab.isPinned ? nil : (tab, tab.group) }
        for (tab, group) in original {
            guard var group else {
                ordered.append(tab)
                continue
            }
            guard let batch = members.removeValue(forKey: group.id) else { continue }
            group.name = TabGroup.title(group.name)
            let placement: TabPlacement? = group.name.isEmpty ? nil : .group(group)
            for member in batch { member.placement = placement }
            ordered.append(contentsOf: batch)
        }
        replaceTabs(ordered)
    }

    /// Build one flat, stable sequence for the horizontal strip and sidebar.
    /// The active folder stays visible when its group folds around it.
    var tabBarItems: [TabBarItem] {
        let tabs = self.tabs
        var items: [TabBarItem] = []
        items.reserveCapacity(tabs.count)
        var index = 0
        while index < tabs.count {
            let tab = tabs[index]
            guard let group = tab.group else {
                items.append(.tab(tab, index: index))
                index += 1
                continue
            }
            var end = index + 1
            while end < tabs.count && tabs[end].group?.id == group.id { end += 1 }
            items.append(.group(group, count: end - index))
            for i in index..<end where !group.collapsed || tabs[i].id == currentID {
                items.append(.tab(tabs[i], index: i))
            }
            index = end
        }
        return items
    }

    var tabGroups: [TabGroup] {
        var groups: [TabGroup] = []
        for tab in tabs {
            if let group = tab.group, group.id != groups.last?.id { groups.append(group) }
        }
        return groups
    }

    var allowsTabChanges: Bool {
        !browserCovered && dialog == nil && groupEditor == nil && window?.attachedSheet == nil
    }

    func beginTabGroup(_ target: TabGroupEdit.Target) {
        guard allowsTabChanges else { return }
        let groups = tabGroups
        let color = TabGroup.Tint.allCases[groups.count % TabGroup.Tint.allCases.count]
        let name: String
        switch target {
        case .tab(let id):
            guard let tab = tabs.first(where: { $0.id == id }) else { return }
            name = tab.active.root.displayName
        case .group(let id):
            guard let group = groups.first(where: { $0.id == id }) else { return }
            groupEditor = TabGroupEdit(target: target, name: group.name, tint: group.tint)
            return
        case .folders(let folders):
            guard let first = folders.first, folders.count <= 48 else { return }
            name = folders.count == 1 ? first.displayName : first.deletingLastPathComponent().displayName
        }
        groupEditor = TabGroupEdit(target: target, name: TabGroup.title(name), tint: color)
    }

    func finishTabGroup(_ edit: TabGroupEdit, name: String, tint: TabGroup.Tint) {
        let title = TabGroup.title(name)
        guard groupEditor?.id == edit.id, !title.isEmpty else { return }
        groupEditor = nil
        let group = TabGroup(id: edit.id, name: title, tint: tint)
        switch edit.target {
        case .group(let id):
            guard var original = tabGroups.first(where: { $0.id == id }) else { return }
            original.name = title
            original.tint = tint
            updateGroup(id, to: original)
        case .tab(let id):
            guard let tab = tabs.first(where: { $0.id == id }) else { return }
            place(tab, in: .group(group))
        case .folders(let folders):
            let mode = pane.mode
            let members = folders.map { url in
                let tab = Page(url, owner: self, mode: mode)
                tab.placement = .group(group)
                return tab
            }
            guard let first = members.first else { return }
            replaceTabs(tabs + members)
            switchTab(first)
        }
    }

    func toggleGroup(_ id: UUID) {
        guard var group = tabGroups.first(where: { $0.id == id }) else { return }
        group.collapsed.toggle()
        updateGroup(id, to: group)
    }

    func ungroup(_ id: UUID) {
        guard tabGroups.contains(where: { $0.id == id }) else { return }
        updateGroup(id, to: nil)
    }

    func updateGroup(_ id: UUID, to group: TabGroup?) {
        let placement = group.map(TabPlacement.group)
        for tab in tabs {
            if tab.group?.id == id { tab.placement = placement }
            if tab.splitOrigin?.placement?.group?.id == id { tab.splitOrigin?.placement = placement }
        }
    }

    @discardableResult
    func addTab(_ sourceID: UUID, toGroup id: UUID) -> Bool {
        guard let tab = tabs.first(where: { $0.id == sourceID }),
            var group = tabGroups.first(where: { $0.id == id })
        else { return false }
        if group.collapsed {
            group.collapsed = false
            updateGroup(id, to: group)
        }
        if tab.group?.id != id { place(tab, in: .group(group)) }
        return true
    }

    func toggleTabPin(_ tab: Page) {
        place(tab, in: tab.isPinned ? nil : .pinned)
    }

    func removeFromGroup(_ tab: Page) {
        guard tab.group != nil else { return }
        place(tab, in: nil)
    }

    private func place(_ tab: Page, in placement: TabPlacement?) {
        guard let old = tabs.firstIndex(where: { $0 === tab }) else { return }
        var order = tabs
        order.remove(at: old)
        let oldGroup = tab.group?.id
        let index: Int
        if let id = placement?.group?.id, let last = order.lastIndex(where: { $0.group?.id == id }) {
            index = last + 1
        } else if tab.isPinned || placement == .pinned {
            index = order.prefix(while: \.isPinned).count
        } else if let oldGroup, let last = order.lastIndex(where: { $0.group?.id == oldGroup }) {
            index = last + 1
        } else {
            index = old
        }
        tab.placement = placement
        order.insert(tab, at: index)
        replaceTabs(order)
    }

    /// The old index can be inside another group after a reorder. Never cut
    /// that group in two when separating, reopening or transferring a tab.
    func insertTab(_ tab: Page, near index: Int) {
        let pinned = tabs.prefix(while: \.isPinned).count
        var position = max(pinned, min(tabs.count, index))
        if tab.isPinned {
            position = min(pinned, max(0, index))
        } else if let id = tab.group?.id, let first = tabs.firstIndex(where: { $0.group?.id == id }),
            let last = tabs.lastIndex(where: { $0.group?.id == id })
        {
            tab.placement = tabs[first].placement
            position = max(first, min(last + 1, index))
        } else if position > 0, position < tabs.count, let id = tabs[position].group?.id,
            tabs[position - 1].group?.id == id
        {
            position = (tabs.lastIndex(where: { $0.group?.id == id }) ?? position) + 1
        }
        var order = tabs
        order.insert(tab, at: position)
        replaceTabs(order)
    }

    func newTab(after tab: Page) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        let fresh = Page(tab.active.root, owner: self, mode: tab.active.mode)
        if let group = tab.group { fresh.placement = .group(group) }
        insertTab(fresh, near: index + 1)
        switchTab(fresh)
    }

    func newTab(inGroup groupID: UUID) {
        guard let last = tabs.last(where: { $0.group?.id == groupID }) else { return }
        newTab(after: last)
    }
}
