import AppKit

extension Workspace {
    func focusTabPane(_ pane: Pane, in tab: Page) {
        guard tabs.contains(where: { $0 === tab }), tab.left === pane || tab.right === pane else { return }
        tab.active = pane
        switchTab(tab)
    }

    @discardableResult
    func joinTabs(_ first: Page, _ second: Page, stacked: Bool = false) -> Bool {
        joinTabs(first, second, at: stacked ? .bottom : .right)
    }

    /// The second tab is the incoming one. Its pane stays focused regardless
    /// of the chosen edge or which tab keeps the pin or group in the strip.
    @discardableResult
    func joinTabs(_ first: Page, _ second: Page, at edge: PaneEdge) -> Bool {
        guard first !== second, first.right == nil, second.right == nil, allowsTabChanges,
            let a = tabs.firstIndex(where: { $0 === first }),
            let b = tabs.firstIndex(where: { $0 === second })
        else { return false }

        // Keep a pin visible, or keep the group if only one tab has one.
        let keepSecond = (second.isPinned && !first.isPinned) || (first.placement == nil && second.group != nil)
        let host = keepSecond ? second : first
        let guest = keepSecond ? first : second
        let guestIndex = keepSecond ? a : b
        let original = first.left
        let incoming = second.left
        let leading = edge.leading ? incoming : original
        host.splitOrigin = SplitOrigin(index: guestIndex, placement: guest.placement, onLeft: guest.left === leading)
        for tab in [first, second] {
            if tab.consoleVisible, let session = tab.session {
                host.splitConsoles[tab.left.id] = session.id
            }
            for session in tab.sessions { session.bind(to: host, pane: tab.left) }
        }
        let visible = second.consoleVisible ? second.session : first.consoleVisible ? first.session : nil
        host.sessions.append(contentsOf: guest.sessions)
        guest.sessions.removeAll()
        host.consoleVisible = visible != nil
        host.consoleID = visible?.id ?? host.consoleID
        host.left = leading
        host.right = edge.leading ? original : incoming
        host.active = incoming
        host.zoomed = false
        host.stacked = edge.stacked
        host.ratio = 0.5
        var order = tabs
        order.remove(at: guestIndex)
        replaceTabs(order)
        switchTab(host)
        return true
    }

    /// The pane that the user was working in stays active, including after
    /// swapping sides. A traditional (duplicated) split separates next door.
    func separateTabs(_ tab: Page) {
        guard let index = tabs.firstIndex(where: { $0 === tab }), let right = tab.right, allowsTabChanges else {
            return
        }
        let origin = tab.splitOrigin
        let original = origin?.onLeft == true ? right : tab.left
        let detached = origin?.onLeft == true ? tab.left : right
        let focusOther = tab.active === detached
        let other = Page(pane: detached, owner: self)
        if let origin {
            other.placement = origin.placement
        } else if let group = tab.group {
            other.placement = .group(group)
        }
        other.consoleHeight = tab.consoleHeight
        tab.splitOrigin = nil
        tab.left = original
        tab.active = original
        tab.right = nil
        tab.zoomed = false
        tab.comparing = false
        tab.ratio = 0.5
        tab.stacked = false
        let activeSession = tab.session?.id
        let visible = tab.consoleVisible
        let remembered = tab.splitConsoles
        tab.splitConsoles.removeAll()
        other.sessions = tab.sessions.filter { $0.paneID == detached.id }
        tab.sessions.removeAll { $0.paneID == detached.id }
        for destination in [tab, other] {
            for session in destination.sessions { session.bind(to: destination, pane: destination.left) }
            let selected = destination.sessions.first { $0.id == activeSession }
            let previous = destination.sessions.first { $0.id == remembered[destination.left.id] }
            destination.consoleID = (selected ?? previous ?? destination.sessions.last)?.id
            destination.consoleVisible = visible && (selected != nil || previous != nil)
        }
        insertTab(other, near: origin?.index ?? (index + 1))
        switchTab(focusOther ? other : tab)
    }

    func setSplit(_ tab: Page, stacked: Bool) {
        guard allowsTabChanges, tabs.contains(where: { $0 === tab }) else { return }
        switchTab(tab)
        if tab.right == nil {
            split(stacked: stacked)
        } else {
            tab.zoomed = false
            if tab.stacked != stacked {
                tab.stacked = stacked
                tab.ratio = 0.5
            }
        }
    }

    var otherTabWindows: [Workspace] {
        library.browsers.allObjects.filter { other in
            guard other !== self, let window = other.window else { return false }
            return window.isVisible || window.isMiniaturized
        }.sorted { ($0.window?.windowNumber ?? 0) < ($1.window?.windowNumber ?? 0) }
    }

    /// A window handoff uses the same workspace library (sizes, files and
    /// history). Do not leave an outgoing browser with an empty tab array.
    @discardableResult
    func moveTab(_ tab: Page, toWindow destination: Workspace, replacingPlaceholder: Bool = false) -> Bool {
        guard destination !== self, library === destination.library, allowsTabChanges,
            destination.allowsTabChanges, activity == nil, destination.activity == nil,
            let index = tabs.firstIndex(where: { $0 === tab }),
            !destination.tabs.contains(where: { $0 === tab })
        else { return false }
        if replacingPlaceholder {
            guard tabs.count > 1, destination.window == nil, destination.tabs.count == 1,
                destination.page.sessions.isEmpty
            else { return false }
        } else {
            guard let window = destination.window, window.isVisible || window.isMiniaturized else { return false }
        }

        let leaving = tabs.count == 1
        let wasActive = page === tab
        endPaletteForNavigation()
        if wasActive { preview.dismiss() }
        var order = tabs
        order.remove(at: index)
        if leaving { order.append(Page(home, owner: self)) }
        replaceTabs(order)
        if wasActive { switchTab(order[min(index, order.count - 1)]) }
        for pane in tab.panes {
            pane.leave()
            pane.owner = destination
        }
        if replacingPlaceholder {
            destination.replaceTabs([tab])
        } else {
            destination.insertTab(tab, near: destination.tabs.count)
        }
        destination.switchTab(tab)
        if leaving { window?.performClose(nil) }
        if destination.window?.isMiniaturized == true { destination.window?.deminiaturize(nil) }
        destination.window?.makeKeyAndOrderFront(nil)
        return true
    }

    func moveTabToNewWindow(_ tab: Page) {
        guard let app = NSApp.delegate as? RoveApp, tabs.count > 1, tabs.contains(where: { $0 === tab }) else { return }
        let next = Workspace(root: tab.active.root, sharing: library)
        if moveTab(tab, toWindow: next, replacingPlaceholder: true) { app.showBrowser(next) }
    }
}
