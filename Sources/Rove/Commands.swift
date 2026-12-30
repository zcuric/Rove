import AppKit
import RoveCore

enum Action: String, CaseIterable {
    case tab = "New Tab"
    case close = "Close Tab"
    case next = "Next Tab"
    case previous = "Previous Tab"
    case folder = "New Folder…"
    case file = "New File…"
    case group = "New Folder with Selection…"
    case open = "Open"
    case openTab = "Open in New Tab"
    case openSide = "Open in Other Pane"
    case openBelow = "Open Below"
    case preview = "Quick Look"
    case reveal = "Show in Finder"
    case terminal = "Open in Terminal"
    case rename = "Rename…"
    case duplicate = "Duplicate"
    case trash = "Move to Trash…"
    case undo = "Undo"
    case cut = "Cut"
    case copy = "Copy"
    case paste = "Paste"
    case moveHere = "Move Items Here"
    case copyTo = "Copy to Folder…"
    case moveTo = "Move to Folder…"
    case copyPath = "Copy Path"
    case select = "Select All"
    case search = "Search"
    case searchMac = "Search This Mac…"
    case save = "Save Search"
    case flat = "Show All Descendants"
    case hidden = "Show Hidden Files"
    case list = "List View"
    case grid = "Icon View"
    case sidebar = "Toggle Sidebar"
    case inspector = "Toggle Inspector"
    case split = "Split Side by Side"
    case paneCommands = "Pane Commands"
    case switchPane = "Switch Pane"
    case verticalTabs = "Vertical Tabs"
    case reopen = "Reopen Closed Tab"
    case duplicateTab = "Duplicate Tab"
    case newTabGroup = "Add Tab to New Group…"
    case pinTab = "Pin Tab"
    case separateTabs = "Separate Tabs"
    case stack = "Split Top and Bottom"
    case swap = "Swap Panes"
    case zoomPane = "Zoom Pane"
    case copyAcross = "Copy to Other Pane"
    case moveAcross = "Move to Other Pane"
    case compare = "Compare Folders"
    case resetColumns = "Reset Columns"
    case calculate = "Calculate Folder Sizes"
    case foldersFirst = "Folders First"
    case ai = "Inspect Folder with AI…"
    case console = "Toggle Terminal Panel"
    case newConsole = "New Terminal Tab Here"
    case photos = "Photo Viewer"
    case slideshow = "Play Slideshow"
    case shelf = "Toggle Transfer Shelf"
    case collect = "Add to Shelf"
    case copyShelf = "Copy Shelf Here"
    case moveShelf = "Move Shelf Here"
    case clearShelf = "Clear Shelf"
    case settings = "Settings…"
    case customize = "Customize Toolbar…"
    case shortcuts = "Keyboard Shortcuts…"
    case status = "Status Bar"
    case pathbar = "Path Bar"
    case newWindow = "New Window"
    case info = "Get Info"
    case tags = "Edit Tags…"
    case share = "Share…"
    case compress = "Compress"
    case alias = "Make Alias"
    case original = "Show Original"
    case package = "Show Package Contents"
    case systemPreview = "System Quick Look"
    case viewOptions = "Show View Options"
    case computer = "Computer"
    case utilities = "Utilities"
    case libraryFolder = "Library"
    case icloudDrive = "iCloud Drive"
    case network = "Network"
    case airdrop = "AirDrop"
    case connect = "Connect to Server…"
    case recentFiles = "Recent Files in Finder"
    case closeOtherTabs = "Close Other Tabs"
    case openWindow = "Open in New Window"
    case selectInverse = "Invert Selection"
    case columnsView = "Column View"
    case galleryView = "Gallery View"
    case parentWindow = "Enclosing Folder in New Window"
    case tabBar = "Tab Bar"
    case toolBar = "Toolbar Buttons"
    case eject = "Eject Volume…"
    case smart = "New Saved Search…"
    case clearHistory = "Clear Recent Folders"
    case redo = "Redo"
    case collapseFolders = "Collapse All Folders"
    case copyQuotedPaths = "Copy Shell-Quoted Paths"
    case copyRelativePaths = "Copy Relative Paths"
    case shelfPreview = "Quick Look Shelf"
    case shelfPaths = "Copy Shelf Paths"
    case shelfAlias = "Make Shelf Aliases Here"
    case reload = "Refresh"
    case palette = "Command Palette"
    case quickOpen = "Quick Open"
    case jump = "Go to Folder…"
    case pin = "Pin Folder"
    case up = "Enclosing Folder"
    case back = "Back"
    case forward = "Forward"
    case homeFolder = "Home"
    case downloads = "Downloads"
    case desktop = "Desktop"
    case documents = "Documents"
    case apps = "Applications"

    @MainActor var shortcut: (String, NSEvent.ModifierFlags) {
        if Preferences.shared.finderKeys {
            switch self {
            case .newWindow: return ("n", [.command])
            case .info: return ("i", [.command])
            case .original: return ("r", [.command])
            case .airdrop: return ("r", [.command, .shift])
            case .reveal: return ("r", [.command, .control, .shift])
            case .recentFiles: return ("f", [.command, .shift])
            case .flat: return ("f", [.command, .option, .shift])
            case .smart: return ("n", [.command, .option])
            case .file: return ("n", [.command, .option, .control])
            case .reopen: return ("t", [.control, .command, .option])
            case .tabBar: return ("t", [.command, .shift])
            case .pin: return ("t", [.command, .control])
            case .desktop: return ("d", [.command, .shift])
            case .sidebar: return ("s", [.command, .option])
            case .swap: return ("s", [.command, .control, .option])
            case .inspector: return ("p", [.command, .shift])
            case .rename: return ("", [])
            default: break
            }
        }
        switch self {
        case .tab: return ("t", [.command])
        case .close: return ("w", [.command])
        case .next: return ("]", [.command, .shift])
        case .previous: return ("[", [.command, .shift])
        case .folder: return ("n", [.command, .shift])
        case .file: return ("n", [.command])
        case .group: return ("n", [.command, .control])
        case .open: return ("o", [.command])
        case .openTab: return ("\r", [.command])
        case .openSide: return ("\r", [.command, .option])
        case .openBelow: return ("\r", [.command, .option, .shift])
        case .preview: return ("", [])
        case .reveal: return ("r", [.command, .shift])
        case .terminal: return ("j", [.command, .option])
        case .rename: return ("r", [.command])
        case .duplicate: return ("d", [.command])
        case .trash: return ("\u{8}", [.command])
        case .undo: return ("z", [.command])
        case .cut: return ("x", [.command])
        case .copy: return ("c", [.command])
        case .paste: return ("v", [.command])
        case .moveHere: return ("v", [.command, .option])
        case .copyTo: return ("", [])
        case .moveTo: return ("", [])
        case .copyPath: return ("c", [.command, .option])
        case .select: return ("a", [.command])
        case .search: return ("f", [.command])
        case .searchMac: return ("f", [.command, .option])
        case .save: return ("s", [.command])
        case .flat: return ("f", [.command, .shift])
        case .hidden: return (".", [.command, .shift])
        case .list: return ("2", [.command])
        case .grid: return ("1", [.command])
        case .sidebar: return ("s", [.command, .control])
        case .inspector: return ("i", [.command])
        case .split: return ("\\", [.command])
        case .paneCommands: return ("w", [.control])
        case .switchPane: return ("", [])
        case .verticalTabs: return ("\\", [.command, .shift])
        case .reopen: return ("t", [.command, .shift])
        case .duplicateTab, .newTabGroup, .pinTab, .separateTabs: return ("", [])
        case .stack: return ("\\", [.command, .option])
        case .swap: return ("s", [.command, .option])
        case .zoomPane: return ("", [])
        case .copyAcross: return ("", [])
        case .moveAcross: return ("", [])
        case .compare: return ("", [])
        case .resetColumns: return ("", [])
        case .calculate: return ("", [])
        case .foldersFirst: return ("", [])
        case .ai: return ("j", [.command, .shift])
        case .console: return ("j", [.command])
        case .newConsole: return ("j", [.command, .control])
        case .photos: return ("y", [.control, .command])
        case .slideshow: return ("y", [.command, .option])
        case .shelf: return ("b", [.command, .shift])
        case .collect: return ("b", [.command])
        case .copyShelf: return ("b", [.command, .option])
        case .moveShelf: return ("", [])
        case .clearShelf: return ("", [])
        case .settings: return (",", [.command])
        case .customize: return ("", [])
        case .shortcuts: return ("", [])
        case .status: return ("/", [.command])
        case .pathbar: return ("p", [.command, .option])
        case .newWindow: return ("n", [.command, .option])
        case .info: return ("i", [.command, .option])
        case .tags: return ("l", [.control, .command])
        case .share: return ("", [])
        case .compress: return ("", [])
        case .alias: return ("a", [.control, .command])
        case .original: return ("", [])
        case .package: return ("", [])
        case .systemPreview: return ("y", [.command])
        case .viewOptions: return ("v", [.command, .control])
        case .computer: return ("c", [.command, .shift])
        case .utilities: return ("u", [.command, .shift])
        case .libraryFolder: return ("l", [.command, .shift])
        case .icloudDrive: return ("i", [.command, .shift])
        case .network: return ("k", [.command, .shift])
        case .airdrop: return ("r", [.command, .control, .shift])
        case .connect: return ("k", [.command, .option])
        case .recentFiles: return ("", [])
        case .closeOtherTabs: return ("w", [.command, .option])
        case .openWindow: return ("", [])
        case .selectInverse: return ("a", [.command, .option])
        case .columnsView: return ("3", [.command])
        case .galleryView: return ("4", [.command])
        case .parentWindow: return ("\u{f700}", [.command, .control])
        case .tabBar: return ("t", [.control, .command, .option])
        case .toolBar: return ("t", [.command, .option])
        case .eject: return ("e", [.command])
        case .smart: return ("f", [.control, .command, .option])
        case .clearHistory: return ("", [])
        case .redo: return ("z", [.command, .shift])
        case .collapseFolders: return ("", [])
        case .copyQuotedPaths: return ("", [])
        case .copyRelativePaths: return ("", [])
        case .shelfPreview: return ("", [])
        case .shelfPaths: return ("", [])
        case .shelfAlias: return ("", [])
        case .reload: return ("r", [.command, .option])
        case .palette: return ("k", [.command])
        case .quickOpen: return ("p", [.command])
        case .jump: return ("g", [.command, .shift])
        case .pin: return ("d", [.command, .shift])
        case .up: return ("\u{f700}", [.command])
        case .back: return ("[", [.command])
        case .forward: return ("]", [.command])
        case .homeFolder: return ("h", [.command, .shift])
        case .downloads: return ("l", [.command, .option])
        case .desktop: return ("d", [.command, .control])
        case .documents: return ("o", [.command, .shift])
        case .apps: return ("a", [.command, .shift])
        }
    }

    @MainActor static var paneTabHint: String {
        NSApp?.isFullKeyboardAccessEnabled == true ? "⌃W   W" : "Tab"
    }
    @MainActor var hint: String {
        if self == .switchPane { return Self.paneTabHint }
        if self == .rename && Preferences.shared.finderKeys { return "↩" }
        if self == .moveAcross { return "F6" }
        if self == .copyAcross { return "F5" }
        if self == .zoomPane { return "⌃W   Z" }
        if self == .preview { return "Space" }
        let (key, flags) = shortcut
        let named = ["\r": "↩", "\u{8}": "⌫", "\u{f700}": "↑"]
        return (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "")
            + (named[key] ?? key.uppercased())
    }
    var symbol: String {
        switch self {
        case .tab: "plus.square.on.square"
        case .close: "xmark"
        case .next: "chevron.right"
        case .previous: "chevron.left"
        case .folder: "folder.badge.plus"
        case .file: "doc.badge.plus"
        case .group: "folder.badge.plus"
        case .open: "arrow.up.forward.square"
        case .openTab: "plus.square.on.square"
        case .openSide: "rectangle.split.2x1"
        case .openBelow: "rectangle.bottomhalf.filled"
        case .preview: "eye"
        case .reveal: "magnifyingglass"
        case .terminal: "terminal"
        case .rename: "pencil"
        case .duplicate: "doc.on.doc"
        case .trash: "trash"
        case .undo: "arrow.uturn.backward"
        case .cut: "scissors"
        case .copy: "doc.on.doc"
        case .paste: "doc.on.clipboard"
        case .moveHere: "doc.on.clipboard"
        case .copyTo: "folder.badge.plus"
        case .moveTo: "folder"
        case .copyPath: "link"
        case .select: "checkmark.circle"
        case .search: "magnifyingglass"
        case .searchMac: "desktopcomputer"
        case .save: "bookmark"
        case .flat: "square.stack.3d.down.right"
        case .hidden: "eye.slash"
        case .list: "list.bullet"
        case .grid: "square.grid.2x2"
        case .sidebar: "sidebar.left"
        case .inspector: "sidebar.right"
        case .split: "rectangle.split.2x1"
        case .paneCommands: "keyboard"
        case .switchPane: "arrow.left.arrow.right"
        case .verticalTabs: "sidebar.left"
        case .reopen: "arrow.uturn.backward.square"
        case .duplicateTab: "plus.rectangle.on.rectangle"
        case .newTabGroup: "rectangle.stack.badge.plus"
        case .pinTab: "pin"
        case .separateTabs: "rectangle.on.rectangle"
        case .stack: "rectangle.split.1x2"
        case .swap: "arrow.left.arrow.right.square"
        case .zoomPane: "arrow.up.left.and.arrow.down.right"
        case .copyAcross: "doc.on.doc"
        case .moveAcross: "arrow.forward.square"
        case .compare: "rectangle.split.2x1"
        case .resetColumns: "rectangle.split.3x1"
        case .calculate: "sum"
        case .foldersFirst: "folder"
        case .ai: "sparkles"
        case .console: "rectangle.bottomthird.inset.filled"
        case .newConsole: "terminal"
        case .photos: "photo.on.rectangle"
        case .slideshow: "play.rectangle"
        case .shelf: "tray"
        case .collect: "tray.and.arrow.down"
        case .copyShelf: "doc.on.doc"
        case .moveShelf: "tray.and.arrow.up"
        case .clearShelf: "tray"
        case .settings: "gearshape"
        case .customize: "slider.horizontal.3"
        case .shortcuts: "keyboard"
        case .status: "rectangle.bottomthird.inset.filled"
        case .pathbar: "rectangle.topthird.inset.filled"
        case .newWindow: "macwindow.badge.plus"
        case .info: "info.circle"
        case .tags: "tag"
        case .share: "square.and.arrow.up"
        case .compress: "doc.zipper"
        case .alias: "arrowshape.turn.up.right"
        case .original: "arrow.uturn.forward"
        case .package: "shippingbox"
        case .systemPreview: "eye"
        case .viewOptions: "slider.horizontal.3"
        case .computer: "desktopcomputer"
        case .utilities: "wrench.and.screwdriver"
        case .libraryFolder: "books.vertical"
        case .icloudDrive: "icloud"
        case .network: "network"
        case .airdrop: "airplayaudio"
        case .connect: "externaldrive.connected.to.line.below"
        case .recentFiles: "clock"
        case .closeOtherTabs: "rectangle.stack.badge.minus"
        case .openWindow: "macwindow.on.rectangle"
        case .selectInverse: "selection.pin.in.out"
        case .columnsView: "rectangle.split.3x1"
        case .galleryView: "rectangle.grid.1x2"
        case .parentWindow: "arrow.up.folder"
        case .tabBar: "rectangle.topthird.inset.filled"
        case .toolBar: "menubar.rectangle"
        case .eject: "eject"
        case .smart: "folder.badge.gearshape"
        case .clearHistory: "clock.arrow.circlepath"
        case .redo: "arrow.uturn.forward"
        case .collapseFolders: "arrow.up.and.down.text.horizontal"
        case .copyQuotedPaths: "terminal"
        case .copyRelativePaths: "arrow.turn.down.right"
        case .shelfPreview: "eye"
        case .shelfPaths: "link"
        case .shelfAlias: "arrowshape.turn.up.right"
        case .reload: "arrow.clockwise"
        case .palette: "command"
        case .quickOpen: "doc.text.magnifyingglass"
        case .jump: "folder"
        case .pin: "pin"
        case .up: "arrow.up"
        case .back: "chevron.left"
        case .forward: "chevron.right"
        case .homeFolder: "house"
        case .downloads: "arrow.down.circle"
        case .desktop: "desktopcomputer"
        case .documents: "doc"
        case .apps: "square.grid.2x2"
        }
    }
}

@MainActor extension Workspace {
    func label(_ action: Action) -> String {
        switch action {
        case .inspector: return inspectorVisible ? "Hide Inspector" : "Show Inspector"
        case .sidebar: return sidebar ? "Hide Sidebar" : "Show Sidebar"
        case .shelf: return shelfVisible ? "Hide Transfer Shelf" : "Show Transfer Shelf"
        case .hidden: return pane.hidden ? "Hide Hidden Files" : "Show Hidden Files"
        case .verticalTabs: return verticalTabs ? "Use Horizontal Tabs" : "Use Vertical Tabs"
        case .openSide where page.right == nil: return "Open to the Right"
        case .zoomPane where page.zoomed: return "Restore Split"
        case .stack where page.zoomed: return "Show Top and Bottom"
        case .split where page.zoomed: return "Show Side by Side"
        case .pinTab: return page.isPinned ? "Unpin Tab" : "Pin Tab"
        case .stack where page.splitOrigin != nil && page.stacked: return "Separate Tabs"
        case .split where page.splitOrigin != nil && !page.stacked: return "Separate Tabs"
        case .stack: return page.right != nil && page.stacked ? "Close Stacked Split" : action.rawValue
        case .compare: return page.comparing ? "End Folder Comparison" : action.rawValue
        case .calculate: return pane.autoSize ? "Pause Background Folder Sizes" : action.rawValue
        case .foldersFirst: return pane.foldersFirst ? "Mix Files and Folders" : "Folders First"
        case .close where terminalFocused: return "Close Terminal Tab"
        case .terminal: return "Open in " + catalog.preferredTerminal.name
        case .split: return page.right != nil && !page.stacked ? "Close Side-by-Side Split" : action.rawValue
        case .console: return page.consoleVisible ? "Hide Terminal Panel" : "Show Terminal Panel"
        case .status: return preferences.statusBar ? "Hide Status Bar" : "Show Status Bar"
        case .pathbar: return preferences.pathBar ? "Hide Path Bar" : "Show Path Bar"
        case .tabBar: return preferences.showTabBar ? "Hide Tab Bar" : "Show Tab Bar"
        case .toolBar: return preferences.showTools ? "Hide Toolbar Buttons" : "Show Toolbar Buttons"
        case .redo: return redoTitle.map { "Redo " + $0 } ?? "Redo"
        case .undo: return undoTitle.map { "Undo " + $0 } ?? "Undo"
        case .pin: return pinned(pinURL) ? "Unpin Folder" : action.rawValue
        case .flat where pane.flat: return "Leave Flat View"
        case .rename where pane.selection.count > 1: return "Rename \(pane.selection.count) Items…"
        default: return action.rawValue
        }
    }
    var pinURL: URL {
        if pane.selection.count == 1, let item = pane.firstSelected, item.isDirectory { return item.url }
        return pane.root
    }
    func enabled(_ a: Action) -> Bool {
        let p = pane
        switch a {
        case .undo: return undoTitle != nil && activity == nil
        case .next, .previous: return tabs.count > 1
        case .open, .group, .preview, .rename, .duplicate, .trash, .cut, .copy, .moveTo, .copyTo:
            return !p.selection.isEmpty
        case .openTab, .openSide, .openBelow: return p.selection.count == 1 && p.firstSelected?.isDirectory == true
        case .switchPane, .zoomPane, .swap, .separateTabs: return page.right != nil
        case .inspector: return inspectorFits
        case .back: return !p.past.isEmpty
        case .forward: return !p.future.isEmpty
        case .up: return p.root.path != "/" || p.searching
        case .reopen: return !closed.isEmpty
        case .copyAcross, .moveAcross: return page.visibleOther != nil && !p.selection.isEmpty && activity == nil
        case .compare: return page.visibleOther != nil
        case .photos: return !p.rows.isEmpty
        case .slideshow: return !p.rows.isEmpty
        case .collect: return !p.selection.isEmpty
        case .copyShelf: return !shelf.isEmpty && activity == nil
        case .moveShelf: return !shelf.isEmpty && activity == nil
        case .clearShelf: return !shelf.isEmpty
        case .tags: return !p.selection.isEmpty && activity == nil
        case .share: return !p.selection.isEmpty
        case .compress: return !p.selection.isEmpty && activity == nil
        case .alias: return !p.selection.isEmpty && activity == nil
        case .original: return p.selection.count == 1
        case .package: return p.selection.count == 1 && p.firstSelected?.isPackage == true
        case .closeOtherTabs: return tabs.contains { $0.id != currentID && !$0.isPinned }
        case .openWindow: return p.selection.count == 1 && p.firstSelected?.isDirectory == true
        case .selectInverse: return !p.rows.isEmpty
        case .parentWindow: return p.root.path != "/"
        case .eject: return ejectTarget != nil && activity == nil
        case .clearHistory: return !recent.isEmpty
        case .redo: return redoTitle != nil && activity == nil
        case .collapseFolders: return p.displayMode == .list && !p.searching && !p.expanded.isEmpty
        case .copyRelativePaths: return !p.selection.isEmpty
        case .shelfPreview: return !shelf.isEmpty
        case .shelfPaths: return !shelf.isEmpty
        case .shelfAlias: return !shelf.isEmpty && activity == nil
        case .save: return p.searching
        default: return true
        }
    }

    func perform(_ a: Action) {
        let p = pane
        switch a {
        case .tab: newTab()
        case .next: cycle(1)
        case .previous: cycle(-1)
        case .close:
            if terminalFocused, let session = page.session { closeSession(session) } else { close(page) }
        case .folder: present(.newFolder)
        case .file: present(.newFile)
        case .group: present(.group)
        case .open: openSelection()
        case .openTab: if let item = p.firstSelected { newTab(item.url) }
        case .openSide: if let item = p.firstSelected { split(item.url) }
        case .openBelow: if let item = p.firstSelected { openBeside(item, stacked: true) }
        case .preview: quickLook()
        case .reveal:
            NSWorkspace.shared.activateFileViewerSelecting(p.selection.isEmpty ? [p.root] : p.selected.map(\.url))
        case .terminal: openTerminal(at: p.root)
        case .rename: present(.rename)
        case .duplicate: run(.duplicate(p.selected.map(\.url)), "Duplicating")
        case .trash: present(.trash)
        case .undo: run(nil, "Undoing")
        case .cut: copy(true)
        case .copy: copy(false)
        case .paste: paste()
        case .moveHere: paste(move: true)
        case .copyTo: present(.copyTo)
        case .moveTo: present(.moveTo)
        case .copyPath: copyPaths(p.selection.isEmpty ? [p.root] : p.selected.map(\.url))
        case .select: p.selection = IndexSet(integersIn: 0..<p.rows.count)
        case .search: searchField?.begin()
        case .quickOpen, .searchMac:
            if a == .quickOpen && paletteVisible && palette.picker != nil {
                palette.dismiss()
            } else {
                palette.show(.quickOpen, query: p.query, scope: .mac)
            }
        case .save: saveSearch()
        case .flat: if p.flat { p.clearSearch() } else { p.go(p.root, query: p.query, flat: true) }
        case .hidden: toggleHidden()
        case .list: p.grid = false
        case .grid: p.grid = true
        case .sidebar: sidebar.toggle()
        case .inspector: if inspectorFits { inspector.toggle() }
        case .split: split(stacked: false)
        case .paneCommands: paneGuide.toggle()
        case .switchPane:
            if let other = page.other {
                activate(other)
                other.focus()
            }
        case .verticalTabs: verticalTabs.toggle()
        case .reopen: reopen()
        case .duplicateTab: duplicate(page)
        case .pinTab: toggleTabPin(page)
        case .newTabGroup: beginTabGroup(.tab(page.id))
        case .separateTabs: separateTabs(page)
        case .stack: split(stacked: true)
        case .swap: swapPanes()
        case .zoomPane: togglePaneZoom()
        case .copyAcross: sendToOther(move: false)
        case .moveAcross: sendToOther(move: true)
        case .compare: if page.visibleOther != nil { page.comparing.toggle() }
        case .resetColumns: p.resetColumns()
        case .calculate: p.autoSize.toggle()
        case .foldersFirst: p.foldersFirst.toggle()
        case .ai: inspect()
        case .console: toggleConsole()
        case .newConsole: startShell()
        case .photos: showPhotos()
        case .slideshow: showPhotos(autoplay: true)
        case .shelf: shelfVisible.toggle()
        case .collect: collect(p.selected.map(\.url))
        case .copyShelf: transferShelf(move: false)
        case .moveShelf: transferShelf(move: true)
        case .clearShelf: shelf.removeAll()
        case .settings: showSettings()
        case .customize: showSettings(.toolbar)
        case .shortcuts: showSettings(.shortcuts)
        case .status: preferences.statusBar.toggle()
        case .pathbar: preferences.pathBar.toggle()
        case .newWindow: newWindow()
        case .info: showInfo()
        case .tags: present(.tags)
        case .share: shareItems()
        case .compress: run(.compress(p.selected.map(\.url), p.root), "Compressing")
        case .alias: run(.aliases(p.selected.map(\.url)), "Creating aliases")
        case .original: showOriginal()
        case .package: if let item = p.firstSelected { p.go(.folder(item.id)) }
        case .systemPreview:
            if let reader { reader.systemPreview() } else { preview.showSelection(in: p) }
        case .viewOptions: showSettings(.browsing)
        case .computer: p.go(.folder("/Volumes"))
        case .utilities: p.go(.folder("/System/Applications/Utilities"))
        case .libraryFolder: p.go(home.appendingPathComponent("Library", isDirectory: true))
        case .icloudDrive: openCloudDrive()
        case .network: openFinderLocation("Network")
        case .airdrop: openFinderLocation("AirDrop")
        case .connect: present(.connect)
        case .recentFiles: openFinderLocation("Recents")
        case .closeOtherTabs: closeOthers(page)
        case .openWindow: if let item = p.firstSelected { newWindow(item.url) }
        case .selectInverse: p.selection = IndexSet(integersIn: p.rows.indices).subtracting(p.selection)
        case .columnsView: p.mode = .columns
        case .galleryView: p.mode = .gallery
        case .parentWindow: newWindow(p.root.deletingLastPathComponent())
        case .tabBar: preferences.showTabBar.toggle()
        case .toolBar: preferences.showTools.toggle()
        case .eject: if let drive = ejectTarget { eject(drive) }
        case .smart: createSmartFolder()
        case .clearHistory: recent = []
        case .redo: run(nil, "Redoing", redo: true)
        case .collapseFolders: p.collapseAll()
        case .copyQuotedPaths: copyPaths(p.selection.isEmpty ? [p.root] : p.selected.map(\.url), format: .shell)
        case .copyRelativePaths: copyPaths(p.selected.map(\.url), format: .relative(p.root))
        case .shelfPreview: preview.show(shelf)
        case .shelfPaths: copyPaths(shelf)
        case .shelfAlias: run(.aliases(shelf, into: p.root), "Creating aliases")
        case .reload:
            TagBadges.shared.invalidate(paths: [p.root.path])
            p.reload(invalidate: true)
            volumeRevision &+= 1
        case .palette: present(.command)
        case .jump: present(.jump)
        case .pin: togglePin(pinURL)
        case .up: p.up()
        case .back: p.back()
        case .forward: p.forward()
        case .homeFolder: p.go(home)
        case .downloads: p.go(home.appendingPathComponent("Downloads", isDirectory: true))
        case .desktop: p.go(home.appendingPathComponent("Desktop", isDirectory: true))
        case .documents: p.go(home.appendingPathComponent("Documents", isDirectory: true))
        case .apps: p.go(.folder("/Applications"))
        }
    }

    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ actions: [Action]) {
            if menu.items.count > 0 { menu.addItem(.separator()) }
            for a in actions where enabled(a) {
                let item = BlockItem(label(a), symbol: a.symbol) { [weak self] in self?.perform(a) }
                menu.addItem(item)
            }
        }
        if pane.selection.isEmpty {
            add([.folder, .file, .paste, .copyShelf, .moveShelf])
            add([.info, .pin, .copyPath, .console, .terminal, .ai, .reveal])
            add([.hidden, .flat, .viewOptions, .reload])
        } else {
            add([.open, .openTab, .openWindow, .openSide, .openBelow, .package, .preview])
            if pane.selection.count <= 48 {
                let folders = pane.selected.filter(\.isDirectory).map(\.url)
                if !folders.isEmpty && folders.count == pane.selection.count {
                    menu.addItem(
                        BlockItem("Open in New Tab Group…", symbol: Action.newTabGroup.symbol) { [weak self] in
                            self?.beginTabGroup(.folders(folders))
                        })
                }
            }
            if let first = pane.firstSelected, Icons.isImage(first) { add([.photos, .slideshow]) }
            if pane.selection.count == 1, let item = pane.firstSelected {
                if item.isDirectory {
                    add([.pin])
                    menu.addItem(FolderTransfers(w: self, folder: item.url).menuItem())
                    menu.addItem(
                        BlockItem("Open in Terminal Panel", symbol: "rectangle.bottomthird.inset.filled") {
                            [weak self] in
                            self?.terminalHere(item.url)
                        })
                    menu.addItem(
                        BlockItem(label(.terminal), symbol: "terminal") { [weak self] in
                            self?.openTerminal(at: item.url)
                        })
                    menu.addItem(
                        BlockItem(label(.ai), symbol: "sparkles") { [weak self] in
                            self?.inspect(in: item.url)
                        })
                } else {
                    let appMenu = NSMenu()
                    for app in NSWorkspace.shared.urlsForApplications(toOpen: item.url) {
                        let option = BlockItem(app.deletingPathExtension().lastPathComponent) {
                            NSWorkspace.shared.open(
                                [item.url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                        }
                        appMenu.addItem(option)
                    }
                    if appMenu.items.count > 0 {
                        let option = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
                        option.submenu = appMenu
                        menu.addItem(option)
                    }
                }
            }
            if let item = pane.firstSelected, pane.selection.count == 1,
                item.isLink
                    || (!item.isDirectory
                        && (try? item.url.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile) == true)
            {
                add([.original])
            }
            add([.info, .tags, .share])
            add([.group, .rename, .duplicate, .alias, .compress])
            add([
                .cut, .copy, NSEvent.modifierFlags.contains(.option) ? .copyQuotedPaths : .copyPath, .collect, .moveTo,
                .copyTo,
            ])
            if let other = page.visibleOther {
                let urls = pane.selected.map(\.url)
                let folder = other.root
                menu.addItem(
                    BlockItem("Copy to “\(folder.displayName)”", symbol: "rectangle.split.2x1") { [weak self] in
                        self?.drop(urls, into: folder, move: false)
                    })
                menu.addItem(
                    BlockItem("Move to “\(folder.displayName)”", symbol: "arrow.right") { [weak self] in
                        self?.drop(urls, into: folder, move: true)
                    })
            }
            add([.reveal, .trash])
        }
        return menu
    }
}

final class BlockItem: NSMenuItem {
    var block: () -> Void
    init(_ title: String, symbol: String? = nil, block: @escaping () -> Void) {
        self.block = block
        super.init(title: title, action: #selector(invoke), keyEquivalent: "")
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc func invoke() { block() }
}
