import AppKit
import RoveCore
import SwiftUI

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

    func matchesRow(_ next: PaletteOption) -> Bool {
        guard title.utf8.elementsEqual(next.title.utf8), hint.utf8.elementsEqual(next.hint.utf8),
            symbol == next.symbol
        else { return false }
        switch (target, next.target) {
        case (.file(let a), .file(let b)): return a == b && a.id.utf8.elementsEqual(b.id.utf8)
        case (.file, _), (_, .file): return false
        default: return true
        }
    }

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
        case .quickOpen: "find files fuzzy picker fzf nvim search path"
        case .searchMac: "spotlight global filenames indexed computer"
        case .paneCommands: "split focus swap resize right below leader vim neovim lazyvim"
        case .zoomPane: "zoom restore split focus maximize pane"
        case .openSide: "split right other pane"
        case .openBelow: "split horizontal stacked bottom pane"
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
@MainActor final class CommandPalette: NSView, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    enum Mode { case command, jump, quickOpen }
    private unowned let w: Workspace
    private let spotlight: (any SpotlightSearching)?
    private let card = PaletteCard()
    private let input = SearchInput()
    private let glyph = NSImageView()
    private let scroll = NSScrollView()
    private let list = NSTableView()
    private let status = NSTextField(labelWithString: "")
    private let enter = NSTextField(labelWithString: "")
    private let empty = NSTextField(labelWithString: "")
    private let escape = NSButton(title: "esc", target: nil, action: nil)
    private let peek = NSButton()
    private var previewHost: NSHostingView<PickerPreview>?
    var previewEntry: Entry? { previewHost?.rootView.entry }
    private let scope = NSSegmentedControl(
        labels: ["Here", "Subfolders", "This Mac"], trackingMode: .selectOne, target: nil, action: nil)
    private var options = [PaletteOption]()
    private var labels = [(String, String)]()
    private var index = PaletteIndex([])
    private(set) var results = [PaletteOption]()
    private var lookup: Task<Void, Never>?
    private var mode = Mode.command
    private var jump: Bool { mode == .jump }
    private(set) var picker: QuickOpenSession?
    private var paintedQuery: QuickOpenQuery?
    var selectedRow: Int { list.selectedRow }
    private var generation = 0
    private var pathIndex = FileIndex()
    private var lastParent: URL?
    private var warm = false
    private var fileQuery: QuickOpenQuery?
    private var showingFileResults: Bool { fileQuery != nil }
    private var fileMode: Bool { picker != nil || showingFileResults }
    private var commandHint = ""
    private var completingDirectory = false
    private var folderCompletions = false
    private var waitingForReturn = false
    private var pendingMove: Int?
    private weak var previousFocus: NSView?
    private var previousRange: NSRange?
    private var priming = false
    var visible: Bool { !isHidden && !priming }
    override func hitTest(_ point: NSPoint) -> NSView? {
        priming ? nil : super.hitTest(point)
    }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    init(_ workspace: Workspace, spotlight: (any SpotlightSearching)? = nil) {
        w = workspace
        self.spotlight = spotlight
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        isHidden = true
        wantsLayer = true
        autoresizingMask = [.width, .height]
        addSubview(card)
        card.wantsLayer = true
        card.layer?.cornerRadius = 16
        card.layer?.masksToBounds = true
        for child in [glyph, input, scroll, status, enter, empty, escape, scope] as [NSView] { card.addSubview(child) }
        peek.isHidden = true
        peek.isBordered = false
        peek.image = NSImage(systemSymbolName: "eye", accessibilityDescription: "Toggle preview")
        peek.imagePosition = .imageOnly
        peek.target = self
        peek.action = #selector(togglePreview)
        updatePeekHelp()
        peek.contentTintColor = .muted
        card.addSubview(peek)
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
        scope.controlSize = .small
        scope.isHidden = true
        scope.target = self
        scope.action = #selector(changeScope)
        scope.toolTip = "Search here, include subfolders or use Spotlight on this Mac   ⇥ / ⇧⇥"
        scope.setToolTip("Only this folder", forSegment: 0)
        scope.setToolTip("Search this folder and its subfolders", forSegment: 1)
        scope.setToolTip("Search indexed filenames on this Mac with Spotlight", forSegment: 2)
        scope.setAccessibilityLabel("Search scope")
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
        list.allowsEmptySelection = true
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
        let files = mode == .quickOpen
        let width = min(previewHost != nil ? 1080 : files ? 670 : 570, bounds.width - 44)
        let height = min(files ? 499 : 423, max(1, bounds.height - 84))
        let top = max(62, min(145, (bounds.height - height) * 0.34))
        let frame = NSRect(x: ((bounds.width - width) / 2).rounded(), y: top.rounded(), width: width, height: height)
        if card.frame != frame {
            card.frame = frame
            needsDisplay = true
        }
        glyph.frame = NSRect(x: 19, y: 20, width: 21, height: 21)
        let pickerWidth: CGFloat = files ? max(204, ceil(scope.intrinsicContentSize.width)) : 0
        input.frame = NSRect(
            x: 51, y: 18, width: max(1, width - (files ? pickerWidth + 157 : peek.isHidden ? 113 : 146)), height: 26)
        peek.frame = NSRect(x: width - (files ? pickerWidth + 96 : 87), y: 17, width: 28, height: 26)
        scope.frame = NSRect(x: width - pickerWidth - 61, y: 18, width: pickerWidth, height: 24)
        escape.frame = NSRect(x: width - 51, y: 18, width: 35, height: 24)
        let resultsWidth = previewHost == nil ? width : (width * 0.53).rounded()
        scroll.frame = NSRect(x: 5, y: 68, width: resultsWidth - 10, height: height - 113)
        previewHost?.frame = NSRect(x: resultsWidth, y: 65, width: width - resultsWidth, height: height - 106)
        let hints: CGFloat = files ? min(436, width * 0.69) : peek.isHidden ? 152 : 246
        status.frame = NSRect(x: 17, y: height - 26, width: max(1, width - hints - 43), height: 17)
        enter.frame = NSRect(x: width - hints - 18, y: height - 26, width: hints, height: 17)
        empty.frame = NSRect(x: 12, y: height / 2, width: resultsWidth - 24, height: 25)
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
        // The field's frame is now final. Prepare text input for this layout
        // without changing first responder. The field editor is shared with
        // search and rename, so leave a live editing session untouched.
        if window.isKeyWindow, window.attachedSheet == nil, !(window.firstResponder is NSTextView),
            let editor = window.fieldEditor(true, for: input) as? NSTextView,
            editor !== window.firstResponder, !editor.hasMarkedText()
        {
            _ = editor.layoutManager
            editor.inputContext?.invalidateCharacterCoordinates()
        }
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
        let files = mode == .quickOpen
        scope.isHidden = !files
        peek.isHidden = !files
        setAccessibilityLabel(files ? "Quick Open" : "Command palette")
        list.setAccessibilityLabel(files ? "Matching files" : "Suggestions")
        let symbol = files ? "magnifyingglass" : jump ? "folder" : "command"
        glyph.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        let prompt =
            files
            ? "Find a file or type a relative path"
            : jump ? "Go to folder or enter a path" : "Search commands, tabs and files"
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

    func show(_ mode: Mode, query: String = "", scope initialScope: QuickOpenSession.Scope? = nil) {
        finishPriming()
        if visible && self.mode == mode && query.isEmpty && initialScope == nil {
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
        picker?.close()
        picker = nil
        removePreview()
        if mode == .quickOpen { fileQuery = nil }
        if glyph.image == nil || self.mode != mode {
            self.mode = mode
            needsLayout = true
            configureField()
        }
        input.stringValue = query
        if mode == .quickOpen {
            picker = QuickOpenSession(w.pane, spotlight: spotlight) { [weak self] result, keep in
                self?.showFiles(result, keep: keep)
            }
            peek.isHidden = false
            updateFileHints()
        } else {
            buildOptions()
        }
        isHidden = false
        layoutSubtreeIfNeeded()
        filter(query, scope: initialScope)
        window?.makeFirstResponder(input)
        input.currentEditor()?.selectedRange = NSRange(location: query.utf16.count, length: 0)
        displayIfNeeded()
    }

    @objc func dismiss() { hide(focus: true) }
    func hide(focus: Bool) {
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        NSAnimationContext.current.allowsImplicitAnimation = false
        defer { NSAnimationContext.endGrouping() }
        generation &+= 1
        lookup?.cancel()
        lookup = nil
        picker?.close()
        picker = nil
        removePreview()
        waitingForReturn = false
        pendingMove = nil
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
                        page.active.root.compactPath, "rectangle.on.rectangle", page.group?.name ?? "Tab",
                        .switchTab(page.id), aliases: "switch tab " + page.tabTitle + " " + (page.group?.name ?? "")))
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

    func resumeEditing() {
        // Focus changes and clicks must cancel the entire buffered command.
        // Keeping Return after dropping Down would open the first file.
        pendingMove = nil
        waitingForReturn = false
        picker?.pendingMove = 0
        picker?.pendingAction = nil
        guard input.navigatingResults else { return }
        input.resumeEditing()
        if !peek.isHidden { updateFileHints() }
    }

    private func updatePeekHelp() {
        let title = previewHost == nil ? "Show file preview" : "Hide file preview"
        peek.setAccessibilityLabel(title)
        peek.toolTip = title + " (⌃/ or Space after navigating results)"
    }

    private func updateFileHints() {
        let key = input.navigatingResults ? "Space" : "⌃/"
        let action = previewHost == nil ? "Preview" : "Hide"
        let hint = key + " " + action
        let text =
            mode == .quickOpen
            ? "⇥ Scope    " + hint + "    ⌃V Right    ⌃X Below    ⌘↩ Reveal    ↩ Open"
            : "↑↓ Choose    " + hint + "    ↩ Open"
        if enter.stringValue != text { enter.stringValue = text }
    }

    func filter(_ text: String, scope initialScope: QuickOpenSession.Scope? = nil) {
        resumeEditing()
        lookup?.cancel()
        lookup = nil
        completingDirectory = false
        folderCompletions = false
        generation &+= 1
        if let picker {
            searchFiles(picker, text, scope: initialScope)
            return
        }
        let generation = generation
        let command = !jump && text.hasPrefix(">")
        let files = !jump && text.hasPrefix("@")
        let path =
            !command && !files
            && (text.hasPrefix("/") || text.hasPrefix("~") || text.hasPrefix("./")
                || text.hasPrefix("../") || text == "." || text == "..")
        let term = String(text.dropFirst(command || files ? 1 : 0)).trimmingCharacters(in: .whitespaces)
        let folderOnly = jump || path
        folderCompletions = folderOnly
        if files != showingFileResults {
            peek.isHidden = !files
            list.setAccessibilityLabel(files ? "Matching files" : "Suggestions")
            if !files { removePreview() }
            needsLayout = true
        }
        fileQuery = files ? QuickOpenQuery(term) : nil
        let local: [PaletteOption] =
            files || path
            ? []
            : index.matches(term).compactMap {
                let option = options[$0]
                return command && !option.target.isCommand ? nil : option
            }
        if files {
            status.stringValue = w.pane.root.displayName
            updateFileHints()
        } else {
            status.stringValue =
                jump || path ? "Tab completes a path" : "@ files in " + w.pane.root.displayName + "    ·    > commands"
            commandHint = jump || path ? "↩  Open folder" : "↑↓  Navigate    ↩  Run"
        }
        update(local)
        guard !command, path || files || !term.isEmpty else { return }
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
                if files {
                    let count = snapshot?.matched ?? 0
                    let prefix = matches.count < count ? "\(matches.count) of " : ""
                    self.status.stringValue =
                        snapshot == nil
                        ? "Couldn’t read this folder"
                        : "\(prefix)\(count) \(count == 1 ? "match" : "matches")  ·  \(directory.displayName)"
                }
                let more = matches.map { file in
                    PaletteOption(
                        path ? file.url.compactPath : file.name, file.isDirectory ? "folder" : "doc",
                        files ? "" : file.isDirectory ? "Folder" : "File", .file(file))
                }
                var combined = local
                if self.completingDirectory && snapshot != nil {
                    combined.append(PaletteOption(directory.compactPath, "folder", "Open folder", .folder(directory)))
                }
                // Keep the command under the keyboard stable while files arrive.
                let anchor = max(self.list.selectedRow + 1, 4)
                combined.insert(contentsOf: more, at: min(combined.count, anchor))
                self.update(combined, keep: true, selection: max(0, self.list.selectedRow))
                if let move = self.pendingMove {
                    self.pendingMove = nil
                    if !combined.isEmpty {
                        self.select(min(combined.count - 1, move))
                    } else {
                        self.resumeEditing()
                    }
                }
                if self.waitingForReturn {
                    self.waitingForReturn = false
                    self.choose(self.list.selectedRow)
                }
            }
        }
    }

    @objc private func changeScope() {
        guard let picker else { return }
        resumeEditing()
        searchFiles(picker, picker.query.text, scope: QuickOpenSession.Scope(rawValue: scope.selectedSegment))
        if input.currentEditor() == nil { window?.makeFirstResponder(input) }
    }

    private func searchFiles(
        _ picker: QuickOpenSession, _ text: String, scope chosen: QuickOpenSession.Scope? = nil
    ) {
        let first = picker.query.isEmpty && !picker.loading && !picker.ready
        let prior = picker.scope
        let delivery = picker.search(text, scope: chosen)
        (window as? RoveWindow)?.pendingSearch = delivery
        let segment = picker.scope.rawValue
        if scope.selectedSegment != segment { scope.selectedSegment = segment }
        if first || prior != picker.scope {
            let placeholder = picker.scope == .mac ? "Search indexed filenames" : "Find a file or type a relative path"
            input.placeholderAttributedString = NSAttributedString(
                string: placeholder,
                attributes: [.font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.muted])
            input.setAccessibilityLabel(placeholder)
        }
        guard picker.loading else { return }
        if first {
            update([])
            empty.stringValue = ""
            status.stringValue = picker.scopeTitle
        }
        // Keep the footer stable while typing. Slow volumes get a progress
        // message, without flashing "Searching" for every in-memory match.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) { [weak self, weak picker] in
            guard let self, let picker, self.picker === picker,
                picker.scope.rawValue == segment, picker.query.text == text, picker.loading, !picker.ready
            else { return }
            self.status.stringValue = "Searching " + picker.scopeTitle
            if self.results.isEmpty { self.empty.stringValue = "" }
        }
    }

    private func showFiles(_ snapshot: SearchSnapshot?, keep: Bool) {
        guard let picker, visible else { return }
        guard w.pane === picker.pane, w.pane.root == picker.root else {
            dismiss()
            return
        }
        guard let snapshot else {
            resumeEditing()
            update([])
            status.stringValue = picker.scopeTitle
            empty.stringValue =
                picker.scope == .mac ? "Spotlight unavailable. Choose Here or Subfolders." : "Couldn’t read this folder"
            return
        }
        let preserveChoice = keep && picker.moved
        var selection: Int? = 0
        if preserveChoice {
            // Once an explicit choice disappears, leave the list unselected
            // across refreshes until navigation or a new query chooses again.
            selection = selectedFile.flatMap { chosen in
                snapshot.entries.firstIndex { $0.id == chosen.id }
            }
            if selection == nil { resumeEditing() }
        }
        let options = snapshot.entries.map { item in
            PaletteOption(item.name, item.isDirectory ? "folder" : "doc", picker.folder(of: item), .file(item))
        }
        update(options, keep: preserveChoice, selection: selection)
        let count = snapshot.matched
        let shown = options.count < count ? "\(options.count) of " : ""
        let state = picker.loading ? "Scanning" : picker.scopeTitle
        let skipped = snapshot.skipped > 0 ? "  ·  \(snapshot.skipped) skipped" : ""
        status.stringValue = "\(shown)\(count) \(count == 1 ? "match" : "matches")  ·  \(state)\(skipped)"
        if picker.scope == .mac {
            // Spotlight reports the count before visibility filtering and
            // deduplication. Never label that as an exact visible match count.
            status.stringValue =
                picker.incomplete
                ? "\(options.count) shown  ·  Spotlight incomplete"
                : picker.query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "This Mac  ·  Spotlight"
                    : picker.loading
                        ? "\(options.count) shown  ·  Searching This Mac…"
                        : "\(options.count) shown  ·  \(count.formatted()) indexed"
            if options.isEmpty {
                if picker.loading {
                    empty.stringValue = "Searching Spotlight…"
                } else if picker.query.text.contains("/") {
                    empty.stringValue = "For a relative path, choose Subfolders."
                } else if picker.query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    empty.stringValue = "Type a filename to search this Mac."
                } else {
                    empty.stringValue = "No visible matches in Spotlight. Try Subfolders."
                }
            }
        } else if options.isEmpty {
            if picker.loading {
                empty.stringValue = "Searching subfolders…"
            } else if picker.query.isEmpty {
                empty.stringValue = "This folder is empty"
            } else if !picker.recursive {
                empty.stringValue = "No matches here. Press Tab to include subfolders."
            }
        }
        if picker.ready {
            if options.isEmpty && !picker.loading { resumeEditing() }
            if picker.pendingMove != 0 {
                applyMove(picker.pendingMove)
                picker.pendingMove = 0
            }
            // Return pressed before any results should wait for the full
            // ranking. A partial batch can still be navigated explicitly.
            if !picker.loading, let action = picker.pendingAction {
                picker.pendingAction = nil
                guard !picker.incomplete, results.indices.contains(list.selectedRow) else { return }
                choose(list.selectedRow, action: action)
            }
        }
    }

    func handleKey(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        guard (input.currentEditor() as? NSTextView)?.hasMarkedText() != true else {
            resumeEditing()
            return false
        }
        if event.isPreviewSpace, input.canPreview(in: window?.firstResponder), picker?.ready != false,
            selectedFile != nil
        {
            if !event.isARepeat { togglePreview() }
            return true
        }
        if flags == .control, event.charactersIgnoringModifiers == "/", fileMode || selectedFile != nil {
            if !event.isARepeat { togglePreview() }
            return true
        }
        guard picker != nil else { return false }
        if flags == .control {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "n", "j": moveSelection(1)
            case "p", "k": moveSelection(-1)
            case "v": if !event.isARepeat { choose(list.selectedRow, action: .right) }
            case "x": if !event.isARepeat { choose(list.selectedRow, action: .below) }
            default: return false
            }
            return true
        }
        if flags == .command && (event.keyCode == 36 || event.keyCode == 76) {
            choose(list.selectedRow, action: .reveal)
            return true
        }
        return false
    }

    private var selectedFile: Entry? {
        guard !folderCompletions, results.indices.contains(list.selectedRow),
            case .file(let hit) = results[list.selectedRow].target
        else { return nil }
        return hit
    }

    @objc private func togglePreview() {
        if previewHost == nil {
            guard fileMode || selectedFile != nil else { return }
            let host = NSHostingView(rootView: PickerPreview(pane: picker?.pane ?? w.pane, entry: nil))
            host.sizingOptions = []
            previewHost = host
            card.addSubview(host)
            peek.contentTintColor = .accent
            updatePeekHelp()
            updateFileHints()
            needsLayout = true
            updatePreview()
        } else {
            removePreview()
        }
        if input.currentEditor() == nil {
            window?.makeFirstResponder(input)
            input.currentEditor()?.selectedRange = NSRange(location: input.stringValue.utf16.count, length: 0)
        }
    }

    private func removePreview() {
        guard let previewHost else { return }
        previewHost.removeFromSuperview()
        self.previewHost = nil
        peek.contentTintColor = .muted
        updatePeekHelp()
        if !peek.isHidden { updateFileHints() }
        needsLayout = true
    }

    private func updatePreview() {
        guard let previewHost else { return }
        let entry = selectedFile
        if previewHost.rootView.entry != entry {
            previewHost.rootView = PickerPreview(pane: picker?.pane ?? w.pane, entry: entry)
        }
    }

    private func moveSelection(_ delta: Int) {
        // A mixed query can have no matching commands. Apply arrows to its first batch
        // before any Return received in the same keyboard burst.
        if lookup != nil, results.isEmpty {
            // Only the keystroke may change editing state. A late batch
            // must never collapse a subsequent selection in the field.
            if !folderCompletions, let editor = input.currentEditor(), editor.selectedRange.length == 0 {
                input.navigateResults()
                if !peek.isHidden { updateFileHints() }
            }
            pendingMove = max(0, (pendingMove ?? 0) + delta)
            return
        }
        guard !results.isEmpty || picker?.ready == false else {
            resumeEditing()
            return
        }
        applyMove(delta)
        if fileMode || selectedFile != nil {
            input.navigateResults()
            updateFileHints()
        } else {
            input.resumeEditing()
        }
    }

    private func applyMove(_ delta: Int) {
        if let picker {
            picker.moved = true
            if !picker.ready {
                picker.pendingMove = max(0, picker.pendingMove + delta)
                return
            }
        }
        select(max(0, min(results.count - 1, list.selectedRow + delta)))
    }

    private func reveal(_ entry: Entry) {
        let pane = w.pane
        let parent = entry.url.deletingLastPathComponent()
        if !pane.searching, pane.root.path == parent.path,
            let row = pane.rows.firstIndex(where: { $0.id == entry.id })
        {
            pane.selection = IndexSet(integer: row)
            pane.reveal &+= 1
            pane.focus()
        } else {
            pane.go(parent, select: [entry.url])
        }
    }

    private func update(_ values: [PaletteOption], keep: Bool = false, selection: Int? = 0) {
        // A newly discovered tool or an incoming batch of files can change
        // the tail without touching the visible commands. Keep those cells.
        let prior = results
        let query = picker?.query ?? fileQuery
        let highlightsChanged = paintedQuery != query
        let overlap = highlightsChanged ? 0 : min(prior.count, values.count)
        var changed = IndexSet()
        for row in 0..<overlap {
            let lhs = prior[row]
            let rhs = values[row]
            if !lhs.matchesRow(rhs) {
                changed.insert(row)
            }
        }
        results = values
        paintedQuery = query
        if highlightsChanged || prior.isEmpty || values.isEmpty || changed.count == overlap {
            if !values.isEmpty || !prior.isEmpty { list.reloadData() }
        } else {
            if prior.count != values.count { list.noteNumberOfRowsChanged() }
            if !changed.isEmpty {
                list.reloadData(forRowIndexes: changed, columnIndexes: IndexSet(integer: 0))
            }
        }
        empty.isHidden = !values.isEmpty
        empty.stringValue =
            fileMode ? "No matching files" : jump ? "No matching folders" : "No matching commands or files"
        if let selection, !values.isEmpty {
            let next = min(selection, values.count - 1)
            if list.selectedRow != next { select(next) }
        } else if list.selectedRow != -1 {
            list.deselectAll(nil)
        }
        if !keep && scroll.contentView.bounds.origin != .zero { list.scroll(.zero) }
        selectionChanged()
    }

    // A command search can interleave files with tools and actions.
    // Preview only real file rows. A command never inherits a file’s Space
    // shortcut or leaves the previous file visible alongside it.
    private func selectionChanged() {
        if !fileMode {
            let file = selectedFile != nil
            if peek.isHidden == file {
                peek.isHidden = !file
                needsLayout = true
            }
            if !file {
                removePreview()
                if enter.stringValue != commandHint { enter.stringValue = commandHint }
                return
            }
            updateFileHints()
        }
        if previewHost != nil { updatePreview() }
    }

    private func select(_ row: Int) {
        guard results.indices.contains(row) else { return }
        list.selectRowIndexes([row], byExtendingSelection: false)
        list.scrollRowToVisible(row)
        selectionChanged()
    }

    @objc private func clicked() {
        // A click belongs to the row under the pointer. Never carry it over
        // to an unrelated result when the pending query finishes.
        guard picker?.ready != false else { return }
        choose(list.clickedRow)
    }
    func choose(_ row: Int, action: QuickOpenSession.Action = .open) {
        if let picker {
            guard w.pane === picker.pane, w.pane.root == picker.root else {
                dismiss()
                return
            }
            if !picker.ready {
                picker.pendingAction = action
                return
            }
        }
        if results.isEmpty && lookup != nil {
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
        case .file(let entry):
            switch action {
            case .open: w.open(entry)
            case .reveal: reveal(entry)
            case .right, .below: w.openBeside(entry, stacked: action == .below)
            }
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
        guard !textView.hasMarkedText() else {
            resumeEditing()
            return false
        }
        switch command {
        case #selector(NSResponder.cancelOperation(_:)): dismiss()
        case #selector(NSResponder.insertNewline(_:)): choose(list.selectedRow)
        case #selector(NSResponder.moveDown(_:)): moveSelection(1)
        case #selector(NSResponder.moveUp(_:)): moveSelection(-1)
        case #selector(NSResponder.insertBacktab(_:)):
            guard let picker else { return false }
            resumeEditing()
            searchFiles(picker, picker.query.text, scope: picker.scope.next(backwards: true))
        case #selector(NSResponder.insertTab(_:)):
            resumeEditing()
            if let picker {
                searchFiles(picker, picker.query.text, scope: picker.scope.next())
                return true
            }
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
        default:
            resumeEditing()
            return false
        }
        return true
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        HighlightRow.reusable(in: tableView)
    }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard results.indices.contains(row) else { return nil }
        let id = NSUserInterfaceItemIdentifier(fileMode ? "quickFile" : "choice")
        let view = list.makeView(withIdentifier: id, owner: nil) as? PaletteRow ?? PaletteRow()
        view.identifier = id
        view.configure(results[row], query: paintedQuery, thumbnails: fileMode && w.pane.listThumbnails)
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
    private var fileHint = false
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

    func configure(_ option: PaletteOption, query: QuickOpenQuery?, thumbnails: Bool) {
        iconRequest?.cancel()
        iconRequest = nil
        var detail = option.hint
        if case .file(let item) = option.target {
            glyph.contentTintColor = nil
            // Never start extra decoding while the user is typing. Reuse
            // a thumbnail from the browser when the setting permits it.
            if thumbnails, !item.dataless, Icons.isImage(item), let hit = Icons.cachedThumbnail(item, size: 17) {
                glyph.image = hit
            } else {
                iconRequest = Icons.display(item) { [weak self] in self?.glyph.image = $0 }
            }
            if detail.isEmpty {
                detail = item.needsTotal || item.isLink ? item.kind : fileSize(item.size)
            }
        } else {
            glyph.contentTintColor = .accent
            glyph.image = NSImage(systemSymbolName: option.symbol, accessibilityDescription: nil)
        }
        fileHint = query != nil && !option.hint.isEmpty
        if let query {
            let marks = query.highlights(name: option.title, folder: option.hint)
            title.attributedStringValue = QuickOpenQuery.label(option.title, highlights: marks.name, size: 14)
            if option.hint.isEmpty {
                hint.stringValue = detail
            } else {
                hint.attributedStringValue = QuickOpenQuery.label(
                    option.hint, highlights: marks.folder, size: 12, secondary: true)
            }
        } else {
            title.stringValue = option.title
            hint.stringValue = option.hint
        }
        setAccessibilityLabel(option.title + " " + detail)
        needsDisplay = true
    }
    override func layout() {
        super.layout()
        let y = bounds.midY.rounded()
        glyph.frame = NSRect(x: 18, y: y - 8, width: 17, height: 17)
    }
    override func draw(_ dirtyRect: NSRect) {
        let y = bounds.midY.rounded()
        let details: CGFloat = fileHint ? (hint.stringValue.isEmpty ? 0 : bounds.width * 0.41) : 85
        title.draw(
            withFrame: NSRect(x: 45, y: y - 9, width: max(1, bounds.width - 69 - details), height: 18), in: self)
        if details > 0 {
            hint.draw(
                withFrame: NSRect(x: bounds.width - details - 20, y: y - 8, width: details, height: 16), in: self)
        }
    }
}
