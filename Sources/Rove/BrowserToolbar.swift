import SwiftUI

/// The leading toolbar item stretches to fill the space the system leaves
/// for tabs and search. AppKit manages grouping, overflow, and display scale.
@MainActor final class BrowserToolbar: NSObject, NSToolbarDelegate {
    struct Layout: Equatable {
        let sidebar: CGFloat
        let glass: Bool
        let tools: [Action]
        let covered: Bool

        @MainActor init(_ w: Workspace, sidebar: CGFloat, glass: Bool) {
            self.sidebar = sidebar
            self.glass = glass
            let prefs = w.preferences
            tools = prefs.showTools ? prefs.toolbar : []
            covered = w.gallery != nil || w.reader != nil || w.assistant != nil
        }
    }

    @MainActor @Observable final class Placement {
        var sidebar: CGFloat = 0
        // The traffic lights can move when entering full screen.
        // Header supplies their real extent once AppKit has laid it out.
        var start: CGFloat = 92
        var glass = false
        var leading: CGFloat { sidebar > 0 ? max(54, sidebar - start + 6) : 30 }
    }

    private final class Header: NSHostingView<TabStrip> {
        weak var toolbar: BrowserToolbar?

        // Drags over the hosted tabs must reach SwiftUI before AppKit
        // interprets them as a drag on the unified title bar.
        override var mouseDownCanMoveWindow: Bool { false }

        override func layout() {
            if window != nil {
                let x = convert(bounds, to: nil).minX
                if x != rootView.placement.start {
                    rootView.placement.start = x
                    toolbar?.fitHeader()
                }
            }
            super.layout()
        }
    }

    private static let tabs = NSToolbarItem.Identifier("Rove.TabStrip")
    private let workspace: Workspace
    private let placement = Placement()
    private var layout: Layout
    private let bar = NSToolbar(identifier: "RoveToolbar." + UUID().uuidString)
    private var minimum: NSLayoutConstraint?
    // Leave room for one tab, the new-tab button and a usable search field.
    private var minimumWidth: CGFloat { placement.leading + 414 }

    private func fitHeader() {
        if let minimum, minimum.constant != minimumWidth { minimum.constant = minimumWidth }
    }

    init(_ w: Workspace, in window: NSWindow) {
        workspace = w
        let width = window.frame.width
        let rail = Shell.sideWidth(defaults.double(forKey: "sidebarWidth"), width: width)
        layout = Layout(
            w, sidebar: w.sidebar ? rail : 0,
            glass: w.preferences.glass && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
        super.init()
        applyPlacement()
        bar.delegate = self
        bar.displayMode = .iconOnly
        if #available(macOS 15, *) { bar.allowsDisplayModeCustomization = false }
        window.toolbar = bar
        window.toolbarStyle = .unified
    }

    private func applyPlacement() {
        placement.sidebar = layout.sidebar
        placement.glass = layout.glass
        fitHeader()
    }

    func update(_ next: Layout) {
        guard layout != next else { return }
        let old = layout
        layout = next
        applyPlacement()
        if old.tools != next.tools {
            // Keep the search field and the editor attached during customization.
            for change in next.tools.difference(from: old.tools) {
                switch change {
                case .remove(let offset, _, _): bar.removeItem(at: offset + 1)
                case .insert(let offset, let action, _):
                    bar.insertItem(withItemIdentifier: .init(action.rawValue), at: offset + 1)
                }
            }
        }
        if old.glass != next.glass {
            for item in bar.items.dropFirst() { item.isBordered = next.glass }
        }
        // Changing NSToolbar.isVisible also changes the window's height.
        // Keep the frame still while the reader or photo viewer is open.
        if old.covered != next.covered || (next.covered && old.tools != next.tools) {
            for item in bar.items {
                if #available(macOS 15, *) { item.isHidden = next.covered } else { item.view?.isHidden = next.covered }
            }
        }
    }

    func resume() {
        update(Layout(workspace, sidebar: layout.sidebar, glass: layout.glass))
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.tabs] + layout.tools.map { NSToolbarItem.Identifier($0.rawValue) }
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar: Bool
    ) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: id)
        item.autovalidates = false
        if id == Self.tabs {
            let host = Header(rootView: TabStrip(w: workspace, placement: placement))
            host.toolbar = self
            host.sizingOptions = []
            let width = host.widthAnchor.constraint(greaterThanOrEqualToConstant: minimumWidth)
            minimum = width
            NSLayoutConstraint.activate([width, host.heightAnchor.constraint(equalToConstant: 42)])
            host.setContentHuggingPriority(.init(1), for: .horizontal)
            item.view = host
            item.label = "Tabs and Search"
            item.isBordered = false
            item.visibilityPriority = .user
            return item
        }
        guard let action = Action(rawValue: id.rawValue) else { return nil }
        item.label = action.rawValue
        let group = ToolbarActions(workspace, action, placement: placement)
        item.view = group
        item.isBordered = layout.glass
        item.menuFormRepresentation = group.overflowEntry()
        return item
    }
}
