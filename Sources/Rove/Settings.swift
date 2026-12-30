import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsPage: String, CaseIterable {
    case general = "General"
    case appearance = "Appearance"
    case sidebar = "Sidebar"
    case toolbar = "Toolbar"
    case browsing = "Browsing"
    case terminal = "Terminal"
    case shortcuts = "Shortcuts"
    case advanced = "Advanced"

    var id: NSToolbarItem.Identifier { .init(rawValue) }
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

/// A single, reusable native Preferences window. The selected pane follows
/// the browser that opened it, including its current sort and column choices.
@MainActor final class SettingsController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {
    private static var current: SettingsController?
    private weak var browser: Workspace?
    private var page: SettingsPage = .general
    static func show(_ w: Workspace, page: SettingsPage?) {
        let controller = current ?? SettingsController()
        current = controller
        let changed = controller.browser !== w
        controller.browser = w
        if changed || page != nil { controller.select(page ?? controller.page) }
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    static func replaceBrowser(_ previous: Workspace, with next: Workspace) {
        guard let current, current.browser === previous else { return }
        current.browser = next
        current.select(current.page)
    }

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 508),
            styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        super.init(window: window)
        window.isRestorable = false
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.toolbarStyle = .preference
        let toolbar = NSToolbar(identifier: "RoveSettings")
        toolbar.displayMode = .iconAndLabel
        toolbar.delegate = self
        window.toolbar = toolbar
        window.setContentSize(NSSize(width: 720, height: 508))
        window.center()
        if let saved = defaults.string(forKey: "settingsPage"), let savedPage = SettingsPage(rawValue: saved) {
            page = savedPage
        }
    }
    required init?(coder: NSCoder) { nil }

    func windowWillClose(_ notification: Notification) {
        if Self.current === self { Self.current = nil }
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsPage.allCases.map(\.id)
    }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }
    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let pane = SettingsPage(rawValue: id.rawValue) else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.rawValue)
        item.label = pane.rawValue
        item.toolTip = pane.help
        item.target = self
        item.action = #selector(choose(_:))
        return item
    }
    @objc private func choose(_ item: NSToolbarItem) {
        if let value = SettingsPage(rawValue: item.itemIdentifier.rawValue) { select(value) }
    }
    private func select(_ page: SettingsPage) {
        guard let window, let browser else { return }
        self.page = page
        defaults.set(page.rawValue, forKey: "settingsPage")
        window.toolbar?.selectedItemIdentifier = page.id
        window.title = page.rawValue
        let view = NSHostingView(rootView: SettingsView(w: browser, page: page, prefs: browser.preferences))
        view.sizingOptions = []
        view.autoresizingMask = [.width, .height]
        view.frame = NSRect(origin: .zero, size: NSSize(width: 720, height: 508))
        window.contentView = view
    }
}

struct SettingsView: View {
    @Bindable var w: Workspace
    let page: SettingsPage
    @Bindable var prefs: Preferences

    var body: some View {
        Group {
            switch page {
            case .general: general
            case .appearance: appearance
            case .sidebar: sidebar
            case .browsing: BrowsingSettings(w: w, pane: w.pane, prefs: prefs)
            case .terminal: TerminalSettings(catalog: w.catalog, prefs: prefs)
            case .toolbar: ToolbarSettings(w: w, prefs: prefs)
            case .shortcuts: ShortcutGuide(prefs: prefs)
            case .advanced: advanced
            }
        }.formStyle(.grouped).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var advanced: some View {
        Form {
            Section("Folder behavior") {
                Toggle("Open folders in new tabs", isOn: $prefs.foldersInTabs)
                Toggle("Browse packages as folders when opening them", isOn: $prefs.browsePackages)
                Toggle("Remember each folder’s view, sort order and columns", isOn: $prefs.rememberFolderViews)
                if prefs.rememberFolderViews {
                    HStack {
                        Text("Saved \(prefs.folderViews.count) of \(Preferences.viewLimit) custom views on this Mac.")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Clear Views") { prefs.clearFolderViews() }.disabled(prefs.folderViews.isEmpty)
                    }
                }
            }
            Section("Dragging files") {
                Toggle("Open folders when I hover over them while dragging", isOn: $prefs.springLoading)
                Picker("Between Rove folders", selection: $prefs.copyOnDrag) {
                    Text("Move").tag(false)
                    Text("Copy").tag(true)
                }.pickerStyle(.segmented)
                Text(
                    "Hold ⌥ to copy, ⌘ to move or ⌥⌘ to make an alias. Drops on tabs and sidebar folders copy by default, as do files from other apps."
                )
                .foregroundStyle(.secondary)
            }
            Section("Previews") {
                Toggle("Prepare selected folders in the inspector", isOn: $prefs.preloadFolders)
                Text(
                    "Reuse the inspector’s scan to open a local folder faster. Rove keeps up to six listings in memory."
                )
                .foregroundStyle(.secondary)
                Toggle("Preload nearby photos", isOn: $prefs.preloadPhotos)
                Text(
                    "Rove reads nearby images in the background. Turn this off to reduce disk activity on slower drives."
                )
                .foregroundStyle(.secondary)
            }
        }
    }

    private var general: some View {
        Form {
            Section("On launch") {
                Picker("Open", selection: $prefs.startup) {
                    ForEach(Startup.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                if prefs.startup == .custom {
                    HStack {
                        Image(systemName: "folder").foregroundStyle(.secondary)
                        Text(URL.folder(prefs.startPath).compactPath).truncationMode(.middle).lineLimit(1)
                        Spacer()
                        Button("Choose…") { chooseFolder() }
                    }
                }
                Toggle("Keep Rove ready after closing the last window", isOn: $prefs.keepReady)
                    .help("Reopen quickly from the Dock. Press ⌘Q to quit completely.")
            }
            FolderHandlerSettings(prefs: prefs)
            Section("Transfer shelf") {
                Toggle("Show shelf in this window", isOn: $w.shelfVisible)
                Toggle(
                    "Keep shelf items across launches",
                    isOn: Binding(
                        get: { prefs.rememberShelf },
                        set: {
                            prefs.rememberShelf = $0
                            w.library.saveShelf()
                        }))
                HStack {
                    Text("The shelf stores paths. Clearing it leaves your files in place.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear Shelf") { w.shelf.removeAll() }.disabled(w.shelf.isEmpty)
                }
            }
            Section("History") {
                Toggle(
                    "Remember recent folders",
                    isOn: Binding(
                        get: { prefs.rememberRecent },
                        set: {
                            prefs.rememberRecent = $0
                            if !$0 { w.recent = [] }
                        }))
                HStack {
                    Text("Recent folders appear in the sidebar and command palette.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear History") { w.recent = [] }.disabled(w.recent.isEmpty)
                }
            }
        }
    }
    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "Choose"
        panel.directoryURL = URL.folder(prefs.startPath)
        guard let window = NSApp.keyWindow else { return }
        panel.beginSheetModal(for: window) { answer in
            if answer == .OK, let url = panel.url { prefs.startPath = url.path }
        }
    }
    private var appearance: some View {
        Form {
            Section("Window") {
                Picker("Style", selection: $prefs.style) {
                    ForEach(WindowStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).disabled(!WindowStyle.supported)
                if !WindowStyle.supported {
                    Text("Liquid Glass requires macOS 26 or later.").foregroundStyle(.secondary)
                }
                Picker("Appearance", selection: $prefs.appearance) {
                    ForEach(AppearanceMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                Picker("Row spacing", selection: $prefs.density) {
                    ForEach(Density.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
            }
            Section("Navigation") {
                Toggle("Show tab bar", isOn: $prefs.showTabBar)
                Toggle("Show toolbar buttons", isOn: $prefs.showTools)
                Toggle("Show path bar", isOn: $prefs.pathBar)
                Toggle("Show status bar", isOn: $prefs.statusBar)
                Toggle("Show inspector in this window", isOn: $w.inspector)
                if !w.inspectorFits, let reason = w.toolDetail(.inspector) {
                    Text(reason).foregroundStyle(.secondary)
                }
                Picker("Tab icons", selection: $prefs.tabIcons) {
                    ForEach(TabIconStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Toggle("Use VS Code icons for supported files and folders", isOn: $prefs.themedIcons)
            }
        }
    }

    private var sidebar: some View {
        Form {
            Section("Tabs") {
                Toggle("Use vertical tabs in this window", isOn: $w.verticalTabs)
                Picker("Show tabs", selection: $prefs.verticalPosition) {
                    ForEach(VerticalPosition.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            Section("Sidebar") {
                Toggle("Show sidebar in this window", isOn: $w.sidebar)
                Toggle("Show storage space", isOn: $prefs.showStorage)
                Toggle("Show Finder tags", isOn: $prefs.showTags)
                if prefs.showTags {
                    HStack {
                        Text("Use + to pin a tag. ⌃1–7 toggle the first seven favorites.").foregroundStyle(.secondary)
                        Spacer()
                        Button("Reset Tags in Sidebar") { prefs.sidebarTags = nil }.disabled(prefs.sidebarTags == nil)
                    }
                }
                Toggle("Show recent folders", isOn: $prefs.showRecent).disabled(!prefs.rememberRecent)
                if !prefs.rememberRecent {
                    Text("Turn on “Remember recent folders” in General to enable this section.").foregroundStyle(
                        .secondary)
                } else if prefs.showRecent {
                    Stepper("Recent folders shown  \(prefs.recentCount)", value: $prefs.recentCount, in: 1...20)
                }
            }
            Section("Favorites") {
                LazyVGrid(
                    columns: [.init(.flexible()), .init(.flexible()), .init(.flexible())], alignment: .leading,
                    spacing: 12
                ) {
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
                                })
                        ) { Label(place.name, systemImage: place.symbol) }.toggleStyle(.checkbox)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding(.vertical, 4)
            }
        }
    }
}

private struct BrowsingSettings: View {
    let w: Workspace
    @Bindable var pane: Pane
    @Bindable var prefs: Preferences
    var body: some View {
        Form {
            Section("Files and folders") {
                Toggle(
                    "Show hidden files",
                    isOn: Binding(get: { pane.hidden }, set: { if $0 != pane.hidden { w.toggleHidden() } }))
                Toggle("Hide filename extensions in the browser", isOn: $prefs.hideExtensions)
                Toggle("Open images in Rove’s photo viewer", isOn: $prefs.openPhotos)
                Toggle("Use system Quick Look for images on Space", isOn: $prefs.systemQuickLook)
                Toggle("Preview text, code and PDFs in Rove on Space", isOn: $prefs.previewDocuments)
                MarkdownPicker(prefs: prefs)
                Toggle("Show previews in icon view", isOn: $prefs.iconPreviews)
            }
            Section("Active pane and new tabs") {
                Toggle("Keep folders on top", isOn: $pane.foldersFirst)
                Toggle("Calculate folder sizes in the background", isOn: $pane.autoSize)
                Toggle("Show image thumbnails in lists", isOn: $pane.listThumbnails)
            }
            Section("List columns") {
                LazyVGrid(
                    columns: [.init(.flexible()), .init(.flexible()), .init(.flexible())], alignment: .leading,
                    spacing: 12
                ) {
                    ForEach(Order.columns, id: \.self) { field in
                        Toggle(
                            field.rawValue,
                            isOn: Binding(
                                get: { pane.columns.contains(field) },
                                set: { on in
                                    if on != pane.columns.contains(field) { pane.toggleColumn(field) }
                                })
                        ).toggleStyle(.checkbox).disabled(field == .name)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding(.vertical, 4)
                Button("Restore Default Columns") { pane.resetColumns() }
            }
        }
    }
}

private struct TerminalSettings: View {
    @Bindable var catalog: ToolCatalog
    @Bindable var prefs: Preferences
    var body: some View {
        Form {
            Section("Open in the current folder") {
                Picker("Terminal button", selection: $prefs.externalByDefault) {
                    Text("Integrated panel").tag(false)
                    Text("External app").tag(true)
                }.pickerStyle(.segmented)
                Picker("External terminal", selection: $catalog.preference) {
                    Text("Automatic · " + catalog.preferredTerminal.name).tag("")
                    ForEach(catalog.available) { app in Text(app.name).tag(app.id) }
                    if !catalog.preference.isEmpty
                        && !catalog.available.contains(where: { $0.id == catalog.preference })
                    {
                        Text("Unavailable").tag(catalog.preference)
                    }
                }
                Text("⌘J toggles the libghostty panel. ⌃⌘J opens a fresh terminal here. ⌥⌘J opens the external app.")
                    .foregroundStyle(.secondary)
            }
            Section("Local command-line tools") {
                ForEach(catalog.agents) { tool in
                    HStack {
                        Text(tool.name).fontWeight(.medium)
                        Spacer()
                        Text(URL(fileURLWithPath: tool.path).compactPath).font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary).truncationMode(.middle).lineLimit(1).help(tool.path)
                        if catalog.custom.contains(tool.path) {
                            Button("Remove") { catalog.remove(tool.path) }
                        }
                    }
                }
                HStack {
                    Button("Add CLI…") { catalog.addTool(NSApp.keyWindow) }
                    Button("Rescan") { catalog.refresh() }.disabled(catalog.scanning)
                    if catalog.scanning { ProgressView().controlSize(.small) }
                    Spacer()
                    Text("Choose a tool with ⇧⌘J. Each tool uses its own account and permissions.").foregroundStyle(
                        .secondary
                    ).font(.caption)
                }
            }
        }
    }
}

private struct ShortcutGuide: View {
    @Bindable var prefs: Preferences
    @State private var query = ""
    var body: some View {
        let rows = guide.filter {
            query.isEmpty || $0.0.localizedCaseInsensitiveContains(query)
                || $0.1.localizedCaseInsensitiveContains(query)
        }
        VStack(spacing: 12) {
            HStack {
                Picker("Shortcuts", selection: $prefs.finderKeys) {
                    Text("Rove").tag(false)
                    Text("Finder").tag(true)
                }.pickerStyle(.segmented).frame(width: 240)
                Spacer()
                TextField("Filter actions or keys", text: $query).textFieldStyle(.roundedBorder).frame(width: 225)
            }
            Text(
                prefs.finderKeys
                    ? "Return renames while browsing and opens search results. ⌘↓ opens the selection."
                    : "Type in the file list to search. Press Return to open a selection or ⌘K to find any command."
            )
            .frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows.indices, id: \.self) { i in
                        HStack {
                            Text(rows[i].0)
                            Spacer()
                            Text(rows[i].1).foregroundStyle(.secondary).monospaced()
                        }.padding(.horizontal, 12).frame(height: 32)
                            .background(i.isMultiple(of: 2) ? Color.primary.opacity(0.035) : .clear)
                    }
                    if rows.isEmpty { Text("No matching shortcuts").padding().foregroundStyle(.secondary) }
                }
            }.background(.background, in: RoundedRectangle(cornerRadius: 9))
        }.padding(20)
    }
    private var guide: [(String, String)] {
        var items = Action.allCases.map { action in
            let label: String =
                switch action {
                case .quickOpen: "Quick Open · This Mac"
                case .search: "Search this folder or its subfolders"
                default: action.rawValue
                }
            return (label, action.hint)
        }.filter { !$0.1.isEmpty }
        if !prefs.finderKeys { items.append(("Command palette", "⇧⌘P")) }
        items.append(("Quick Open · This Mac while browsing", "⌃P"))
        items += [
            ("Toggle a favorite Finder tag", "⌃1–7"), ("Remove all Finder tags", "⌃0"),
            ("Open selection", "⌘↓"), ("Rename selection", "F2"), ("Quick Look", "F3"), ("New folder", "F7"),
            ("Rename in a single pane", "F5"), ("Move between tabs", "⌃Tab / ⌃⇧Tab"),
            ("Expand or collapse a folder in List view", prefs.finderKeys ? "← / →" : "⌥← / ⌥→"),
            ("Copy a dragged item", "⌥ drag"), ("Move within Rove", "⌘ drag"), ("Create a Finder alias", "⌥⌘ drag"),
            ("Search names from the file list", "Type"), ("Clear search or dismiss", "Esc"),
            ("Search files in the palette", "⌘K   @"), ("Show only commands in the palette", "⌘K   >"),
            ("Quick Open or ⌘K · Preview file results", "↑ or ↓ then Space, or ⌃/"),
            ("Quick Open · Switch between This Mac, Here and Subfolders", "Tab / ⇧Tab"),
            ("Quick Open · Split right or below", "⌃V / ⌃X"),
            ("Pane · Split right or below", "⌃W   V / S"), ("Pane · Focus by direction", "⌃W   H J K L"),
            ("Pane · Grow or shrink", "⌃W   + / −"),
            ("Pane · Swap or equalize", "⌃W   X / ="), ("Pane · Keep only this pane", "⌃W   O"),
            ("Preview · Next or previous file", "J / K"), ("Preview · Find in text", "⌘F"),
            ("Preview · Previous or next PDF page", "← / →"),
            ("Photos · Play or pause", "P"), ("Photos · Toggle filmstrip", "T"),
            ("Photos · Rotate", "R"), ("Photos · Full screen", "F"), ("Photos · Shuffle", "S"),
        ]
        return items.sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }
}
