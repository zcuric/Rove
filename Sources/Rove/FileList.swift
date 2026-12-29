import RoveCore
import SwiftUI

@MainActor func fileKey(_ event: NSEvent, pane: Pane) -> Bool {
    guard let w = pane.owner else { return false }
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
        case 49: w.quickLook()
        case 51: pane.up()
        case 53: if pane.searching { pane.clearSearch() } else { pane.selection = [] }
        case 48:
            if let other = w.page.other {
                w.activate(other)
                other.focus()
            } else {
                return false
            }
        case 96:
            if w.enabled(.copyAcross) { w.perform(.copyAcross) } else if !pane.selection.isEmpty { w.present(.rename) }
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

final class FileTable: NSTableView, NSSpringLoadingDestination {
    weak var pane: Pane?
    var presentRows: (() -> Void)?
    var transition: (([Entry], IndexSet) -> Bool)?
    let spring = FolderSpring()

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
    override func draggingEnded(_ info: NSDraggingInfo) {
        super.draggingEnded(info)
        spring.finish(accepted: false)
    }

    override func mouseDown(with event: NSEvent) {
        pane?.activate()
        super.mouseDown(with: event)
    }
    override func keyDown(with event: NSEvent) {
        if let pane, fileKey(event, pane: pane) { return }
        super.keyDown(with: event)
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let pane else { return nil }
        pane.activate()
        let index = row(at: convert(event.locationInWindow, from: nil))
        if index < 0 {
            deselectAll(nil)
        } else if !selectedRowIndexes.contains(index) {
            selectRowIndexes([index], byExtendingSelection: false)
        }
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

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        let table = FileTable()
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
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.openRow(_:))
        table.setDraggingSourceOperationMask([.copy, .move, .link], forLocal: true)
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        table.registerForDraggedTypes([.fileURL])
        scroll.documentView = table
        table.autoresizingMask = []
        context.coordinator.attach(table, scroll)
        if !namesOnly {
            table.transition = { [weak coordinator = context.coordinator] rows, selection in
                coordinator?.transition(to: rows, selection: selection) == true
            }
            table.presentRows = { [weak table, weak coordinator = context.coordinator] in
                guard let table, let coordinator, !coordinator.syncing else { return }
                synchronize(table, coordinator)
            }
        }
        pane.listView = table
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = scroll.documentView as? FileTable else { return }
        synchronize(table, context.coordinator)
    }

    private func synchronize(_ table: FileTable, _ c: Coordinator) {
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
        let reload =
            c.appearance != appearance || c.revision != pane.revision || c.autoSize != pane.autoSize
            || c.previews != pane.listThumbnails || needsLayout
        if reload {
            c.appearance = appearance
            c.autoSize = pane.autoSize
            c.previews = pane.listThumbnails
            c.revision = pane.revision
            table.spring.revision = c.revision
            c.install(pane.rows, in: table)
        }
        if table.selectedRowIndexes != pane.selection {
            table.selectRowIndexes(pane.selection, byExtendingSelection: false)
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
        var rows = [Entry]()
        var revision = -1, reset = -1, reveal = -1
        var syncing = false, searching = false
        init(_ pane: Pane) { self.pane = pane }
        weak var table: FileTable?
        var columns = [Order]()
        var appearance: FileAppearance?
        var adaptive = true, autoSize = true, previews = true
        var order = Order.name, ascending = true
        var inventoryVersion = -1
        private var fitting = false
        private var presentingRows = false
        private var visibleRows = [String: Int]()

        // Switch to the two-line search layout together with the first
        // matching rows. The next SwiftUI pass sees the same revision.
        func install(_ entries: [Entry], in table: FileTable) {
            searching = pane.searching
            rows = entries
            let base = Preferences.shared.density.height
            let height = searching ? max(43, base + 15) : base
            if table.rowHeight != height { table.rowHeight = height }
            table.reloadData()
        }

        /// Install the actual data source and the visible rows before the
        /// surrounding inspector and navigation controls have to be laid out.
        func transition(to entries: [Entry], selection: IndexSet) -> Bool {
            guard !syncing, !fitting, revision == pane.revision, let table else { return false }
            presentingRows = true
            syncing = true
            defer {
                presentingRows = false
                syncing = false
            }
            return table.present {
                revision = pane.revision &+ 1
                table.spring.revision = revision
                reset = pane.scrollReset &+ 1
                install(entries, in: table)
                table.scrollToStart()
                if table.selectedRowIndexes != selection {
                    table.selectRowIndexes(selection, byExtendingSelection: false)
                }
                if let row = selection.first, row > 0 { table.scrollRowToVisible(row) }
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
            pane.refreshSize = { [weak self] key in self?.updateSize(key) }
        }

        @objc private func resized() {
            fit()
            viewportChanged()
        }
        @objc func viewportChanged() {
            guard !presentingRows, let table else { return }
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
            table.headerView?.needsDisplay = true
        }

        func tableViewColumnDidResize(_ notification: Notification) {
            guard !fitting, !syncing, let column = notification.userInfo?["NSTableColumn"] as? NSTableColumn else {
                return
            }
            defaults.set(column.width, forKey: "column." + column.field.rawValue)
            if column.field != .name { fit() }
        }

        func tableViewColumnDidMove(_ notification: Notification) {
            guard !fitting, !syncing, let table else { return }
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
            let id = NSUserInterfaceItemIdentifier("rove.fileRow")
            let view = tableView.makeView(withIdentifier: id, owner: nil) as? HighlightRow ?? HighlightRow()
            view.identifier = id
            return view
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
                    outline: list ? pane : nil, depth: depth, excerpt: pane.excerpts[rows[row].id])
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
            guard !syncing, revision == pane.revision, let table = notification.object as? NSTableView else { return }
            pane.selection = table.selectedRowIndexes
        }
        @objc func openRow(_ sender: NSTableView) {
            if rows.indices.contains(sender.clickedRow) {
                pane.owner?.openFromClick(rows[sender.clickedRow], modifiers: NSEvent.modifierFlags)
            }
        }
        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            rows.indices.contains(row) ? rows[row].url as NSURL : nil
        }
        func tableView(
            _ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
            proposedDropOperation op: NSTableView.DropOperation
        ) -> NSDragOperation {
            guard revision == pane.revision else { return [] }
            if (tableView as? FileTable)?.spring.targetsBackground(at: info.draggingLocation) == true
                || op != .on || !rows.indices.contains(row) || !rows[row].isDirectory
            {
                tableView.setDropRow(-1, dropOperation: .on)
            }
            return fileDropOperation(info)
        }
        func tableView(
            _ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
            dropOperation op: NSTableView.DropOperation
        ) -> Bool {
            guard revision == pane.revision, let urls = fileURLs(info.draggingPasteboard) else { return false }
            let background = (tableView as? FileTable)?.spring.targetsBackground(at: info.draggingLocation) == true
            let target =
                !background && op == .on && rows.indices.contains(row) && rows[row].isDirectory
                ? rows[row].url : pane.root
            pane.activate()
            let accepted = pane.owner?.acceptDrop(urls, into: target, operation: fileDropOperation(info)) == true
            (tableView as? FileTable)?.spring.finish(accepted: accepted)
            return accepted
        }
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
