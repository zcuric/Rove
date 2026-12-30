import AppKit
import RoveCore

enum PaneEdge: CaseIterable {
    case left, right, top, bottom

    var stacked: Bool { self == .top || self == .bottom }
    var leading: Bool { self == .left || self == .top }

    /// Keep a generous neutral area for drags travelling across the browser.
    static func target(_ point: CGPoint, in size: CGSize) -> Self? {
        guard CGRect(origin: .zero, size: size).contains(point) else { return nil }
        let x = min(point.x, size.width - point.x) / min(180, size.width / 4)
        let y = min(point.y, size.height - point.y) / min(145, size.height / 4)
        guard min(x, y) <= 1 else { return nil }
        if x < y { return point.x < size.width / 2 ? .left : .right }
        return point.y < size.height / 2 ? .top : .bottom
    }

    var label: String {
        switch self {
        case .left: "Split Left"
        case .right: "Split Right"
        case .top: "Split Above"
        case .bottom: "Split Below"
        }
    }

    var symbol: String {
        switch self {
        case .left: "rectangle.lefthalf.filled"
        case .right: "rectangle.righthalf.filled"
        case .top: "rectangle.tophalf.filled"
        case .bottom: "rectangle.bottomhalf.filled"
        }
    }
}

enum PaneCommand: String {
    case vertical = "v"
    case horizontal = "s"
    case left = "h"
    case down = "j"
    case up = "k"
    case right = "l"
    case next = "w"
    case swap = "x"
    case zoom = "z"
    case equalize = "="
    case only = "o"
    case grow = "+"
    case shrink = "-"

    var edge: PaneEdge? {
        switch self {
        case .left: .left
        case .right: .right
        case .up: .top
        case .down: .bottom
        default: nil
        }
    }
}

extension Page {
    /// A narrow window may clamp the saved split. Resize from the visible
    /// position and leave the saved ratio alone when already at a limit.
    func resizedRatio(growing: Bool) -> CGFloat? {
        guard visibleOther != nil, splitLength > 1 else { return nil }
        let shown = PaneDivider(length: splitLength, stacked: stacked, ratio: ratio)
        let splitLimits = shown.range
        let step: CGFloat = (active === left) == growing ? 0.05 : -0.05
        let now = min(splitLimits.upperBound, max(splitLimits.lowerBound, ratio))
        let next = min(splitLimits.upperBound, max(splitLimits.lowerBound, now + step))
        let proposed = PaneDivider(length: splitLength, stacked: stacked, ratio: next)
        return proposed.first == shown.first ? nil : next
    }
}

extension Workspace {
    func attach(_ second: Pane, at edge: PaneEdge) {
        let tab = page
        guard tab.right == nil else { return }
        endPaletteForNavigation()
        second.owner = self
        tab.stacked = edge.stacked
        tab.ratio = 0.5
        tab.right = edge.leading ? tab.left : second
        if edge.leading { tab.left = second }
        tab.active = second
    }

    /// A drop can arrive asynchronously after the window, source or target changed.
    /// Only resolve IDs in this window. A tab drag never supplies a filesystem path.
    @discardableResult
    func dockTab(_ sourceID: UUID, on targetID: UUID, at edge: PaneEdge) -> Bool {
        guard page.id == targetID, page.right == nil,
            let source = tabs.first(where: { $0.id == sourceID }),
            dialog == nil, gallery == nil, reader == nil, assistant == nil, window?.attachedSheet == nil
        else { return false }
        attach(Pane(copying: source.active), at: edge)
        pane.focus()
        return true
    }

    /// Quick Open can reveal a file beside the current folder without launching it.
    /// Reuse an existing side so Back still returns to its previous location.
    func openBeside(_ item: Entry, stacked: Bool) {
        let folder = item.isDirectory ? item.url : item.url.deletingLastPathComponent()
        let selection = item.isDirectory ? nil : [item.url]
        if let other = page.other {
            if pane === page.right { swapPanes() }
            if page.stacked != stacked {
                page.stacked = stacked
                page.ratio = 0.5
            }
            activate(other)
            other.go(folder, select: selection)
        } else {
            let second = Pane(folder, mode: pane.mode)
            if let selection { second.refresh(select: selection) }
            attach(second, at: stacked ? .bottom : .right)
            second.focus()
        }
    }

    func performPaneCommand(_ command: PaneCommand) {
        paneGuide = false
        let tab = page
        if let edge = command.edge {
            guard tab.stacked == edge.stacked, let right = tab.right else { return }
            activate(edge.leading ? tab.left : right)
            pane.focus()
            return
        }
        switch command {
        case .vertical, .horizontal:
            let stacked = command == .horizontal
            if tab.right == nil, pane.selection.count == 1, let item = pane.firstSelected, item.isDirectory {
                openBeside(item, stacked: stacked)
            } else if tab.right == nil || tab.zoomed || tab.stacked != stacked {
                split(stacked: stacked)
            }
        case .next: perform(.switchPane)
        case .swap: swapPanes()
        case .zoom: perform(.zoomPane)
        case .equalize: if !tab.zoomed { tab.ratio = 0.5 }
        case .grow, .shrink:
            if let next = tab.resizedRatio(growing: command == .grow) { tab.ratio = next }
        case .only:
            if tab.right != nil {
                tab.zoomed = false
                split()
            }
        default: break
        }
    }

    /// Route only the second keystroke. Escape consumes the chord. An
    /// unrelated command dismisses the guide and keeps its normal meaning.
    func handlePaneKey(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        if event.isARepeat { return true }
        paneGuide = false
        if event.keyCode == 53 { return true }
        // A plus or angle bracket often requires Shift. Match the typed
        // character on the current keyboard layout.
        if page.visibleOther != nil, flags.subtracting([.shift, .control]).isEmpty {
            switch event.charactersIgnoringModifiers {
            case "=":
                performPaneCommand(.equalize)
                return true
            case "+", ">":
                performPaneCommand(.grow)
                return true
            case "-", "<":
                performPaneCommand(.shrink)
                return true
            default: break
            }
        }
        guard flags.isEmpty || flags == .control else { return false }
        let command: PaneCommand?
        switch event.keyCode {
        case 123: command = .left
        case 124: command = .right
        case 125: command = .down
        case 126: command = .up
        case 48: command = .next
        default: command = PaneCommand(rawValue: event.charactersIgnoringModifiers?.lowercased() ?? "")
        }
        guard let command else { return false }
        if page.visibleOther == nil, command == .grow || command == .shrink || command == .equalize { return false }
        if page.right == nil, command == .zoom { return false }
        performPaneCommand(command)
        return true
    }
}
