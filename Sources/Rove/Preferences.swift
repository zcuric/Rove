import AppKit
import Observation
import RoveCore

enum WindowStyle: String, CaseIterable {
    case glass = "Liquid Glass"
    case classic = "Classic"
    static var supported: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }
}
enum AppearanceMode: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
enum VerticalPosition: String, CaseIterable {
    case top = "Above Favorites"
    case locations = "In Locations"
    case bottom = "Below Locations"
}
enum TabIconStyle: String, CaseIterable {
    case folders = "Folder icons"
    case symbols = "Symbols"
    case none = "No icons"
}
enum Startup: String, CaseIterable {
    case restore = "Previous tabs"
    case home = "Home"
    case downloads = "Downloads"
    case desktop = "Desktop"
    case custom = "Choose folder…"
}
enum Density: String, CaseIterable {
    case compact = "Compact"
    case standard = "Standard"
    case roomy = "Spacious"
    var height: CGFloat {
        switch self {
        case .compact: 26
        case .standard: 34
        case .roomy: 42
        }
    }
}

/// Shared app preferences stay separate from each tab's selection, sort and view.
@MainActor @Observable final class Preferences {
    static let shared = Preferences()
    var style =
        WindowStyle(rawValue: defaults.string(forKey: "windowStyle") ?? "")
        ?? (WindowStyle.supported ? .glass : .classic)
    {
        didSet { defaults.set(style.rawValue, forKey: "windowStyle") }
    }
    var glass: Bool { WindowStyle.supported && style == .glass }
    var appearance = AppearanceMode(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system {
        didSet {
            defaults.set(appearance.rawValue, forKey: "appearance")
            NSApp?.appearance = appearance.appearance
        }
    }
    var startup = Startup(rawValue: defaults.string(forKey: "startup") ?? "") ?? .restore {
        didSet {
            defaults.set(startup.rawValue, forKey: "startup")
            if startup != oldValue { NotificationCenter.default.post(name: .roveReadyPolicyChanged, object: nil) }
        }
    }
    var keepReady = defaults.object(forKey: "keepReady") as? Bool ?? true {
        didSet {
            defaults.set(keepReady, forKey: "keepReady")
            if keepReady != oldValue { NotificationCenter.default.post(name: .roveReadyPolicyChanged, object: nil) }
        }
    }
    var startPath = defaults.string(forKey: "startPath") ?? home.path {
        didSet { defaults.set(startPath, forKey: "startPath") }
    }
    var initialFolder: URL {
        switch startup {
        case .restore, .home: home
        case .downloads: home.appendingPathComponent("Downloads", isDirectory: true)
        case .desktop: home.appendingPathComponent("Desktop", isDirectory: true)
        case .custom: URL.folder(startPath)
        }
    }
    var density = Density(rawValue: defaults.string(forKey: "rowDensity") ?? "") ?? .standard {
        didSet { defaults.set(density.rawValue, forKey: "rowDensity") }
    }
    var tabIcons = TabIconStyle(rawValue: defaults.string(forKey: "tabIcons") ?? "") ?? .folders {
        didSet { defaults.set(tabIcons.rawValue, forKey: "tabIcons") }
    }
    var verticalPosition = VerticalPosition(rawValue: defaults.string(forKey: "verticalPosition") ?? "") ?? .top {
        didSet { defaults.set(verticalPosition.rawValue, forKey: "verticalPosition") }
    }
    var showTabBar = defaults.object(forKey: "showTabBar") as? Bool ?? true {
        didSet { defaults.set(showTabBar, forKey: "showTabBar") }
    }
    var showTools = defaults.object(forKey: "showTools") as? Bool ?? true {
        didSet { defaults.set(showTools, forKey: "showTools") }
    }
    var showTags = defaults.object(forKey: "showTags") as? Bool ?? true {
        didSet { defaults.set(showTags, forKey: "showTags") }
    }
    var sidebarTags = defaults.stringArray(forKey: "sidebarTags") {
        didSet { defaults.set(sidebarTags, forKey: "sidebarTags") }
    }
    var showRecent = defaults.object(forKey: "showRecent") as? Bool ?? true {
        didSet { defaults.set(showRecent, forKey: "showRecent") }
    }
    var rememberRecent = defaults.object(forKey: "rememberRecent") as? Bool ?? true {
        didSet {
            defaults.set(rememberRecent, forKey: "rememberRecent")
            if !rememberRecent { defaults.removeObject(forKey: "recent") }
        }
    }
    var recentCount = min(20, max(1, defaults.object(forKey: "recentCount") as? Int ?? 5)) {
        didSet { defaults.set(recentCount, forKey: "recentCount") }
    }
    var rememberShelf = defaults.bool(forKey: "rememberShelf") {
        didSet {
            defaults.set(rememberShelf, forKey: "rememberShelf")
            if !rememberShelf { defaults.removeObject(forKey: "shelf") }
        }
    }
    var hideExtensions = defaults.bool(forKey: "hideExtensions") {
        didSet { defaults.set(hideExtensions, forKey: "hideExtensions") }
    }
    var iconPreviews = defaults.object(forKey: "iconPreviews") as? Bool ?? true {
        didSet { defaults.set(iconPreviews, forKey: "iconPreviews") }
    }
    var themedIcons = defaults.object(forKey: "themedIcons") as? Bool ?? true {
        didSet { defaults.set(themedIcons, forKey: "themedIcons") }
    }
    var systemQuickLook = defaults.bool(forKey: "systemQuickLook") {
        didSet { defaults.set(systemQuickLook, forKey: "systemQuickLook") }
    }
    var previewDocuments = defaults.object(forKey: "previewDocuments") as? Bool ?? true {
        didSet { defaults.set(previewDocuments, forKey: "previewDocuments") }
    }
    var formatMarkdown = defaults.object(forKey: "formatMarkdown") as? Bool ?? true {
        didSet { defaults.set(formatMarkdown, forKey: "formatMarkdown") }
    }
    var openPhotos = defaults.bool(forKey: "openPhotos") {
        didSet { defaults.set(openPhotos, forKey: "openPhotos") }
    }
    var statusBar = defaults.object(forKey: "statusBar") as? Bool ?? true {
        didSet { defaults.set(statusBar, forKey: "statusBar") }
    }
    var pathBar = defaults.object(forKey: "pathBar") as? Bool ?? true {
        didSet { defaults.set(pathBar, forKey: "pathBar") }
    }
    var showStorage = defaults.object(forKey: "showStorage") as? Bool ?? true {
        didSet { defaults.set(showStorage, forKey: "showStorage") }
    }
    var hiddenPlaces = Set(
        defaults.stringArray(forKey: "hiddenPlaces") ?? ["Library", "Users", "Utilities", "Volumes"])
    {
        didSet { defaults.set(Array(hiddenPlaces).sorted(), forKey: "hiddenPlaces") }
    }
    var collapsed = Set(defaults.stringArray(forKey: "collapsedSections") ?? []) {
        didSet { defaults.set(Array(collapsed).sorted(), forKey: "collapsedSections") }
    }
    var finderKeys = defaults.bool(forKey: "finderKeys") {
        didSet {
            defaults.set(finderKeys, forKey: "finderKeys")
            NotificationCenter.default.post(name: .roveKeymapChanged, object: nil)
        }
    }
    var browsePackages = defaults.bool(forKey: "browsePackages") {
        didSet { defaults.set(browsePackages, forKey: "browsePackages") }
    }
    var foldersInTabs = defaults.bool(forKey: "foldersInTabs") {
        didSet { defaults.set(foldersInTabs, forKey: "foldersInTabs") }
    }
    var springLoading = defaults.object(forKey: "springLoading") as? Bool ?? true {
        didSet { defaults.set(springLoading, forKey: "springLoading") }
    }
    var copyOnDrag = defaults.object(forKey: "copyOnDrag") as? Bool ?? true {
        didSet { defaults.set(copyOnDrag, forKey: "copyOnDrag") }
    }
    var preloadFolders = defaults.object(forKey: "preloadFolders") as? Bool ?? true {
        didSet { defaults.set(preloadFolders, forKey: "preloadFolders") }
    }
    var preloadPhotos = defaults.object(forKey: "preloadPhotos") as? Bool ?? true {
        didSet { defaults.set(preloadPhotos, forKey: "preloadPhotos") }
    }
    var rememberFolderViews = defaults.bool(forKey: "rememberFolderViews") {
        didSet {
            defaults.set(rememberFolderViews, forKey: "rememberFolderViews")
            if !rememberFolderViews { clearFolderViews() }
        }
    }
    static let viewLimit = 128
    private(set) var folderViews = loadFolderViews()

    private static func loadFolderViews() -> [TabState.Side] {
        guard defaults.bool(forKey: "rememberFolderViews"),
            let data = defaults.data(forKey: "folderViews"),
            let saved = try? JSONDecoder().decode([TabState.Side].self, from: data)
        else { return [] }
        return Array(saved.prefix(viewLimit))
    }

    /// Save only folders the user customizes. Each path is stored once, with
    /// the most recent customizations winning when two windows share a folder.
    func setFolderView(_ view: TabState.Side) {
        guard rememberFolderViews else { return }
        if folderViews.first == view { return }
        folderViews.removeAll { $0.path == view.path }
        folderViews.insert(view, at: 0)
        if folderViews.count > Self.viewLimit { folderViews.removeLast() }
        defaults.set(try? JSONEncoder().encode(folderViews), forKey: "folderViews")
    }

    func clearFolderViews() {
        folderViews = []
        defaults.removeObject(forKey: "folderViews")
    }

    func follow(_ moves: FileRelocations) {
        if let next = moves.replacement(for: startPath) { startPath = next }
        guard rememberFolderViews else { return }
        var views = folderViews
        var changes = Set<String>()
        var changed = IndexSet()
        for index in views.indices where views[index].follow(moves) {
            changes.insert(views[index].path)
            changed.insert(index)
        }
        guard !changes.isEmpty else { return }
        folderViews = views.enumerated().compactMap { index, view in
            changed.contains(index) || !changes.contains(view.path) ? view : nil
        }
        defaults.set(try? JSONEncoder().encode(folderViews), forKey: "folderViews")
    }

    var externalByDefault = defaults.bool(forKey: "externalByDefault") {
        didSet { defaults.set(externalByDefault, forKey: "externalByDefault") }
    }

    var quickTooltips = defaults.object(forKey: "quickTooltips") as? Bool ?? true {
        didSet { defaults.set(quickTooltips, forKey: "quickTooltips") }
    }

    static let initialTools: [Action] = [.console, .split, .shelf, .inspector]
    static let tools: [Action] = [
        .console, .split, .shelf, .inspector, .ai, .terminal, .collect, .hidden,
        .folder, .file, .palette, .quickOpen, .searchMac, .jump, .photos, .slideshow, .pin, .copyPath, .compare, .flat,
        .grid, .list, .columnsView, .galleryView, .verticalTabs, .stack, .reload, .settings, .info, .share, .tags,
        .compress, .alias, .newWindow, .viewOptions,
    ]
    var toolbar = Preferences.restoredTools() {
        didSet { defaults.set(toolbar.map(\.rawValue), forKey: "toolbarItems") }
    }

    private static func restoredTools() -> [Action] {
        guard let saved = defaults.stringArray(forKey: "toolbarItems") else { return initialTools }
        var seen = Set<Action>()
        return saved.compactMap(Action.init(rawValue:)).filter { tools.contains($0) && seen.insert($0).inserted }
    }

    func place(_ item: Action, at slot: Int) {
        guard Self.tools.contains(item) else { return }
        var next = toolbar.filter { $0 != item }
        next.insert(item, at: max(0, min(slot, next.count)))
        toolbar = next
    }
    func hide(_ item: Action) { toolbar.removeAll { $0 == item } }
}

extension Notification.Name {
    static let roveReadyPolicyChanged = Notification.Name("local.rove.readyPolicyChanged")
    static let roveKeymapChanged = Notification.Name("local.rove.keymapChanged")
}

extension Entry {
    func label(hideExtensions: Bool) -> String {
        if !hideExtensions || isDirectory || fileExtension.isEmpty { return name }
        return String(name.dropLast(fileExtension.count + 1))
    }
}

/// All browser windows in this process share one index of folder sizes,
/// transfer shelf, tool discovery and navigation history.
@MainActor @Observable final class WorkspaceLibrary {
    let catalog = ToolCatalog()
    let sizes = FolderSizeCache()
    let history = DirectoryHistory()
    @ObservationIgnored let browsers = NSHashTable<Workspace>(options: [.weakMemory, .objectPointerPersonality])
    var files: FileClipboard?
    var cut: ClipboardVersion? { files?.cut == true ? files?.version : nil }
    var pins = [Bookmark]() {
        didSet { defaults.set(try? JSONEncoder().encode(pins), forKey: "bookmarks") }
    }
    var recent = [String]() {
        didSet {
            if Preferences.shared.rememberRecent { defaults.set(recent, forKey: "recent") }
        }
    }
    var shelf = [URL]() {
        didSet { saveShelf() }
    }

    init(restore: Bool) {
        guard restore else { return }
        let prefs = Preferences.shared
        if let data = defaults.data(forKey: "bookmarks"),
            let saved = try? JSONDecoder().decode([Bookmark].self, from: data)
        {
            pins = saved
        }
        if prefs.rememberRecent { recent = defaults.stringArray(forKey: "recent") ?? [] }
        if prefs.rememberShelf {
            shelf = (defaults.stringArray(forKey: "shelf") ?? []).map {
                URL(fileURLWithPath: $0, isDirectory: $0.hasSuffix("/"))
            }
        }
    }
    func saveShelf() {
        if Preferences.shared.rememberShelf {
            let paths = shelf.map { $0.hasDirectoryPath && $0.path != "/" ? $0.path + "/" : $0.path }
            defaults.set(paths, forKey: "shelf")
        }
    }

    func follow(_ moves: FileRelocations) {
        Preferences.shared.follow(moves)
        var seen = Set<String>()
        let updatedShelf = shelf.map(moves.updated).filter { seen.insert($0.path).inserted }
        if updatedShelf != shelf { shelf = updatedShelf }
        seen.removeAll()
        let updatedRecent = recent.map { moves.replacement(for: $0) ?? $0 }.filter { seen.insert($0).inserted }
        if updatedRecent != recent { recent = updatedRecent }
        var updatedPins = pins
        var changed = false
        for index in updatedPins.indices {
            if let path = moves.replacement(for: updatedPins[index].path) {
                updatedPins[index].path = path
                changed = true
            }
        }
        if changed { pins = updatedPins }
    }
}

struct FileAppearance: Equatable {
    let density: Density
    let hideExtensions: Bool
    let themed: Bool
    let previews: Bool
    @MainActor init(_ prefs: Preferences) {
        density = prefs.density
        hideExtensions = prefs.hideExtensions
        themed = prefs.themedIcons
        previews = prefs.iconPreviews
    }
}
