import Foundation
import RoveCore

/// A tab stores only layout and folders. Searches, file selections and child
/// processes are intentionally transient. Old one-path-only tabs still load.
struct TabState: Codable {
    struct Side: Codable, Equatable {
        var path: String
        let grid: Bool
        let mode: BrowserMode?
        let order: Order
        let ascending: Bool
        let columns: [Order]
        let adaptive: Bool
        let iconSize: CGFloat?

        @MainActor init(_ pane: Pane) {
            path = pane.root.path
            grid = pane.grid
            mode = pane.mode
            order = pane.order
            ascending = pane.ascending
            columns = pane.columns
            adaptive = pane.adaptiveColumns
            iconSize = pane.iconSize
        }
        @MainActor func apply(to pane: Pane) {
            pane.applyView(self)
        }
        mutating func follow(_ moves: FileRelocations) -> Bool {
            guard let next = moves.replacement(for: path) else { return false }
            path = next
            return true
        }
    }
    var left: Side
    var right: Side?
    let ratio: Double
    let stacked: Bool
    let activeRight: Bool
    var placement: TabPlacement?
    var splitOrigin: SplitOrigin?
    @MainActor init(_ page: Page) {
        left = Side(page.left)
        right = page.right.map(Side.init)
        ratio = page.ratio
        stacked = page.stacked
        activeRight = page.right === page.active
        placement = page.placement
        splitOrigin = page.splitOrigin
    }
    @MainActor func restore(in w: Workspace) -> Page? {
        // A saved path may need user consent or a disconnected volume.
        // Check the spelling here and let the visible pane read it off
        // the main thread. Inactive tabs should do no I/O on startup.
        let second = right.flatMap { Self.savedFolder($0.path) }
        guard let first = Self.savedFolder(left.path) else {
            if let right, let second {
                let page = Page(second, owner: w, grid: right.grid, mode: right.mode)
                right.apply(to: page.left)
                page.placement = splitOrigin?.onLeft == false ? splitOrigin?.placement : placement
                return page
            }
            return nil
        }
        let page = Page(first, owner: w, grid: left.grid, mode: left.mode)
        left.apply(to: page.left)
        page.placement = placement
        if let right, let second {
            let pane = Pane(second, grid: right.grid, mode: right.mode)
            pane.owner = w
            right.apply(to: pane)
            page.right = pane
            page.splitOrigin = splitOrigin
            page.ratio = min(0.8, max(0.2, ratio))
            page.stacked = stacked
            if activeRight { page.active = pane }
        } else if splitOrigin?.onLeft == true {
            page.placement = splitOrigin?.placement
        }
        return page
    }

    static func savedFolder(_ path: String) -> URL? {
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }
}
