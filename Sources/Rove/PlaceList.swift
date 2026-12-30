import SwiftUI

/// One hosted view per section. The buttons retain AppKit's key handling,
/// focus rings and accessibility actions. Their menus are built on demand.
struct PlaceList: NSViewRepresentable {
    enum Section { case favorites, locations, recent }

    let workspace: Workspace
    let places: [Place]
    let section: Section
    let active: String?

    static func recent(_ history: [String]) -> [Place] {
        let urls = history.map(URL.folder)
        let groups = Dictionary(grouping: urls, by: { $0.displayName.lowercased() })
        return urls.map { url in
            let ambiguous = (groups[url.displayName.lowercased()]?.count ?? 0) > 1
            return Place(
                url: url, name: url.displayName, symbol: "clock",
                detail: ambiguous ? url.deletingLastPathComponent().compactPath : nil)
        }
    }

    static func height(_ places: [Place]) -> CGFloat {
        places.reduce(CGFloat.zero) { $0 + $1.rowHeight } + CGFloat(max(0, places.count - 1))
    }

    func makeNSView(context: Context) -> Stack { Stack(frame: .zero) }

    func updateNSView(_ stack: Stack, context: Context) { stack.display(self) }

    final class Stack: NSView {
        private(set) var buttons = [PlaceButton]()
        override var isFlipped: Bool { true }

        func display(_ list: PlaceList) {
            // A volume or hidden favorite can disappear above the focused
            // button. Keep each surviving control attached to its own path.
            var available = buttons
            let next = list.places.map { place in
                let button: PlaceButton
                if let index = available.firstIndex(where: { $0.place.id == place.id }) {
                    button = available.remove(at: index)
                } else {
                    button = PlaceButton(place)
                }
                button.update(place, in: list)
                return button
            }
            if buttons != next {
                buttons = next
                subviews = buttons
                setAccessibilityChildrenInNavigationOrder(buttons)
            }
            var y: CGFloat = 0
            for button in buttons {
                let height = button.place.rowHeight
                button.frame = NSRect(x: 0, y: y, width: bounds.width, height: height)
                y += height + 1
            }
        }
    }
}

extension Place {
    fileprivate var rowHeight: CGFloat { detail == nil ? 31 : 42 }
}

final class PlaceButton: NSButton {
    private weak var workspace: Workspace?
    private var section: PlaceList.Section = .locations
    private(set) var place: Place
    private var active = false
    private var hovered = false
    private let symbol = NSImageView()
    private let drop = FolderDropView(frame: .zero)
    private let nameCell = labelCell(13.5, .ink)
    private lazy var detailCell: NSTextFieldCell = {
        let field = labelCell(11, .muted)
        field.lineBreakMode = .byTruncatingHead
        return field
    }()

    init(_ place: Place) {
        self.place = place
        super.init(frame: .zero)
        isBordered = false
        setAccessibilityRole(.button)
        autoresizingMask = [.width]
        target = self
        action = #selector(clicked)
        nameCell.lineBreakMode = .byTruncatingTail
        symbol.setAccessibilityElement(false)
        addSubview(symbol)
        drop.autoresizingMask = [.width, .height]
        drop.frame = bounds
        addSubview(drop)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    // The automatic bezel expands AX bounds by one point per edge.
    // These flat rows draw and hit-test exactly within their own bounds.
    override func accessibilityFrame() -> NSRect {
        guard window != nil else { return super.accessibilityFrame() }
        return NSAccessibility.screenRect(fromView: self, rect: bounds)
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    func update(_ next: Place, in list: PlaceList) {
        let initial = workspace == nil
        workspace = list.workspace
        drop.configure(list.workspace, FileDropDestination(folder: next.url))
        section = list.section
        let active = list.active == next.id
        guard
            initial || title != next.name || place.symbol != next.symbol || place.detail != next.detail
                || self.active != active
        else { return }
        if initial || place.symbol != next.symbol {
            symbol.image = NSImage(systemSymbolName: next.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        }
        place = next
        self.active = active
        title = next.name
        toolTip = next.url.compactPath
        setAccessibilityLabel(next.name)
        setAccessibilityHelp(toolTip)
        setAccessibilityValue(next.detail)
        setAccessibilitySelected(active)
        nameCell.stringValue = next.name
        nameCell.font = .systemFont(ofSize: 13.5, weight: active ? .semibold : .regular)
        nameCell.textColor = active ? .accent : .ink
        if let text = next.detail { detailCell.stringValue = text }
        symbol.frame = NSRect(x: 10, y: (next.rowHeight / 2 - 9).rounded(), width: 18, height: 18)
        updateTint()
        needsDisplay = true
    }

    private func updateTint() {
        let palette = FileColors.palette(effectiveAppearance)
        symbol.contentTintColor = active ? .accent : palette.ink.withAlphaComponent(palette.increased ? 1 : 0.76)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateTint()
        needsDisplay = true
    }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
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
        if active || hovered || pressed {
            let shape = NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7)
            if active {
                NSColor.selection.setFill()
                shape.fill()
            }
            if pressed || hovered {
                NSColor.labelColor.withAlphaComponent(pressed ? 0.13 : 0.068).setFill()
                shape.fill()
            }
        }
        // Account for NSTextFieldCell's two-point inset on both sides.
        let width = max(0, bounds.width - 44)
        let y = place.detail == nil ? (bounds.midY - 9).rounded() : 4
        nameCell.draw(withFrame: NSRect(x: 36, y: y, width: width, height: 18), in: self)
        if place.detail != nil {
            detailCell.draw(withFrame: NSRect(x: 36, y: 23, width: width, height: 15), in: self)
        }
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        let mouse = event?.type == .leftMouseUp || event?.type == .leftMouseDown
        activate(mouse ? event?.modifierFlags ?? [] : [])
    }

    override func accessibilityPerformPress() -> Bool {
        // The VoiceOver chord itself includes Option. An accessibility
        // press always opens in place, even if a modifier is still held.
        guard isEnabled, workspace != nil, !isHiddenOrHasHiddenAncestor else { return false }
        activate([])
        return true
    }

    func activate(_ modifiers: NSEvent.ModifierFlags) {
        guard let w = workspace else { return }
        if modifiers.contains(.command) {
            w.newTab(place.url)
        } else if modifiers.contains(.option) {
            w.split(place.url)
        } else {
            w.pane.go(place.url)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? { locationMenu() }

    override func accessibilityPerformShowMenu() -> Bool {
        guard workspace != nil, window != nil else { return false }
        // Return before AppKit enters the modal menu tracking loop.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window?.isKeyWindow == true, !self.isHiddenOrHasHiddenAncestor,
                let menu = self.locationMenu()
            else { return }
            menu.popUp(positioning: nil, at: NSPoint(x: self.bounds.minX, y: self.bounds.maxY), in: self)
        }
        return true
    }

    func locationMenu() -> NSMenu? {
        guard let w = workspace else { return nil }
        let menu = NSMenu()
        let url = place.url
        menu.addItem(BlockItem("Open in New Tab") { w.newTab(url) })
        menu.addItem(BlockItem("Open in New Window") { w.newWindow(url) })
        menu.addItem(BlockItem("Open in Other Pane") { w.split(url) })
        if place.symbol != "trash" { menu.addItem(FolderTransfers(w: w, folder: url).menuItem()) }
        menu.addItem(BlockItem("Copy Path") { w.copyPaths([url]) })
        menu.addItem(BlockItem(w.pinned(url) ? "Unpin Folder" : "Pin Folder") { w.togglePin(url) })
        if place.symbol == "externaldrive" { menu.addItem(BlockItem("Eject…") { w.eject(url) }) }
        if section == .favorites {
            let label = place.name
            menu.addItem(BlockItem("Hide in Sidebar") { w.preferences.hiddenPlaces.insert(label) })
        } else if section == .recent {
            menu.addItem(.separator())
            menu.addItem(BlockItem("Remove from Recent Folders") { w.recent.removeAll { $0 == url.path } })
            menu.addItem(BlockItem("Clear Recent Folders") { w.recent = [] })
        }
        return menu
    }
}
