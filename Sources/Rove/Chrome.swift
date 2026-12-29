import RoveCore
import SwiftUI

extension Page {
    fileprivate var showsBothFolders: Bool { right != nil && left.root != right?.root }
}

struct TabStrip: View {
    let w: Workspace
    let placement: BrowserToolbar.Placement
    private var glass: Bool { placement.glass }
    @State private var searchFocused = false
    @State private var filters = false
    var body: some View {
        GeometryReader { geo in
            bar(width: geo.size.width)
        }
        .environment(\.roveGlass, glass)
        .foregroundStyle(Color.ink).tint(Color.tint)
        .ignoresSafeArea()
    }

    private func bar(width: CGFloat) -> some View {
        let lead = placement.leading
        let searchWidth = min(260, max(188, width - lead - 216))
        return HStack(spacing: 6) {
            Tool(
                "sidebar.left", w.label(.sidebar), detail: w.toolDetail(.sidebar), shortcut: Action.sidebar.hint,
                size: 15
            ) {
                w.sidebar.toggle()
            }
            .padding(.trailing, w.sidebar ? 24 : 0)
            .frame(width: lead, alignment: .trailing)
            if !w.preferences.showTabBar || (w.verticalTabs && w.sidebar) {
                Text(w.page.tabTitle).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    .padding(.leading, 7)
                Spacer(minLength: 4)
            } else {
                tabs
            }
            searchBox(width: searchWidth).padding(.trailing, 6)
        }.frame(height: 42)
            .contextMenu {
                Button(w.label(.verticalTabs)) { w.perform(.verticalTabs) }
                Button(w.label(.tabBar)) { w.perform(.tabBar) }
                Button(w.label(.toolBar)) { w.perform(.toolBar) }
                Button("Customize Toolbar…") { w.showSettings(.toolbar) }
            }
    }

    private var tabs: some View {
        GeometryReader { area in
            let available = max(0, area.size.width - 34)
            let normal = min(available, 168)
            let wide = min(available, 252)
            let total = w.tabs.reduce(CGFloat.zero) { length, tab in
                length + (length == 0 ? 0 : 4) + (tab.showsBothFolders ? wide : normal)
            }
            HStack(spacing: 4) {
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        GlassGroup {
                            HStack(spacing: 4) {
                                ForEach(w.tabs) { tab in
                                    TabChip(w: w, tab: tab)
                                        .frame(width: tab.showsBothFolders ? wide : normal).id(tab.id)
                                }
                            }.frame(height: 42)
                        }
                    }
                    .frame(width: min(available, total), height: 42)
                    .clipped()
                    .scrollIndicators(.never).onChange(of: w.currentID, initial: true) { _, id in
                        if let id { reader.scrollTo(id) }
                    }
                }
                Tool("plus", "New Tab", detail: "Open a new tab", shortcut: Action.tab.hint, size: 14) {
                    w.newTab()
                }
            }.frame(maxHeight: .infinity)
        }
    }

    private func searchBox(width: CGFloat) -> some View {
        let p = w.pane
        let radius: CGFloat = glass ? 16 : 9
        return HStack(spacing: 5) {
            Button {
                w.searchField?.begin()
            } label: {
                Image(systemName: "magnifyingglass").foregroundStyle(searchFocused ? Color.tint : Color.muted)
                    .font(.system(size: 13, weight: .medium)).frame(width: 21, height: 28)
            }.buttonStyle(Press(radius: 9)).toolHelp(
                "Search Current Folder", detail: "Search this folder", shortcut: Action.search.hint)
            SearchField(w: w, focused: $searchFocused).frame(maxWidth: .infinity).frame(height: 17)
            Group {
                if p.searching || !p.query.isEmpty {
                    Tool("xmark.circle.fill", "Clear Search", size: 13, width: 28) { p.clearSearch() }
                } else {
                    KeyCap(Action.search.hint)
                        .onTapGesture { w.searchField?.begin() }
                        .toolHelp("Search Current Folder", detail: "Search this folder", shortcut: Action.search.hint)
                        .accessibilityHidden(true)
                }
            }.frame(width: 28)
            Tool(
                "slider.horizontal.3", "Search Filters", detail: "Filter results by kind, date, size or content",
                active: filters, size: 13, width: 24
            ) { filters.toggle() }
            .popover(isPresented: $filters, arrowEdge: .bottom) {
                FilterPanel(p: p) {
                    filters = false
                    w.searchField?.begin()
                }
            }
        }.padding(.horizontal, 8).frame(width: width, height: 32)
            .navigationSurface(.primary.opacity(0.055), radius: radius)
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .circular).strokeBorder(
                    searchFocused ? Color.tint.opacity(0.84) : .primary.opacity(glass ? 0 : 0.09),
                    lineWidth: searchFocused ? 2 : 1
                )
                .allowsHitTesting(false)
            )
            .transaction { $0.animation = nil }
    }
}

/// Edit one value of each filter without destroying other tokens. Custom
/// numeric ranges and quoted names round-trip through the popover.
struct FilterDraft {
    static let dates = ["modified", "created", "added", "accessed"]
    static let kinds = ["Folder", "File", "Document", "Image", "Audio", "Video", "Archive"]
    var kind = "", ext = "", date = "", size = "", tag = "", excluding = "", contents = ""
    var dateField = "modified"
    var preserved = [String]()

    init(_ query: String) {
        for token in SearchSyntax.split(query) {
            let lower = token.lowercased()
            if ext.isEmpty && lower.hasPrefix("ext:") {
                ext = String(token.dropFirst(4))
            } else if kind.isEmpty && Self.kinds.contains(where: { lower == "kind:" + $0.lowercased() }) {
                kind = lower
            } else if size.isEmpty && (lower.hasPrefix("size:>") || lower.hasPrefix("size:<")) {
                size = lower
            } else if date.isEmpty,
                let field = Self.dates.first(where: { lower.hasPrefix($0 + ":<") || lower.hasPrefix($0 + ":>") })
            {
                dateField = field
                date = String(lower.dropFirst(field.count + 1))
            } else if contents.isEmpty && lower.hasPrefix("text:") {
                contents = SearchSyntax.unquoted(String(token.dropFirst(5)))
            } else if tag.isEmpty && lower.hasPrefix("tag:") {
                tag = SearchSyntax.unquoted(String(token.dropFirst(4)))
            } else if excluding.isEmpty && lower.hasPrefix("-") && lower.count > 1 && !lower.contains(":") {
                excluding = String(token.dropFirst()).replacingOccurrences(of: "\"", with: "")
            } else {
                preserved.append(token)
            }
        }
    }

    var query: String {
        let cleaned = ext.filter { !$0.isWhitespace }
        var values =
            preserved + [
                kind, cleaned.isEmpty ? "" : "ext:" + cleaned, date.isEmpty ? "" : dateField + ":" + date, size,
            ]
        if !tag.isEmpty { values.append(Self.tagQuery(tag)) }
        if !contents.isEmpty { values.append("text:" + SearchSyntax.quoted(contents)) }
        if !excluding.isEmpty {
            let value = excluding.replacingOccurrences(of: "\"", with: "")
            values.append(value.contains(where: \.isWhitespace) ? "-\"\(value)\"" : "-" + value)
        }
        return values.filter { !$0.isEmpty }.joined(separator: " ")
    }
    static func tagQuery(_ tag: String) -> String {
        "tag:" + SearchSyntax.quoted(tag)
    }
}

struct FilterPanel: View {
    let p: Pane
    var completion: () -> Void
    @State private var draft = FilterDraft("")
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Search filters").font(.headline)
            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Kind")
                    Picker("Kind", selection: $draft.kind) {
                        Text("Any kind").tag("")
                        ForEach(FilterDraft.kinds, id: \.self) {
                            Text($0).tag("kind:" + $0.lowercased())
                        }
                    }.labelsHidden()
                }
                GridRow {
                    Text("Extension")
                    TextField("pdf,docx", text: $draft.ext)
                }
                GridRow {
                    Picker("Date field", selection: $draft.dateField) {
                        ForEach(FilterDraft.dates, id: \.self) { Text($0.capitalized).tag($0) }
                    }.labelsHidden().frame(width: 103)
                    Picker("Age", selection: $draft.date) {
                        Text("Any time").tag("")
                        Text("Last 24 hours").tag("<1d")
                        Text("Last week").tag("<7d")
                        Text("Last month").tag("<30d")
                        Text("Over a year ago").tag(">365d")
                        if !["", "<1d", "<7d", "<30d", ">365d"].contains(draft.date) {
                            Text(draft.date).tag(draft.date)
                        }
                    }.labelsHidden()
                }
                GridRow {
                    Text("Size")
                    Picker("Size", selection: $draft.size) {
                        Text("Any size").tag("")
                        Text("Under 1 MB").tag("size:<1mb")
                        Text("Over 10 MB").tag("size:>10mb")
                        Text("Over 100 MB").tag("size:>100mb")
                        Text("Over 1 GB").tag("size:>1gb")
                        if !["", "size:<1mb", "size:>10mb", "size:>100mb", "size:>1gb"].contains(draft.size) {
                            Text(draft.size).tag(draft.size)
                        }
                    }.labelsHidden()
                }
                GridRow {
                    Text("Contents")
                    TextField("Words inside files", text: $draft.contents)
                }
                GridRow {
                    Text("Finder tag")
                    TextField("Tag name or *", text: $draft.tag)
                }
                GridRow {
                    Text("Exclude")
                    TextField("draft or *.tmp", text: $draft.excluding)
                }
            }
            Text(
                draft.contents.isEmpty
                    ? "Use quotes for a phrase, * for any text and ? for one character."
                    : "Searches local UTF-8 text files up to 8 MB. Skips links and cloud-only files."
            ).font(.callout)
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Clear") {
                    p.clearSearch()
                    completion()
                }
                Spacer()
                Button("Apply") {
                    p.query = draft.query
                    completion()
                }.keyboardShortcut(.defaultAction)
            }
        }.frame(width: 310).padding(18)
            .onAppear { draft = FilterDraft(p.query) }
    }
}

struct PathBar: View {
    let w: Workspace
    let pane: Pane
    var split: Bool { w.page.right != nil }
    // Keep the table and its header stationary when typing. A split pane
    // or hidden path bar still gets its own search controls.
    private var inlineSearch: Bool {
        !split && w.preferences.pathBar && pane.searching && !pane.flat
    }
    var body: some View {
        if w.preferences.pathBar {
            GeometryReader { bounds in
                controls(compact: bounds.size.width < 540)
            }.frame(height: 47)
        } else if split {
            (w.pane === pane ? Color.tint : Color.line).frame(height: 2)
        }
        if pane.searching && !inlineSearch {
            HStack(spacing: 9) {
                if pane.flat {
                    Label("All descendants", systemImage: "square.stack.3d.down.right").lineLimit(1)
                } else {
                    scopePicker
                }
                Spacer()
                if !split { Text("Sorted by " + pane.sort.rawValue.lowercased()).foregroundStyle(Color.muted) }
                saveSearch
                Tool("xmark", "End search", size: 11, width: 24) { pane.clearSearch() }
            }.font(.system(size: 12)).padding(.horizontal, 13).frame(height: 39).background(Color.chrome)
            Rule()
        }
    }

    private func controls(compact: Bool) -> some View {
        HStack(spacing: 2) {
            Tool(
                "chevron.left", "Back", detail: "Go back to the previous folder", shortcut: Action.back.hint,
                size: 13, width: 26
            ) {
                pane.activate()
                pane.back()
            }.disabled(pane.past.isEmpty).contextMenu { history(forward: false) }
            Tool(
                "chevron.right", "Forward", detail: "Go forward to the next folder", shortcut: Action.forward.hint,
                size: 13, width: 26
            ) {
                pane.activate()
                pane.forward()
            }.disabled(pane.future.isEmpty).contextMenu { history(forward: true) }
            if !split {
                Tool("arrow.up", "Enclosing Folder", detail: "Go up one folder", shortcut: Action.up.hint, size: 14) {
                    pane.up()
                }.disabled(
                    pane.root.path == "/" && !pane.searching)
            }
            Rule(vertical: true).frame(height: 17).padding(.horizontal, 7)
            GeometryReader { box in
                let count = split || inlineSearch ? 1 : max(1, min(4, Int((box.size.width - 24) / 88)))
                breadcrumbs(count).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }.frame(minWidth: 48)
            Tool(
                pane.hidden ? "eye.fill" : "eye.slash", pane.hidden ? "Hide Hidden Files" : "Show Hidden Files",
                detail: pane.hidden ? "Hide hidden files" : "Show hidden files", shortcut: Action.hidden.hint,
                active: pane.hidden, size: 14
            ) {
                pane.activate()
                w.toggleHidden()
            }
            if inlineSearch {
                ViewThatFits(in: .horizontal) {
                    scopePicker.fixedSize()
                    Menu {
                        Picker("Scope", selection: scope) {
                            Text("This folder").tag(false)
                            Text("Subfolders").tag(true)
                        }.pickerStyle(.inline)
                    } label: {
                        Image(systemName: pane.recursive ? "square.stack.3d.down.right" : "folder")
                            .frame(width: 20, height: 24)
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    .accessibilityLabel("Search scope")
                    .accessibilityValue(pane.recursive ? "Subfolders" : "This folder")
                    .help(pane.recursive ? "Searching subfolders" : "Searching this folder")
                }
                .font(.system(size: 12)).padding(.horizontal, 4)
                saveSearch
                sortMenu
            } else if !split {
                Tool(
                    "folder.badge.plus", "New Folder", detail: "Create a folder", shortcut: Action.folder.hint,
                    size: 15
                ) {
                    w.present(.newFolder)
                }
                sortMenu
                Rule(vertical: true).frame(height: 17).padding(.horizontal, 7)
                if compact {
                    modeMenu
                } else {
                    HStack(spacing: 2) {
                        ForEach(BrowserMode.allCases, id: \.self) { mode in
                            let action = mode.action
                            Tool(
                                action.symbol, action.rawValue, detail: w.toolDetail(action), shortcut: action.hint,
                                active: pane.mode == mode,
                                size: 14, width: 26
                            ) { pane.mode = mode }
                        }
                    }
                }
            }
            if split && w.page.stacked { sortMenu }
            moreMenu.padding(.leading, 4)
        }.padding(.horizontal, 12).frame(height: 47)
            .background(Color.canvas, ignoresSafeAreaEdges: [])
            .overlay(alignment: .bottom) {
                if split && w.pane === pane { Color.tint.frame(height: 2) } else { Rule() }
            }.simultaneousGesture(TapGesture().onEnded { pane.activate() })
    }

    // Leave the current folder legible when both side panels are open.
    // Use the selected mode as the button and keep all four shortcuts.
    private var modeMenu: some View {
        Menu {
            Picker("View", selection: Binding(get: { pane.mode }, set: { pane.mode = $0 })) {
                ForEach(BrowserMode.allCases, id: \.self) { mode in
                    Label(mode.action.rawValue, systemImage: mode.action.symbol).tag(mode)
                }
            }.pickerStyle(.inline)
        } label: {
            MenuSymbol(pane.mode.action.symbol, title: "View Mode", size: 14).frame(width: 26, height: 28)
        }
        .menuStyle(.borderlessButton).fixedSize()
        .toolHelp("View Mode", detail: "Choose how to display files")
        .accessibilityValue(pane.mode.action.rawValue)
    }

    private var saveSearch: some View {
        Tool("bookmark", "Save Search", shortcut: Action.save.hint, size: 13, width: 24) {
            pane.activate()
            w.saveSearch()
        }
    }

    private var scope: Binding<Bool> {
        Binding(get: { pane.recursive }, set: { pane.recursive = $0 })
    }

    private var scopePicker: some View {
        Picker("Scope", selection: scope) {
            Text("This folder").tag(false)
            Text("Subfolders").tag(true)
        }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 175)
    }

    @ViewBuilder private func history(forward: Bool) -> some View {
        let stack = forward ? pane.future : pane.past
        ForEach(0..<min(stack.count, 30), id: \.self) { i in
            let location = stack[stack.count - 1 - i]
            let suffix = location.searching ? " · " + (location.query.isEmpty ? "All descendants" : location.query) : ""
            Button(location.root.compactPath + suffix) {
                pane.activate()
                if forward { pane.forward(i + 1) } else { pane.back(i + 1) }
            }
        }
    }

    private var ancestors: [URL] {
        var url = pane.root
        var result = [url]
        while url.path != "/" && result.count < 64 {
            url = url.deletingLastPathComponent()
            result.insert(url, at: 0)
        }
        return result
    }
    private func breadcrumbs(_ count: Int) -> some View {
        let parts = ancestors
        return HStack(spacing: 3) {
            if parts.count > count || split {
                Menu {
                    ForEach(parts.reversed(), id: \.path) { url in
                        Button(url.displayName) {
                            pane.activate()
                            pane.go(url)
                        }
                    }
                } label: {
                    MenuSymbol("ellipsis", title: "Enclosing Folders", size: 12).frame(width: 20, height: 24)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .toolHelp("Enclosing Folders", detail: "Go to an enclosing folder")
            }
            ForEach(parts.suffix(count), id: \.path) { url in
                let here = url.path == pane.root.path
                if url.path != "/" && !split && count > 1 {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(
                        Color.muted.opacity(0.65))
                }
                Button {
                    pane.activate()
                    if NSEvent.modifierFlags.contains(.command) {
                        w.newTab(url)
                    } else if NSEvent.modifierFlags.contains(.option) {
                        w.split(url)
                    } else if here {
                        w.present(.jump)
                    } else {
                        pane.go(url)
                    }
                } label: {
                    HStack(spacing: 6) {
                        if url.path == "/" && !split { Image(systemName: "internaldrive").font(.system(size: 14)) }
                        Text(url.displayName).lineLimit(1).truncationMode(.middle).font(
                            .system(size: 13, weight: here ? .semibold : .regular))
                    }.foregroundStyle(here ? Color.ink : Color.muted).padding(.horizontal, 4).frame(height: 26)
                }.buttonStyle(Press()).layoutPriority(here ? 2 : 1)
                    .help(here ? "Go to Folder (⇧⌘G)" : url.path)
                    .contextMenu {
                        Button("Open in New Tab") { w.newTab(url) }
                        Button("Open in New Window") { w.newWindow(url) }
                        Button("Open in Other Pane") { w.split(url) }
                        FolderTransfers(w: w, folder: url)
                        Button("Open in Terminal Panel") { w.terminalHere(url) }
                        Button("Inspect with AI…") { w.inspect(in: url) }
                        Divider()
                        Button("Copy Path") { w.copyPaths([url]) }
                        Button(w.pinned(url) ? "Unpin Folder" : "Pin Folder") { w.togglePin(url) }
                    }
            }
        }
    }
    private var sortMenu: some View {
        Menu {
            ForEach(Order.allCases.filter { $0 != .relevance || pane.searching }, id: \.rawValue) { order in
                Button {
                    pane.changeSort(order)
                } label: {
                    if pane.sort == order {
                        Label(order.rawValue, systemImage: pane.asc ? "arrow.up" : "arrow.down")
                    } else {
                        Text(order.rawValue)
                    }
                }
            }
            Divider()
            Menu("Show Columns") {
                ForEach(Order.columns, id: \.self) { column in
                    Toggle(
                        column.rawValue,
                        isOn: Binding(
                            get: { pane.columns.contains(column) },
                            set: { _ in pane.toggleColumn(column) })
                    ).disabled(column == .name)
                }
                Divider()
                Button("Reset Columns") { pane.resetColumns() }
            }
            Toggle("Image Thumbnails", isOn: Binding(get: { pane.listThumbnails }, set: { pane.listThumbnails = $0 }))
            Toggle("Calculate Folder Sizes", isOn: Binding(get: { pane.autoSize }, set: { pane.autoSize = $0 }))
            Toggle("Folders First", isOn: Binding(get: { pane.foldersFirst }, set: { pane.foldersFirst = $0 }))
        } label: {
            MenuSymbol("arrow.up.arrow.down", title: "Sort and Columns", size: 14).frame(width: 28, height: 28)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .toolHelp("Sort and Columns", detail: "Change sorting and visible columns")
        .accessibilityValue(pane.sort.rawValue + (pane.asc ? ", ascending" : ", descending"))
    }
    private var moreMenu: some View {
        Menu {
            actions([.folder, .file, .group])
            Divider()
            if split {
                actions([.up, .list, .grid, .columnsView, .galleryView, .switchPane, .compare])
                Divider()
            } else if inlineSearch {
                actions([.list, .grid, .columnsView, .galleryView])
                Divider()
            }
            actions([.pin, .jump, .copyPath, .console, .terminal, .reveal])
            Divider()
            actions([.photos, .slideshow])
            Divider()
            actions([.flat, .hidden, .viewOptions, .reload, .palette])
        } label: {
            MenuSymbol("ellipsis.circle", title: "More Actions", size: 16).frame(width: 26, height: 28)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().toolHelp(
            "More Actions", detail: "Show more folder actions")
    }
    private func actions(_ list: [Action]) -> some View {
        ForEach(list, id: \.self) { action in
            if action == .hidden {
                Toggle(
                    "Show Hidden Files",
                    isOn: Binding(
                        get: { pane.hidden },
                        set: { _ in
                            pane.activate()
                            w.toggleHidden()
                        }))
            } else {
                Button {
                    pane.activate()
                    w.perform(action)
                } label: {
                    Label(w.label(action), systemImage: action.symbol)
                }
                .disabled(action == .group && pane.selection.isEmpty)
            }
        }
    }
}

struct TabChip: View {
    let w: Workspace
    let tab: Page
    @Environment(\.roveGlass) private var glass
    @State private var target = false
    @State private var hovered = false
    private var position: Int { w.tabs.firstIndex { $0 === tab } ?? 0 }
    var body: some View {
        let active = tab === w.page
        return HStack(spacing: 6) {
            Button {
                w.switchTab(tab)
            } label: {
                HStack(spacing: 8) {
                    if w.preferences.tabIcons != .none {
                        if w.preferences.tabIcons == .folders && tab.right == nil {
                            FileArtwork(tab.active.root, folder: true).scaledToFit().frame(width: 19, height: 19)
                        } else {
                            Image(systemName: tab.right == nil ? "folder.fill" : tab.splitIcon + ".fill")
                                .font(.system(size: 14)).foregroundStyle(Color.tint)
                        }
                    }
                    Text(tab.tabTitle).font(.system(size: 13, weight: .medium))
                        .truncationMode(.middle).lineLimit(1)
                    Spacer(minLength: 0)
                }.padding(.leading, 11).frame(height: 32).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .help(tab.panes.map { $0.root.path }.joined(separator: "\n"))
                .accessibilityAddTraits(active ? .isSelected : [])
            Tool(
                "xmark", "Close Tab", detail: "Close this tab", shortcut: active ? Action.close.hint : "", size: 10,
                width: 22
            ) {
                w.close(tab)
            }
        }.padding(.trailing, 4)
            .background(hovered && !active ? Color.hover : .clear, in: RoundedRectangle(cornerRadius: 9))
            .onHover { hovered = $0 }
            .modifier(TabSurface(selected: active, inSidebar: w.verticalTabs && w.sidebar))
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(
                        target ? Color.tint : .primary.opacity(active && !glass ? 0.065 : 0), lineWidth: target ? 2 : 1
                    )
                    .allowsHitTesting(false)
            )
            .draggable(DraggedTab(id: tab.id)) {
                Label(tab.tabTitle, systemImage: "folder").padding(8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
            .dropDestination(for: DraggedTab.self) { payload, _ in
                guard let token = payload.first, let source = w.tabs.first(where: { $0.id == token.id })
                else { return false }
                w.moveTab(source, to: position)
                return true
            } isTargeted: {
                target = $0
            }
            .contextMenu {
                Button("Duplicate Tab") { w.duplicate(tab) }
                if w.page.right == nil {
                    Button("Split Right") { w.dockTab(tab.id, on: w.page.id, at: .right) }
                    Button("Split Below") { w.dockTab(tab.id, on: w.page.id, at: .bottom) }
                }
                Button("Move Tab Earlier") { w.moveTab(tab, to: position - 1) }.disabled(position == 0)
                Button("Move Tab Later") { w.moveTab(tab, to: position + 1) }.disabled(position + 1 >= w.tabs.count)
                Button(w.label(.verticalTabs)) { w.perform(.verticalTabs) }
                FolderTransfers(w: w, folder: tab.active.root)
                Button("Copy Path") { w.copyPaths([tab.active.root]) }
                Divider()
                Button("Reopen Closed Tab") { w.reopen() }.disabled(w.closed.isEmpty)
                Button("Close Tab") { w.close(tab) }
                Button("Close Other Tabs") {
                    w.closeOthers(tab)
                }.disabled(w.tabs.count == 1)
            }
    }

}
