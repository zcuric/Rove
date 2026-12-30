import RoveCore
import SwiftUI

// A directory scan can publish between two input events. Check the
// AppKit view before acting on a selection that may not be visible yet.
@MainActor protocol FileSelectionView: NSView {
    var pane: Pane? { get }
    var spring: FolderSpring { get }
    var displayedSelection: IndexSet { get }
}

extension FileSelectionView {
    var showsCurrentRows: Bool {
        guard let pane else { return false }
        return pane.listView === self && spring.revision == pane.revision
    }

    func showsSelection(of source: Pane) -> Bool {
        pane === source && showsCurrentRows && displayedSelection == source.selection
    }
}

@MainActor func fileKey(_ event: NSEvent, pane: Pane, fullKeyboardAccess: Bool? = nil) -> Bool {
    guard let w = pane.owner else { return false }
    // Accessibility and keyboard focus can enter a table without a click.
    // Never dispatch a transfer through a different or detached selection.
    if w.pane !== pane {
        guard w.page.other === pane else { return false }
        w.activate(pane)
    }
    let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
    if modifiers == [.option] || (modifiers.isEmpty && w.preferences.finderKeys),
        event.keyCode == 123 || event.keyCode == 124,
        pane.disclosureKey(right: event.keyCode == 124)
    {
        return true
    }
    if modifiers.intersection([.command, .control]).isEmpty, event.keyCode != 49, event.keyCode != 96,
        let char = event.characters?.unicodeScalars.first, !CharacterSet.controlCharacters.contains(char),
        !(0xF700...0xF8FF).contains(char.value), let field = w.searchField
    {
        field.begin(event)
        return true
    }
    if modifiers == [] {
        switch event.keyCode {
        case 36, 76:
            if w.preferences.finderKeys && !pane.searching && !pane.selection.isEmpty {
                w.present(.rename)
            } else {
                w.openSelection()
            }
        case 49: return (w.window as? RoveWindow)?.handlePreviewSpace(event) ?? false
        case 51: pane.up()
        case 53: if pane.searching { pane.clearSearch() } else { pane.selection = [] }
        case 48:
            // Let AppKit advance through the full key loop when requested.
            if fullKeyboardAccess ?? NSApplication.shared.isFullKeyboardAccessEnabled { return false }
            if let other = w.page.other {
                w.activate(other)
                other.focus()
            } else {
                return false
            }
        case 96:
            if w.page.other == nil {
                if !pane.selection.isEmpty { w.present(.rename) }
            } else if w.enabled(.copyAcross) {
                w.perform(.copyAcross)
            }
        case 97: if w.enabled(.moveAcross) { w.perform(.moveAcross) }
        case 98: w.present(.newFolder)
        case 99: w.quickLook()
        case 120: if !pane.selection.isEmpty { w.present(.rename) }
        case 123:
            if pane.displayMode == .gallery {
                pane.moveResult(-1)
            } else if !pane.grid {
                pane.up()
            } else {
                return false
            }
        case 124:
            if pane.displayMode == .gallery {
                pane.moveResult(1)
            } else if !pane.grid, pane.selection.count == 1, pane.firstSelected?.isDirectory == true {
                w.openSelection()
            } else {
                return false
            }
        default: return false
        }
        return true
    }
    return false
}

final class FileTable: NSTableView, NSSpringLoadingDestination, FileSelectionView {
    weak var pane: Pane?
    var displayedSelection: IndexSet { selectedRowIndexes }
    var activeSelection = true {
        didSet {
            guard activeSelection != oldValue else { return }
            enumerateAvailableRowViews { [activeSelection] row, _ in
                (row as? HighlightRow)?.activeSelection = activeSelection
            }
        }
    }
    var presentRows: (() -> Void)?
    var restore: ((DirectoryHistory.Snapshot, DirectoryHistory.Snapshot, IndexSet) -> Bool)?
    override var acceptsFirstResponder: Bool {
        guard let pane else { return super.acceptsFirstResponder }
        return pane.listView === self && super.acceptsFirstResponder
    }
    var transition: (([Entry], IndexSet) -> Bool)?
    let spring = FolderSpring()

    /// The empty table must already describe this folder. If a column,
    /// density or mode has just changed, use the normal synchronized update.
    func populate(_ entries: [Entry], scrollReset: Int) -> Bool {
        guard let pane, let page = enclosingScrollView as? FileList.Page, page.files === self,
            page.owner.canSwitch, page.owner.order == pane.sort, page.owner.ascending == pane.asc,
            numberOfRows == 0
        else { return false }
        return page.owner.transition(to: entries, selection: [], scrollReset: scrollReset)
    }

    // The pinned header occupies the first part of the clip view. Scrolling
    // to (0, 0) hides the top row underneath it in a scrollable table.
    func scrollToStart() {
        let start = NSPoint(x: 0, y: -(headerView?.frame.height ?? 0))
        if enclosingScrollView?.contentView.bounds.origin != start { scroll(start) }
    }

    /// Commit the live rows without waiting for the rest of the window to lay out.
    @discardableResult
    func present(_ update: () -> Void) -> Bool {
        guard let scroll = enclosingScrollView, let window, window.isVisible, !window.inLiveResize, !inLiveResize
        else { return false }
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        NSAnimationContext.current.allowsImplicitAnimation = false
        update()
        scroll.layoutSubtreeIfNeeded()
        scroll.displayIfNeeded()
        NSAnimationContext.endGrouping()
        CATransaction.flush()
        return true
    }

    private func hovered(_ info: NSDraggingInfo) -> Int? {
        row(at: convert(info.draggingLocation, from: nil))
    }
    func springLoadingUpdated(_ info: NSDraggingInfo) -> NSSpringLoadingOptions {
        spring.update(info, in: self, pane: pane, index: hovered(info))
    }
    func springLoadingActivated(_ activated: Bool, draggingInfo info: NSDraggingInfo) {
        if activated { spring.activate(info, in: self, pane: pane, index: hovered(info)) }
    }
    func springLoadingHighlightChanged(_ info: NSDraggingInfo) {
        needsDisplay = true
    }
    override func draggingExited(_ info: NSDraggingInfo?) {
        clearFileDropHint()
        if NSTableView.instancesRespond(to: #selector(NSDraggingDestination.draggingExited(_:))) {
            super.draggingExited(info)
        }
    }

    override func draggingEnded(_ info: NSDraggingInfo) {
        clearFileDropHint()
        // AppKit sends this optional message even when a tab just crossed
        // the list. NSTableView doesn't implement it on all macOS versions.
        if NSTableView.instancesRespond(to: #selector(NSDraggingDestination.draggingEnded(_:))) {
            super.draggingEnded(info)
        }
        spring.finish(accepted: false)
    }

    override func mouseDown(with event: NSEvent) {
        guard pane?.listView === self else { return }
        pane?.activate()
        // Clicking an already selected row may not send a change notification.
        pane?.noteSelectionIntent()
        super.mouseDown(with: event)
    }
    override func keyDown(with event: NSEvent) {
        if let pane, pane.listView === self, fileKey(event, pane: pane) { return }
        super.keyDown(with: event)
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let pane, showsCurrentRows else { return nil }
        pane.activate()
        pane.noteSelectionIntent()
        let index = row(at: convert(event.locationInWindow, from: nil))
        if index < 0 {
            deselectAll(nil)
        } else if !selectedRowIndexes.contains(index) {
            selectRowIndexes([index], byExtendingSelection: false)
        }
        guard showsSelection(of: pane) else { return nil }
        return pane.owner?.contextMenu()
    }
    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 3 {
            pane?.back()
        } else if event.buttonNumber == 4 {
            pane?.forward()
        } else {
            super.otherMouseDown(with: event)
        }
    }
}

struct FileList: NSViewRepresentable {
    let pane: Pane
    var namesOnly = false
    func makeCoordinator() -> Coordinator { Coordinator(pane) }

    enum RowLayout: Equatable {
        case browsing
        case names(parent: String)
        case details

        @MainActor init(_ pane: Pane) {
            self = pane.searching ? Self.results(for: pane.spot, hasExcerpts: !pane.excerpts.isEmpty) : .browsing
        }

        static func results(for location: Location, hasExcerpts: Bool) -> Self {
            guard !location.recursive, !location.flat, !hasExcerpts else { return .details }
            // Only ordinary filename terms share the compact layout. Keep
            // scope, filters, exclusions, glob patterns and literals unchanged.
            var wordStart = true
            for character in location.query {
                if character == ":" || character == "*" || character == "?" || character == "\""
                    || (wordStart && character == "-")
                {
                    return .details
                }
                wordStart = character.isWhitespace
            }
            return .names(parent: location.root.compactPath)
        }

        var sharedParent: String? {
            if case .names(let parent) = self { return parent }
            return nil
        }
    }

    /// One live list and at most one previous list per pane. The spare
    /// keeps only its visible AppKit cells. History owns the listing itself.
    @MainActor final class Page: NSScrollView {
        let owner: Coordinator
        let files = FileTable()

        init(_ coordinator: Coordinator) {
            owner = coordinator
            super.init(frame: .zero)
            wantsLayer = true
            autoresizingMask = [.width, .height]
        }
        required init?(coder: NSCoder) { fatalError() }

        // In the legacy style, hiding the vertical scroller gives its space to
        // Name. Every date, size and sometimes the set of columns then jumps.
        // Keep the existing gutter until the search ends. Overlay scrollers
        // take no space and always use the system's normal behavior.
        func updateScrollers(searching: Bool) {
            guard searching, scrollerStyle == .legacy, hasVerticalScroller else {
                guard !autohidesScrollers else { return }
                autohidesScrollers = true
                hasHorizontalScroller = true
                return
            }
            guard autohidesScrollers, verticalScroller?.isHidden == false else { return }
            if horizontalScroller?.isHidden == true { hasHorizontalScroller = false }
            autohidesScrollers = false
        }

        // AppKit has a single auto-hide flag for both axes. While the
        // vertical gutter is reserved, show the horizontal bar only on overflow.
        func fitHorizontalScroller(to columnWidth: CGFloat? = nil) {
            guard !autohidesScrollers else { return }
            if scrollerStyle != .legacy {
                updateScrollers(searching: false)
                return
            }
            let width = columnWidth ?? files.tableColumns.reduce(0) { $0 + $1.width }
            let overflow = width > contentView.bounds.width + 0.1
            if hasHorizontalScroller != overflow { hasHorizontalScroller = overflow }
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            alphaValue > 0 ? super.hitTest(point) : nil
        }
    }

    @MainActor final class Host: NSView {
        private(set) var active: Page!
        private(set) var spare: Page?

        func show(_ page: Page) {
            spare = active
            active = page
            spare?.alphaValue = 0
            page.alphaValue = 1
            page.owner.activate()
            setAccessibilityChildren([page])
            setAccessibilityChildrenInNavigationOrder([page])
        }

        func switchPage(
            to next: Page, leaving: DirectoryHistory.Snapshot, entering: DirectoryHistory.Snapshot,
            selection: IndexSet
        ) -> Bool {
            let from = active.owner
            let to = next.owner
            guard !to.syncing, !active.files.inLiveResize, !next.files.inLiveResize else { return false }
            let focused = window?.firstResponder === active.files
            from.syncing = true
            to.syncing = true
            defer {
                from.syncing = false
                to.syncing = false
            }
            let shown = next.files.present {
                from.park(leaving)
                next.files.activeSelection = active.files.activeSelection
                show(next)
                to.restore(entering, in: next.files, matching: from, selection: selection)
            }
            // Moving focus before the table commits redraws both selections.
            // Still route the next key to the new table in this event.
            if shown && focused { window?.makeFirstResponder(next.files) }
            return shown
        }
    }

    func makeNSView(context: Context) -> Host {
        let host = Host(frame: .zero)
        host.show(makePage(host, context.coordinator))
        return host
    }

    private func makePage(_ host: Host, _ coordinator: Coordinator) -> Page {
        let scroll = Page(coordinator)
        scroll.alphaValue = 0
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        let table = scroll.files
        // A multi-column list has dozens of small label views. Draw the
        // visible cells into the table's backing layer in one transaction.
        table.canDrawSubviewsIntoLayer = !namesOnly
        scroll.hasHorizontalScroller = true
        table.allowsColumnResizing = true
        table.pane = pane
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = true
        table.rowSizeStyle = .custom
        table.style = .plain
        table.intercellSpacing = .zero
        table.usesAlternatingRowBackgroundColors = false
        table.usesAutomaticRowHeights = false
        table.focusRingType = .none
        table.backgroundColor = .clear
        table.headerView = namesOnly ? nil : FileHeader(frame: NSRect(x: 0, y: 0, width: 0, height: 30))
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.delegate = coordinator
        table.dataSource = coordinator
        table.target = coordinator
        table.doubleAction = #selector(Coordinator.openRow(_:))
        table.setDraggingSourceOperationMask([.copy, .move, .link], forLocal: true)
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        table.registerForDraggedTypes([.fileURL])
        scroll.documentView = table
        table.autoresizingMask = []
        coordinator.attach(table, scroll)
        if !namesOnly {
            table.restore = { [weak host, weak scroll] source, destination, selection in
                guard let host, let scroll, host.active === scroll,
                    scroll.owner.canSwitch, let window = host.window, window.isVisible, !window.inLiveResize
                else { return false }
                let next = host.spare ?? makePage(host, Coordinator(pane))
                let shown = host.switchPage(to: next, leaving: source, entering: destination, selection: selection)
                if !shown && host.spare == nil { next.removeFromSuperview() }
                return shown
            }
            table.transition = { [weak coordinator] rows, selection in
                coordinator?.transition(to: rows, selection: selection) == true
            }
            table.presentRows = { [weak table, weak coordinator] in
                guard let table, let coordinator, !coordinator.syncing else { return }
                synchronize(table, coordinator)
            }
        }
        scroll.frame = host.bounds
        host.addSubview(scroll)
        return scroll
    }
    func updateNSView(_ host: Host, context: Context) {
        host.active.files.activeSelection = context.environment.appearsActive && pane.owner?.pane === pane
        synchronize(host.active.files, host.active.owner)
    }

    private func synchronize(_ table: FileTable, _ c: Coordinator) {
        // Committing native rows can reenter SwiftUI before the pane
        // publishes its revision. Keep watching it even on that early pass.
        let revision = pane.revision
        guard !c.syncing else { return }
        c.syncing = true
        defer { c.syncing = false }
        let columns = namesOnly ? [Order.name] : pane.columns
        let adaptive = namesOnly || pane.adaptiveColumns
        let needsLayout = c.columns != columns || c.adaptive != adaptive
        c.columns = columns
        c.adaptive = adaptive
        if needsLayout { c.fit(reset: true) }
        if c.order != pane.sort || c.ascending != pane.asc {
            c.order = pane.sort
            c.ascending = pane.asc
            table.headerView?.needsDisplay = true
        }
        let prefs = Preferences.shared
        let appearance = FileAppearance(prefs)
        // Adding a filter can leave every result unchanged. Match the row
        // layout too, even when the pane reuses its previous revision.
        let layout = RowLayout(pane)
        let restyle =
            c.appearance != appearance || c.autoSize != pane.autoSize || c.previews != pane.listThumbnails
            || needsLayout || (c.layout != layout && !pane.loading)
        let reload = restyle || c.revision != revision
        if reload {
            let previous = c.revision
            c.appearance = appearance
            c.autoSize = pane.autoSize
            c.previews = pane.listThumbnails
            c.revision = revision
            table.spring.revision = c.revision
            if !restyle, layout == .browsing, c.layout == .browsing, previous &+ 1 == revision,
                let change = pane.fileUpdate, change.revision == revision,
                pane.rows.indices.contains(change.row), table.numberOfRows == pane.rows.count
            {
                c.rows = pane.rows
                table.reloadData(
                    forRowIndexes: IndexSet(integer: change.row),
                    columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
            } else {
                c.install(pane.rows, in: table, layout: layout)
            }
        }
        if table.selectedRowIndexes != pane.selectedRows {
            table.selectRowIndexes(pane.selectedRows, byExtendingSelection: false)
        }
        if c.reset != pane.scrollReset {
            c.reset = pane.scrollReset
            table.scrollToStart()
        }
        if c.reveal != pane.reveal {
            c.reveal = pane.reveal
            if let index = pane.selection.first { table.scrollRowToVisible(index) }
        }
        if reload || c.inventoryVersion != pane.inventoryVersion {
            c.inventoryVersion = pane.inventoryVersion
            c.viewportChanged()
        }
    }

    @MainActor final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let pane: Pane
        private var drop = DropValidation()
        private weak var parked: DirectoryHistory.Snapshot?
        private var parkedWidth: CGFloat = 0
        private var nameMinimum: Double = 0
        private var liveRows = [Entry]()
        var rows: [Entry] {
            get { parked?.rows ?? liveRows }
            set {
                parked = nil
                liveRows = newValue
            }
        }
        var revision = -1, reset = -1, reveal = -1
        var syncing = false
        private(set) var layout = RowLayout.browsing
        private var searching: Bool { layout != .browsing }
        init(_ pane: Pane) { self.pane = pane }
        weak var table: FileTable?
        var columns = [Order]()
        var appearance: FileAppearance?
        var adaptive = true, autoSize = true, previews = true
        var order = Order.name, ascending = true
        var inventoryVersion = -1
        private var fitting = false
        private var fittedWidth: CGFloat?
        private var presentingRows = false
        private var visibleRows = [String: Int]()

        var canSwitch: Bool {
            !syncing && !fitting && !searching && revision == pane.revision && !columns.isEmpty
                && appearance == FileAppearance(Preferences.shared) && autoSize == pane.autoSize
                && previews == pane.listThumbnails && pane.columns == columns && pane.adaptiveColumns == adaptive
        }

        func park(_ snapshot: DirectoryHistory.Snapshot) {
            parked = snapshot
            parkedWidth = table?.enclosingScrollView?.contentView.bounds.width ?? 0
            nameMinimum = defaults.double(forKey: "column.Name")
            liveRows = []
        }

        private func matchesColumns(of current: Coordinator) -> Bool {
            guard let table, let other = current.table,
                columns == current.columns, adaptive == current.adaptive,
                parkedWidth == table.enclosingScrollView?.contentView.bounds.width,
                adaptive || nameMinimum == defaults.double(forKey: "column.Name"),
                table.tableColumns.count == other.tableColumns.count
            else { return false }
            // Name fills the remaining width. A vertical scrollbar in only
            // one of the two folders correctly makes that column narrower.
            return zip(table.tableColumns, other.tableColumns).allSatisfy {
                $0.field == $1.field && ($0.field == .name || $0.width == $1.width)
            }
        }

        func restore(
            _ snapshot: DirectoryHistory.Snapshot, in table: FileTable, matching current: Coordinator,
            selection: IndexSet
        ) {
            presentingRows = true
            defer { presentingRows = false }
            let sameColumns = matchesColumns(of: current)
            if sameColumns, parked === snapshot, !searching, appearance == current.appearance,
                autoSize == current.autoSize, previews == current.previews,
                Calendar.current.isDateInToday(snapshot.captured)
            {
                rows = snapshot.rows
                // The shared size queue can finish without a filesystem change.
                for path in visibleRows.keys { updateSize(path) }
            } else {
                columns = current.columns
                adaptive = current.adaptive
                appearance = current.appearance
                autoSize = current.autoSize
                previews = current.previews
                if !sameColumns { fit(reset: true) }
                install(snapshot.rows, in: table, layout: .browsing)
            }
            select(selection, in: table)
        }

        private func select(_ selection: IndexSet, in table: FileTable, scrollReset: Int? = nil) {
            revision = pane.revision &+ 1
            table.spring.revision = revision
            reset = scrollReset ?? (pane.scrollReset &+ 1)
            table.scrollToStart()
            if table.selectedRowIndexes != selection {
                table.selectRowIndexes(selection, byExtendingSelection: false)
            }
            if let row = selection.first, row > 0 { table.scrollRowToVisible(row) }
        }

        // Relative dates in retained cells expire at the end of the day.
        private var namesInstalled: Date?

        // Switch row geometry together with the first matching rows. The
        // next SwiftUI pass sees the same layout and revision.
        func install(_ entries: [Entry], in table: FileTable, layout: RowLayout) {
            let page = table.enclosingScrollView as? Page
            if layout != .browsing { page?.updateScrollers(searching: true) }
            self.layout = layout
            namesInstalled = layout.sharedParent == nil ? nil : .now
            rows = entries
            let base = Preferences.shared.density.height
            let height = layout == .details ? max(43, base + 15) : base
            if table.rowHeight != height { table.rowHeight = height }
            table.reloadData()
            // Restore auto-hiding only once the original rows occupy the
            // clip. Releasing it earlier can rebuild adaptive columns twice.
            if layout == .browsing { page?.updateScrollers(searching: false) }
        }

        /// A local name search uses the same row height as the directory.
        /// Rebind AppKit's existing cells without detaching and laying them out
        /// again. Include rows AppKit keeps just outside the visible rectangle.
        func refineNames(_ entries: [Entry], in table: FileTable, layout next: RowLayout) -> Bool {
            guard case .names(let parent) = next, parked == nil, !liveRows.isEmpty, !entries.isEmpty,
                table.headerView != nil, table.numberOfColumns > 0, table.numberOfRows == liveRows.count,
                table.rowHeight == Preferences.shared.density.height, table.rows(in: table.visibleRect).location == 0,
                let scroll = table.enclosingScrollView, appearance == FileAppearance(Preferences.shared),
                previews == pane.listThumbnails, autoSize == pane.autoSize, columns == pane.columns,
                adaptive == pane.adaptiveColumns
            else { return false }
            let entering = layout == .browsing
            if entering {
                // AppKit's incremental row-count update can cost more than
                // a reload when a full listing shrinks to a capped result page.
                guard liveRows.count <= FileIndex.resultLimit else { return false }
            } else {
                guard layout == next, order == pane.sort, ascending == pane.asc,
                    let namesInstalled, Calendar.current.isDateInToday(namesInstalled)
                else { return false }
            }
            let countChanged = liveRows.count != entries.count
            // A legacy scrollbar can change the width and adaptive columns.
            if countChanged, scroll.autohidesScrollers, scroll.scrollerStyle == .legacy,
                CGFloat(min(liveRows.count, entries.count)) * table.rowHeight <= scroll.bounds.height
            {
                return false
            }
            let totals = columns.contains(where: \.usesTotals)
            var changed = IndexSet()
            var retained = 0
            table.enumerateAvailableRowViews { [liveRows] _, row in
                guard entries.indices.contains(row), liveRows.indices.contains(row) else { return }
                // On entry even an unchanged name loses its disclosure button
                // and gains a parent path in its accessibility value.
                if !entering && (!totals || !entries[row].needsTotal) && entries[row] == liveRows[row] {
                    retained += 1
                } else {
                    changed.insert(row)
                }
            }
            guard entering || entries.count < liveRows.count || retained > changed.count else { return false }

            if entering {
                (scroll as? Page)?.updateScrollers(searching: true)
                layout = next
                namesInstalled = .now
            }
            rows = entries
            if countChanged { table.noteNumberOfRowsChanged() }
            guard !changed.isEmpty else { return true }
            // Updating one final result needs no walk over the visible cells.
            if entries.count == 1 && !entering {
                table.reloadData(forRowIndexes: changed, columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
                return true
            }
            table.enumerateAvailableRowViews { [previews, pane] view, row in
                guard changed.contains(row) else { return }
                for column in 0..<view.numberOfColumns {
                    switch view.view(atColumn: column) {
                    case let cell as NameCell:
                        cell.display(entries[row], search: true, previews: previews, sharedParent: parent)
                    case let cell as DetailCell:
                        cell.display(entries[row], pane: pane)
                    default:
                        break
                    }
                }
            }
            return true
        }

        /// Install the actual data source and the visible rows before the
        /// surrounding inspector and navigation controls have to be laid out.
        func transition(to entries: [Entry], selection: IndexSet, scrollReset: Int? = nil) -> Bool {
            guard !syncing, !fitting, revision == pane.revision, let table else { return false }
            presentingRows = true
            syncing = true
            defer {
                presentingRows = false
                syncing = false
            }
            return table.present {
                let next = RowLayout(pane)
                if !refineNames(entries, in: table, layout: next) {
                    install(entries, in: table, layout: next)
                }
                select(selection, in: table, scrollReset: scrollReset)
            }
        }

        func attach(_ table: FileTable, _ scroll: NSScrollView) {
            self.table = table
            let clip = scroll.contentView
            clip.postsBoundsChangedNotifications = true
            clip.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(viewportChanged),
                name: NSView.boundsDidChangeNotification, object: clip)
            NotificationCenter.default.addObserver(
                self, selector: #selector(resized),
                name: NSView.frameDidChangeNotification, object: clip)
        }

        func activate() {
            pane.listView = table
            pane.refreshSize = { [weak self] key in self?.updateSize(key) }
        }

        @objc private func resized() {
            guard pane.listView === table, let clip = table?.enclosingScrollView?.contentView else { return }
            // Showing a horizontal bar only changes height. Fitting again
            // would undo the wider Name column that made the bar necessary.
            if clip.bounds.width != fittedWidth { fit() }
            viewportChanged()
        }
        @objc func viewportChanged() {
            guard !presentingRows, let table, pane.listView === table else { return }
            let range = table.rows(in: table.visibleRect)
            guard range.location != NSNotFound else { return }
            visibleRows.removeAll(keepingCapacity: true)
            var folders = [String]()
            for row in range.location..<NSMaxRange(range) where rows.indices.contains(row) && rows[row].needsTotal {
                let key = rows[row].id
                visibleRows[key] = row
                folders.append(key)
            }
            pane.updateViewport(folders)
        }
        private func updateSize(_ path: String) {
            guard let table, let row = visibleRows[path], rows.indices.contains(row), rows[row].id == path else {
                return
            }
            for (index, column) in table.tableColumns.enumerated() where column.field.usesTotals {
                let cell = table.view(atColumn: index, row: row, makeIfNecessary: false) as? DetailCell
                cell?.display(rows[row], pane: pane)
            }
        }

        func fit(reset: Bool = false) {
            guard !fitting, let table, let scroll = table.enclosingScrollView, !columns.isEmpty else { return }
            fitting = true
            defer { fitting = false }
            let width = scroll.contentView.bounds.width
            fittedWidth = width
            let desired = columns.filter { field in
                guard adaptive else { return true }
                switch field {
                case .kind: return width >= 640
                case .modified: return width >= 476
                default: return true
                }
            }
            if table.tableColumns.map(\.field) != desired || reset {
                for column in table.tableColumns { table.removeTableColumn(column) }
                for field in desired {
                    let column = NSTableColumn(identifier: .init(field.rawValue))
                    column.title = field.rawValue
                    column.headerToolTip = "Sort by " + field.rawValue.lowercased() + " · Right-click to choose columns"
                    column.minWidth = field == .name ? 133 : 60
                    column.resizingMask = .userResizingMask
                    let stored = defaults.double(forKey: "column." + field.rawValue)
                    column.width = stored > 0 ? stored : field.suggestedWidth
                    table.addTableColumn(column)
                }
            }
            let fixed = table.tableColumns.filter { $0.field != .name }.reduce(CGFloat.zero) { $0 + $1.width }
            if let name = table.tableColumns.first(where: { $0.field == .name }) {
                let minName = adaptive ? 133 : max(133, defaults.double(forKey: "column.Name"))
                let target = max(minName, width - fixed)
                if name.width != target { name.width = target }
            }
            let full = table.tableColumns.reduce(CGFloat.zero) { $0 + $1.width }
            if abs(table.frame.width - full) > 0.1 {
                table.setFrameSize(NSSize(width: full, height: table.frame.height))
            }
            (scroll as? Page)?.fitHorizontalScroller(to: full)
            table.headerView?.needsDisplay = true
        }

        func tableViewColumnDidResize(_ notification: Notification) {
            guard !fitting, !syncing, pane.listView === table,
                let column = notification.userInfo?["NSTableColumn"] as? NSTableColumn
            else {
                return
            }
            defaults.set(column.width, forKey: "column." + column.field.rawValue)
            if column.field == .name {
                (table?.enclosingScrollView as? Page)?.fitHorizontalScroller()
            } else {
                fit()
            }
        }

        func tableViewColumnDidMove(_ notification: Notification) {
            guard !fitting, !syncing, let table, pane.listView === table else { return }
            let next = table.tableColumns.map(\.field)
            if next != columns {
                columns = next
                adaptive = false
                pane.columns = next
                pane.adaptiveColumns = false
            }
        }

        func tableView(_ tableView: NSTableView, didClick tableColumn: NSTableColumn) {
            pane.activate()
            pane.changeSort(tableColumn.field)
        }

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            HighlightRow.reusable(in: tableView, active: (tableView as? FileTable)?.activeSelection ?? true)
        }
        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard rows.indices.contains(row) else { return nil }
            guard let field = tableColumn?.field else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("item." + field.rawValue)
            if field == .name {
                let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? NameCell ?? NameCell()
                cell.identifier = identifier
                let list = !searching && tableView.headerView != nil
                let depths = list ? pane.visibleOutline?.depths : nil
                let depth = depths.flatMap { $0.indices.contains(row) ? Int($0[row]) : nil } ?? 0
                cell.display(
                    rows[row], search: searching, previews: previews, browse: tableView.headerView == nil,
                    outline: list ? pane : nil, depth: depth, excerpt: pane.excerpts[rows[row].id],
                    sharedParent: layout.sharedParent)
                return cell
            }
            let cell =
                tableView.makeView(withIdentifier: identifier, owner: nil) as? DetailCell ?? DetailCell(field: field)
            cell.identifier = identifier
            cell.display(rows[row], pane: pane)
            return cell
        }
        func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
            rows.indices.contains(row) ? rows[row].name : nil
        }
        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !syncing, let table = notification.object as? NSTableView,
                pane.listView === table
            else { return }
            let selected = table.selectedRowIndexes
            if revision != pane.revision {
                // A background refresh can publish between a mouse click and
                // SwiftUI updating this table. Keep the click only if every
                // selected position still refers to the same file.
                guard !selected.isEmpty,
                    selected.allSatisfy({
                        rows.indices.contains($0) && pane.rows.indices.contains($0) && rows[$0].id == pane.rows[$0].id
                    })
                else { return }
            }
            pane.selection = selected
        }
        @objc func openRow(_ sender: NSTableView) {
            if pane.listView === sender, revision == pane.revision, rows.indices.contains(sender.clickedRow) {
                pane.owner?.openFromClick(rows[sender.clickedRow], modifiers: NSEvent.modifierFlags)
            }
        }
        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard pane.listView === tableView, revision == pane.revision, rows.indices.contains(row) else { return nil }
            return rows[row].url as NSURL
        }
        func tableView(
            _ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
            proposedDropOperation op: NSTableView.DropOperation
        ) -> NSDragOperation {
            guard pane.listView === tableView, revision == pane.revision else {
                tableView.clearFileDropHint()
                drop = DropValidation()
                return []
            }
            let background = (tableView as? FileTable)?.spring.targetsBackground(at: info.draggingLocation) == true
            let onFolder = !background && op == .on && rows.indices.contains(row) && rows[row].isDirectory
            if !onFolder {
                tableView.setDropRow(-1, dropOperation: .on)
            }
            return drop.validate(info, in: tableView, target: onFolder ? rows[row].url : pane.root)
        }
        func tableView(
            _ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
            dropOperation op: NSTableView.DropOperation
        ) -> Bool {
            defer { tableView.clearFileDropHint() }
            guard pane.listView === tableView, revision == pane.revision else { return false }
            let background = (tableView as? FileTable)?.spring.targetsBackground(at: info.draggingLocation) == true
            let target =
                !background && op == .on && rows.indices.contains(row) && rows[row].isDirectory
                ? rows[row].url : pane.root
            guard drop.matches(info, target: target, springBackground: background),
                let urls = fileURLs(info.draggingPasteboard)
            else { return false }
            pane.activate()
            let accepted = pane.owner?.acceptDrop(urls, into: target, operation: fileDropOperation(info)) == true
            (tableView as? FileTable)?.spring.finish(accepted: accepted)
            return accepted
        }
    }
}

/// AppKit can retain a proposed row while a refresh replaces the entries.
/// Remember the destination, not the row or revision: the same folder can
/// survive a refresh, and a new validation can intentionally retarget it.
@MainActor struct DropValidation {
    private var proposed: (sequence: Int, path: String, operation: NSDragOperation)?
    private var count = 0

    mutating func validate(_ info: NSDraggingInfo, in view: NSView, target: URL) -> NSDragOperation {
        let workspace = (view.window as? RoveWindow)?.workspace
        let operation: NSDragOperation = workspace?.activity == nil ? fileDropOperation(info) : []
        let sequence = info.draggingSequenceNumber
        guard !operation.isEmpty else {
            proposed = nil
            view.clearFileDropHint()
            return []
        }
        let path = target.path
        if let workspace {
            if proposed?.sequence != sequence {
                count = max(1, info.draggingPasteboard.pasteboardItems?.count ?? 1)
            }
            let hint = FileDropHint(owner: ObjectIdentifier(view), folder: target, operation: operation, count: count)
            if workspace.fileDropHint != hint { workspace.fileDropHint = hint }
        }
        proposed = (sequence, path, operation)
        return operation
    }

    mutating func matches(_ info: NSDraggingInfo, target: URL, springBackground: Bool = false) -> Bool {
        defer { proposed = nil }
        // Spring loading can open a folder under a stationary pointer without
        // AppKit proposing another row. Its target is the newly opened root.
        guard let proposed else { return springBackground }
        return proposed.sequence == info.draggingSequenceNumber && proposed.path == target.path
            && proposed.operation == fileDropOperation(info)
    }
}

@MainActor func fileDropOperation(_ info: NSDraggingInfo) -> NSDragOperation {
    fileDropOperation(
        local: info.draggingSource != nil, allowed: info.draggingSourceOperationMask,
        keys: NSEvent.modifierFlags, copyByDefault: Preferences.shared.copyOnDrag)
}

/// Keep external drags non-destructive. An explicit modifier takes precedence
/// over the internal preference, but can never override the source's mask.
func fileDropOperation(
    local: Bool, allowed: NSDragOperation,
    keys: NSEvent.ModifierFlags, copyByDefault: Bool
) -> NSDragOperation {
    if keys.contains([.command, .option]) {
        return allowed.contains(.link) ? .link : []
    }
    if local && !keys.contains(.option) && (!copyByDefault || keys.contains(.command)) && allowed.contains(.move) {
        return .move
    }
    return allowed.contains(.copy) ? .copy : []
}
