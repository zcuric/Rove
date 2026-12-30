import CoreText
import RoveCore
import SwiftUI

extension NSTableColumn {
    var field: Order { Order(rawValue: identifier.rawValue) ?? .name }
}

final class FileHeader: NSTableHeaderView {
    override func draw(_ dirtyRect: NSRect) {
        guard let table = tableView as? FileTable, let pane = table.pane else { return }
        NSColor.chrome.setFill()
        dirtyRect.fill()
        NSColor.separator.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
        for (index, column) in table.tableColumns.enumerated() where !column.isHidden {
            let frame = headerRect(ofColumn: index)
            if !frame.intersects(dirtyRect) { continue }
            let order = column.field
            let active = pane.sort == order
            let font = NSFont.systemFont(ofSize: 12, weight: .medium)
            let color: NSColor = active ? .ink : .muted
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            style.alignment = order.number ? .right : .left
            let inset: CGFloat = index == 0 ? 18 : 10
            let end: CGFloat = index == table.numberOfColumns - 1 ? 18 : 10
            let text = NSRect(
                x: frame.minX + inset, y: frame.midY - 7.5,
                width: max(0, frame.width - inset - end - (active ? 14 : 0)), height: 16)
            (order.rawValue as NSString).draw(
                in: text,
                withAttributes: [
                    .font: font, .foregroundColor: color,
                    .paragraphStyle: style,
                ])
            if active {
                let x = min(
                    text.maxX,
                    order.number
                        ? text.maxX : text.minX + (order.rawValue as NSString).size(withAttributes: [.font: font]).width
                )
                let y = frame.midY
                let d: CGFloat = pane.asc ? 1.6 : -1.6
                let arrow = NSBezierPath()
                arrow.move(to: NSPoint(x: x + 5, y: y + d))
                arrow.line(to: NSPoint(x: x + 8.5, y: y - d))
                arrow.line(to: NSPoint(x: x + 12, y: y + d))
                arrow.lineWidth = 1.35
                arrow.lineCapStyle = .round
                arrow.lineJoinStyle = .round
                color.setStroke()
                arrow.stroke()
            }
            NSColor.separator.setFill()
            NSRect(x: frame.maxX - 1, y: frame.midY - 6, width: 1, height: 12).fill()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let pane = (tableView as? FileTable)?.pane else { return nil }
        pane.activate()
        let menu = NSMenu()
        for column in Order.columns {
            let item = menu.addItem(withTitle: column.rawValue, action: #selector(toggle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = column.rawValue
            item.state = pane.columns.contains(column) ? .on : .off
            if column == .name { item.action = nil }
        }
        menu.addItem(.separator())
        let auto = menu.addItem(withTitle: "Calculate Folder Sizes", action: #selector(sizes), keyEquivalent: "")
        auto.target = self
        auto.state = pane.autoSize ? .on : .off
        let pictures = menu.addItem(withTitle: "Image Thumbnails", action: #selector(previews), keyEquivalent: "")
        pictures.target = self
        pictures.state = pane.listThumbnails ? .on : .off
        menu.addItem(withTitle: "Reset Columns", action: #selector(reset), keyEquivalent: "").target = self
        return menu
    }
    @objc private func toggle(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let field = Order(rawValue: name) else { return }
        (tableView as? FileTable)?.pane?.toggleColumn(field)
    }
    @objc private func reset() { (tableView as? FileTable)?.pane?.resetColumns() }
    @objc private func previews() { (tableView as? FileTable)?.pane?.listThumbnails.toggle() }
    @objc private func sizes() { (tableView as? FileTable)?.pane?.autoSize.toggle() }
}

final class HighlightRow: NSTableRowView {
    // Search keeps the field editor focused while the result is active.
    // Use the owning pane rather than just the table's first responder.
    var activeSelection = true {
        didSet { if isSelected && activeSelection != oldValue { needsDisplay = true } }
    }

    static func reusable(in table: NSTableView, active: Bool = true) -> HighlightRow {
        let id = NSUserInterfaceItemIdentifier("rove.fileRow")
        let view = table.makeView(withIdentifier: id, owner: nil) as? HighlightRow ?? HighlightRow()
        view.identifier = id
        view.activeSelection = active
        return view
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 0.5), xRadius: 6, yRadius: 6)
        (activeSelection ? NSColor.selection : .secondarySelection).setFill()
        path.fill()
        if activeSelection, FileColors.palette(effectiveAppearance).increased {
            NSColor.ink.setStroke()
            path.stroke()
        }
    }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

/// Table labels are non-editable. Draw them in their native reuse cell so
/// AppKit does not need a text view and backing layer for every metadata value.
@MainActor func labelCell(_ size: CGFloat, _ color: NSColor) -> NSTextFieldCell {
    let field = NSTextFieldCell(textCell: "")
    field.isBezeled = false
    field.isBordered = false
    field.drawsBackground = false
    field.usesSingleLineMode = true
    field.lineBreakMode = .byTruncatingMiddle
    field.font = .systemFont(ofSize: size)
    field.textColor = color
    return field
}

/// Keep a shaped line only for the lifetime of a reusable cell's current
/// value. AppKit handles truncation, control characters and font fallback.
@MainActor final class FileLabel {
    private let font: NSFont
    private let color: NSColor
    private let right: Bool
    private let truncation: NSLineBreakMode
    private var line: CTLine?
    private var advance: CGFloat = 0

    init(_ font: NSFont, _ color: NSColor, right: Bool = false, truncation: NSLineBreakMode = .byTruncatingMiddle) {
        self.font = font
        self.color = color
        self.right = right
        self.truncation = truncation
    }

    private lazy var native: NSTextFieldCell = {
        let field = labelCell(font.pointSize, color)
        field.font = font
        field.alignment = right ? .right : .left
        field.lineBreakMode = truncation
        return field
    }()

    var stringValue = "" {
        didSet {
            if !oldValue.utf8.elementsEqual(stringValue.utf8) { line = nil }
        }
    }

    func draw(withFrame frame: NSRect, in view: NSView) {
        if line == nil, stringValue.utf8.allSatisfy({ (32...126).contains($0) }) {
            let text = NSAttributedString(
                string: stringValue,
                attributes: [
                    .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
                ])
            let prepared = CTLineCreateWithAttributedString(text)
            advance = CGFloat(CTLineGetTypographicBounds(prepared, nil, nil, nil))
            line = prepared
        }
        guard let line, advance <= frame.width - 4, !view.isFlipped,
            let context = NSGraphicsContext.current?.cgContext
        else {
            if native.stringValue != stringValue { native.stringValue = stringValue }
            native.draw(withFrame: frame, in: view)
            return
        }
        // Match AppKit's two-point inset and single-line baseline. Preserve
        // fractional advances so right-aligned sizes share a trailing edge.
        let x = right ? frame.maxX - 2 - advance : frame.minX + 2
        let baseline = (frame.midY - (font.ascender + font.descender) / 2).rounded() - 1
        let prior = context.textMatrix
        context.saveGState()
        context.textMatrix = .identity
        color.setFill()
        context.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line, context)
        context.restoreGState()
        context.textMatrix = prior
    }
}

final class NameCell: NSTableCellView {
    // Buttons keep per-folder labels and actions. Share just the two
    // template images across visible rows, including the columns view.
    private static let chevron = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
    private static let right = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?
        .withSymbolConfiguration(chevron)
    private static let down = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
        .withSymbolConfiguration(chevron)
    private(set) var icon: NSImage? { didSet { needsDisplay = true } }
    let name = FileLabel(.systemFont(ofSize: 13), .ink)
    private let path = FileLabel(.systemFont(ofSize: 11), .muted)
    private(set) var hasPath = false
    private var hiddenFile = false
    private var disclosure: NSImageView?
    private var expandButton: NSButton?
    private weak var outlinePane: Pane?
    private var folder: Entry?
    private var indent: CGFloat = 0
    private var request: Task<Void, Never>?
    private let tags = TagIndicator()
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.cell)
        layerContentsRedrawPolicy = .duringViewResize
    }
    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        request?.cancel()
        request = nil
        tags.unbind()
        super.prepareForReuse()
    }
    deinit { request?.cancel() }

    @objc private func toggleFolder() {
        guard let pane = outlinePane, let folder else { return }
        pane.activate()
        pane.setExpanded(folder, !pane.expanded.contains(folder.id))
        pane.focus()
    }

    func display(
        _ item: Entry, search: Bool, previews: Bool, browse: Bool = false, outline: Pane? = nil, depth: Int = 0,
        excerpt: String? = nil, sharedParent: String? = nil
    ) {
        indent = outline == nil ? 0 : 7 + CGFloat(depth) * 17
        outlinePane = outline
        folder = item.isDirectory ? item : nil
        if let outline, item.isDirectory {
            let arrow = expandButton ?? NSButton(frame: .zero)
            if expandButton == nil {
                arrow.isBordered = false
                arrow.imagePosition = .imageOnly
                arrow.target = self
                arrow.action = #selector(toggleFolder)
                arrow.focusRingType = .none
                arrow.contentTintColor = .secondaryLabelColor
                addSubview(arrow)
                expandButton = arrow
            }
            let expanded = outline.expanded.contains(item.id)
            let label = (expanded ? "Collapse " : "Expand ") + item.name
            let image = expanded ? Self.down : Self.right
            if arrow.image !== image { arrow.image = image }
            let hint = label + (expanded ? "   ⌥←" : "   ⌥→")
            if arrow.toolTip != hint {
                arrow.setAccessibilityLabel(label)
                arrow.toolTip = hint
            }
            arrow.isHidden = false
        } else {
            expandButton?.isHidden = true
        }
        if browse && item.isDirectory {
            if disclosure == nil {
                let arrow = NSImageView()
                arrow.image = Self.right
                arrow.contentTintColor = .secondaryLabelColor
                addSubview(arrow)
                disclosure = arrow
            }
            disclosure?.isHidden = false
        } else {
            disclosure?.isHidden = true
        }
        request?.cancel()
        let url = item.url
        let preview = previews && Icons.isImage(item) && !item.dataless
        if preview {
            let cached = Icons.thumbnailStatus(item, size: 60)
            icon = cached.image ?? Icons.icon(url, folder: false)
            if cached.ready {
                request = nil
            } else {
                request = Task { [weak self] in
                    guard !Task.isCancelled, let picture = await Icons.thumbnail(item, size: 60), !Task.isCancelled
                    else {
                        return
                    }
                    self?.icon = picture
                }
            }
        } else {
            request = Icons.display(item) { [weak self] in self?.icon = $0 }
        }
        hiddenFile = item.isHidden
        name.stringValue = item.label(hideExtensions: Preferences.shared.hideExtensions)
        // A direct search shares one parent, already visible in the path bar.
        // Keep it in the accessible value even when there is no second line.
        let detail = search ? excerpt ?? sharedParent ?? url.deletingLastPathComponent().compactPath : ""
        hasPath = search && (sharedParent == nil || excerpt != nil)
        path.stringValue = hasPath ? detail : ""
        setAccessibilityLabel(item.name)
        tags.bind(
            item, to: self, tooltip: url.compactPath, accessibility: search ? item.name + " " + detail : item.name)
        if expandButton != nil || disclosure != nil { needsLayout = true }
        needsDisplay = true
    }
    override func layout() {
        super.layout()
        let mid = bounds.midY.rounded()
        let offset = min(indent, max(0, bounds.width - 112))
        expandButton?.frame = NSRect(x: max(0, offset - 3), y: mid - 12, width: 18, height: 24)
        disclosure?.frame = NSRect(x: bounds.width - 21, y: mid - 7, width: 10, height: 14)
    }
    override func draw(_ dirtyRect: NSRect) {
        tags.willDraw()
        // The list draws cells into a shared layer. A translucent NSView
        // can disappear there. Dim only the icon and text being painted.
        let context = hiddenFile ? NSGraphicsContext.current?.cgContext : nil
        context?.saveGState()
        context?.setAlpha(0.76)
        defer { context?.restoreGState() }
        let mid = bounds.midY.rounded()
        let side: CGFloat = bounds.height < 30 ? 18 : (bounds.height == 42 ? 30 : 24)
        let offset = min(indent, max(0, bounds.width - 112))
        if let icon {
            let width = max(icon.size.width, 1)
            let height = max(icon.size.height, 1)
            let scale = side / max(width, height)
            let frame = NSRect(
                x: offset + 29 - width * scale / 2, y: mid - height * scale / 2,
                width: width * scale, height: height * scale)
            icon.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let trailing: CGFloat = disclosure?.isHidden == false ? 75 : 58
        var frame = NSRect(
            x: 46 + offset, y: mid - 9 + (hasPath ? 8 : 0),
            width: max(0, bounds.width - trailing - offset + 4), height: 18)
        if let mark = tags.mark {
            frame.size.width -= mark.draw(right: frame.maxX, y: frame.midY, available: frame.width - 26)
        }
        name.draw(withFrame: frame, in: self)
        if hasPath {
            path.draw(withFrame: NSRect(x: 46, y: mid - 17, width: max(0, bounds.width - 54), height: 16), in: self)
        }
    }
}

final class DetailCell: NSTableCellView {
    private let value: FileLabel
    private let field: Order

    init(field: Order) {
        self.field = field
        value = FileLabel(
            field.number ? .monospacedDigitSystemFont(ofSize: 12, weight: .regular) : .systemFont(ofSize: 12.5),
            .muted, right: field.number, truncation: field == .parent ? .byTruncatingMiddle : .byTruncatingTail)
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.cell)
        setAccessibilityLabel(field.rawValue)
        layerContentsRedrawPolicy = .duringViewResize
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        value.draw(
            withFrame: NSRect(x: 6, y: bounds.midY.rounded() - 9, width: max(0, bounds.width - 19), height: 18),
            in: self)
    }
    func display(_ item: Entry, pane: Pane) {
        var hint: String?
        let text: String?
        switch field {
        case .size, .files:
            if !item.needsTotal {
                text = field == .size ? fileSize(item.size) : nil
                if field == .size { hint = "\(item.size.formatted()) bytes" }
            } else if let cache = pane.owner?.sizes {
                let final = cache.totals[item.id]
                if let size = final ?? cache.progress(for: item.id) {
                    let prefix = final == nil || size.skipped > 0 ? "≥ " : ""
                    text = prefix + (field == .size ? fileSize(size.bytes) : size.files.formatted())
                    hint =
                        "\(size.bytes.formatted()) bytes in \(size.files.formatted()) files"
                        + (size.skipped > 0 ? " · \(size.skipped) skipped" : "")
                        + (final == nil ? " · Counting…" : "")
                } else if let error = cache.error(for: item.id) {
                    text = "—"
                    hint = error
                } else if !SizePolicy.automatic(item.id) {
                    text = "—"
                    hint = "Select this folder and click Calculate in the inspector"
                } else {
                    text = pane.autoSize || pane.sort.usesTotals ? "…" : "—"
                }
            } else {
                text = nil
            }
        case .modified: text = Dates.string(item.modified)
        case .created: text = item.created.map(Dates.string)
        case .added: text = item.added.map(Dates.string)
        case .accessed: text = item.accessed.map(Dates.string)
        case .kind: text = item.kind
        case .owner: text = item.owner.map(String.init)
        case .permissions: text = item.permissions.map { String(format: "%04o", $0) }
        case .ext: text = item.isDirectory ? nil : item.fileExtension
        case .parent: text = item.url.deletingLastPathComponent().compactPath
        case .name, .relevance: text = nil
        }
        let label = text.flatMap { $0.isEmpty ? nil : $0 } ?? "—"
        let nextTip = hint ?? text
        if value.stringValue == label && toolTip == nextTip { return }
        if value.stringValue != label { value.stringValue = label }
        setAccessibilityValue(label)
        if toolTip != nextTip { toolTip = nextTip }
        needsDisplay = true
    }
}
