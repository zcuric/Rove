import AppKit
import RoveCore

/// Use the system's drag-hover timing and Force Click support. Reset the
/// system timer as the pointer crosses folders inside a single destination.
@MainActor final class FolderSpring {
    private var candidate: URL?
    private var openedAt: NSPoint?
    private weak var browser: Pane?
    var revision = -1

    /// A new folder can lay out another row at the stationary pointer. Until
    /// it moves again, releasing the mouse drops in the folder just opened.
    func targetsBackground(at point: NSPoint) -> Bool {
        guard let openedAt else { return false }
        if abs(point.x - openedAt.x) <= 4 && abs(point.y - openedAt.y) <= 4 { return true }
        self.openedAt = nil
        return false
    }

    private func folder(_ info: NSDraggingInfo, in view: NSView, pane: Pane?, index: Int?) -> URL? {
        guard Preferences.shared.springLoading, let pane, revision == pane.revision, !pane.loading,
            !targetsBackground(at: info.draggingLocation), let index, pane.rows.indices.contains(index),
            !(info.draggingSource as? NSView === view && pane.selection.contains(index)),
            !fileDropOperation(info).isEmpty,
            info.draggingPasteboard.availableType(from: [.fileURL]) != nil
        else { return nil }
        let item = pane.rows[index]
        guard item.isDirectory, !item.isLink, !item.dataless else { return nil }
        return item.url
    }

    func update(_ info: NSDraggingInfo, in view: NSView, pane: Pane?, index: Int?) -> NSSpringLoadingOptions {
        let next = folder(info, in: view, pane: pane, index: index)
        if candidate != next {
            let reset = candidate != nil
            candidate = next
            if reset { info.resetSpringLoading() }
        }
        return next == nil ? [] : .enabled
    }

    func activate(_ info: NSDraggingInfo, in view: NSView, pane: Pane?, index: Int?) {
        guard let pane, let candidate, candidate == folder(info, in: view, pane: pane, index: index) else { return }
        self.candidate = nil
        browser = pane
        openedAt = info.draggingLocation
        pane.springOpen(candidate)
        info.resetSpringLoading()
    }

    func finish(accepted: Bool) {
        candidate = nil
        openedAt = nil
        browser?.finishSpring(accepted: accepted)
        browser = nil
    }
}
