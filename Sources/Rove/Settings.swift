import AppKit
import SwiftUI

enum SettingsPage: String, CaseIterable {
    case general = "General"
    case appearance = "Appearance"
    case sidebar = "Sidebar"
    case toolbar = "Toolbar"
    case browsing = "Browsing"
    case terminal = "Terminal"
    case shortcuts = "Shortcuts"
    case advanced = "Advanced"

    var help: String {
        switch self {
        case .general: "Choose startup, folder opening and shelf behavior"
        case .appearance: "Choose Liquid Glass, Classic and window appearance"
        case .sidebar: "Choose which folders and sections appear"
        case .toolbar: "Arrange toolbar buttons and set tooltip timing"
        case .browsing: "Change previews, icons and file list settings"
        case .terminal: "Choose a terminal and manage AI assistants"
        case .shortcuts: "See keyboard shortcuts and switch to Finder keys"
        case .advanced: "Manage folder preferences and other advanced settings"
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "circle.lefthalf.filled"
        case .sidebar: "sidebar.left"
        case .toolbar: "menubar.rectangle"
        case .browsing: "folder"
        case .terminal: "terminal"
        case .shortcuts: "keyboard"
        case .advanced: "gearshape.2"
        }
    }
}

extension Workspace {
    func showSettings(_ page: SettingsPage? = nil) {
        SettingsController.show(self, page: page)
    }
}

final class SettingsWindow: NSWindow {
    weak var search: NSSearchField?
    weak var panel: SettingsPanel?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, attachedSheet == nil, let panel,
            event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command
        else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "f":
            if let search {
                makeFirstResponder(search)
                search.selectText(nil)
            }
        case "[": panel.back()
        case "]": panel.forward()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}

/// One settings window follows the browser it belongs to. Only replace its
/// detail host when ownership changes, never on a keystroke or page change.
@MainActor final class SettingsController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {
    private static var current: SettingsController?
    private weak var browser: Workspace?
    let panel: SettingsPanel
    private let split = NSSplitViewController()
    private let history = NSToolbarItemGroup(itemIdentifier: .init("settings.history"))
    private let sidebar: NSHostingController<SettingsSidebar>
    private let detail: NSHostingController<SettingsView>

    static func show(_ w: Workspace, page: SettingsPage?) {
        let controller = current ?? SettingsController(w)
        current = controller
        if controller.browser !== w { controller.use(w) }
        if let page { controller.panel.show(page) }
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    static func replaceBrowser(_ previous: Workspace, with next: Workspace) {
        guard let current, current.browser === previous else { return }
        current.use(next)
    }

    private func use(_ next: Workspace) {
        browser = next
        sidebar.rootView = SettingsSidebar(panel: panel, prefs: next.preferences)
        detail.rootView = SettingsView(w: next, panel: panel, prefs: next.preferences)
    }

    init(_ w: Workspace) {
        let initial = defaults.string(forKey: "settingsPage").flatMap(SettingsPage.init(rawValue:)) ?? .general
        let model = SettingsPanel(page: initial)
        browser = w
        panel = model
        sidebar = NSHostingController(rootView: SettingsSidebar(panel: model, prefs: w.preferences))
        detail = NSHostingController(rootView: SettingsView(w: w, panel: model, prefs: w.preferences))
        let size = NSSize(width: 740, height: 520)
        let window = SettingsWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        super.init(window: window)
        window.isRestorable = false
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.panel = panel
        window.titlebarSeparatorStyle = .none
        window.toolbarStyle = .unified
        window.backgroundColor = NSColor(SettingsColors.canvas)
        window.contentMinSize = NSSize(width: 692, height: 484)
        window.contentMaxSize = NSSize(width: 1040, height: 1100)
        sidebar.sizingOptions = []
        detail.sizingOptions = []
        split.splitView.isVertical = true
        split.splitView.dividerStyle = .thin
        let column = NSSplitViewItem(sidebarWithViewController: sidebar)
        column.minimumThickness = 194
        column.maximumThickness = 238
        column.preferredThicknessFraction = 215 / size.width
        column.canCollapse = false
        column.titlebarSeparatorStyle = .none
        let content = NSSplitViewItem(viewController: detail)
        content.minimumThickness = 464
        content.titlebarSeparatorStyle = .none
        split.addSplitViewItem(column)
        split.addSplitViewItem(content)
        window.contentViewController = split

        history.isNavigational = true
        history.label = "Settings history"
        history.selectionMode = .momentary
        history.controlRepresentation = .expanded
        history.subitems = [
            historyItem("Back", symbol: "chevron.left", shortcut: "⌘[", action: #selector(back)),
            historyItem("Forward", symbol: "chevron.right", shortcut: "⌘]", action: #selector(forward)),
        ]
        let toolbar = NSToolbar(identifier: "RoveSettings")
        toolbar.displayMode = .iconOnly
        toolbar.delegate = self
        window.toolbar = toolbar
        window.setContentSize(size)
        window.center()
        split.splitView.setPosition(215, ofDividerAt: 0)
        if defaults === UserDefaults.standard { window.setFrameAutosaveName("Rove Settings") }
        panel.onNavigate = { [weak self] in self?.updatePage() }
        updatePage()
    }

    required init?(coder: NSCoder) { nil }

    private func historyItem(_ title: String, symbol: String, shortcut: String, action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: .init(title))
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        item.toolTip = "\(title) (\(shortcut))"
        item.isBordered = true
        item.autovalidates = false
        item.target = self
        item.action = action
        return item
    }

    @objc private func back() { panel.back() }
    @objc private func forward() { panel.forward() }

    private func updatePage() {
        guard let window else { return }
        if let search = (window as? SettingsWindow)?.search, let editor = search.currentEditor(),
            window.firstResponder === editor
        {
            window.makeFirstResponder(nil)
        }
        let nav = panel.navigation
        if window.title != nav.page.rawValue {
            window.title = nav.page.rawValue
            defaults.set(nav.page.rawValue, forKey: "settingsPage")
        }
        history.subitems[0].isEnabled = nav.canGoBack
        history.subitems[1].isEnabled = nav.canGoForward
    }

    func windowWillClose(_ notification: Notification) {
        if Self.current === self { Self.current = nil }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.sidebarTrackingSeparator, history.itemIdentifier, .flexibleSpace]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        if id == .sidebarTrackingSeparator {
            return NSTrackingSeparatorToolbarItem(identifier: id, splitView: split.splitView, dividerIndex: 0)
        }
        return id == history.itemIdentifier ? history : nil
    }
}

struct SettingsView: View {
    @Bindable var w: Workspace
    let panel: SettingsPanel
    @Bindable var prefs: Preferences

    var body: some View {
        Group {
            if panel.navigation.page == .shortcuts {
                ShortcutGuide(prefs: prefs, initialQuery: panel.navigation.shortcutFilter)
                    .id(panel.revision)
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            switch panel.navigation.page {
                            case .general: general
                            case .appearance: appearance
                            case .sidebar: sidebar
                            case .browsing: BrowsingSettings(w: w, pane: w.pane, prefs: prefs)
                            case .terminal: TerminalSettings(catalog: w.catalog, prefs: prefs)
                            case .toolbar: ToolbarSettings(w: w, prefs: prefs)
                            case .advanced: advanced
                            case .shortcuts: EmptyView()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                        .id("top")
                    }
                    .task(id: panel.revision) {
                        guard !Task.isCancelled else { return }
                        if let section = panel.navigation.section {
                            reader.scrollTo(section, anchor: .top)
                        } else {
                            reader.scrollTo("top", anchor: .top)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SettingsColors.canvas.ignoresSafeArea())
        .environment(\.settingsTarget, panel.navigation.section)
    }

    @ViewBuilder private var general: some View {
        SettingsBlock(.startup) {
            SettingsRow(.startup) {
                Picker(SettingsField.startup.rawValue, selection: $prefs.startup) {
                    ForEach(Startup.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.fixedSize()
            }
            if prefs.startup == .custom {
                SettingsRule()
                HStack {
                    Image(systemName: "folder.fill").foregroundStyle(Color.tint)
                    Text(URL.folder(prefs.startPath).compactPath)
                        .truncationMode(.middle).lineLimit(1).help(prefs.startPath)
                    Spacer()
                    Button("Choose…") { chooseFolder() }
                }.frame(minHeight: 38)
            }
            SettingsRule()
            SettingsSwitch(
                .keepReady,
                "Reopen faster from the Dock. Press ⌘Q to quit.",
                isOn: $prefs.keepReady)
        }
        FolderHandlerSettings(prefs: prefs)
        SettingsBlock(.shelf) {
            SettingsSwitch(.shelf, isOn: $w.shelfVisible)
            SettingsRule()
            SettingsSwitch(
                .rememberShelf,
                isOn: Binding(
                    get: { prefs.rememberShelf },
                    set: {
                        prefs.rememberShelf = $0
                        w.library.saveShelf()
                    }))
            SettingsRule()
            SettingsRow(.shelfItems, "Clearing the shelf leaves your files in place.") {
                Button("Clear Shelf") { w.shelf.removeAll() }.disabled(w.shelf.isEmpty)
            }
        }
        SettingsBlock(.history) {
            SettingsSwitch(
                .rememberRecent, "Show them in the sidebar and command palette.",
                isOn: Binding(
                    get: { prefs.rememberRecent },
                    set: {
                        prefs.rememberRecent = $0
                        if !$0 { w.recent = [] }
                    }))
            SettingsRule()
            SettingsRow(.recentFolders) {
                Button("Clear History") { w.recent = [] }.disabled(w.recent.isEmpty)
            }
        }
    }

    private func chooseFolder() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.prompt = "Choose"
        picker.directoryURL = URL.folder(prefs.startPath)
        guard let window = NSApp.keyWindow else { return }
        picker.beginSheetModal(for: window) { answer in
            if answer == .OK, let url = picker.url { prefs.startPath = url.path }
        }
    }

    @ViewBuilder private var appearance: some View {
        SettingsBlock(.theme) {
            AppearanceChoices(prefs: prefs).padding(.vertical, 12)
            SettingsRule()
            SettingsRow(.material, WindowStyle.supported ? nil : "Liquid Glass requires macOS 26.") {
                Picker(SettingsField.material.rawValue, selection: $prefs.style) {
                    ForEach(WindowStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).frame(width: 220).disabled(!WindowStyle.supported)
            }
        }
        SettingsBlock(.density) {
            SettingsRow(.listRows, "\(Int(prefs.density.height)) pt") {
                Picker("Row spacing", selection: $prefs.density) {
                    ForEach(Density.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).frame(width: 266)
            }
        }
        SettingsBlock(.navigation) {
            SettingsSwitch(.tabBar, isOn: $prefs.showTabBar)
            SettingsRule()
            SettingsSwitch(.toolbarButtons, isOn: $prefs.showTools)
            SettingsRule()
            SettingsSwitch(.pathBar, isOn: $prefs.pathBar)
            SettingsRule()
            SettingsSwitch(.statusBar, isOn: $prefs.statusBar)
            SettingsRule()
            SettingsSwitch(
                .inspector,
                w.inspectorFits ? nil : w.toolDetail(.inspector), isOn: $w.inspector)
            SettingsRule()
            SettingsRow(.tabIcons) {
                Picker(SettingsField.tabIcons.rawValue, selection: $prefs.tabIcons) {
                    ForEach(TabIconStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.fixedSize()
            }
            SettingsRule()
            SettingsSwitch(.themedIcons, isOn: $prefs.themedIcons)
        }
    }

    @ViewBuilder private var sidebar: some View {
        SettingsBlock(.tabs) {
            SettingsSwitch(.verticalTabs, isOn: $w.verticalTabs)
            SettingsRule()
            SettingsRow(.tabPosition) {
                Picker(SettingsField.tabPosition.rawValue, selection: $prefs.verticalPosition) {
                    ForEach(VerticalPosition.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.fixedSize()
            }
        }
        SettingsBlock(.locations) {
            SettingsSwitch(.sidebar, isOn: $w.sidebar)
            SettingsRule()
            SettingsSwitch(.storage, isOn: $prefs.showStorage)
            SettingsRule()
            SettingsSwitch(.finderTags, isOn: $prefs.showTags)
            if prefs.showTags {
                SettingsRule()
                SettingsRow(.favoriteTags, "Use + to pin a tag. ⌃1–7 toggle the first seven.") {
                    Button("Reset Tags in Sidebar") { prefs.sidebarTags = nil }
                        .disabled(prefs.sidebarTags == nil)
                }
            }
            SettingsRule()
            SettingsSwitch(
                .showRecent,
                prefs.rememberRecent ? nil : "Enable “Remember recent folders” in General first.",
                isOn: $prefs.showRecent
            )
            .disabled(!prefs.rememberRecent)
            if prefs.rememberRecent && prefs.showRecent {
                SettingsRule()
                SettingsRow(.recentCount) {
                    HStack(spacing: 8) {
                        Text("\(prefs.recentCount)").monospacedDigit()
                        Stepper("Recent folders shown", value: $prefs.recentCount, in: 1...20)
                            .accessibilityValue("\(prefs.recentCount)")
                    }.fixedSize()
                }
            }
        }
        SettingsBlock(.favorites) {
            LazyVGrid(columns: [.init(.adaptive(minimum: 124), alignment: .leading)], alignment: .leading, spacing: 12)
            {
                ForEach(favorites) { place in
                    Toggle(
                        isOn: Binding(
                            get: { !prefs.hiddenPlaces.contains(place.name) },
                            set: { on in
                                if on {
                                    prefs.hiddenPlaces.remove(place.name)
                                } else {
                                    prefs.hiddenPlaces.insert(place.name)
                                }
                            }
                        )
                    ) { Label(place.name, systemImage: place.symbol) }
                    .toggleStyle(.checkbox)
                }
            }.padding(.vertical, 13)
        }
    }

    @ViewBuilder private var advanced: some View {
        SettingsBlock(.folderViews) {
            SettingsSwitch(.foldersInTabs, isOn: $prefs.foldersInTabs)
            SettingsRule()
            SettingsSwitch(.browsePackages, isOn: $prefs.browsePackages)
            SettingsRule()
            SettingsSwitch(.rememberViews, isOn: $prefs.rememberFolderViews)
            if prefs.rememberFolderViews {
                SettingsRule()
                SettingsRow(.savedViews, "\(prefs.folderViews.count) of \(Preferences.viewLimit) on this Mac") {
                    Button("Clear Views") { prefs.clearFolderViews() }.disabled(prefs.folderViews.isEmpty)
                }
            }
        }
        VStack(alignment: .leading, spacing: 7) {
            SettingsBlock(.dragging) {
                SettingsSwitch(.springLoading, isOn: $prefs.springLoading)
                SettingsRule()
                SettingsRow(.dropBehavior) {
                    Picker(SettingsField.dropBehavior.rawValue, selection: $prefs.copyOnDrag) {
                        Text("Move").tag(false)
                        Text("Copy").tag(true)
                    }.pickerStyle(.segmented).frame(width: 175)
                }
            }
            SettingsFooter(
                "Hold ⌥ to copy, ⌘ to move or ⌥⌘ to make an alias. Drops on tabs and sidebar folders copy by default, as do files from other apps."
            )
        }
        SettingsBlock(.performance) {
            SettingsSwitch(
                .preloadFolders,
                "Reuse up to six folder listings in memory to open them faster.", isOn: $prefs.preloadFolders)
            SettingsRule()
            SettingsSwitch(
                .preloadPhotos,
                "Turn this off to reduce disk activity on slower drives.", isOn: $prefs.preloadPhotos)
        }
    }
}

private struct BrowsingSettings: View {
    let w: Workspace
    @Bindable var pane: Pane
    @Bindable var prefs: Preferences

    var body: some View {
        SettingsBlock(.files) {
            SettingsSwitch(
                .hidden, "Press ⇧⌘. in the browser to toggle hidden files.",
                isOn:
                    Binding(get: { pane.hidden }, set: { if $0 != pane.hidden { w.toggleHidden() } }))
            SettingsRule()
            SettingsSwitch(.hideExtensions, isOn: $prefs.hideExtensions)
        }
        SettingsBlock(.previews) {
            SettingsSwitch(.openPhotos, isOn: $prefs.openPhotos)
            SettingsRule()
            SettingsSwitch(.systemQuickLook, isOn: $prefs.systemQuickLook)
            SettingsRule()
            SettingsSwitch(.previewDocuments, isOn: $prefs.previewDocuments)
            SettingsRule()
            SettingsRow(.markdown) {
                MarkdownPicker(prefs: prefs).frame(width: 188)
            }
            SettingsRule()
            SettingsSwitch(.iconPreviews, isOn: $prefs.iconPreviews)
        }
        SettingsBlock(.listing) {
            SettingsSwitch(.foldersFirst, isOn: $pane.foldersFirst)
            SettingsRule()
            SettingsSwitch(.autoSize, isOn: $pane.autoSize)
            SettingsRule()
            SettingsSwitch(.listThumbnails, isOn: $pane.listThumbnails)
        }
        SettingsBlock(.columns) {
            LazyVGrid(columns: [.init(.adaptive(minimum: 126), alignment: .leading)], alignment: .leading, spacing: 12)
            {
                ForEach(Order.columns, id: \.self) { field in
                    Toggle(
                        field.rawValue,
                        isOn: Binding(
                            get: { pane.columns.contains(field) },
                            set: { on in
                                if on != pane.columns.contains(field) { pane.toggleColumn(field) }
                            }
                        )
                    ).toggleStyle(.checkbox).disabled(field == .name)
                }
            }.padding(.vertical, 13)
            SettingsRule()
            Button("Restore Default Columns") { pane.resetColumns() }
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .trailing)
        }
    }
}

private struct TerminalSettings: View {
    @Bindable var catalog: ToolCatalog
    @Bindable var prefs: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            SettingsBlock(.terminal) {
                SettingsRow(.terminalButton) {
                    Picker(SettingsField.terminalButton.rawValue, selection: $prefs.externalByDefault) {
                        Text("Integrated panel").tag(false)
                        Text("External app").tag(true)
                    }.pickerStyle(.segmented).frame(width: 238)
                }
                SettingsRule()
                SettingsRow(.externalTerminal) {
                    Picker(SettingsField.externalTerminal.rawValue, selection: $catalog.preference) {
                        Text("Automatic · " + catalog.automaticTerminal.name).tag("")
                        ForEach(catalog.available) { app in Text(app.name).tag(app.id) }
                        if !catalog.preference.isEmpty
                            && !catalog.available.contains(where: { $0.id == catalog.preference })
                        {
                            Text("Unavailable").tag(catalog.preference)
                        }
                    }.fixedSize()
                }
            }
            SettingsFooter(
                "⌘J toggles the integrated terminal. ⌃⌘J opens a fresh terminal here. ⌥⌘J opens the external app.")
        }
        VStack(alignment: .leading, spacing: 7) {
            SettingsBlock(.tools) {
                if catalog.agents.isEmpty {
                    SettingsCaption(
                        title: catalog.scanning ? "Looking for tools…" : "No tools found",
                        detail: "Add an installed command-line tool or rescan your Mac."
                    )
                    .padding(.vertical, 10)
                    SettingsRule()
                }
                ForEach(catalog.agents) { tool in
                    HStack(spacing: 10) {
                        Image(systemName: "terminal").foregroundStyle(Color.muted)
                            .accessibilityHidden(true)
                        Text(tool.name).fontWeight(.medium)
                        Spacer(minLength: 0)
                        Text(URL(fileURLWithPath: tool.path).compactPath)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Color.muted).truncationMode(.middle).lineLimit(1).help(tool.path)
                            .layoutPriority(-1)
                        if catalog.custom.contains(tool.path) {
                            Button("Remove") { catalog.remove(tool.path) }
                                .accessibilityLabel("Remove " + tool.name)
                                .help("Remove " + tool.name + " from Rove")
                        }
                    }.frame(minHeight: 38)
                    SettingsRule()
                }
                HStack(spacing: 8) {
                    if catalog.scanning { ProgressView().controlSize(.small).accessibilityLabel("Looking for tools") }
                    Spacer()
                    Button("Rescan") { catalog.refresh() }.disabled(catalog.scanning)
                    Button("Add CLI…") { catalog.addTool(NSApp.keyWindow) }
                }.frame(minHeight: 40)
            }
            SettingsFooter(
                "Press ⇧⌘J to run a tool in the current folder. Each tool uses its own account and permissions.")
        }
    }
}
