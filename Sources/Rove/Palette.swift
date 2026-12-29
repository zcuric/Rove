import AppKit
import RoveCore

enum PaletteTarget {
    case agent(AgentTool)
    case command(Action)
    case sort(Order)
    case column(Order)
    case switchTab(UUID)
    case folder(URL)
    case file(Entry)
    case session(UUID, UUID)
    case savedSearch(Bookmark)

    var isCommand: Bool {
        switch self {
        case .agent, .command, .sort, .column: true
        case .switchTab, .folder, .file, .session, .savedSearch: false
        }
    }
}

struct PaletteOption {
    var title: String
    var symbol: String
    var hint: String
    var aliases: String
    var target: PaletteTarget

    init(_ title: String, _ symbol: String, _ hint: String, _ target: PaletteTarget, aliases: String = "") {
        self.title = title
        self.symbol = symbol
        self.hint = hint
        self.target = target
        self.aliases = aliases
    }
}

extension Action {
    fileprivate var keywords: String {
        switch self {
        case .settings: "preferences advanced general classic glass liquid appearance privacy history"
        case .shortcuts: "finder hotkeys keyboard help"
        case .customize: "move add reorder remove icons tab bar"
        case .alias, .original: "shortcut link symlink"
        case .tags: "labels finder metadata"
        case .compress: "zip archive"
        case .smart: "smart folder saved search"
        case .galleryView: "filmstrip image preview"
        case .columnsView: "miller hierarchy columns"
        case .connect: "mount network smb share"
        case .shelf, .collect: "hold clipboard stash transfer"
        case .terminal: "default external terminal rex ghostty"
        case .console, .newConsole: "integrated terminal libghostty shell bottom panel zsh"
        case .trash: "delete remove bin"
        case .hidden: "dotfiles invisible"
        case .flat: "recursive subfolders branch view"
        case .grid: "thumbnails icons photos"
        case .jump: "navigate path location"
        case .preview: "space photo preview"
        case .inspector: "details info metadata"
        case .group: "group organize"
        case .folder: "create directory mkdir"
        case .reload: "reload rescan"
        case .up: "parent"
        default: ""
        }
    }
}

/// Lives above the hosting view. No sheet transition, window creation, application
/// activation or deferred dispatch between Return and the selected command.
@MainActor final class CommandPalette: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private unowned let w: Workspace
    private let card = PaletteCard()
    private let input = NSTextField()
    private let glyph = NSImageView()
    private let scroll = NSScrollView()
    private let list = NSTableView()
    private let status = NSTextField(labelWithString: "")
    private let enter = NSTextField(labelWithString: "")
    private let empty = NSTextField(labelWithString: "")
    private let escape = NSButton(title: "esc", target: nil, action: nil)
    private var options = [PaletteOption]()
    private var labels = [(String, String)]()
    private var index = PaletteIndex([])
    private(set) var results = [PaletteOption]()
    private var lookup: Task<Void, Never>?
    private var jump = false
    private var generation = 0
    private var pathIndex = FileIndex()
    private var lastParent: URL?
    private var warm = false
    private var completingDirectory = false
    private var waitingForReturn = false
    private weak var previousFocus: NSView?
    private var previousRange: NSRange?
    private var priming = false
    var visible: Bool { !isHidden && !priming }
    override func hitTest(_ point: NSPoint) -> NSView? {
        priming ? nil : super.hitTest(point)
    }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    init(_ workspace: Workspace) {
        w = workspace
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        isHidden = true
        wantsLayer = true
        autoresizingMask = [.width, .height]
        addSubview(card)
        card.wantsLayer = true
        card.layer?.cornerRadius = 16
        card.layer?.masksToBounds = true
        for child in [glyph, input, scroll, status, enter, empty, escape] as [NSView] { card.addSubview(child) }
        glyph.contentTintColor = .accent
        glyph.imageScaling = .scaleProportionallyUpOrDown
        input.isBordered = false
        input.drawsBackground = false
        input.focusRingType = .none
        input.font = .systemFont(ofSize: 18)
        input.textColor = .ink
        input.cell?.usesSingleLineMode = true
        input.delegate = self
        input.nextKeyView = escape
        escape.nextKeyView = input
        escape.target = self
        escape.action = #selector(dismiss)
        escape.isBordered = false
        escape.font = .systemFont(ofSize: 12, weight: .medium)
        escape.contentTintColor = .muted
        escape.setAccessibilityLabel("Close palette")
        for text in [status, enter, empty] {
            text.font = .systemFont(ofSize: 12)
            text.textColor = .muted
            text.lineBreakMode = .byTruncatingMiddle
        }
        enter.alignment = .right
        empty.alignment = .center
        empty.font = .systemFont(ofSize: 14)
        empty.isHidden = true
        let column = NSTableColumn(identifier: .init("option"))
        column.minWidth = 0
        column.resizingMask = .autoresizingMask
        list.addTableColumn(column)
        list.headerView = nil
        list.style = .plain
        list.intercellSpacing = .zero
        list.backgroundColor = .clear
        list.rowSizeStyle = .custom
        list.rowHeight = 38
        list.usesAutomaticRowHeights = false
        list.focusRingType = .none
        list.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        list.delegate = self
        list.dataSource = self
        list.target = self
        list.action = #selector(clicked)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = list
        list.autoresizingMask = [.width]
        setAccessibilityRole(.group)
        setAccessibilityLabel("Command palette")
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let width = min(570, bounds.width - 44)
        let height = min(423, bounds.height - 44)
        let top = max(18, min(145, (bounds.height - height) * 0.34))
        let frame = NSRect(x: ((bounds.width - width) / 2).rounded(), y: top.rounded(), width: width, height: height)
        if card.frame != frame {
            card.frame = frame
            needsDisplay = true
        }
        glyph.frame = NSRect(x: 19, y: 20, width: 21, height: 21)
        input.frame = NSRect(x: 51, y: 18, width: width - 113, height: 26)
        escape.frame = NSRect(x: width - 51, y: 18, width: 35, height: 24)
        scroll.frame = NSRect(x: 5, y: 68, width: width - 10, height: height - 113)
        status.frame = NSRect(x: 17, y: height - 26, width: width - 195, height: 17)
        enter.frame = NSRect(x: width - 170, y: height - 26, width: 152, height: 17)
        empty.frame = NSRect(x: 12, y: height / 2, width: width - 24, height: 25)
    }

    // A fixed path lets Core Animation composite the dimmer and card shadow
    // without asking Core Graphics to blur a full-window bitmap on every open.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        guard let layer else { return }
        layer.backgroundColor = NSColor.black.withAlphaComponent(0.28).cgColor
        layer.shadowColor = NSColor.black.cgColor
        layer.shadowOpacity = 0.34
        layer.shadowRadius = 19
        layer.shadowOffset = CGSize(width: 0, height: 7)
        layer.shadowPath = CGPath(roundedRect: card.frame, cornerWidth: 16, cornerHeight: 16, transform: nil)
    }

    func prepare() {
        guard !warm, !visible else { return }
        warm = true
        if let editor = window?.fieldEditor(true, for: input) as? NSTextView {
            _ = editor.inputContext
            _ = editor.layoutManager
        }
        configureField()
        needsLayout = true
        layoutSubtreeIfNeeded()
        buildOptions()
        filter("")
        list.layoutSubtreeIfNeeded()
        // The enclosing view starts hidden, so AppKit may not have requested
        // any rows yet. Prime only the first screen of reusable command cells.
        let visible = Int(ceil(scroll.contentSize.height / list.rowHeight))
        for index in 0..<min(results.count, max(0, visible)) {
            _ = list.view(atColumn: 0, row: index, makeIfNecessary: true)
        }
        // Let AppKit prepare the layers during its normal launch transaction.
        // Never delay an opening to wait for this pass, or take the user's focus.
        guard let window, window.isVisible, !window.inLiveResize else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor [weak self] in self?.finishPriming() }
        }
        priming = true
        alphaValue = 0
        isHidden = false
        displayIfNeeded()
        CATransaction.commit()
    }

    private func finishPriming() {
        guard priming else { return }
        isHidden = true
        alphaValue = 1
        priming = false
    }

    private func configureField() {
        glyph.image = NSImage(systemSymbolName: jump ? "folder" : "command", accessibilityDescription: nil)
        let prompt = jump ? "Go to folder or enter a path" : "Search commands, tabs and files"
        input.placeholderAttributedString = NSAttributedString(
            string: prompt,
            attributes: [
                .font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.muted,
            ])
        input.setAccessibilityLabel(jump ? "Go to folder" : prompt)
    }

    private static let trace = ProcessInfo.processInfo.environment["ROVE_TRACE_PALETTE"] == "1"
    func toggleFromKeyboard(_ event: NSEvent) {
        guard Self.trace && !visible else {
            show(.command)
            return
        }
        let start = event.timestamp
        let arrival = ProcessInfo.processInfo.systemUptime
        show(.command)
        let focused = ProcessInfo.processInfo.systemUptime
        DispatchQueue.main.async {
            let loop = ProcessInfo.processInfo.systemUptime
            let times = [arrival, focused, loop].map { String(format: "%.2f", ($0 - start) * 1000) }
            print("Palette ms from event (arrival / focused / next loop)", times.joined(separator: " / "))
            fflush(stdout)
        }
    }

    func show(_ mode: Dialog, query: String = "") {
        finishPriming()
        if visible && jump == (mode == .jump) && query.isEmpty {
            dismiss()
            return
        }
        if !visible {
            previousRange = nil
            if let search = w.searchField, let editor = search.currentEditor(), window?.firstResponder === editor {
                previousFocus = search
                previousRange = editor.selectedRange
            } else {
                previousFocus = window?.firstResponder as? NSView
            }
        }
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        NSAnimationContext.current.allowsImplicitAnimation = false
        defer { NSAnimationContext.endGrouping() }
        if glyph.image == nil || jump != (mode == .jump) {
            jump = mode == .jump
            configureField()
        }
        input.stringValue = query
        buildOptions()
        isHidden = false
        layoutSubtreeIfNeeded()
        filter(query)
        window?.makeFirstResponder(input)
        input.currentEditor()?.selectedRange = NSRange(location: query.utf16.count, length: 0)
        displayIfNeeded()
    }

    @objc func dismiss() { hide(focus: true) }
    private func hide(focus: Bool) {
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        NSAnimationContext.current.allowsImplicitAnimation = false
        defer { NSAnimationContext.endGrouping() }
        generation &+= 1
        lookup?.cancel()
        lookup = nil
        waitingForReturn = false
        lastParent = nil
        pathIndex.invalidate()
        window?.makeFirstResponder(nil)
        isHidden = true
        defer {
            previousFocus = nil
            previousRange = nil
        }
        guard focus else { return }
        if let window, let previousFocus, previousFocus.window === window,
            !previousFocus.isHiddenOrHasHiddenAncestor, window.makeFirstResponder(previousFocus)
        {
            if let range = previousRange, let search = previousFocus as? SearchInput,
                NSMaxRange(range) <= search.stringValue.utf16.count
            {
                search.currentEditor()?.selectedRange = range
            }
        } else {
            w.pane.focus()
        }
    }

    override func mouseDown(with event: NSEvent) {
        if !card.frame.contains(convert(event.locationInWindow, from: nil)) {
            dismiss()
        } else {
            window?.makeFirstResponder(input)
        }
    }

    private func buildOptions() {
        options.removeAll(keepingCapacity: true)
        if !jump {
            let preferred: [Action] =
                w.pane.selection.isEmpty
                ? [.jump, .search, .folder, .file, .split, .flat, .hidden]
                : [
                    .open, .openTab, .openSide, .preview, .rename, .copyPath, .copyTo, .moveTo, .group, .duplicate,
                    .pin,
                ]
            let actions = preferred + Action.allCases.filter { !preferred.contains($0) }
            for a in actions where a != .palette && w.enabled(a) {
                options.append(PaletteOption(w.label(a), a.symbol, a.hint, .command(a), aliases: a.keywords))
            }
            for tool in w.catalog.agents {
                options.append(
                    PaletteOption(
                        "Inspect with " + tool.name, "sparkles", "AI", .agent(tool),
                        aliases: tool.name + " " + tool.command + " agent assistant"))
            }
            for page in w.tabs where page !== w.page {
                options.append(
                    PaletteOption(
                        page.active.root.compactPath, "rectangle.on.rectangle", "Tab",
                        .switchTab(page.id), aliases: "switch tab " + page.active.root.displayName))
            }
            for page in w.tabs {
                for session in page.sessions {
                    options.append(
                        PaletteOption(
                            session.title + " · " + session.location.compactPath,
                            session.agent ? "sparkles" : "terminal", "Terminal", .session(page.id, session.id),
                            aliases: "session shell switch tab " + session.location.displayName))
                }
            }
            for pin in w.pins where pin.flat || !pin.query.isEmpty {
                let scope = pin.recursive ? "Tree" : "Here"
                options.append(
                    PaletteOption(
                        pin.title + " · " + pin.url.compactPath, "magnifyingglass",
                        "Saved · " + scope, .savedSearch(pin),
                        aliases: "saved search smart folder " + pin.title))
            }
            for column in Order.columns {
                options.append(
                    PaletteOption("Sort by " + column.rawValue, "arrow.up.arrow.down", "Sort", .sort(column)))
                if column != .name {
                    let toggle = w.pane.columns.contains(column) ? "Hide " : "Show "
                    options.append(
                        PaletteOption(
                            toggle + column.rawValue + " Column", "rectangle.split.3x1", "Columns",
                            .column(column)))
                }
            }
        }
        var seen = Set<String>()
        let paths = [w.pane.root] + w.recent.map(URL.folder) + w.pins.map(\.url) + favorites.map(\.url)
        for url in paths where seen.insert(url.path).inserted {
            options.append(PaletteOption(url.compactPath, "folder", "Go to", .folder(url), aliases: url.displayName))
        }
        let next = options.map { ($0.title, $0.aliases) }
        if !next.elementsEqual(labels, by: ==) {
            labels = next
            index = PaletteIndex(next)
        }
    }

    func controlTextDidChange(_ note: Notification) { filter(input.stringValue) }

    func filter(_ text: String) {
        lookup?.cancel()
        lookup = nil
        waitingForReturn = false
        completingDirectory = false
        generation &+= 1
        let generation = generation
        let command = !jump && text.hasPrefix(">")
        let files = !jump && text.hasPrefix("@")
        let path =
            !command && !files
            && (text.hasPrefix("/") || text.hasPrefix("~") || text.hasPrefix("./")
                || text.hasPrefix("../") || text == "." || text == "..")
        let term = String(text.dropFirst(command || files ? 1 : 0)).trimmingCharacters(in: .whitespaces)
        let local: [PaletteOption] =
            files || path
            ? []
            : index.matches(term).compactMap {
                let option = options[$0]
                return command && !option.target.isCommand ? nil : option
            }
        status.stringValue =
            jump || path ? "Tab completes a path" : "@ files in " + w.pane.root.displayName + "    ·    > commands"
        enter.stringValue = jump || path ? "↩  Open folder" : "↑↓  Navigate    ↩  Run"
        update(local)
        guard !command, path || files || !term.isEmpty else { return }
        let folderOnly = jump || path
        var root = w.pane.root
        var engine = w.pane.index
        var needle = term
        if path {
            let typed =
                term.hasPrefix(".")
                ? root.appendingPathComponent(term, isDirectory: true).standardizedFileURL : URL.folder(term)
            let expand = term.hasSuffix("/") || term == "~" || term == "." || term == ".."
            completingDirectory = expand
            root = expand ? typed : typed.deletingLastPathComponent()
            if lastParent != root {
                pathIndex.invalidate()
                lastParent = root
            }
            engine = pathIndex
            needle = expand ? "" : typed.lastPathComponent
        }
        let hidden = w.pane.hidden || (path && needle.hasPrefix("."))
        let query = (folderOnly ? "kind:folder " : "") + needle
        let limit = files || folderOnly ? 70 : 9
        let directory = root
        let lookupIndex = engine
        if local.isEmpty { empty.stringValue = "" }
        lookup = Task.detached(priority: .userInitiated) { [weak self] in
            let snapshot = try? lookupIndex.search(
                directory, query: query, hidden: hidden,
                recursive: false, limit: limit
            ) { _ in }
            guard !Task.isCancelled else { return }
            let matches = snapshot?.entries ?? []
            await MainActor.run { [weak self] in
                guard let self, self.generation == generation, self.visible else { return }
                self.lookup = nil
                let more = matches.map { file in
                    PaletteOption(
                        path ? file.url.compactPath : file.name, file.isDirectory ? "folder" : "doc",
                        file.isDirectory ? "Folder" : "File", .file(file))
                }
                var combined = local
                if self.completingDirectory && snapshot != nil {
                    combined.append(PaletteOption(directory.compactPath, "folder", "Open folder", .folder(directory)))
                }
                // Keep the command under the keyboard stable while files arrive.
                let anchor = max(self.list.selectedRow + 1, 4)
                combined.insert(contentsOf: more, at: min(combined.count, anchor))
                self.update(combined, keep: true)
                if self.waitingForReturn {
                    self.waitingForReturn = false
                    self.choose(self.list.selectedRow)
                }
            }
        }
    }

    private func update(_ values: [PaletteOption], keep: Bool = false) {
        let selection = keep ? max(0, list.selectedRow) : 0
        // A newly discovered tool or an incoming batch of files can change
        // the tail without touching the visible commands. Keep those cells.
        let prior = results
        let overlap = min(prior.count, values.count)
        var changed = IndexSet()
        for row in 0..<overlap {
            let lhs = prior[row]
            let rhs = values[row]
            if lhs.title != rhs.title || lhs.hint != rhs.hint || lhs.symbol != rhs.symbol {
                changed.insert(row)
            }
        }
        results = values
        if prior.isEmpty || values.isEmpty || changed.count == overlap {
            if !values.isEmpty || !prior.isEmpty { list.reloadData() }
        } else {
            if prior.count != values.count { list.noteNumberOfRowsChanged() }
            if !changed.isEmpty {
                list.reloadData(forRowIndexes: changed, columnIndexes: IndexSet(integer: 0))
            }
        }
        empty.isHidden = !values.isEmpty
        empty.stringValue = jump ? "No matching folders" : "No matching commands or files"
        if !values.isEmpty {
            let next = min(selection, values.count - 1)
            if list.selectedRow != next { select(next) }
        }
        if !keep && scroll.contentView.bounds.origin != .zero { list.scroll(.zero) }
    }

    private func select(_ row: Int) {
        guard results.indices.contains(row) else { return }
        list.selectRowIndexes([row], byExtendingSelection: false)
        list.scrollRowToVisible(row)
    }

    @objc private func clicked() { choose(list.clickedRow) }
    func choose(_ row: Int) {
        if row < 0 && results.isEmpty && lookup != nil {
            waitingForReturn = true
            return
        }
        guard results.indices.contains(row) else {
            NSSound.beep()
            return
        }
        let option = results[row]
        let closing = w.page.session.flatMap { previousFocus === $0.view ? $0 : nil }
        hide(focus: false)
        switch option.target {
        case .agent(let tool): w.inspect(tool)
        case .command(let action):
            if action == .close, let closing { w.closeSession(closing) } else if w.enabled(action) { w.perform(action) }
        case .savedSearch(let pin):
            w.pane.go(pin.url, query: pin.query, recursive: pin.recursive, flat: pin.flat)
        case .folder(let url): w.pane.go(url)
        case .file(let entry): w.open(entry)
        case .switchTab(let id):
            if let tab = w.tabs.first(where: { $0.id == id }) { w.switchTab(tab) }
        case .session(let id, let sessionID):
            if let tab = w.tabs.first(where: { $0.id == id }),
                let session = tab.sessions.first(where: { $0.id == sessionID })
            {
                if tab !== w.page { w.switchTab(tab) }
                w.showSession(session)
            }
        case .sort(let order): w.pane.changeSort(order)
        case .column(let order): w.pane.toggleColumn(order)
        }
        if window?.firstResponder === window && w.dialog == nil && w.gallery == nil { w.pane.focus() }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.cancelOperation(_:)): dismiss()
        case #selector(NSResponder.insertNewline(_:)): choose(list.selectedRow)
        case #selector(NSResponder.moveDown(_:)): select(min(results.count - 1, list.selectedRow + 1))
        case #selector(NSResponder.moveUp(_:)): select(max(0, list.selectedRow - 1))
        case #selector(NSResponder.insertTab(_:)):
            let row = completingDirectory && list.selectedRow == 0 ? 1 : list.selectedRow
            guard results.indices.contains(row) else { return true }
            let url: URL
            switch results[row].target {
            case .folder(let value): url = value
            case .file(let value) where value.isDirectory: url = value.url
            default:
                select(min(results.count - 1, list.selectedRow + 1))
                return true
            }
            let path = url.compactPath + (url.path == "/" ? "" : "/")
            input.stringValue = path
            textView.string = path
            textView.setSelectedRange(NSRange(location: path.utf16.count, length: 0))
            filter(path)
        default: return false
        }
        return true
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { HighlightRow() }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard results.indices.contains(row) else { return nil }
        let id = NSUserInterfaceItemIdentifier("choice")
        let view = list.makeView(withIdentifier: id, owner: nil) as? PaletteRow ?? PaletteRow()
        view.identifier = id
        view.configure(results[row])
        return view
    }
}

private final class PaletteCard: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.canvas.setFill()
        bounds.fill()
        NSColor.chrome.setFill()
        NSRect(x: 0, y: bounds.maxY - 37, width: bounds.width, height: 37).fill()
        NSColor.separator.setFill()
        for y in [CGFloat(59), bounds.maxY - 37] {
            NSRect(x: 0, y: y, width: bounds.width, height: 1).fill()
        }
        NSColor.ink.withAlphaComponent(0.13).setStroke()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16).stroke()
        NSColor.separator.setStroke()
        NSBezierPath(
            roundedRect: NSRect(x: bounds.width - 50, y: 19, width: 33, height: 22),
            xRadius: 5, yRadius: 5
        ).stroke()
    }
}

private final class PaletteRow: NSTableCellView {
    private let glyph = NSImageView()
    private var iconRequest: Task<Void, Never>?
    private let title = labelCell(14, .ink)
    private let hint = labelCell(12, .muted)
    override init(frame: NSRect) {
        super.init(frame: frame)
        glyph.imageScaling = .scaleProportionallyUpOrDown
        setAccessibilityElement(true)
        setAccessibilityRole(.cell)
        layerContentsRedrawPolicy = .duringViewResize
        hint.alignment = .right
        hint.font = .systemFont(ofSize: 12, weight: .medium)
        addSubview(glyph)
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { iconRequest?.cancel() }
    override func prepareForReuse() {
        iconRequest?.cancel()
        iconRequest = nil
        super.prepareForReuse()
    }

    func configure(_ option: PaletteOption) {
        iconRequest?.cancel()
        iconRequest = nil
        if case .file(let item) = option.target {
            glyph.contentTintColor = nil
            if item.isApplication {
                iconRequest = ApplicationIcons.display(item) { [weak self] in self?.glyph.image = $0 }
            } else {
                glyph.image = Icons.icon(item.url, folder: item.isDirectory)
            }
        } else {
            glyph.contentTintColor = .accent
            glyph.image = NSImage(systemSymbolName: option.symbol, accessibilityDescription: nil)
        }
        title.stringValue = option.title
        hint.stringValue = option.hint
        setAccessibilityLabel(option.title + " " + option.hint)
        needsDisplay = true
    }
    override func layout() {
        super.layout()
        let y = bounds.midY.rounded()
        glyph.frame = NSRect(x: 18, y: y - 8, width: 17, height: 17)
    }
    override func draw(_ dirtyRect: NSRect) {
        let y = bounds.midY.rounded()
        title.draw(
            withFrame: NSRect(x: 45, y: y - 9, width: max(1, bounds.width - 154), height: 18), in: self)
        hint.draw(withFrame: NSRect(x: bounds.width - 105, y: y - 8, width: 85, height: 16), in: self)
    }
}
