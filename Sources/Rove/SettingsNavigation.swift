import Foundation

/// A row uses the same label for display, accessibility and search.
enum SettingsField: String, CaseIterable {
    case startup = "Open at launch"
    case keepReady = "Keep Rove ready after closing the last window"
    case finderKeys = "Use Finder keyboard shortcuts"
    case shelf = "Show shelf in this window"
    case rememberShelf = "Keep shelf items across launches"
    case shelfItems = "Shelf items"
    case rememberRecent = "Remember recent folders"
    case recentFolders = "Recent folders"
    case hidden = "Show hidden files"
    case hideExtensions = "Hide filename extensions in the browser"
    case openPhotos = "Open images in Rove’s photo viewer"
    case systemQuickLook = "Use system Quick Look for images on Space"
    case previewDocuments = "Preview text, code and PDFs in Rove on Space"
    case markdown = "Markdown previews"
    case iconPreviews = "Show previews in icon view"
    case foldersFirst = "Keep folders on top"
    case autoSize = "Calculate folder sizes in the background"
    case listThumbnails = "Show image thumbnails in lists"
    case material = "Window material"
    case listRows = "List rows"
    case tabBar = "Show tab bar"
    case toolbarButtons = "Show toolbar buttons"
    case pathBar = "Show path bar"
    case statusBar = "Show status bar"
    case inspector = "Show inspector in this window"
    case tabIcons = "Tab icons"
    case themedIcons = "Use VS Code icons for supported files and folders"
    case verticalTabs = "Use vertical tabs in this window"
    case tabPosition = "Tab position"
    case sidebar = "Show sidebar in this window"
    case storage = "Show storage space"
    case finderTags = "Show Finder tags"
    case favoriteTags = "Favorite tags"
    case showRecent = "Show recent folders"
    case recentCount = "Recent folders shown"
    case quickTooltips = "Show tooltips sooner"
    case terminalButton = "Terminal button"
    case externalTerminal = "External terminal"
    case foldersInTabs = "Open folders in new tabs"
    case browsePackages = "Browse packages as folders"
    case rememberViews = "Remember each folder’s view, sort order and columns"
    case savedViews = "Saved folder views"
    case springLoading = "Open folders when I hover over them while dragging"
    case dropBehavior = "Between Rove folders"
    case preloadFolders = "Prepare selected folders in the inspector"
    case preloadPhotos = "Preload nearby photos"

    var section: SettingsSection {
        switch self {
        case .startup, .keepReady: .startup
        case .finderKeys: .integration
        case .shelf, .rememberShelf, .shelfItems: .shelf
        case .rememberRecent, .recentFolders: .history
        case .hidden, .hideExtensions: .files
        case .openPhotos, .systemQuickLook, .previewDocuments, .markdown, .iconPreviews: .previews
        case .foldersFirst, .autoSize, .listThumbnails: .listing
        case .material: .theme
        case .listRows: .density
        case .tabBar, .toolbarButtons, .pathBar, .statusBar, .inspector, .tabIcons, .themedIcons: .navigation
        case .verticalTabs, .tabPosition: .tabs
        case .sidebar, .storage, .finderTags, .favoriteTags, .showRecent, .recentCount: .locations
        case .quickTooltips: .buttons
        case .terminalButton, .externalTerminal: .terminal
        case .foldersInTabs, .browsePackages, .rememberViews, .savedViews: .folderViews
        case .springLoading, .dropBehavior: .dragging
        case .preloadFolders, .preloadPhotos: .performance
        }
    }
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case startup, integration, shelf, history
    case files, previews, listing, columns
    case theme, density, navigation
    case tabs, locations, favorites
    case buttons, availableButtons
    case terminal, tools
    case shortcuts
    case folderViews, dragging, performance

    var id: String { rawValue }
    var page: SettingsPage { details.page }
    var title: String { details.title }

    // Keep search independent of installed apps, enabled controls and the
    // current folder. A preference is discoverable even when disabled.
    private var details: (page: SettingsPage, title: String, aliases: [String]) {
        switch self {
        case .startup:
            (
                .general, "On launch",
                ["startup", "previous tabs", "home downloads desktop", "choose folder", "reopen", "quit", "Dock"]
            )
        case .integration:
            (
                .general, "macOS integration",
                [
                    "default folder app", "folder opening", "restore Finder", "use Rove", "Finder Services",
                    "reveal in Rove", "use this copy",
                ]
            )
        case .shelf:
            (.general, "Transfer shelf", ["clear shelf", "copy move"])
        case .history:
            (.general, "History", ["clear history"])
        case .files:
            (.browsing, "Files and folders", ["invisible dotfiles", "dot files"])
        case .previews:
            (
                .browsing, "Previews",
                ["slideshow", "formatted source", "QuickLook", "preview documents"]
            )
        case .listing:
            (
                .browsing, "Active pane and new tabs",
                ["list view", "folders first", "directory size"]
            )
        case .columns:
            (
                .browsing, "List columns",
                [
                    "restore default columns", "name kind size extension", "date modified created added",
                    "last accessed",
                    "where files inside", "owner ID permissions",
                ]
            )
        case .theme:
            (.appearance, "Window style", ["theme", "Liquid Glass", "Classic", "system light dark mode"])
        case .density:
            (.appearance, "Row spacing", ["density", "compact standard spacious", "list row height"])
        case .navigation:
            (
                .appearance, "Navigation",
                ["folder symbols", "no icons", "VSCode icons"]
            )
        case .tabs:
            (.sidebar, "Tabs", ["above favorites", "in locations", "below locations"])
        case .locations:
            (
                .sidebar, "Sidebar",
                ["disk capacity", "pin tag favorites", "reset tags"]
            )
        case .favorites:
            (
                .sidebar, "Favorites",
                [
                    "favourites", "places", "home desktop documents downloads", "pictures music movies applications",
                    "library utilities users volumes",
                ]
            )
        case .buttons:
            (
                .toolbar, "On the tab bar",
                [
                    "toolbar buttons", "reorder drag remove", "restore defaults", "overflow", "show tooltips sooner",
                    "help timing",
                ]
            )
        case .availableButtons:
            (
                .toolbar, "Add a button",
                [
                    "available buttons", "customize toolbar", "quick open", "search This Mac", "Spotlight",
                    "split panes",
                    "command palette",
                ]
            )
        case .terminal:
            (
                .terminal, "Terminal",
                [
                    "integrated panel", "console shell", "libghostty", "external app", "current folder",
                    "iTerm2", "automatic",
                ]
            )
        case .tools:
            (.terminal, "Local command-line tools", ["AI assistants", "agents", "add CLI", "remove rescan"])
        case .shortcuts:
            (
                .shortcuts, "Keyboard shortcuts",
                [
                    "Finder keys", "key bindings", "hotkeys", "filter actions", "search shortcuts", "Quick Open",
                    "command palette", "Return rename", "Space preview",
                ]
            )
        case .folderViews:
            (
                .advanced, "Folder behavior",
                ["clear views", "bundles"]
            )
        case .dragging:
            (.advanced, "Dragging files", ["drag drop", "spring loading", "copy move alias"])
        case .performance:
            (
                .advanced, "Preloading",
                [
                    "performance", "previews", "prepare selected folders", "inspector", "nearby photos",
                    "disk activity",
                    "cache listings memory",
                ]
            )
        }
    }

    private static func words(_ text: String) -> [Substring] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
    }

    // Fold the small, fixed catalogue once, rather than doing it on every edit.
    private static let index = allCases.map { section in
        let details = section.details
        let title = words(details.title)
        let labels = SettingsField.allCases.filter { $0.section == section }.map { words($0.rawValue) }
        var keywords = words(details.page.rawValue) + details.aliases.flatMap(words)
        keywords.append(contentsOf: labels.joined())
        // Index supported names without launching a process or looking on disk.
        if section == .terminal {
            for terminal in ExternalTerminal.allCases { keywords += words(terminal.name) }
        } else if section == .tools {
            for (command, name) in ToolDiscovery.known { keywords += words(command + " " + name) }
        }
        let phrases = labels.map { $0.joined(separator: " ") }
        return (
            section: section, title: title, heading: title.joined(separator: " "), labels: phrases, keywords: keywords
        )
    }

    static func matches(_ text: String) -> [SettingsSection] {
        let query = words(text)
        guard !query.isEmpty else { return [] }
        let phrase = query.joined(separator: " ")
        let matches = index.compactMap { item -> (section: SettingsSection, score: Int)? in
            if item.heading == phrase { return (item.section, 0) }
            if item.labels.contains(phrase) { return (item.section, 1) }
            if item.heading.hasPrefix(phrase) { return (item.section, 2) }
            var score = 3
            for term in query {
                if item.title.contains(term) { continue }
                if item.title.contains(where: { $0.hasPrefix(term) }) {
                    score += 1
                } else if item.keywords.contains(term) {
                    score += 2
                } else if item.keywords.contains(where: { $0.hasPrefix(term) }) {
                    score += 3
                } else if item.title.contains(where: { $0.contains(term) }) {
                    score += 4
                } else if item.keywords.contains(where: { $0.contains(term) }) {
                    score += 5
                } else {
                    return nil
                }
            }
            return (item.section, score)
        }
        // Swift's stable sort preserves catalogue order when scores tie.
        return matches.sorted { $0.score < $1.score }.map(\.section)
    }
}

struct SettingsNavigation {
    private struct Destination: Equatable {
        let page: SettingsPage
        let section: SettingsSection?
        let shortcutFilter: String
    }

    private static let historyLimit = 32
    private var current: Destination
    private var past = [Destination]()
    private var future = [Destination]()

    init(page: SettingsPage) {
        current = Destination(page: page, section: nil, shortcutFilter: "")
    }

    var page: SettingsPage { current.page }
    var section: SettingsSection? { current.section }
    var shortcutFilter: String { current.shortcutFilter }
    var canGoBack: Bool { !past.isEmpty }
    var canGoForward: Bool { !future.isEmpty }

    mutating func show(_ page: SettingsPage, section: SettingsSection? = nil, shortcutFilter: String = "") {
        guard section == nil || section?.page == page else { return }
        let next = Destination(
            page: page, section: section,
            shortcutFilter: page == .shortcuts ? shortcutFilter : "")
        guard next != current else { return }
        if past.count == Self.historyLimit { past.removeFirst() }
        past.append(current)
        current = next
        future.removeAll(keepingCapacity: true)
    }

    mutating func back() {
        guard let previous = past.popLast() else { return }
        future.append(current)
        current = previous
    }

    mutating func forward() {
        guard let next = future.popLast() else { return }
        past.append(current)
        current = next
    }
}
