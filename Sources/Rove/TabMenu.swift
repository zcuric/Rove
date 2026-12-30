import SwiftUI

/// The reference is the tab under the pointer. Opening a menu on a
/// background tab must not navigate away from the working folder.
struct TabMenu: View {
    let w: Workspace
    let tab: Page

    private var vertical: Bool { w.verticalTabs && w.sidebar }
    private var position: Int? { w.tabs.firstIndex(where: { $0 === tab }) }

    var body: some View {
        let current = w.page
        Button(vertical ? "New Tab Below" : "New Tab to the Right") { w.newTab(after: tab) }
        if tab.right != nil {
            Button("Separate Tabs") { w.separateTabs(tab) }
            splitControls
        } else {
            if current !== tab && current.right == nil {
                Button("New Split View with Current Tab") {
                    guard w.page === current else { return }
                    w.joinTabs(current, tab)
                }
            }
            splitChoices(current: current)
        }
        groups
        windows
        Divider()
        Button("Reload") {
            guard w.tabs.contains(where: { $0 === tab }) else { return }
            for pane in tab.panes { pane.refresh() }
        }
        Button("Duplicate Tab") { w.duplicate(tab) }
        Button(tab.isPinned ? "Unpin Tab" : "Pin Tab") { w.toggleTabPin(tab) }
        Divider()
        FolderTransfers(w: w, folder: tab.active.root)
        Button("Copy Path") { w.copyPaths([tab.active.root]) }
        Divider()
        order
        Button(vertical ? "Show Tabs Horizontally" : "Show Tabs Vertically") {
            w.verticalTabs = !vertical
        }
        Divider()
        if !w.closed.isEmpty { Button("Reopen Closed Tab") { w.reopen() } }
        Button("Close Tab") { w.close(tab) }
        Button("Close Other Tabs") { w.closeOthers(tab) }
            .disabled(TabCloseScope.others(tab).resolve(in: w.tabs).isEmpty)
        Button(vertical ? "Close Tabs Below" : "Close Tabs to the Right") { w.closeTabs(.after(tab)) }
            .disabled(TabCloseScope.after(tab).resolve(in: w.tabs).isEmpty)
    }

    private func splitChoices(current: Page) -> some View {
        let choices = w.tabs.filter { $0 !== tab && $0.right == nil }
        return Menu(current === tab ? "New Split View" : "Split View") {
            if current !== tab && current.right == nil {
                Button("Stack with Current Tab") {
                    guard w.page === current else { return }
                    w.joinTabs(current, tab, stacked: true)
                }
                Divider()
            }
            Button("Split Right") { w.setSplit(tab, stacked: false) }
            Button("Split Below") { w.setSplit(tab, stacked: true) }
            if !choices.isEmpty {
                Section("Split with Another Tab") {
                    ForEach(choices) { other in
                        Button {
                            w.joinTabs(tab, other)
                        } label: {
                            Text(verbatim: title(for: other))
                        }
                    }
                }
            }
        }
    }

    private func title(for other: Page) -> String {
        let sameName = w.tabs.contains { $0 !== other && $0.tabTitle == other.tabTitle }
        let number = (w.tabs.firstIndex(where: { $0 === other }) ?? 0) + 1
        let prefix = other.group.map { $0.name + "  ·  " } ?? ""
        return sameName ? "\(number).  \(prefix)\(other.active.root.compactPath)" : prefix + other.tabTitle
    }

    private var splitControls: some View {
        Menu("Split View") {
            Button(tab.stacked ? "Side by Side" : "Top and Bottom") { w.setSplit(tab, stacked: !tab.stacked) }
            Button("Swap Panes") {
                guard w.tabs.contains(where: { $0 === tab }), tab.right != nil else { return }
                w.switchTab(tab)
                w.swapPanes()
            }
            Button("Equal Sizes") {
                tab.zoomed = false
                tab.ratio = 0.5
            }
            Button(tab.zoomed ? "Restore Split" : "Zoom Active Pane") {
                guard w.tabs.contains(where: { $0 === tab }), tab.right != nil else { return }
                w.switchTab(tab)
                w.togglePaneZoom()
            }
        }
    }

    @ViewBuilder private var groups: some View {
        let groups = w.tabGroups
        if groups.isEmpty {
            Button("Add Tab to New Group…") { w.beginTabGroup(.tab(tab.id)) }
        } else {
            Menu(tab.group == nil ? "Add Tab to Group" : "Move Tab to Group") {
                Button("New Group…") { w.beginTabGroup(.tab(tab.id)) }
                Divider()
                ForEach(groups) { group in
                    Button {
                        w.addTab(tab.id, toGroup: group.id)
                    } label: {
                        Label {
                            Text(verbatim: group.name)
                        } icon: {
                            Image(systemName: group.id == tab.group?.id ? "checkmark.circle.fill" : "circle.fill")
                                .foregroundStyle(group.tint.color)
                        }
                    }.disabled(group.id == tab.group?.id)
                }
            }
            if tab.group != nil {
                Button("Remove Tab from Group") { w.removeFromGroup(tab) }
            }
        }
    }

    private var windows: some View {
        let windows = w.otherTabWindows
        return Menu("Move Tab to Another Window") {
            Button("New Window") { w.moveTabToNewWindow(tab) }.disabled(w.tabs.count == 1)
            if !windows.isEmpty {
                Divider()
                ForEach(windows, id: \.currentID) { destination in
                    let count = destination.tabs.count
                    Button {
                        w.moveTab(tab, toWindow: destination)
                    } label: {
                        Text(
                            verbatim: destination.pane.root.compactPath + "  ·  \(count) "
                                + (count == 1 ? "tab" : "tabs"))
                    }.disabled(!destination.allowsTabChanges || destination.activity != nil)
                }
            }
        }.disabled(w.activity != nil || (w.tabs.count == 1 && windows.isEmpty))
    }

    private var order: some View {
        let i = position ?? 0
        return Menu("Tab Order") {
            Button("Move Tab Earlier") {
                if let position { w.moveTab(tab, to: position - 1) }
            }.disabled(i == 0 || !w.tabs.indices.contains(i - 1) || w.tabs[i - 1].isPinned != tab.isPinned)
            Button("Move Tab Later") {
                if let position { w.moveTab(tab, to: position + 1) }
            }.disabled(!w.tabs.indices.contains(i + 1) || w.tabs[i + 1].isPinned != tab.isPinned)
        }.disabled(w.tabs.count == 1)
    }
}
