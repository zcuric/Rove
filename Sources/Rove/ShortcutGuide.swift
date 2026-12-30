import SwiftUI

struct ShortcutGuide: View {
    @Bindable var prefs: Preferences
    @State private var query: String
    @FocusState private var filtering: Bool

    init(prefs: Preferences, initialQuery: String = "") {
        self.prefs = prefs
        _query = State(initialValue: initialQuery)
    }

    var body: some View {
        let groups = ShortcutGroup.list(finderKeys: prefs.finderKeys, matching: query)
        VStack(alignment: .leading, spacing: 0) {
            controls
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            ScrollViewReader { reader in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        ForEach(groups) { group in
                            SettingsGroup(group.title) {
                                ForEach(group.items) { item in
                                    if item.id != group.items.first?.id { SettingsRule() }
                                    row(item)
                                }
                            }
                        }
                        if groups.isEmpty {
                            ContentUnavailableView(
                                "No matching shortcuts", systemImage: "keyboard",
                                description: Text("Try an action like “Rename” or keys like “Cmd P”."))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
                .onChange(of: query) {
                    if let first = groups.first { reader.scrollTo(first.id, anchor: .top) }
                }
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Picker("Shortcut preset", selection: $prefs.finderKeys) {
                    Text("Rove").tag(false)
                    Text("Finder").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 158)
                TextField("Filter actions or keys", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($filtering)
                    .accessibilityLabel("Filter shortcuts by action or key")
                    .accessibilityHint("Try Rename or Command P.")
                if !query.isEmpty {
                    Button("Clear filter", systemImage: "xmark.circle.fill") {
                        query = ""
                        filtering = true
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear filter")
                }
            }
            Text(
                prefs.finderKeys
                    ? "Return renames files and opens search results. ⌘↓ opens the selection."
                    : "Type to search. Return opens the selection. ⌘K finds a command."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ item: ShortcutGroup.Item) -> some View {
        HStack(spacing: 10) {
            Text(item.title).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 5) {
                ForEach(item.keys, id: \.self) { key in
                    if key != item.keys.first {
                        Text("or").font(.caption).foregroundStyle(.secondary)
                    }
                    Text(key.replacingOccurrences(of: "   ", with: " › "))
                        .font(.callout.weight(.medium))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .frame(minWidth: 22, minHeight: 21)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                }
            }
            .fixedSize()
        }
        .padding(.vertical, 8)
        .frame(minHeight: 38)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(item.title))
        .accessibilityValue(Text(item.spokenKeys))
    }
}

struct ShortcutGroup: Identifiable {
    let title: String
    let items: [Item]
    var id: String { title }

    struct Item: Identifiable {
        let action: Action?
        let title: String
        let keys: [String]
        var id: String { title }
        var spokenKeys: String { keys.map(ShortcutKey.spoken).joined(separator: ", or ") }

        init(_ title: String, _ keys: String...) {
            action = nil
            self.title = title
            self.keys = keys
        }

        // Use the active menu hints, including the Full Keyboard Access pane binding.
        @MainActor init?(_ action: Action) {
            let hint = action.hint
            guard !hint.isEmpty else { return nil }
            self.action = action
            title =
                switch action {
                case .quickOpen: "Quick Open · This Mac"
                case .search: "Search this folder or its subfolders"
                default: action.rawValue.trimmingCharacters(in: CharacterSet(charactersIn: "…"))
                }
            keys =
                switch action {
                case .open: [hint, "⌘↓"]
                case .rename: [hint, "F2"]
                case .folder: [hint, "F7"]
                case .preview: [hint, "F3"]
                default: [hint]
                }
        }
    }

    /// A complete key combination takes precedence over a single letter
    /// that might otherwise match dozens of settings.
    @MainActor static func keyMatches(_ query: String) -> [Item]? {
        guard ShortcutKey(query).isCombination else { return nil }
        return list(finderKeys: Preferences.shared.finderKeys, matching: query).flatMap(\.items)
    }

    @MainActor static func list(finderKeys: Bool, matching query: String = "") -> [Self] {
        let filter = ShortcutKey(query)
        var groups = [Self]()
        @MainActor func group(_ title: String, _ actions: [Action] = [], also extra: [Item] = []) {
            let rows = actions.compactMap { Item($0) } + extra
            let visible = filter.matches(title) ? rows : rows.filter { filter.matches($0) }
            if !visible.isEmpty { groups.append(Self(title: title, items: visible)) }
        }

        var aliases = [Item("Quick Open · This Mac while browsing", "⌃P")]
        if !finderKeys { aliases.append(Item("Command palette while browsing", "⇧⌘P")) }
        group("Search and commands", [.quickOpen, .searchMac, .search, .palette], also: aliases)
        group(
            "Quick Open",
            also: [
                Item("Switch between This Mac, Here and Subfolders", "Tab", "⇧Tab"),
                Item("Previous result", "⌃P", "⌃K"),
                Item("Next result", "⌃N", "⌃J"),
                Item("Reveal result in its folder", "⌘↩"),
                Item("Open to the right or below", "⌃V", "⌃X"),
            ])
        group(
            "Quick Open and the command palette",
            also: [
                Item("Preview a file result", "⌃/"),
                Item("Preview after moving to a result", "↑   Space", "↓   Space"),
            ])
        group(
            "Search filters", [.save, .smart, .flat],
            also: [
                Item("Search names from the file list", "Type"),
                Item("Clear search or dismiss", "Esc"),
                Item("Search files in the palette", "⌘K   @"),
                Item("Show only commands in the palette", "⌘K   >"),
            ])
        group(
            "Files and folders",
            [
                .folder, .file, .group, .open, .openTab, .openSide, .openBelow,
                .rename, .duplicate, .trash, .alias, .original, .info, .reveal, .eject,
            ],
            also: [
                Item(finderKeys ? "Open a search result" : "Open selection", "↩"),
                Item("Rename in a single pane", "F5"),
                Item("Collapse or expand a folder in List view", finderKeys ? "←" : "⌥←", finderKeys ? "→" : "⌥→"),
            ])
        group(
            "Editing and selection",
            [
                .undo, .redo, .select, .selectInverse, .cut, .copy, .paste, .moveHere, .copyPath,
            ])
        group(
            "Finder tags", [.tags],
            also: [
                Item("Toggle a favorite Finder tag", "⌃1–7"),
                Item("Remove all Finder tags", "⌃0"),
            ])
        group(
            "Dragging and the transfer shelf", [.shelf, .collect, .copyShelf],
            also: [
                Item("Copy a dragged item", "⌥ drag"),
                Item("Move within Rove", "⌘ drag"),
                Item("Create a Finder alias", "⌥⌘ drag"),
            ])
        group("Navigation", [.jump, .back, .forward, .up, .parentWindow, .pin, .reload])
        group(
            "Locations",
            [
                .homeFolder, .desktop, .downloads, .documents, .apps, .utilities, .libraryFolder, .icloudDrive,
                .computer, .network, .airdrop, .connect, .recentFiles,
            ])
        group(
            "Views",
            [
                .grid, .list, .columnsView, .galleryView, .viewOptions, .hidden,
                .sidebar, .inspector, .pathbar, .status, .toolBar,
            ])
        group(
            "Windows and tabs",
            [
                .newWindow, .tab, .close, .reopen, .closeOtherTabs, .next, .previous, .tabBar, .verticalTabs,
            ], also: [Item("Next or previous tab", "⌃Tab", "⌃⇧Tab")])
        group(
            "Panes",
            [
                .split, .stack, .switchPane, .swap, .zoomPane, .copyAcross, .moveAcross, .paneCommands,
            ],
            also: [
                Item("Split right or below", "⌃W   V", "⌃W   S"),
                Item("Focus left or right", "⌃W   H", "⌃W   L"),
                Item("Focus down or up", "⌃W   J", "⌃W   K"),
                Item("Grow or shrink", "⌃W   +", "⌃W   −"),
                Item("Swap or equalize", "⌃W   X", "⌃W   ="),
                Item("Keep only this pane", "⌃W   O"),
            ])
        group(
            "Preview", [.preview, .systemPreview],
            also: [
                Item("Next or previous file", "J", "K"),
                Item("Find in text", "⌘F"),
                Item("Previous or next PDF page", "←", "→"),
            ])
        group(
            "Photos", [.photos, .slideshow],
            also: [
                Item("Play or pause", "P"), Item("Toggle filmstrip", "T"), Item("Rotate", "R"),
                Item("Full screen", "F"), Item("Shuffle", "S"),
            ])
        group(
            "Tools and settings", [.terminal, .console, .newConsole, .ai, .settings],
            also: [
                Item("Search settings", "⌘F"),
                Item("Previous settings page", "⌘["),
                Item("Next settings page", "⌘]"),
            ])
        return groups
    }
}

private struct ShortcutKey {
    private static let names = [
        "⌃": "Control", "⌥": "Option", "⇧": "Shift", "⌘": "Command", "↩": "Return", "⌫": "Delete",
        "←": "Left", "→": "Right", "↑": "Up", "↓": "Down", "–": "through", "−": "Minus",
        "/": "Slash", "\\": "Backslash", ",": "Comma", ".": "Period", "[": "Left bracket", "]": "Right bracket",
        "@": "At", ">": "Greater than", "+": "Plus", "=": "Equals",
    ]
    private static let aliases = Dictionary(uniqueKeysWithValues: names.map { ($0.value.lowercased(), $0.key) })
        .merging(["cmd": "⌘", "ctrl": "⌃", "opt": "⌥", "alt": "⌥", "enter": "↩", "escape": "esc"]) { a, _ in a }

    static func spoken(_ key: String) -> String {
        key.components(separatedBy: "   ").map { chord in
            chord.map { names[String($0)].map { " \($0) " } ?? String($0) }
                .joined().split(separator: " ").joined(separator: " ")
        }.joined(separator: ", then ")
    }

    private let text: String
    private let shortcut: String
    private let modifiers: String

    init(_ query: String) {
        let raw = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        text = raw
        // Normalize modifier order once per edit, independent of how the user spells the chord.
        let words = raw.split { $0.isWhitespace || $0 == "+" }
        let symbols = words.map { Self.aliases[String($0)] ?? String($0) }.joined() + (raw.hasSuffix("+") ? "+" : "")
        let order = "⌃⌥⇧⌘"
        let flags = order.filter { symbols.contains($0) }
        modifiers = flags
        shortcut = flags + symbols.filter { !order.contains($0) }
    }

    var isCombination: Bool { !modifiers.isEmpty && shortcut.count == modifiers.count + 1 }

    func matches(_ title: String) -> Bool {
        // "command p" is a key combination, even though it also starts "Command Palette".
        if isCombination { return false }
        return text.isEmpty || title.localizedCaseInsensitiveContains(text)
    }

    func matches(_ item: ShortcutGroup.Item) -> Bool {
        if matches(item.title) { return true }
        return item.keys.contains { key in
            let compact = key.lowercased().filter { !$0.isWhitespace }
            if modifiers.isEmpty {
                return key.localizedCaseInsensitiveContains(text)
                    || (!shortcut.isEmpty && compact.contains(shortcut))
            }
            if shortcut == modifiers { return modifiers.allSatisfy { compact.contains($0) } }
            if compact == "⌃1–7", modifiers == "⌃", shortcut.count == 2, let key = shortcut.last {
                return "1234567".contains(key)
            }
            return compact == shortcut
        }
    }
}
