import RoveCore
import SwiftUI

private final class TileView: NSView {
    let icon = NSImageView()
    let title = NSTextField(wrappingLabelWithString: "")
    let tags = TagIndicator()
    var activeSelection = true {
        didSet { if selected && activeSelection != oldValue { needsDisplay = true } }
    }
    var selected = false { didSet { needsDisplay = true } }
    var dropTarget = false { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        icon.imageScaling = .scaleProportionallyUpOrDown
        title.font = .systemFont(ofSize: 12.5)
        title.textColor = .ink
        title.alignment = .center
        title.maximumNumberOfLines = 2
        title.cell?.truncatesLastVisibleLine = true
        addSubview(icon)
        addSubview(title)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let side = max(0, bounds.height - 48)
        icon.frame = NSRect(x: (bounds.midX - side / 2).rounded(), y: 40, width: side, height: side)
        title.frame = NSRect(x: 4, y: 5, width: max(0, bounds.width - 8), height: 32)
    }

    override func draw(_ dirtyRect: NSRect) {
        tags.willDraw()
        if selected || dropTarget {
            let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 9, yRadius: 9)
            (activeSelection || dropTarget ? NSColor.selection : .secondarySelection).setFill()
            box.fill()
            if dropTarget || (activeSelection && FileColors.palette(effectiveAppearance).increased) {
                NSColor.accent.setStroke()
                box.lineWidth = 2
                box.stroke()
            }
        }
        // The icon has a 13-point gutter on each side. Stay clear of its
        // image, the selection border and the two-line title underneath.
        if let mark = tags.mark, bounds.maxX - icon.frame.maxX >= 12 {
            mark.draw(right: bounds.maxX - 3, y: icon.frame.maxY - 5, available: icon.frame.height, vertical: true)
        }
    }
}

private final class GridItem: NSCollectionViewItem {
    static let reuseID = NSUserInterfaceItemIdentifier("fileGridItem")
    private var request: Task<Void, Never>?

    override func loadView() {
        let tile = TileView(frame: .zero)
        view = tile
        imageView = tile.icon
        textField = tile.title
    }

    override var isSelected: Bool { didSet { highlight() } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { highlight() } }

    private func highlight() {
        guard isViewLoaded, let tile = view as? TileView else { return }
        tile.selected = highlightState == .forSelection || (isSelected && highlightState != .forDeselection)
        tile.dropTarget = highlightState == .asDropTarget
    }

    func display(_ entry: Entry, size: CGFloat) {
        request?.cancel()
        request = nil
        view.setAccessibilityLabel(entry.name)
        (view as? TileView)?.tags.bind(entry, to: view, tooltip: entry.url.compactPath, accessibility: entry.name)
        textField?.stringValue = entry.label(hideExtensions: Preferences.shared.hideExtensions)
        highlight()
        // Keep the selection and drop highlight at full opacity.
        imageView?.alphaValue = entry.isHidden ? 0.76 : 1
        textField?.textColor = entry.isHidden ? NSColor.ink.withAlphaComponent(0.76) : .ink
        guard Preferences.shared.iconPreviews && Icons.canThumbnail(entry) else {
            request = Icons.display(entry) { [weak self] in self?.imageView?.image = $0 }
            return
        }
        let cached = Icons.thumbnailStatus(entry, size: size)
        imageView?.image = cached.image ?? Icons.icon(entry.url, folder: false)
        guard !cached.ready else { return }
        request = Task { [weak self] in
            guard let image = await Icons.thumbnail(entry, size: size), !Task.isCancelled else { return }
            self?.imageView?.image = image
        }
    }

    func cancel() {
        request?.cancel()
        request = nil
        (view as? TileView)?.tags.unbind()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cancel()
    }
    deinit { request?.cancel() }
}

private final class FileCollection: NSCollectionView, NSSpringLoadingDestination, FileSelectionView {
    weak var pane: Pane?
    var displayedSelection: IndexSet { selectionIndexes }
    var activeSelection = true {
        didSet {
            guard activeSelection != oldValue else { return }
            for item in visibleItems() { (item.view as? TileView)?.activeSelection = activeSelection }
        }
    }
    let spring = FolderSpring()
    private func hovered(_ info: NSDraggingInfo) -> Int? {
        indexPathForItem(at: convert(info.draggingLocation, from: nil))?.item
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
        if NSCollectionView.instancesRespond(to: #selector(NSDraggingDestination.draggingExited(_:))) {
            super.draggingExited(info)
        }
    }

    override func draggingEnded(_ info: NSDraggingInfo) {
        clearFileDropHint()
        if NSCollectionView.instancesRespond(to: #selector(NSDraggingDestination.draggingEnded(_:))) {
            super.draggingEnded(info)
        }
        spring.finish(accepted: false)
    }

    var stripWidth: CGFloat?

    private var initialReveal: Int?

    func reveal(_ index: Int, afterLayout: Bool) {
        // SwiftUI creates the collection at a provisional width. At that
        // width a file can be in a completely different row. Resolve the
        // first reveal just before drawing, once the clip has its real size.
        if afterLayout {
            initialReveal = index
            needsDisplay = true
            return
        }
        initialReveal = nil
        if stripWidth != nil {
            scrollToVisible(FilmstripLayout.rect(index).insetBy(dx: -6, dy: 0))
        } else {
            layoutSubtreeIfNeeded()
            let path = IndexPath(item: index, section: 0)
            if let frame = collectionViewLayout?.layoutAttributesForItem(at: path)?.frame {
                scrollToVisible(frame.insetBy(dx: 0, dy: -6))
            } else {
                scrollToItems(at: [path], scrollPosition: .nearestVerticalEdge)
            }
        }
    }

    override func viewWillDraw() {
        if let index = initialReveal {
            initialReveal = nil
            if showsCurrentRows, selectionIndexes.first == index {
                reveal(index, afterLayout: false)
            }
        }
        super.viewWillDraw()
    }

    // AppKit sometimes fits the document to the clip width when the scroller
    // appears. Keep the entire intrinsic width available for horizontal reveal.
    override func setFrameSize(_ newSize: NSSize) {
        guard let stripWidth else {
            super.setFrameSize(newSize)
            return
        }
        let visible = enclosingScrollView?.contentSize.width ?? 0
        super.setFrameSize(NSSize(width: max(visible, stripWidth), height: max(114, newSize.height)))
    }

    override func mouseDown(with event: NSEvent) {
        guard showsCurrentRows else { return }
        pane?.activate()
        pane?.noteSelectionIntent()
        let hit = indexPathForItem(at: convert(event.locationInWindow, from: nil))
        let revision = pane?.revision
        super.mouseDown(with: event)
        if event.clickCount == 2, let pane, pane.revision == revision, showsCurrentRows,
            let hit, pane.rows.indices.contains(hit.item)
        {
            pane.owner?.openFromClick(pane.rows[hit.item], modifiers: event.modifierFlags)
        }
    }

    override func keyDown(with event: NSEvent) {
        if let pane, pane.listView === self, fileKey(event, pane: pane) { return }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let pane, showsCurrentRows else { return nil }
        pane.activate()
        if let hit = indexPathForItem(at: convert(event.locationInWindow, from: nil)) {
            if !selectionIndexPaths.contains(hit) { selectionIndexPaths = [hit] }
        } else {
            selectionIndexPaths = []
        }
        guard showsCurrentRows else { return nil }
        pane.selection = selectionIndexes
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

/// Fixed-size strip layout computes attributes only for the requested range.
/// It has one row even while a pane is being resized or a scroller appears.
private final class FilmstripLayout: NSCollectionViewLayout {
    static let step: CGFloat = 110
    private var count: Int { collectionView?.numberOfItems(inSection: 0) ?? 0 }
    override var collectionViewContentSize: NSSize {
        NSSize(width: Self.step * CGFloat(count) + 18, height: 114)
    }
    static func rect(_ index: Int) -> NSRect {
        NSRect(x: 12 + CGFloat(index) * step, y: 1, width: 104, height: 112)
    }
    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        let value = NSCollectionViewLayoutAttributes(forItemWith: indexPath)
        value.frame = Self.rect(indexPath.item)
        return value
    }
    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        let n = count
        guard n > 0 else { return [] }
        let start = Int(max(0, min(CGFloat(n), floor((rect.minX - 12) / Self.step))))
        let end = Int(max(CGFloat(start), min(CGFloat(n), ceil((rect.maxX - 12) / Self.step))))
        return (start..<end).compactMap { layoutAttributesForItem(at: IndexPath(item: $0, section: 0)) }
    }
}

/// Preserve the user's scroll position unless a resize would push the
/// currently visible selection out of the filmstrip.
private final class FilmstripClip: NSClipView {
    override func setFrameSize(_ newSize: NSSize) {
        let grid = documentView as? NSCollectionView
        let selection = grid?.selectionIndexes.first.map(FilmstripLayout.rect)
        let keep = newSize.width < bounds.width && selection.map { bounds.intersects($0) } == true
        super.setFrameSize(newSize)
        if keep, let selection, !bounds.contains(selection) {
            grid?.scrollToVisible(selection.insetBy(dx: -6, dy: 0))
        }
    }
}

struct FileGrid: NSViewRepresentable {
    let pane: Pane
    var strip = false
    private var size: CGFloat { strip ? 66 : pane.iconSize }
    func makeCoordinator() -> Coordinator { Coordinator(pane) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: strip ? 130 : 240))
        if strip { scroll.contentView = FilmstripClip(frame: scroll.bounds) }
        scroll.hasVerticalScroller = !strip
        scroll.hasHorizontalScroller = strip
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false

        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = strip ? .horizontal : .vertical
        layout.itemSize = NSSize(width: max(103, size + 26), height: size + 48)
        let inset: CGFloat = strip ? 5 : 12
        layout.sectionInset = NSEdgeInsets(top: inset, left: 12, bottom: inset, right: 12)
        layout.minimumLineSpacing = 6
        layout.minimumInteritemSpacing = 4

        let grid = FileCollection(frame: NSRect(origin: .zero, size: scroll.contentSize))
        grid.pane = pane
        grid.collectionViewLayout = strip ? FilmstripLayout() : layout
        grid.backgroundColors = [.clear]
        grid.focusRingType = .none
        grid.isSelectable = true
        grid.allowsMultipleSelection = true
        grid.allowsEmptySelection = true
        grid.register(GridItem.self, forItemWithIdentifier: GridItem.reuseID)
        grid.dataSource = context.coordinator
        grid.delegate = context.coordinator
        grid.setDraggingSourceOperationMask([.copy, .move, .link], forLocal: true)
        grid.setDraggingSourceOperationMask(.copy, forLocal: false)
        grid.registerForDraggedTypes([.fileURL])
        scroll.documentView = grid
        grid.autoresizingMask = strip ? [.height] : [.width]
        pane.listView = grid
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let grid = scroll.documentView as? FileCollection else { return }
        grid.activeSelection = context.environment.appearsActive && pane.owner?.pane === pane
        let c = context.coordinator
        c.syncing = true
        defer { c.syncing = false }
        if c.pane !== pane {
            grid.pane = pane
            pane.listView = grid
            c.pane = pane
            c.revision = -1
            c.reset = -1
            c.reveal = -1
        }
        let appearance = FileAppearance(Preferences.shared)
        if c.appearance != appearance || c.revision != pane.revision || c.size != size {
            c.appearance = appearance
            let changedSize = c.size != size
            c.size = size
            if changedSize, let layout = grid.collectionViewLayout as? NSCollectionViewFlowLayout {
                layout.itemSize = NSSize(width: max(103, c.size + 26), height: c.size + 48)
                layout.invalidateLayout()
            }
            c.rows = pane.rows
            c.revision = pane.revision
            grid.spring.revision = c.revision
            if strip { grid.stripWidth = CGFloat(c.rows.count) * FilmstripLayout.step + 18 }
            grid.reloadData()
            if strip {
                let content = CGFloat(c.rows.count) * FilmstripLayout.step + 18
                grid.setFrameSize(
                    NSSize(width: max(content, scroll.contentSize.width), height: max(114, scroll.contentSize.height)))
            }
        }
        if grid.selectionIndexes != pane.selectedRows {
            grid.selectionIndexes = pane.selectedRows
        }
        if c.reset != pane.scrollReset {
            c.reset = pane.scrollReset
            grid.scroll(.zero)
        }
        if c.reveal != pane.reveal {
            let firstLayout = c.reveal == -1
            c.reveal = pane.reveal
            if let index = pane.selection.first, c.rows.indices.contains(index) {
                grid.reveal(index, afterLayout: firstLayout)
            }
        }
    }

    @MainActor final class Coordinator: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate {
        var pane: Pane
        private var drop = DropValidation()
        var rows = [Entry]()
        var appearance: FileAppearance?
        var size: CGFloat = 96
        var revision = -1, reset = -1, reveal = -1
        var syncing = false
        init(_ pane: Pane) { self.pane = pane }

        func collectionView(_ grid: NSCollectionView, numberOfItemsInSection section: Int) -> Int { rows.count }

        func collectionView(_ grid: NSCollectionView, itemForRepresentedObjectAt path: IndexPath)
            -> NSCollectionViewItem
        {
            let item = grid.makeItem(withIdentifier: GridItem.reuseID, for: path) as! GridItem
            (item.view as? TileView)?.activeSelection = (grid as? FileCollection)?.activeSelection ?? true
            item.display(rows[path.item], size: size)
            return item
        }

        func collectionView(
            _ grid: NSCollectionView, didEndDisplaying item: NSCollectionViewItem,
            forRepresentedObjectAt path: IndexPath
        ) {
            (item as? GridItem)?.cancel()
        }

        private func changed(_ grid: NSCollectionView) {
            guard !syncing, pane.listView === grid, revision == pane.revision else { return }
            pane.selection = grid.selectionIndexes
        }
        func collectionView(_ grid: NSCollectionView, didSelectItemsAt paths: Set<IndexPath>) { changed(grid) }
        func collectionView(_ grid: NSCollectionView, didDeselectItemsAt paths: Set<IndexPath>) { changed(grid) }

        func collectionView(_ grid: NSCollectionView, pasteboardWriterForItemAt path: IndexPath) -> NSPasteboardWriting?
        {
            guard pane.listView === grid, revision == pane.revision, rows.indices.contains(path.item) else {
                return nil
            }
            return rows[path.item].url as NSURL
        }

        func collectionView(
            _ grid: NSCollectionView, validateDrop info: NSDraggingInfo,
            proposedIndexPath path: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
            dropOperation op: UnsafeMutablePointer<NSCollectionView.DropOperation>
        ) -> NSDragOperation {
            guard pane.listView === grid, revision == pane.revision else {
                grid.clearFileDropHint()
                drop = DropValidation()
                return []
            }
            if (grid as? FileCollection)?.spring.targetsBackground(at: info.draggingLocation) != true,
                let hit = grid.indexPathForItem(at: grid.convert(info.draggingLocation, from: nil)),
                rows.indices.contains(hit.item), rows[hit.item].isDirectory
            {
                path.pointee = hit as NSIndexPath
                op.pointee = .on
                return drop.validate(info, in: grid, target: rows[hit.item].url)
            } else {
                op.pointee = .before
            }
            return drop.validate(info, in: grid, target: pane.root)
        }

        func collectionView(
            _ grid: NSCollectionView, acceptDrop info: NSDraggingInfo,
            indexPath path: IndexPath, dropOperation op: NSCollectionView.DropOperation
        ) -> Bool {
            defer { grid.clearFileDropHint() }
            guard pane.listView === grid, revision == pane.revision else { return false }
            let background = (grid as? FileCollection)?.spring.targetsBackground(at: info.draggingLocation) == true
            let target =
                !background && op == .on && rows.indices.contains(path.item) && rows[path.item].isDirectory
                ? rows[path.item].url : pane.root
            guard drop.matches(info, target: target, springBackground: background),
                let urls = fileURLs(info.draggingPasteboard)
            else { return false }
            pane.activate()
            let accepted = pane.owner?.acceptDrop(urls, into: target, operation: fileDropOperation(info)) == true
            (grid as? FileCollection)?.spring.finish(accepted: accepted)
            return accepted
        }
    }
}
