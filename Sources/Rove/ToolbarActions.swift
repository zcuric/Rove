import AppKit
import Observation
import UniformTypeIdentifiers

/// One movable item can contain multiple buttons. Let the system toolbar
/// handle overflow and glass. Track only the state used by this item's icons.
final class ToolbarActions: NSView, NSDraggingSource, NSMenuDelegate, NSMenuItemValidation {
    private static let pasteType = NSPasteboard.PasteboardType(BarItem.type.identifier)
    private let workspace: Workspace
    private let action: Action
    private let placement: BrowserToolbar.Placement
    private var controls = [Icon]()
    private var width: CGFloat = 0

    init(_ workspace: Workspace, _ action: Action, placement: BrowserToolbar.Placement) {
        self.workspace = workspace
        self.action = action
        self.placement = placement
        super.init(frame: .zero)
        // AppKit otherwise folds a one-button custom view into the toolbar
        // item's static title, losing both the live action and its shortcut.
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        registerForDraggedTypes(action == .shelf ? [Self.pasteType, .fileURL] : [Self.pasteType])
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: width, height: 28) }

    private func refresh() {
        let w = workspace
        let (items, glass, fast) = withObservationTracking {
            (w.buttons(for: action), placement.glass, w.preferences.quickTooltips)
        } onChange: { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        while controls.count > items.count { controls.removeLast().removeFromSuperview() }
        let padding: CGFloat = glass ? 2 : 1
        var next = padding
        for (index, item) in items.enumerated() {
            if index == controls.count {
                let button = Icon(frame: .zero)
                button.target = self
                button.action = #selector(invoke(_:))
                controls.append(button)
                addSubview(button)
            }
            let control = controls[index]
            let size: CGFloat = item.disclosure ? 18 : 30
            let frame = NSRect(x: next, y: 0, width: size, height: 28)
            if control.frame != frame { control.frame = frame }
            control.update(item, glass: glass, fast: fast)
            next += size
        }
        if width != next + padding {
            width = next + padding
            setFrameSize(intrinsicContentSize)
            invalidateIntrinsicContentSize()
        }
    }

    @objc private func invoke(_ sender: Icon) {
        guard let command = sender.command, sender.isEnabled else { return }
        HelpTag.shared.dismiss()
        let w = workspace
        if command.disclosure {
            // Return from the accessibility action before AppKit enters
            // the menu tracking loop. Otherwise AXPress times out.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window?.isKeyWindow == true, !self.isHiddenOrHasHiddenAncestor else { return }
                self.options().popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: self)
            }
        } else if command.action == .split || command.action == .stack {
            let stacked = command.action == .stack
            if w.page.right != nil && w.page.stacked == stacked {
                w.split()
            } else {
                w.performPaneCommand(stacked ? .horizontal : .vertical)
            }
        } else if w.enabled(command.action) {
            w.perform(command.action)
        }
    }

    /// The overflow must offer the same choices as the visible control.
    /// Populate submenus at opening time so new sessions, folders, and
    /// terminal preferences are visible even if the control started in overflow.
    func overflowEntry() -> NSMenuItem {
        let item = NSMenuItem(title: workspace.label(action), action: nil, keyEquivalent: "")
        item.representedObject = action.rawValue
        item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
        switch action {
        case .console, .split:
            let menu = options()
            item.title = menu.title
            item.submenu = menu
        case .stack:
            item.target = self
            item.action = #selector(invokeStack)
        default:
            item.target = NSApp.delegate
            item.action = #selector(RoveApp.invoke(_:))
        }
        return item
    }

    private func options() -> NSMenu {
        let menu = NSMenu(title: action == .console ? "Terminals and AI Assistants" : "Panes and Tabs")
        menu.delegate = self
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if action == .console { workspace.fillTerminalMenu(menu) } else { workspace.fillSplitMenu(menu) }
    }

    @objc private func invokeStack() {
        if let button = controls.first { invoke(button) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let command = controls.first?.command else { return false }
        item.title = command.title
        return command.enabled
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let w = workspace
        let prefs = w.preferences
        let item = action
        guard let slot = prefs.toolbar.firstIndex(of: item) else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let left = BlockItem("Move Left") { prefs.place(item, at: slot - 1) }
        left.isEnabled = slot > 0
        menu.addItem(left)
        let right = BlockItem("Move Right") { prefs.place(item, at: slot + 1) }
        right.isEnabled = slot + 1 < prefs.toolbar.count
        menu.addItem(right)
        menu.addItem(BlockItem("Remove from Toolbar") { prefs.hide(item) })
        menu.addItem(.separator())
        menu.addItem(BlockItem("Customize Toolbar…") { [weak w] in w?.showSettings(.toolbar) })
        return menu
    }

    // Only the action identifier is transferable. Folder drops have a
    // separate path and work exclusively on the transfer shelf.
    private func drag(_ event: NSEvent) {
        let data = NSPasteboardItem()
        data.setData(Data(action.rawValue.utf8), forType: Self.pasteType)
        let item = NSDraggingItem(pasteboardWriter: data)
        let image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: action.rawValue)
        let point = convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24), contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    {
        context == .withinApplication ? [.copy, .move] : []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let types = sender.draggingPasteboard.types ?? []
        guard
            (sender.draggingSource != nil && types.contains(Self.pasteType))
                || (action == .shelf && types.contains(.fileURL))
        else { return [] }
        wantsLayer = true
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = NSColor.controlAccentColor.cgColor
        }
        layer?.cornerRadius = 9
        layer?.borderWidth = 2
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { layer?.borderWidth = 0 }
    override func draggingEnded(_ sender: NSDraggingInfo) { layer?.borderWidth = 0 }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { layer?.borderWidth = 0 }
        return acceptDrop(sender.draggingPasteboard, local: sender.draggingSource != nil)
    }

    func acceptDrop(_ board: NSPasteboard, local: Bool) -> Bool {
        let prefs = workspace.preferences
        if local, let data = board.data(forType: Self.pasteType),
            let tool = Action(rawValue: String(decoding: data, as: UTF8.self)),
            let slot = prefs.toolbar.firstIndex(of: action), Preferences.tools.contains(tool)
        {
            prefs.place(tool, at: slot)
            return true
        }
        guard action == .shelf else { return false }
        let urls = ServiceRequest.urls(from: board)
        guard !urls.isEmpty else { return false }
        workspace.collect(urls)
        return true
    }

    private final class Icon: NSButton {
        private(set) var command: ButtonInfo?
        private var fast = false
        private var glass = false
        private var hovering = false
        private var ticket: UInt?
        private var pressedAt: NSPoint?

        override init(frame: NSRect) {
            super.init(frame: frame)
            isBordered = false
            title = ""
            imagePosition = .imageOnly
            imageScaling = .scaleNone
            wantsLayer = true
            addTrackingArea(
                NSTrackingArea(
                    rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited], owner: self))
        }
        required init?(coder: NSCoder) { fatalError() }

        func update(_ next: ButtonInfo, glass: Bool, fast: Bool) {
            guard next != command || fast != self.fast || glass != self.glass else { return }
            leave()
            if next.symbol != command?.symbol || next.title != command?.title {
                let size: CGFloat = next.disclosure ? 9 : 15
                image = NSImage(systemSymbolName: next.symbol, accessibilityDescription: next.title)?
                    .withSymbolConfiguration(.init(pointSize: size, weight: next.disclosure ? .bold : .medium))
            }
            command = next
            self.glass = glass
            self.fast = fast
            isEnabled = next.enabled
            setAccessibilityLabel(next.title)
            setAccessibilityHelp(next.hint)
            setAccessibilitySelected(next.active)
            setAccessibilityRole(next.disclosure ? .menuButton : .button)
            toolTip = fast ? nil : next.hint
            paint()
        }

        private func paint() {
            let selected = command?.active == true
            let active = isEnabled && hovering
            contentTintColor = selected ? .accent : .labelColor
            // CALayer stores a resolved color. AppKit can update the toolbar
            // outside a drawing pass while the window uses another appearance.
            effectiveAppearance.performAsCurrentDrawingAppearance {
                let shade = NSColor.labelColor.withAlphaComponent(active ? 0.08 : 0)
                layer?.backgroundColor = (selected ? NSColor.selection : shade).cgColor
            }
            layer?.cornerRadius = glass ? min(14, bounds.width / 2) : 7
        }
        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            paint()
        }

        private func leave() {
            if let ticket { HelpTag.shared.leave(ticket) }
            ticket = nil
            hovering = false
        }

        override func viewWillMove(toWindow window: NSWindow?) {
            if window == nil { leave() }
            super.viewWillMove(toWindow: window)
        }

        override func mouseEntered(with event: NSEvent) {
            hovering = true
            paint()
            if fast, let command {
                ticket = HelpTag.shared.enter(command.detail, shortcut: command.shortcut)
            }
        }
        override func mouseExited(with event: NSEvent) {
            leave()
            paint()
        }
        override func accessibilityPerformPress() -> Bool {
            guard isEnabled, command?.disclosure == true else { return super.accessibilityPerformPress() }
            return sendAction(action, to: target)
        }

        override func accessibilityPerformShowMenu() -> Bool {
            guard isEnabled, command?.disclosure == true else { return super.accessibilityPerformShowMenu() }
            return sendAction(action, to: target)
        }

        override func menu(for event: NSEvent) -> NSMenu? { superview?.menu(for: event) }

        // A click is committed only on release. Once the pointer starts a
        // reorder, lifting it must never also invoke the button.
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with event: NSEvent) {
            pressedAt = event.locationInWindow
            if isEnabled { highlight(true) }
        }
        override func mouseDragged(with event: NSEvent) {
            guard let start = pressedAt, let group = superview as? ToolbarActions else { return }
            let p = event.locationInWindow
            guard hypot(p.x - start.x, p.y - start.y) >= 5 else { return }
            pressedAt = nil
            highlight(false)
            group.drag(event)
        }
        override func mouseUp(with event: NSEvent) {
            guard pressedAt != nil else { return }
            pressedAt = nil
            highlight(false)
            if isEnabled, bounds.contains(convert(event.locationInWindow, from: nil)) {
                sendAction(action, to: target)
            }
        }
    }
}

private struct ButtonInfo: Equatable {
    let action: Action
    let symbol: String
    let title: String
    let detail: String
    var shortcut = ""
    var active = false
    var enabled = true
    var disclosure = false
    var hint: String { shortcut.isEmpty ? detail : "\(detail) (\(shortcut))" }
}

extension Workspace {
    fileprivate func buttons(for action: Action) -> [ButtonInfo] {
        switch action {
        case .console:
            let primary = preferences.externalByDefault ? Action.terminal : Action.console
            return [
                ButtonInfo(
                    action: primary, symbol: "terminal", title: label(primary),
                    detail: toolDetail(primary) ?? label(primary),
                    shortcut: primary.hint, active: page.consoleVisible),
                ButtonInfo(
                    action: action, symbol: "chevron.down", title: "Terminals and AI Assistants",
                    detail: "Choose a terminal or AI assistant", disclosure: true),
            ]
        case .split:
            var items = [splitButton(stacked: false)]
            if !preferences.toolbar.contains(.stack) { items.append(splitButton(stacked: true)) }
            items.append(
                ButtonInfo(
                    action: action, symbol: "chevron.down", title: "Panes and Tabs", detail: "Manage panes and tabs",
                    disclosure: true))
            return items
        case .stack:
            return [splitButton(stacked: true)]
        case .shelf:
            return [
                ButtonInfo(
                    action: action, symbol: shelf.isEmpty ? "tray" : "tray.full", title: label(action),
                    detail: shelfVisible ? "Hide transfer shelf" : "Show transfer shelf", shortcut: action.hint,
                    active: shelfVisible)
            ]
        default:
            return [
                ButtonInfo(
                    action: action, symbol: action.symbol, title: label(action),
                    detail: toolDetail(action) ?? label(action),
                    shortcut: action == .inspector && !inspectorFits ? "" : action.hint,
                    active: toolSelected(action), enabled: enabled(action))
            ]
        }
    }

    private func splitButton(stacked: Bool) -> ButtonInfo {
        let split = page.right != nil
        let current = split && page.stacked == stacked
        let openFolder = !split && enabled(.openSide)
        let direction: Action = stacked ? .stack : .split
        let shortcut: Action = openFolder ? (stacked ? .openBelow : .openSide) : direction
        let name: String
        if page.zoomed {
            name = label(direction)
        } else if current {
            name = page.splitOrigin == nil ? "Close Other Pane" : "Separate Tabs"
        } else if split {
            name = stacked ? "Arrange Top and Bottom" : "Arrange Side by Side"
        } else if openFolder {
            name = stacked ? "Open Folder Below" : "Open Folder to the Right"
        } else {
            name = stacked ? "Split Down" : "Split Right"
        }
        return ButtonInfo(
            action: direction, symbol: direction.symbol, title: name,
            detail: name.prefix(1) + name.dropFirst().lowercased(), shortcut: shortcut.hint,
            active: current && !page.zoomed)
    }

    private func toolSelected(_ action: Action) -> Bool {
        switch action {
        case .inspector: inspectorVisible
        case .hidden: pane.hidden
        case .pin: pinned(pinURL)
        case .verticalTabs: verticalTabs
        case .list, .columnsView, .galleryView, .grid: pane.displayMode.action == action
        case .flat: pane.flat
        case .compare: page.comparing && !page.zoomed
        default: false
        }
    }
}
