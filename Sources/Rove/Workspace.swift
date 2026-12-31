import AppKit
import Observation
import RoveCore

enum Dialog: String, Identifiable {
    case command, jump, tags, connect, newFolder, newFile, rename, group, trash, copyTo, moveTo
    var id: String { rawValue }
    var title: String {
        switch self {
        case .command: "Commands"
        case .tags: "Edit Tags"
        case .connect: "Connect to Server"
        case .jump: "Go to Folder"
        case .newFolder: "New Folder"
        case .newFile: "New File"
        case .rename: "Rename"
        case .group: "New Folder with Selection"
        case .trash: "Move to Trash"
        case .copyTo: "Copy to Folder"
        case .moveTo: "Move to Folder"
        }
    }
}

@Observable @MainActor
final class Workspace {
    private(set) var tabs = [Page]()
    private(set) var closed = [TabState]()
    var verticalTabs = defaults.bool(forKey: "verticalTabs") {
        didSet {
            defaults.set(verticalTabs, forKey: "verticalTabs")
            if verticalTabs {
                sidebar = true
                preferences.showTabBar = true
                preferences.collapsed.remove("Tabs")
            }
        }
    }
    var currentID: UUID?
    var page: Page { tabs.first { $0.id == currentID } ?? tabs[0] }
    var pane: Pane { page.active }
    var sidebar = defaults.object(forKey: "sidebar") as? Bool ?? true {
        didSet { defaults.set(sidebar, forKey: "sidebar") }
    }
    var inspector = defaults.object(forKey: "inspector") as? Bool ?? true {
        didSet { defaults.set(inspector, forKey: "inspector") }
    }
    // Transient window state never overwrites the user's inspector preference.
    var inspectorFits = true
    var inspectorVisible: Bool { inspectorFits && inspector }
    var terminalOwnsCloseShortcut = false
    let library: WorkspaceLibrary
    let preferences = Preferences.shared
    var pins: [Bookmark] {
        get { library.pins }
        set { library.pins = newValue }
    }
    var recent: [String] {
        get { library.recent }
        set { library.recent = newValue }
    }
    @ObservationIgnored private var commandPalette: CommandPalette?
    @ObservationIgnored weak var paletteHost: NSView? {
        didSet {
            if let commandPalette { attach(commandPalette) }
        }
    }
    var paletteVisible: Bool { commandPalette?.visible == true }
    var palette: CommandPalette {
        if let commandPalette { return commandPalette }
        let view = CommandPalette(self)
        commandPalette = view
        attach(view)
        return view
    }
    private func attach(_ view: CommandPalette) {
        guard let paletteHost else { return }
        view.frame = paletteHost.bounds
        paletteHost.addSubview(view)
    }

    var dialog: Dialog?
    var groupEditor: TabGroupEdit?
    var dialogSelection: [Entry] = []
    var target: URL = home
    var error: String?
    var activity: String?
    var transfer: TransferProgress?
    var canCancel = false
    @ObservationIgnored private var transferID: UUID?
    @ObservationIgnored private var runningTransfer: Task<Void, Never>?
    var notice: String?
    var noticeIcon = "checkmark.circle"
    var noticeOffersUndo = false
    var fileDropHint: FileDropHint?
    var tabDropHint: TabDropHint?
    var undoTitle: String?
    var redoTitle: String?
    @ObservationIgnored weak var searchField: SearchInput?
    var volumeRevision = 0
    var shelf: [URL] {
        get { library.shelf }
        set { library.shelf = newValue }
    }
    var shelfVisible = false
    var paneGuide = false
    var gallery: Gallery?
    var reader: ReadingSession?
    @ObservationIgnored var galleryWork: Task<Void, Never>?
    var assistant: AssistantRequest?
    var browserCovered: Bool { gallery != nil || reader != nil || assistant != nil }
    var catalog: ToolCatalog { library.catalog }
    var sizes: FolderSizeCache { library.sizes }
    @ObservationIgnored private let operations = FileOperations()
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?
    @ObservationIgnored let preview = Preview()
    @ObservationIgnored weak var window: NSWindow?

    init(root: URL? = nil, sharing library: WorkspaceLibrary? = nil, opening: [URL] = []) {
        self.library = library ?? WorkspaceLibrary(restore: root == nil)
        self.library.browsers.add(self)
        if let root {
            tabs.append(Page(root, owner: self))
            currentID = tabs[0].id
            if library != nil { record(root) }
            return
        }
        if preferences.startup != .restore {
            let folder = opening.first ?? preferences.initialFolder
            tabs = [Page(folder, owner: self)]
        } else if let data = defaults.data(forKey: "layouts"),
            let states = try? JSONDecoder().decode([TabState].self, from: data)
        {
            tabs = states.prefix(48).compactMap { $0.restore(in: self) }
        } else {
            for path in (defaults.stringArray(forKey: "tabs") ?? []).prefix(48) {
                if let url = TabState.savedFolder(path) { tabs.append(Page(url, owner: self)) }
            }
        }
        if tabs.isEmpty { tabs.append(Page(opening.first ?? home, owner: self)) }
        currentID = tabs[min(max(0, defaults.integer(forKey: "tab")), tabs.count - 1)].id
        if tabs.contains(where: { $0.placement != nil }) { normalizeTabOrder() }
        for folder in opening { showFolder(folder) }
        record(pane.root)
        shelfVisible = !shelf.isEmpty
    }

    func trimInactiveTabs() {
        let current = page
        for tab in tabs where tab !== current {
            for pane in tab.panes { pane.trimInactiveListing() }
        }
    }

    func suspendForReopen() {
        preview.dismiss()
        if paletteVisible { palette.dismiss() }
        window?.makeFirstResponder(nil)
        paneGuide = false
        galleryWork?.cancel()
        gallery = nil
        reader = nil
        assistant = nil
        groupEditor = nil
        dialog = nil
        dialogSelection = []
        noticeTimer?.cancel()
        notice = nil
        error = nil
        library.history.purge()
        for tab in tabs {
            tab.consoleVisible = false
            tab.consoleID = nil
            tab.comparing = false
            tab.zoomed = false
            for pane in tab.panes { pane.suspendForReopen() }
        }
    }

    func save() {
        defaults.set(try? JSONEncoder().encode(tabs.map(TabState.init)), forKey: "layouts")
        defaults.set(tabs.map { $0.active.root.path }, forKey: "tabs")
        defaults.set(tabs.firstIndex { $0.id == currentID } ?? 0, forKey: "tab")
    }

    func record(_ url: URL) {
        guard preferences.rememberRecent, recent.first != url.path else { return }
        recent = [url.path] + Array(recent.lazy.filter { $0 != url.path }.prefix(29))
    }

    func pinned(_ url: URL) -> Bool { pins.contains { $0.path == url.path && $0.query.isEmpty && !$0.flat } }
    func togglePin(_ url: URL) {
        if pinned(url) {
            pins.removeAll { $0.path == url.path && $0.query.isEmpty && !$0.flat }
        } else {
            pins.append(Bookmark(path: url.path, query: "", recursive: true, flat: false))
            sidebar = true
        }
    }
    func saveSearch() {
        let s = pane.spot
        guard s.searching else { return }
        pins.removeAll {
            $0.path == s.root.path && $0.query == s.query && $0.recursive == s.recursive && $0.flat == s.flat
        }
        pins.append(Bookmark(path: s.root.path, query: s.query, recursive: s.recursive, flat: s.flat))
        sidebar = true
        flash("Saved search")
    }
    /// Keyboard navigation and tab drops can change the active pane
    /// while a file search still has pending results.
    func endPaletteForNavigation() {
        if let commandPalette, commandPalette.visible { commandPalette.hide(focus: false) }
    }
    func activate(_ item: Pane) {
        if page.panes.contains(where: { $0 === item }) && pane !== item {
            let previous = pane.listView
            endPaletteForNavigation()
            page.active = item
            // A menu can switch panes without ever clicking its table.
            // Keep arrow keys and commands pointed at the same selection.
            if let window, window.attachedSheet == nil, let previous, window.firstResponder === previous,
                let next = item.listView, next.window === window
            {
                window.makeFirstResponder(next)
            }
        }
    }
    func switchTab(_ tab: Page) {
        guard tabs.contains(where: { $0 === tab }) else { return }
        endPaletteForNavigation()
        paneGuide = false
        if let group = tab.group, group.collapsed { toggleGroup(group.id) }
        currentID = tab.id
        record(pane.root)
        pane.focus()
    }
    func cycle(_ offset: Int) {
        let i = tabs.firstIndex { $0.id == page.id } ?? 0
        switchTab(tabs[(i + offset + tabs.count) % tabs.count])
    }
    /// A browser must always have a current tab, even while AppKit is
    /// handling nested events for a menu, a sheet or window teardown.
    func replaceTabs(_ order: [Page]) {
        guard !order.isEmpty else { return }
        tabs = order
    }
    func newTab(_ url: URL? = nil) {
        let tab = Page(url ?? pane.root, owner: self, mode: pane.mode)
        if let group = page.group, let index = tabs.firstIndex(where: { $0.id == currentID }) {
            tab.placement = .group(group)
            insertTab(tab, near: index + 1)
        } else {
            tabs.append(tab)
        }
        switchTab(tab)
    }
    func close(_ tab: Page) {
        closeTabs(.one(tab))
    }
    func closeOthers(_ tab: Page) {
        closeTabs(.others(tab))
    }

    func closeTabs(_ scope: TabCloseScope) {
        let open = tabs
        let closing = scope.resolve(in: open)
        guard !closing.isEmpty else { return }
        guard closing.count < open.count else {
            window?.performClose(nil)
            return
        }
        // A terminal confirmation can run a nested event loop. Re-resolve
        // membership and sessions before ending any of the user's processes.
        let sessions = closing.flatMap(\.sessions)
        guard confirmEnd(sessions), tabs.elementsEqual(open, by: { $0 === $1 }),
            scope.resolve(in: tabs).elementsEqual(closing, by: { $0 === $1 }),
            closing.flatMap(\.sessions).elementsEqual(sessions, by: { $0 === $1 })
        else { return }
        let removing = Set(closing.map(\.id))
        let previous = page
        let position = open.firstIndex(where: { $0 === previous }) ?? 0
        for session in sessions { session.terminate() }
        closed.append(contentsOf: closing.map(TabState.init))
        closed = Array(closed.suffix(16))
        tabs = open.filter { !removing.contains($0.id) }
        if case .others(let keep) = scope {
            switchTab(keep)
        } else if removing.contains(previous.id) {
            switchTab(open[position...].first { !removing.contains($0.id) } ?? tabs[tabs.count - 1])
        }
    }
    func duplicate(_ tab: Page) {
        guard let index = tabs.firstIndex(where: { $0 === tab }),
            let copy = TabState(tab).restore(in: self)
        else { return }
        // A duplicate is a new, closable tab even if its source was pinned.
        if copy.isPinned { copy.placement = nil }
        copy.splitOrigin = nil
        insertTab(copy, near: index + 1)
        switchTab(copy)
    }
    func reopen() {
        while let last = closed.popLast() {
            if let tab = last.restore(in: self) {
                insertTab(tab, near: tabs.count)
                switchTab(tab)
                return
            }
        }
        flash("No closed tabs available")
    }
    // Both ends of a drag must still belong to this window when the drop arrives.
    func moveTab(_ sourceID: UUID, onto target: Page) -> Bool {
        guard let source = tabs.first(where: { $0.id == sourceID }),
            let index = tabs.firstIndex(where: { $0 === target })
        else { return false }
        moveTab(source, to: index)
        return true
    }

    func moveTab(_ tab: Page, to index: Int) {
        guard let old = tabs.firstIndex(where: { $0 === tab }), index != old else { return }
        let pinned = tabs.prefix(while: \.isPinned).count
        let destination = tab.isPinned ? min(pinned - 1, max(0, index)) : min(tabs.count - 1, max(pinned, index))
        guard destination != old else { return }
        // Dropping on a group member joins the group. Dropping outside
        // leaves it. A reorder must not create two runs with the same id.
        let placement = tabs[destination].placement
        var updated = tabs
        updated.remove(at: old)
        tab.placement = placement
        updated.insert(tab, at: destination)
        replaceTabs(updated)
        if let group = tab.group, group.collapsed { toggleGroup(group.id) }
    }
    func split(_ url: URL? = nil, stacked: Bool? = nil) {
        let tab = page
        if let right = tab.right {
            endPaletteForNavigation()
            let wasZoomed = tab.zoomed
            tab.zoomed = false
            if let url, let other = tab.other {
                activate(other)
                other.go(url)
                return
            }
            if let stacked, tab.stacked != stacked {
                tab.stacked = stacked
                tab.ratio = 0.5
            } else if !wasZoomed && tab.splitOrigin != nil {
                separateTabs(tab)
                return
            } else if !wasZoomed {
                if pane === right { tab.left = right }
                tab.right = nil
                tab.comparing = false
            }
        } else {
            let second = url.map { Pane($0, mode: pane.mode) } ?? Pane(copying: pane)
            attach(second, at: stacked == true ? .bottom : .right)
        }
        pane.focus()
    }

    func togglePaneZoom() {
        guard page.right != nil else { return }
        endPaletteForNavigation()
        paneGuide = false
        page.zoomed.toggle()
        pane.focus()
    }

    func swapPanes() {
        let tab = page
        guard let second = tab.right else { return }
        tab.zoomed = false
        let first = tab.left
        tab.left = second
        tab.right = first
        tab.splitOrigin?.onLeft.toggle()
        tab.ratio = 1 - tab.ratio
        pane.focus()
    }
    func sendToOther(move: Bool) {
        guard let other = page.visibleOther, !pane.selection.isEmpty else { return }
        if let view = pane.listView as? FileSelectionView, !view.showsSelection(of: pane) {
            flash("The file list changed. Check the selection and try again.")
            return
        }
        guard other.root.path != pane.root.path else {
            flash("Choose another destination in the other pane")
            return
        }
        drop(pane.selected.map(\.url), into: other.root, move: move)
    }
    private func browseAsFolder(_ item: Entry) -> Bool {
        item.isDirectory || (item.isPackage && preferences.browsePackages) || (item.isLink && item.url.directory)
    }

    func open(_ item: Entry) {
        if browseAsFolder(item) {
            let folder = URL(fileURLWithPath: item.id, isDirectory: true)
            if preferences.foldersInTabs { newTab(folder) } else { pane.go(folder) }
        } else if preferences.openPhotos && Icons.isImage(item) {
            if pane.selection.count == 1, pane.firstSelected?.id == item.id {
                showPhotos()
            } else if let index = pane.rows.firstIndex(where: { $0.id == item.id }) {
                pane.selection = IndexSet(integer: index)
                showPhotos()
            } else {
                window?.makeFirstResponder(nil)
                gallery = Gallery(pane, entries: [item], index: 0, preserveSelection: true)
            }
        } else if !NSWorkspace.shared.open(item.url) {
            error = "Couldn’t open “\(item.name)”. Choose an app with Open With."
        }
    }
    private var photoSelection: Bool {
        let p = pane
        guard !p.selection.isEmpty else { return false }
        let rows = p.rows
        return p.selection.allSatisfy { rows.indices.contains($0) && Icons.isImage(rows[$0]) }
    }

    func openSelection() {
        if preferences.openPhotos && photoSelection {
            showPhotos()
            return
        }
        let selected = pane.selected
        guard !selected.isEmpty else { return }
        guard selected.count >= 20 else {
            openItems(selected)
            return
        }
        guard let window else { return }
        let prompt = NSAlert()
        prompt.messageText = "Open \(selected.count) items?"
        prompt.informativeText = "Folders will open in tabs. Files will open in their default apps."
        prompt.addButton(withTitle: "Open All")
        prompt.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        prompt.beginSheetModal(for: window) { [weak self] answer in
            if answer == .alertFirstButtonReturn { self?.openItems(selected) }
        }
    }

    private func openItems(_ selected: [Entry]) {
        if selected.count == 1, let first = selected.first {
            open(first)
            return
        }
        for item in selected {
            if browseAsFolder(item) {
                newTab(URL.folder(item.id))
            } else if !NSWorkspace.shared.open(item.url) {
                error = "Couldn’t open “\(item.name)”. Choose an app with Open With."
            }
        }
    }

    func quickLook() {
        if let reader {
            reader.close()
            return
        }
        if let gallery {
            gallery.close()
            return
        }
        if preview.isVisible {
            preview.dismiss()
            return
        }
        if !preferences.systemQuickLook && photoSelection {
            showPhotos()
        } else if pane.selection.count == 1, let item = pane.firstSelected,
            item.dataless || (preferences.previewDocuments && DocumentFormat(item) != nil)
        {
            paneGuide = false
            window?.makeFirstResponder(nil)
            reader = ReadingSession(pane)
        } else {
            preview.showSelection(in: pane, localOnly: true)
        }
    }

    func present(_ next: Dialog, target url: URL? = nil) {
        if next == .jump || next == .command {
            palette.show(next == .jump ? .jump : .command)
            return
        }
        dialogSelection = pane.selected
        target = url ?? pane.root
        dialog = next
    }
    func flash(_ message: String, icon: String = "checkmark.circle", undo: Bool = false) {
        noticeTimer?.cancel()
        noticeIcon = icon
        noticeOffersUndo = undo
        notice = message
        noticeTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    func toggleHidden() {
        let value = !pane.hidden
        defaults.set(value, forKey: "hidden")
        for p in tabs.flatMap(\.panes) where p.hidden != value { p.hidden = value }
        flash(value ? "Hidden files visible" : "Hidden files off")
    }

    /// Only a dedicated, re-signed test executable may replace the system board.
    nonisolated static var filePasteboard: NSPasteboard {
        #if ROVE_ISOLATED_CLIPBOARD
            guard let id = Bundle.main.bundleIdentifier, id.hasPrefix("local.rove.copytest."),
                Bundle.main.object(forInfoDictionaryKey: "RoveIsolatedPasteboardV1") as? Bool == true
            else { preconditionFailure("An isolated clipboard build needs the test bundle.") }
            return NSPasteboard(name: .init(id))
        #else
            return .general
        #endif
    }

    func copy(_ cut: Bool, to board: NSPasteboard = Workspace.filePasteboard) {
        let urls = pane.selected.map(\.url)
        guard !urls.isEmpty else { return }
        board.clearContents()
        guard board.writeObjects(urls as [NSURL]) else {
            flash("Couldn’t copy the selection to the clipboard")
            return
        }
        let files = FileClipboard(board, urls: urls, cut: cut)
        library.files = files
        flash(files.prompt, icon: cut ? "scissors" : "doc.on.doc")
    }
    func copyPaths(_ urls: [URL], format: PathFormat = .absolute) {
        let board = Self.filePasteboard
        board.clearContents()
        library.files = nil
        board.setString(format.text(urls), forType: .string)
        flash(urls.count == 1 ? "Path copied" : "Copied \(urls.count) paths")
    }
    func paste(
        move: Bool = false, from board: NSPasteboard = Workspace.filePasteboard, into folder: URL? = nil,
        expecting displayed: ClipboardVersion? = nil
    ) {
        let version = ClipboardVersion(board)
        if let saved = library.files, saved.version != version { library.files = nil }
        if let displayed, displayed != version || library.files?.version != displayed {
            flash("The clipboard changed. Press ⌘V to paste the new selection.", icon: "info.circle")
            return
        }
        guard let urls = library.files?.urls ?? fileURLs(board), !urls.isEmpty else {
            flash("No files on the clipboard. Select files and press ⌘C.", icon: "info.circle")
            return
        }
        guard version == ClipboardVersion(board) else {
            flash("The clipboard changed. Paste again to use the new selection.", icon: "exclamationmark.triangle")
            return
        }
        let cut = library.cut == version || move
        let destination = folder ?? pane.root
        run(cut ? .move(urls, destination) : .copy(urls, destination), cut ? "Moving" : "Copying") { [library] in
            if library.files?.version == version { library.files = nil }
        }
    }
    @discardableResult
    func acceptDrop(_ urls: [URL], into folder: URL, operation: NSDragOperation) -> Bool {
        guard !urls.isEmpty, activity == nil else { return false }
        switch operation {
        case .link: run(.aliases(urls, into: folder), "Creating aliases")
        case .move, .copy: drop(urls, into: folder, move: operation == .move)
        default: return false
        }
        return true
    }
    func drop(_ urls: [URL], into folder: URL, move: Bool) {
        guard !urls.isEmpty else { return }
        if move { run(.move(urls, folder), "Moving") } else { run(.copy(urls, folder), "Copying") }
    }
    func cancelTransfer() {
        guard canCancel, let runningTransfer else { return }
        canCancel = false
        transferID = nil
        transfer = nil
        activity = "Cancelling…"
        runningTransfer.cancel()
    }

    func run(_ action: FileAction?, _ verb: String, redo: Bool = false, onSuccess: (() -> Void)? = nil) {
        guard activity == nil else {
            flash("Wait for the current operation to finish")
            return
        }
        activity = verb + "…"
        let origin = pane
        // Capture intent before scheduling the job. The user can keep
        // working in either pane or another tab while the files arrive.
        let selections = tabs.reduce(into: [UUID: UInt]()) { versions, page in
            for pane in page.panes { versions[pane.id] = pane.selectionVersion }
        }
        canCancel = action?.isTransfer == true
        let token = UUID()
        transferID = canCancel ? token : nil
        let job = Task {
            do {
                let command = action.map(FileOperations.Command.apply) ?? (redo ? .redo : .undo)
                let result = try await operations.execute(command) { [weak workspace = self] value in
                    Task { @MainActor [weak workspace] in
                        guard let workspace, workspace.transferID == token else { return }
                        workspace.transfer = value
                    }
                }
                // An explicit Move Shelf clears those source items first.
                onSuccess?()
                library.sizes.didCommit(result)
                library.history.purge()
                if result.editedTags {
                    // A tag change doesn't create or move a file. Each pane
                    // keeps its own selection, including on Undo and Redo.
                    refreshTags(result.selection)
                } else if result.relocations.isEmpty {
                    if result.didChange { refresh(targets: result.selection, startingSelections: selections) }
                } else {
                    library.follow(result.relocations)
                    for browser in library.browsers.allObjects {
                        browser.refresh(
                            targets: browser === self ? result.selection : nil, following: result.relocations,
                            startingSelections: selections)
                    }
                }
                if let action {
                    flash(action.receipt(for: result), undo: result.didChange)
                } else {
                    flash(redo ? "Redo complete" : "Undo complete", undo: redo)
                }
            } catch is CancellationError {
                self.flash("Transfer cancelled")
                self.refresh()
            } catch {
                self.error = error.localizedDescription
                self.refresh()
            }
            transferID = nil
            transfer = nil
            canCancel = false
            runningTransfer = nil
            undoTitle = await operations.undoTitle
            redoTitle = await operations.redoTitle
            activity = nil
            if origin === pane, window?.firstResponder as? NSTextView == nil, !terminalFocused { pane.focus() }
        }
        if canCancel { runningTransfer = job }
    }
    private func refreshTags(_ urls: [URL]) {
        TagBadges.shared.invalidate(paths: urls.map(\.path))
        let folders = Set(urls.map { $0.deletingLastPathComponent().path })
        for browser in library.browsers.allObjects {
            for p in browser.tabs.flatMap(\.panes) {
                let root = p.root.path
                let prefix = root == "/" ? "/" : root + "/"
                guard
                    folders.contains(root) || !p.expanded.isDisjoint(with: folders)
                        || (p.recursive && folders.contains(where: { $0.hasPrefix(prefix) }))
                else { continue }
                p.refresh()
            }
        }
    }

    private func updateClosedTabs(_ moves: FileRelocations) {
        var saved = closed
        var changed = false
        for i in saved.indices {
            if saved[i].left.follow(moves) { changed = true }
            if saved[i].right?.follow(moves) == true { changed = true }
        }
        if changed { closed = saved }
    }

    /// The originating window receives the operation's selection. Other
    /// windows update only tabs that follow a moved file or directory.
    func refresh(
        targets: [URL]? = [], following moves: FileRelocations? = nil, startingSelections: [UUID: UInt]? = nil
    ) {
        if let moves { updateClosedTabs(moves) }
        let byFolder = Dictionary(grouping: targets ?? []) { $0.deletingLastPathComponent().path }
        for p in tabs.flatMap(\.panes) {
            let unchanged = startingSelections == nil || startingSelections?[p.id] == p.selectionVersion
            let keep = moves.flatMap { p.follow($0) }
            guard targets != nil || keep != nil else { continue }
            var local = byFolder[p.root.path] ?? []
            if !p.searching && !p.expanded.isEmpty {
                for (folder, items) in byFolder where p.expanded.contains(folder) {
                    local.append(contentsOf: items)
                }
            }
            p.refresh(select: unchanged && !local.isEmpty ? local : keep)
        }
        volumeRevision &+= 1
    }
}

/// A cut remains a normal file pasteboard outside Rove. Only our windows
/// recognize the matching pasteboard generation as a move request.
struct ClipboardVersion: Equatable {
    private let name: NSPasteboard.Name
    private let generation: Int

    init(_ board: NSPasteboard) {
        name = board.name
        generation = board.changeCount
    }
}

// Validate the full array before considering any alternate pasteboard format.
// AppKit can synthesize a legacy filename for a remote URL, losing its host.
func fileReferences(_ board: NSPasteboard) -> [URL]? {
    guard let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
        !files.isEmpty
    else { return nil }
    return files
}

func fileURLs(_ board: NSPasteboard) -> [URL]? {
    if let files = fileReferences(board) {
        return files.allSatisfy(\.isLocalFileReference) ? files : nil
    }
    // Some file managers still supply only an explicit list of filenames.
    // Text copied from an editor or terminal is never interpreted as a path.
    guard let paths = board.propertyList(forType: .init("NSFilenamesPboardType")) as? [String],
        !paths.isEmpty, paths.allSatisfy({ $0.hasPrefix("/") && !$0.utf8.contains(0) })
    else { return nil }
    return paths.map { URL(fileURLWithPath: $0, isDirectory: false) }
}
