import SwiftUI

/// A path bar does not need to instantiate its menu tree to lay out the
/// window. Read selection, sort and command availability on opening, after
/// the clicked pane has become active.
struct PathMenu: NSViewRepresentable {
    enum Kind: Equatable {
        case ancestors, sort
        case view(BrowserMode)
        case more
    }
    let pane: Pane
    let kind: Kind

    func makeNSView(context: Context) -> Button {
        Button(frame: .zero)
    }

    func updateNSView(_ button: Button, context: Context) {
        button.bind(pane, kind)
    }

    final class Button: NSButton {
        private weak var pane: Pane?
        private var kind: Kind?
        private var hovered = false

        override init(frame: NSRect) {
            super.init(frame: frame)
            isBordered = false
            imagePosition = .imageOnly
            title = ""
            contentTintColor = .ink.withAlphaComponent(0.88)
            addTrackingArea(
                NSTrackingArea(
                    rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited], owner: self))
            setAccessibilityRole(.menuButton)
            target = self
            action = #selector(show)
        }

        required init?(coder: NSCoder) { fatalError() }

        func bind(_ pane: Pane, _ next: Kind) {
            self.pane = pane
            guard kind != next else { return }
            kind = next
            let (symbol, name, size): (String, String, CGFloat) =
                switch next {
                case .ancestors: ("ellipsis", "Enclosing Folders", 12)
                case .sort: ("arrow.up.arrow.down", "Sort and Columns", 14)
                case .view(let mode): (mode.action.symbol, "View Mode", 14)
                case .more: ("ellipsis.circle", "More Actions", 16)
                }
            setAccessibilityLabel(name)
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)?
                .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
        }

        override func mouseEntered(with event: NSEvent) {
            hovered = true
            needsDisplay = true
        }

        override func mouseExited(with event: NSEvent) {
            hovered = false
            needsDisplay = true
        }

        override func draw(_ dirtyRect: NSRect) {
            let pressed = cell?.isHighlighted == true
            if isEnabled && (pressed || hovered) {
                NSColor.labelColor.withAlphaComponent(pressed ? 0.13 : 0.068).setFill()
                NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
            }
            super.draw(dirtyRect)
        }

        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with event: NSEvent) {
            if isEnabled { show() }
        }

        override func accessibilityPerformPress() -> Bool {
            guard isEnabled, let pane, kind != nil, window != nil else { return false }
            // Let the accessibility request return before AppKit begins
            // tracking the menu. A tab switch may have replaced this control.
            DispatchQueue.main.async { [weak self, weak pane] in
                guard let self, let pane, self.pane === pane, self.window?.isKeyWindow == true, self.isEnabled,
                    !self.isHiddenOrHasHiddenAncestor
                else { return }
                self.show()
            }
            return true
        }

        override func accessibilityPerformShowMenu() -> Bool { accessibilityPerformPress() }

        @objc private func show() {
            guard let kind, let pane, let w = pane.owner else { return }
            pane.activate()
            guard w.pane === pane else { return }
            let menu = pane.pathMenu(kind, in: w)
            highlight(true)
            defer { highlight(false) }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.height + 2 : -2), in: self)
        }
    }
}

extension Pane {
    func pathTail(_ limit: Int) -> [URL] {
        var url = root
        var parts = [url]
        while url.path != "/" && parts.count < limit {
            let parent = url.deletingLastPathComponent()
            guard parent.path != url.path else { break }
            parts.append(parent)
            url = parent
        }
        return parts.reversed()
    }

    func pathMenu(_ kind: PathMenu.Kind, in w: Workspace) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        switch kind {
        case .ancestors:
            for url in pathTail(.max).reversed() {
                menu.addItem(BlockItem(url.displayName) { [weak self] in self?.go(url) })
            }
        case .sort:
            for order in Order.allCases where order != .relevance || searching {
                let icon = sort == order ? (asc ? "arrow.up" : "arrow.down") : nil
                menu.addItem(BlockItem(order.rawValue, symbol: icon) { [weak self] in self?.changeSort(order) })
            }
            menu.addItem(.separator())
            let sub = NSMenu(title: "Show Columns")
            sub.autoenablesItems = false
            for column in Order.columns {
                let item = BlockItem(column.rawValue) { [weak self] in self?.toggleColumn(column) }
                item.isEnabled = column != .name
                item.state = columns.contains(column) ? .on : .off
                sub.addItem(item)
            }
            sub.addItem(.separator())
            sub.addItem(BlockItem("Reset Columns") { [weak self] in self?.resetColumns() })
            menu.addItem(withTitle: sub.title, action: nil, keyEquivalent: "").submenu = sub
            func toggle(_ name: String, _ key: ReferenceWritableKeyPath<Pane, Bool>) {
                let item = BlockItem(name) { [weak self] in self?[keyPath: key].toggle() }
                item.state = self[keyPath: key] ? .on : .off
                menu.addItem(item)
            }
            toggle("Image Thumbnails", \.listThumbnails)
            toggle("Calculate Folder Sizes", \.autoSize)
            toggle("Folders First", \.foldersFirst)
        case .view:
            for choice in BrowserMode.allCases {
                let item = w.toolbarCommand(choice.action)
                item.state = choice == displayMode ? .on : .off
                menu.addItem(item)
            }
        case .more:
            func group(_ actions: [Action]) {
                if menu.numberOfItems > 0 { menu.addItem(.separator()) }
                for action in actions {
                    let item = w.toolbarCommand(action)
                    if action == displayMode.action { item.state = .on }
                    if action == .hidden {
                        item.title = "Show Hidden Files"
                        item.state = hidden ? .on : .off
                        item.image = nil
                    }
                    menu.addItem(item)
                }
            }
            group([.folder, .file, .group])
            if w.page.visibleOther != nil {
                group([.up, .list, .grid, .columnsView, .galleryView])
                let sort = menu.addItem(withTitle: "Sort and Columns", action: nil, keyEquivalent: "")
                sort.image = NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: nil)
                sort.submenu = pathMenu(.sort, in: w)
                group([.zoomPane, .switchPane, .compare])
            } else if searching && !flat {
                group([.list, .grid, .columnsView, .galleryView])
            }
            group([.pin, .jump, .copyPath, .console, .terminal, .reveal])
            group([.photos, .slideshow])
            group([.flat, .hidden, .viewOptions, .reload, .palette])
        }
        return menu
    }
}
