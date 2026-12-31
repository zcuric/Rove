import AppKit

extension PaneEdge {
    /// Tab buttons are wide and shallow. Normalize each axis so the middle
    /// of the top and bottom is as usable as the left and right ends.
    /// The horizontal band makes a straight tab-to-tab drag predictable.
    static func tabTarget(_ point: CGPoint, in rect: CGRect) -> Self? {
        guard rect.width > 0, rect.height > 0, rect.contains(point) else { return nil }
        let x = (point.x - rect.midX) / rect.width
        let y = (point.y - rect.midY) / rect.height
        if abs(y) > max(0.16, abs(x)) { return y < 0 ? .top : .bottom }
        return x < 0 ? .left : .right
    }
}

struct TabDropHint: Equatable {
    enum Action: Equatable {
        case split(PaneEdge)
        case reorder
        case separateFirst
        case pinnedBoundary
    }

    let owner: ObjectIdentifier
    let source: String
    let target: String
    let action: Action
}

/// One tab under the pointer owns the preview. Neither a preview nor a
/// cancelled drag changes the active tab, reads a folder or mounts a browser.
@MainActor final class TabDropSession {
    private let owner: ObjectIdentifier
    private let source: Page
    private let target: Page
    private let sourceLocation: FileDropDestination
    private let targetLocation: FileDropDestination
    private let sequence: Int
    private let generation: Int
    private let sourceName: String
    private let targetName: String
    private(set) var action: TabDropHint.Action?

    init?(_ info: NSDraggingInfo, in w: Workspace, owner: NSView, targetID: UUID) {
        guard w.allowsTabChanges, !w.paletteVisible, let tab = DraggedTab.read(from: info),
            tab.id != targetID, let source = w.tabs.first(where: { $0.id == tab.id }),
            let target = w.tabs.first(where: { $0.id == targetID })
        else { return nil }
        self.owner = ObjectIdentifier(owner)
        self.source = source
        self.target = target
        sourceLocation = FileDropDestination(tab: source)
        targetLocation = FileDropDestination(tab: target)
        sequence = info.draggingSequenceNumber
        generation = info.draggingPasteboard.changeCount
        let same = source.tabTitle == target.tabTitle
        sourceName = same ? source.active.root.compactPath : source.tabTitle
        targetName = same ? target.active.root.compactPath : target.tabTitle
    }

    private func matches(_ info: NSDraggingInfo) -> Bool {
        sequence == info.draggingSequenceNumber && generation == info.draggingPasteboard.changeCount
    }

    private func proposal(
        _ info: NSDraggingInfo, in w: Workspace, view: NSView, reorder: Bool
    ) -> TabDropHint.Action? {
        guard matches(info), info.draggingSource != nil, ObjectIdentifier(view) == owner,
            !info.draggingSourceOperationMask.intersection([.move, .generic, .copy]).isEmpty,
            w.allowsTabChanges, !w.paletteVisible, !view.isHiddenOrHasHiddenAncestor,
            sourceLocation == FileDropDestination(tab: source), targetLocation == FileDropDestination(tab: target),
            w.tabs.contains(where: { $0 === source }), w.tabs.contains(where: { $0 === target })
        else { return nil }
        let point = view.convert(info.draggingLocation, from: nil)
        guard view.visibleRect.contains(point), let edge = PaneEdge.tabTarget(point, in: view.bounds) else {
            return nil
        }
        if reorder { return source.isPinned == target.isPinned ? .reorder : .pinnedBoundary }
        if source.right != nil || target.right != nil { return .separateFirst }
        return .split(edge)
    }

    private func operation(_ info: NSDraggingInfo) -> NSDragOperation {
        guard let action, action != .separateFirst, action != .pinnedBoundary else { return [] }
        // Some SwiftUI drag sources advertise only .copy for a Transferable.
        // Our private payload always refers to the original live tab.
        let mask = info.draggingSourceOperationMask
        if mask.contains(.move) { return .move }
        if mask.contains(.generic) { return .generic }
        return mask.contains(.copy) ? .copy : []
    }

    func update(
        _ info: NSDraggingInfo, in w: Workspace, view: NSView, reorder: Bool
    ) -> NSDragOperation {
        let next = proposal(info, in: w, view: view, reorder: reorder)
        if let next {
            if action != next || w.tabDropHint?.owner != owner {
                action = next
                w.tabDropHint = TabDropHint(owner: owner, source: sourceName, target: targetName, action: next)
                view.needsDisplay = true
            }
        } else {
            clear(in: w, view: view)
        }
        return operation(info)
    }

    func clear(in w: Workspace?, view: NSView) {
        if action != nil { view.needsDisplay = true }
        action = nil
        if w?.tabDropHint?.owner == owner { w?.tabDropHint = nil }
    }

    func prepared(_ info: NSDraggingInfo, in w: Workspace, view: NSView, reorder: Bool) -> Bool {
        guard let action, w.tabDropHint?.owner == owner, !operation(info).isEmpty else { return false }
        return action == proposal(info, in: w, view: view, reorder: reorder)
    }

    func perform(_ info: NSDraggingInfo, in w: Workspace, view: NSView, reorder: Bool) -> Bool {
        guard prepared(info, in: w, view: view, reorder: reorder), let action else { return false }
        clear(in: w, view: view)
        switch action {
        case .split(let edge): return w.joinTabs(target, source, at: edge)
        case .reorder: return w.moveTab(source.id, onto: target)
        case .separateFirst, .pinnedBoundary: return false
        }
    }

    /// The chip and the full-size pane preview use the same edge. Draw
    /// directly in the existing destination, with no tab strip relayout.
    func draw(in bounds: CGRect) {
        guard let action else { return }
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        outline.addClip()
        let tint = NSColor.controlAccentColor
        if case .split(let edge) = action {
            let side: CGRectEdge
            switch edge {
            case .left: side = .minXEdge
            case .right: side = .maxXEdge
            case .top: side = .minYEdge
            case .bottom: side = .maxYEdge
            }
            let half = bounds.divided(atDistance: (edge.stacked ? bounds.height : bounds.width) / 2, from: side).slice
            tint.withAlphaComponent(0.30).setFill()
            half.fill()
            tint.setStroke()
        } else if action == .reorder {
            tint.withAlphaComponent(0.18).setFill()
            outline.fill()
            tint.setStroke()
        } else {
            NSColor.secondaryLabelColor.setStroke()
        }
        outline.lineWidth = 3
        outline.stroke()
    }
}
