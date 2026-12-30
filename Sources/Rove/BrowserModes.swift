import RoveCore
import SwiftUI

enum BrowserMode: String, Codable, CaseIterable {
    case grid, list, columns, gallery
    var action: Action {
        switch self {
        case .grid: .grid
        case .list: .list
        case .columns: .columnsView
        case .gallery: .galleryView
        }
    }
}

struct GalleryBrowser: View {
    let pane: Pane
    var body: some View {
        VStack(spacing: 0) {
            if let index = pane.selection.first, pane.rows.indices.contains(index) {
                FileStage(pane: pane, entry: pane.rows[index], prefetch: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.clear.frame(maxHeight: .infinity)
            }
            Rule()
            FileGrid(pane: pane, strip: true).frame(height: 130)
        }.onChange(of: pane.revision, initial: true) { _, _ in
            pane.selectGalleryItemIfNeeded()
        }
    }
}

private struct FileStage: View {
    let pane: Pane
    let entry: Entry
    var prefetch = false
    @Environment(\.displayScale) private var scale
    @State private var displayed: (Entry, NSImage)?
    private struct Request: Equatable {
        let item: Entry
        let size: CGFloat
    }

    var body: some View {
        if let format = DocumentFormat(entry), format != .pdf {
            VStack(spacing: 0) {
                DocumentCanvas(file: entry, revision: pane.itemPreviewVersion)
                Text(entry.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 12).padding(.vertical, 9)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { pane.owner?.open(entry) }
            .simultaneousGesture(
                TapGesture().onEnded {
                    pane.activate()
                    pane.focus()
                }
            )
            .onDrag { NSItemProvider(object: entry.url as NSURL) }
        } else {
            thumbnail
        }
    }

    private var thumbnail: some View {
        GeometryReader { geo in
            let side = max(128, min(2048, ceil(max(geo.size.width, geo.size.height) * scale / 256) * 128))
            let value = displayed?.0 == entry ? displayed?.1 : Icons.cachedThumbnail(entry, size: side)
            VStack(spacing: 9) {
                FileArtwork(entry, detailed: !Icons.isImage(entry), thumbnail: value)
                    .scaledToFit()
                    .frame(maxWidth: value == nil && !Icons.isImage(entry) ? 160 : .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                if geo.size.height > 100 {
                    Text(entry.label(hideExtensions: Preferences.shared.hideExtensions))
                        .font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    if geo.size.height > 175 {
                        let description = entry.needsTotal ? entry.kind : entry.kind + "  ·  " + fileSize(entry.size)
                        Text(description).font(.callout).foregroundStyle(Color.muted).lineLimit(1)
                    }
                }
            }.padding(16).frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle()).clipped()
                .onTapGesture(count: 2) {
                    pane.activate()
                    pane.owner?.open(entry)
                }
                .simultaneousGesture(
                    TapGesture().onEnded {
                        pane.activate()
                        pane.focus()
                    }
                )
                .onDrag { NSItemProvider(object: entry.url as NSURL) }
                .task(id: Request(item: entry, size: side)) {
                    guard !entry.isDirectory, !entry.dataless else { return }
                    if let image = await Icons.thumbnail(entry, size: side), !Task.isCancelled {
                        displayed = (entry, image)
                    }
                    guard !Task.isCancelled, prefetch, let index = pane.selection.first, Icons.isImage(entry) else {
                        return
                    }
                    let entries = [1, -1].compactMap {
                        pane.rows.indices.contains(index + $0) ? pane.rows[index + $0] : nil
                    }
                    await Icons.preheat(entries, size: side)
                }
        }
    }
}

struct ColumnBrowser: View {
    let pane: Pane
    private var selected: Entry? {
        guard pane.selection.count == 1, let i = pane.selection.first, pane.rows.indices.contains(i) else { return nil }
        return pane.rows[i]
    }
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let parent = pane.root.deletingLastPathComponent()
            let withParent = parent.path != pane.root.path && width > 580
            let showDetail = width > 370
            HStack(spacing: 0) {
                if withParent {
                    AdjacentDirectory(folder: parent, pane: pane, highlight: pane.root.path)
                        .id(parent.path).frame(width: (width * 0.30).rounded())
                    Rule(vertical: true)
                }
                VStack(spacing: 0) {
                    ColumnHeading(url: pane.root, active: true) {
                        pane.activate()
                        pane.focus()
                    }
                    FileList(pane: pane, namesOnly: true)
                }.frame(width: showDetail ? (width * (withParent ? 0.35 : 0.50)).rounded() : width)
                if showDetail {
                    Rule(vertical: true)
                    if let selected {
                        if selected.isDirectory && !selected.dataless {
                            AdjacentDirectory(folder: selected.url, pane: pane, highlight: nil).id(selected.id)
                        } else {
                            FileStage(pane: pane, entry: selected)
                        }
                    } else {
                        VStack(spacing: 9) {
                            Image(systemName: pane.selection.isEmpty ? "rectangle.split.3x1" : "square.stack")
                                .font(.system(size: 25, weight: .light))
                            Text(pane.selection.isEmpty ? "Select an item" : "\(pane.selection.count) items selected")
                                .font(.callout)
                        }.foregroundStyle(Color.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }
}

private struct ColumnHeading: View {
    let url: URL
    var active = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "folder").foregroundStyle(active ? Color.tint : Color.muted)
                Text(url.displayName).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }.padding(.horizontal, 12).frame(height: 30).font(.system(size: 12, weight: .medium))
                .background(active ? Color.chosen.opacity(0.55) : Color.chrome)
        }.buttonStyle(.plain).help(url.compactPath)
        Rule()
    }
}

/// Adjacent columns never change the tab's search scope or operation target
/// until the user enters one. Their watches and loads end with the view.
private struct AdjacentDirectory: View {
    let folder: URL
    let pane: Pane
    let highlight: String?
    @State private var rows = [Entry]()
    @State private var loading = true
    @State private var message: String?
    @State private var watch: DirectoryWatch?
    @State private var revision = 0
    @State private var version = 0
    private struct Key: Equatable {
        let hidden: Bool, first: Bool
        let revision: Int
    }
    var body: some View {
        VStack(spacing: 0) {
            ColumnHeading(url: folder) {
                pane.activate()
                pane.go(folder)
            }
            ZStack {
                AdjacentTable(rows: rows, version: version, pane: pane, highlight: highlight, folder: folder)
                if rows.isEmpty {
                    if loading {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(message ?? "Empty folder").padding().foregroundStyle(Color.muted).font(.callout)
                    }
                }
            }
        }
        .onDisappear { watch = nil }
        .task(id: Key(hidden: pane.hidden, first: pane.foldersFirst, revision: revision)) {
            if watch == nil {
                let ready = await DirectoryWatch.connect(folder.path) { revision &+= 1 }
                guard !Task.isCancelled else { return }
                watch = ready.watch
            }
            let hidden = pane.hidden
            let first = pane.foldersFirst
            let work = Task.detached(priority: .userInitiated) { [folder] in
                try FileIndex().list(folder, hidden: hidden, nameOrder: (true, first))
            }
            do {
                let snapshot = try await withTaskCancellationHandler(
                    operation: { try await work.value },
                    onCancel: { work.cancel() })
                guard !Task.isCancelled else { return }
                rows = snapshot
                message = nil
            } catch {
                guard !Task.isCancelled else { return }
                rows = []
                message = Pane.folderError(error, at: folder)
            }
            version &+= 1
            loading = false
        }
    }
}

/// During pointer tracking a selection may turn into a drag. Leave that
/// interaction to NSTableView's normal action on click release.
private final class AdjacentFileTable: NSTableView {
    override func draggingExited(_ info: NSDraggingInfo?) {
        clearFileDropHint()
        if NSTableView.instancesRespond(to: #selector(NSDraggingDestination.draggingExited(_:))) {
            super.draggingExited(info)
        }
    }

    override func draggingEnded(_ info: NSDraggingInfo) {
        clearFileDropHint()
        if NSTableView.instancesRespond(to: #selector(NSDraggingDestination.draggingEnded(_:))) {
            super.draggingEnded(info)
        }
    }

    private(set) var trackingClick = false

    override func mouseDown(with event: NSEvent) {
        trackingClick = true
        defer { trackingClick = false }
        super.mouseDown(with: event)
    }
}

private struct AdjacentTable: NSViewRepresentable {
    let rows: [Entry]
    let version: Int
    let pane: Pane
    let highlight: String?
    let folder: URL

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        let table = AdjacentFileTable()
        table.headerView = nil
        table.style = .plain
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.focusRingType = .none
        table.rowSizeStyle = .custom
        table.usesAutomaticRowHeights = false
        let column = NSTableColumn(identifier: .init("Name"))
        column.resizingMask = .autoresizingMask
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.addTableColumn(column)
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.action = #selector(Coordinator.choose(_:))
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        table.setDraggingSourceOperationMask([.copy, .move, .link], forLocal: true)
        scroll.documentView = table
        table.autoresizingMask = [.width]
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = scroll.documentView as? NSTableView else { return }
        let c = context.coordinator
        // Reloading and highlighting the current folder are not user selections.
        c.syncing = true
        defer { c.syncing = false }
        let appearance = FileAppearance(Preferences.shared)
        let reload = c.appearance != appearance || c.version != version || c.previews != pane.listThumbnails
        c.owner = pane
        c.folder = folder
        if reload {
            c.version = version
            c.rows = rows
            c.appearance = appearance
            c.previews = pane.listThumbnails
            table.rowHeight = appearance.density.height
            table.reloadData()
            table.sizeLastColumnToFit()
        }
        if reload || c.highlight != highlight {
            c.highlight = highlight
            if let highlight, let index = rows.firstIndex(where: { $0.id == highlight }) {
                table.selectRowIndexes([index], byExtendingSelection: false)
                table.scrollRowToVisible(index)
            } else {
                table.deselectAll(nil)
            }
        }
    }
    @MainActor final class Coordinator: NSObject, NSTableViewDelegate, NSTableViewDataSource {
        private var drop = DropValidation()
        var rows = [Entry]()
        var version = -1
        var previews = true
        var appearance: FileAppearance?
        var highlight: String?
        var folder: URL?
        weak var owner: Pane?
        var syncing = false
        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            HighlightRow.reusable(in: tableView, active: false)
        }
        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard rows.indices.contains(row) else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("side.name")
            let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? NameCell ?? NameCell()
            cell.identifier = identifier
            cell.display(rows[row], search: false, previews: previews, browse: true)
            return cell
        }
        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            rows.indices.contains(row) ? rows[row].url as NSURL : nil
        }
        func tableView(
            _ table: NSTableView, validateDrop info: NSDraggingInfo,
            proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation
        ) -> NSDragOperation {
            guard let folder else {
                table.clearFileDropHint()
                drop = DropValidation()
                return []
            }
            let onFolder = op == .on && rows.indices.contains(row) && rows[row].isDirectory
            if !onFolder {
                table.setDropRow(-1, dropOperation: .on)
            }
            return drop.validate(info, in: table, target: onFolder ? rows[row].url : folder)
        }
        func tableView(
            _ table: NSTableView, acceptDrop info: NSDraggingInfo,
            row: Int, dropOperation op: NSTableView.DropOperation
        ) -> Bool {
            defer { table.clearFileDropHint() }
            guard let folder, let owner else { return false }
            let target = op == .on && rows.indices.contains(row) && rows[row].isDirectory ? rows[row].url : folder
            guard drop.matches(info, target: target), let urls = fileURLs(info.draggingPasteboard) else { return false }
            owner.activate()
            return owner.owner?.acceptDrop(urls, into: target, operation: fileDropOperation(info)) == true
        }
        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !syncing, let table = notification.object as? AdjacentFileTable,
                !table.trackingClick, NSEvent.pressedMouseButtons == 0,
                table.window?.firstResponder === table, table.numberOfSelectedRows == 1
            else { return }
            // Keyboard and accessibility selections have no clickedRow.
            promote(table.selectedRow, in: table)
        }

        @objc func choose(_ table: NSTableView) {
            guard rows.indices.contains(table.clickedRow) else {
                owner?.focus()
                return
            }
            promote(table.clickedRow, in: table)
        }

        private func promote(_ row: Int, in table: NSTableView) {
            // Navigation changes the root synchronously. A late table action
            // from the old hierarchy must never navigate the same path twice.
            guard let owner, let folder, let w = owner.owner, let window = table.window,
                window === w.window, window.attachedSheet == nil, !table.isHiddenOrHasHiddenAncestor,
                w.dialog == nil, !w.browserCovered, !w.paletteVisible,
                w.page.panes.contains(where: { $0 === owner }), owner.displayMode == .columns,
                rows.indices.contains(row), owner.root.path != folder.path
            else { return }
            let parent = owner.root.deletingLastPathComponent().path == folder.path
            let child = owner.selection.count == 1 && owner.firstSelected?.url.path == folder.path
            guard parent || child else { return }
            owner.activate()
            let entry = rows[row]
            if entry.id == owner.root.path { owner.focus() } else { owner.go(folder, select: [entry.url]) }
        }
    }
}
