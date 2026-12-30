import AppKit
import Observation
import RoveCore

let home = FileManager.default.homeDirectoryForCurrentUser
let rootDisk = URL(fileURLWithPath: "/", isDirectory: true)
let defaults: UserDefaults = {
    if ProcessInfo.processInfo.processName.contains("xctest") || NSClassFromString("XCTestCase") != nil {
        return UserDefaults(suiteName: "local.rove.tests.\(ProcessInfo.processInfo.processIdentifier)")!
    }
    return .standard
}()

extension URL {
    var displayName: String { path == "/" ? driveName : lastPathComponent }
    var compactPath: String {
        let full = path
        let base = home.path
        if full == base { return "~" }
        return full.hasPrefix(base + "/") ? "~" + full.dropFirst(base.count) : full
    }
    var directory: Bool {
        var flag: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &flag) && flag.boolValue
    }
    static func folder(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
    }
}

let driveName = (try? rootDisk.resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName) ?? "Macintosh HD"

extension Entry {
    var kind: String {
        if isLink { return "Alias" }
        if isDirectory { return "Folder" }
        let ext = fileExtension.lowercased()
        switch ext {
        case "app": return "Application"
        case "zip", "rar", "7z", "gz", "tar", "bz2": return "Archive"
        case "png", "jpg", "jpeg", "tiff", "webp", "heic", "gif", "svg", "bmp", "avif":
            return ext.uppercased() + " image"
        case "mp4", "mov", "mkv", "avi", "m4v": return "Movie"
        case "md": return "Markdown"
        case "pdf": return "PDF"
        case "txt": return "Plain text"
        case "": return "File"
        default: return AudioFormat.identify(ext) != nil ? "Audio" : ext.prefix(9).uppercased() + " file"
        }
    }
}

struct Location {
    var root: URL
    var query = ""
    var recursive = false
    var flat = false
    var searching: Bool { flat || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

@Observable @MainActor
final class Pane: Identifiable {
    nonisolated let id = UUID()
    // Reading the current path or search mode must not subscribe every
    // breadcrumb, tab and sidebar row to every character typed.
    private(set) var root: URL
    private var showingSearch = false
    private var expression = ""
    // Native typing has already changed the field. Let commands see the
    // edit immediately, but lay out the scope bar, footer and inspector
    // with the first matching rows or the slow-search progress indicator.
    @ObservationIgnored private var pendingQuery: String?
    var searching: Bool { showingSearch || pendingQuery != nil }
    private var includesChildren = false {
        didSet {
            // A new Subfolders session must see edits even when macOS has
            // yet to deliver them. Keep the current folder's index hot.
            if oldValue && !includesChildren {
                if treeChanged || checkingChanges {
                    resetWatchChanges()
                } else {
                    index.invalidateSubfolders()
                }
            }
        }
    }
    private(set) var flat = false
    private(set) var spot: Location {
        get { Location(root: root, query: query, recursive: includesChildren, flat: flat) }
        set {
            pendingQuery = nil
            if root != newValue.root { root = newValue.root }
            if expression != newValue.query { expression = newValue.query }
            if includesChildren != newValue.recursive { includesChildren = newValue.recursive }
            if flat != newValue.flat { flat = newValue.flat }
            let active = newValue.searching
            if active != showingSearch { showingSearch = active }
        }
    }
    var query: String {
        get {
            let committed = expression
            return pendingQuery ?? committed
        }
        set {
            guard newValue != query else { return }
            let wasSearching = searching
            if !wasSearching { rememberBrowsingSelection() }
            spot.query = newValue
            if !wasSearching || !searching { searchOrder = .relevance }
            if !searching { includesChildren = false }
            reload(reset: true, typing: true)
        }
    }

    @discardableResult
    func editedQuery(_ text: String) -> SearchDelivery? {
        guard text != query else { return nil }
        guard !flat, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            query = text
            return nil
        }
        if !searching {
            rememberBrowsingSelection()
            searchOrder = .relevance
        }
        pendingQuery = text
        let delivery = SearchDelivery()
        reload(reset: true, typing: true, delivery: delivery)
        return delivery
    }

    var recursive: Bool {
        get { includesChildren }
        set {
            guard newValue != includesChildren || flat else { return }
            spot.recursive = newValue
            spot.flat = false
            // A scope change is a refinement in the same folder. Keep its
            // current results on screen until the new scope answers.
            reload(reset: true, typing: searching)
        }
    }
    var iconSize: CGFloat = CGFloat(defaults.object(forKey: "iconSize") as? Double ?? 96) {
        didSet { if !rememberView() { defaults.set(Double(iconSize), forKey: "iconSize") } }
    }
    var mode: BrowserMode {
        didSet {
            guard !applyingView else { return }
            if mode != .list { collapseAll() }
            if !rememberView() {
                defaults.set(mode.rawValue, forKey: "browserMode")
                defaults.set(mode == .grid, forKey: "grid")
            }
            configureSizes()
            focus()
        }
    }
    var grid: Bool {
        get { mode == .grid }
        set { mode = newValue ? .grid : .list }
    }
    var displayMode: BrowserMode {
        if let spring { return spring.mode }
        return searching && mode == .columns ? .list : mode
    }
    var hidden: Bool { didSet { refresh() } }
    var foldersFirst: Bool {
        didSet {
            defaults.set(foldersFirst, forKey: "foldersFirst")
            unfiltered = nil
            resort()
        }
    }
    var order: Order = .name { didSet { rememberView() } }
    var ascending = true { didSet { rememberView() } }
    var searchOrder: Order = .relevance
    var searchAscending = true
    var sort: Order { searching ? searchOrder : order }
    var asc: Bool { searching ? searchAscending : ascending }
    // Let the browser observe just the empty-state transition. The list and
    // inspector subscribe to the changing contents independently.
    private(set) var hasNoRows = true
    var rows = [Entry]() {
        didSet { if rows.isEmpty != oldValue.isEmpty { hasNoRows = rows.isEmpty } }
    }
    // Views keep drawing the last committed highlight while commands see
    // no actionable selection until the new query supplies matching rows.
    private(set) var selectedRows = IndexSet()
    // A transfer can run across several folder refreshes. An intentional
    // change of selection takes priority over selecting a new arrival.
    @ObservationIgnored private(set) var selectionVersion: UInt = 0
    func noteSelectionIntent() { selectionVersion &+= 1 }
    var selection: IndexSet {
        get {
            let committed = selectedRows
            return calculatingMatches ? [] : committed
        }
        set {
            noteSelectionIntent()
            selectedRows = newValue
        }
    }
    var firstSelected: Entry? {
        guard let index = selection.first, rows.indices.contains(index) else { return nil }
        return rows[index]
    }
    var selected: [Entry] { selection.compactMap { rows.indices.contains($0) ? rows[$0] : nil } }
    var revision = 0
    // A view can use this hint only when moving from the immediately
    // preceding revision. A hidden or reconfigured view always reloads.
    @ObservationIgnored private(set) var fileUpdate: (revision: Int, row: Int)?
    var columns = defaults.stringArray(forKey: "columns")?.compactMap(Order.init(rawValue:)) ?? Order.standard {
        didSet {
            guard !applyingView else { return }
            if !rememberView() { defaults.set(columns.map(\.rawValue), forKey: "columns") }
            configureSizes()
        }
    }
    var adaptiveColumns = defaults.object(forKey: "adaptiveColumns") as? Bool ?? true {
        didSet { if !rememberView() { defaults.set(adaptiveColumns, forKey: "adaptiveColumns") } }
    }
    var listThumbnails = defaults.object(forKey: "listThumbnails") as? Bool ?? true {
        didSet { defaults.set(listThumbnails, forKey: "listThumbnails") }
    }
    var autoSize = defaults.object(forKey: "autoSize") as? Bool ?? true {
        didSet {
            defaults.set(autoSize, forKey: "autoSize")
            configureSizes()
        }
    }
    var inventoryVersion = 0
    // Tags and folder contents can change without changing an Entry. Search
    // refinements, on the other hand, can replace rows without changing either.
    private(set) var itemPreviewVersion = 0
    @ObservationIgnored var inventory = FolderInventory(paths: [])
    @ObservationIgnored var viewport = [String]()
    @ObservationIgnored var displayed = false
    @ObservationIgnored private var needsRefresh = false
    @ObservationIgnored private var pendingSelection: [URL]?
    @ObservationIgnored var refreshSize: ((String) -> Void)?
    @ObservationIgnored var indexChanged: ((_ subfoldersOnly: Bool) -> Void)?
    @ObservationIgnored var reordering: Task<Void, Never>?
    @ObservationIgnored var sizeTimer: Task<Void, Never>?
    @ObservationIgnored var sortAgain = false
    @ObservationIgnored var sortID = UUID()
    @ObservationIgnored private var unfilteredInventory = FolderInventory(paths: [])
    @ObservationIgnored var ranked: [Entry]?

    var scrollReset = 0
    var reveal = 0
    // A cached folder can finish within one display frame. Keep the
    // cancel action live, but don't build or flash two progress indicators.
    private(set) var progressVisible = false
    @ObservationIgnored private var progressID: UInt = 0
    private var busy = false {
        didSet {
            guard busy != oldValue else { return }
            progressID &+= 1
            if busy {
                let ticket = progressID
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120)) { [weak self] in
                    guard let self, self.busy, self.progressID == ticket else { return }
                    self.progressVisible = true
                }
            } else if progressVisible {
                progressVisible = false
            }
        }
    }
    // Keep an in-memory search from laying out a spinner, a zero count
    // and an empty inspector just to replace all three on the next turn.
    @ObservationIgnored private var calculatingMatches = false
    var loading: Bool {
        get { busy || calculatingMatches }
        set {
            calculatingMatches = false
            if let text = pendingQuery { spot.query = text }
            busy = newValue
        }
    }
    var error: String?
    var scanned = 0
    var matched = 0
    var skipped = 0
    var past = [Location]()
    var future = [Location]()
    // The positions belong only to this exact listing. Replacing, reordering
    // or evicting it must never leave a selection pointing to different files.
    @ObservationIgnored private var browsingSelection = IndexSet()
    @ObservationIgnored var unfiltered: [Entry]? {
        didSet { browsingSelection = [] }
    }
    @ObservationIgnored var outline: FolderOutline?
    @ObservationIgnored var excerpts = [String: String]()
    var expanded = Set<String>()
    @ObservationIgnored private var requestID = UUID()
    @ObservationIgnored private var beforeFirstMatch = false
    @ObservationIgnored private var pendingArrows = 0
    @ObservationIgnored private var submit: (() -> Void)?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var refreshTimer: Task<Void, Never>?
    @ObservationIgnored private var nextCheck: (recursive: Bool, time: ContinuousClock.Instant)?
    // Filesystem changes can arrive faster than a scan completes.
    // Keep at most one follow-up, and leave the visible result set in place.
    @ObservationIgnored private(set) var treeChanged = false
    @ObservationIgnored private var stoppedSearch = false
    @ObservationIgnored private(set) var checkingChanges = false
    @ObservationIgnored private var changedPreview: String?
    @ObservationIgnored private var changedFile: String?
    @ObservationIgnored private var watcher: DirectoryMonitor?
    @ObservationIgnored private(set) var index = FileIndex()
    @ObservationIgnored weak var listView: NSView?
    @ObservationIgnored weak var owner: Workspace?
    @ObservationIgnored private var applyingView = false
    @ObservationIgnored private var baselineView: TabState.Side?

    init(_ url: URL, grid: Bool? = nil, mode: BrowserMode? = nil) {
        root = url
        let saved = BrowserMode(rawValue: defaults.string(forKey: "browserMode") ?? "")
        self.mode = mode ?? grid.map { $0 ? .grid : .list } ?? saved ?? (defaults.bool(forKey: "grid") ? .grid : .list)
        hidden = defaults.bool(forKey: "hidden")
        foldersFirst = defaults.object(forKey: "foldersFirst") as? Bool ?? true
        baselineView = TabState.Side(self)
        restoreFolderView()
    }

    /// Populate the new side before its first appearance. The two sides
    /// never share watchers, selection, history, or in-flight queries.
    convenience init(copying source: Pane) {
        self.init(source.root, mode: source.mode)
        applyView(TabState.Side(source))
        spot = source.spot
        searchOrder = source.searchOrder
        searchAscending = source.searchAscending
        if source.selection.count == 1, let item = source.firstSelected {
            pendingSelection = [item.url]
        } else if source.selection.isEmpty, source.pendingSelection?.count == 1 {
            pendingSelection = source.pendingSelection
        }
    }

    @discardableResult private func rememberView() -> Bool {
        guard !applyingView else { return true }
        let preferences = Preferences.shared
        if preferences.rememberFolderViews {
            preferences.setFolderView(TabState.Side(self))
            return true
        }
        baselineView = TabState.Side(self)
        return false
    }

    /// Apply a complete view before the first read. This deliberately bypasses
    /// global defaults, focus requests and sizing on the outgoing folder.
    func applyView(_ view: TabState.Side) {
        applyingView = true
        defer { applyingView = false }
        mode = view.mode ?? (view.grid ? .grid : .list)
        order = view.order == .relevance ? .name : view.order
        ascending = view.ascending
        if view.columns.contains(.name), !view.columns.contains(.relevance),
            Set(view.columns).count == view.columns.count
        {
            columns = view.columns
            adaptiveColumns = view.adaptive
        }
        if let size = view.iconSize { iconSize = min(176, max(56, size)) }
        if !Preferences.shared.rememberFolderViews { baselineView = TabState.Side(self) }
    }

    private func restoreFolderView() {
        let preferences = Preferences.shared
        guard preferences.rememberFolderViews,
            let view = preferences.folderViews.first(where: { $0.path == root.path }) ?? baselineView
        else { return }
        applyView(view)
    }

    deinit {
        work?.cancel()
        refreshTimer?.cancel()
        reordering?.cancel()
        sizeTimer?.cancel()
    }

    func focus() {
        DispatchQueue.main.async { [weak self] in
            if let self, self.displayed, let owner = self.owner, owner.pane === self,
                let view = self.listView, let window = view.window, window.attachedSheet == nil,
                !owner.paletteVisible, owner.gallery == nil, owner.reader == nil, owner.assistant == nil
            {
                window.makeFirstResponder(view)
            }
        }
    }

    func activate() { owner?.activate(self) }

    static func folderError(_ error: Error, at folder: URL) -> String {
        let issue = error as NSError
        guard issue.domain == NSPOSIXErrorDomain else { return issue.localizedDescription }
        if issue.code == ENOENT {
            return "“\(folder.displayName)” is unavailable. Reconnect its drive or choose another folder."
        }
        if issue.code == EPERM || issue.code == EACCES {
            return
                "Access denied. Check folder permissions and Rove’s access in System Settings → Privacy & Security → Files & Folders."
        }
        return issue.localizedDescription
    }

    func start(delivery: SearchDelivery? = nil) {
        guard !displayed else { return }
        displayed = true
        owner?.sizes.observe(id) { [weak self] path in
            guard let self, self.viewport.contains(path) else { return }
            self.refreshSize?(path)
            if self.sort.usesTotals && !SizePolicy.automatic(path) { self.scheduleSizeSort() }
        }
        let first = watcher == nil
        if first { watch() }
        if needsRefresh || first {
            reload(reset: first && rows.isEmpty, invalidate: needsRefresh, select: pendingSelection, delivery: delivery)
            needsRefresh = false
        } else {
            // The retained Gallery view may have neither remounted nor
            // received a revision after the last window closed.
            selectGalleryItemIfNeeded()
            configureSizes()
        }
    }

    func selectGalleryItemIfNeeded() {
        guard mode == .gallery, !rows.isEmpty, selection.isEmpty else { return }
        selection = [0]
        reveal &+= 1
    }

    func leave() {
        finishSpring(accepted: false)
        displayed = false
        if !recursive { index.invalidateSubfolders() }
        owner?.sizes.observe(id, nil)
        owner?.sizes.untrack(id)
        sizeTimer?.cancel()
        sizeTimer = nil
        // Stop can cancel a scan before its first snapshot, even though
        // loading is already false by the time the tab goes away.
        if let watcher, !searching, unfiltered == nil || !watcher.tracking {
            needsRefresh = true
        }
        if loading || checkingChanges || treeChanged || refreshTimer != nil || reordering != nil {
            needsRefresh = true
            refreshTimer?.cancel()
            refreshTimer = nil
            reordering?.cancel()
            reordering = nil
            sortID = UUID()
            stop()
        }
    }

    /// Only under memory pressure. Don't expand a compact Select All index
    /// set into thousands of URLs on the main thread while reclaiming RAM.
    static let retainedSelectionLimit = 256

    func trimInactiveListing() {
        guard !displayed, watcher != nil, !loading, reordering == nil else { return }
        index.invalidate()
        if !searching, pendingSelection == nil, !selection.isEmpty {
            guard selection.count <= Self.retainedSelectionLimit else { return }
            pendingSelection = selected.map(\.url)
        }

        let old = (unfiltered, unfilteredInventory, outline, rows, inventory, ranked, excerpts)
        defer { DispatchQueue.global(qos: .utility).async { withExtendedLifetime(old) {} } }
        unfiltered = nil
        unfilteredInventory = FolderInventory(paths: [])
        outline = nil
        // Keep the query, current results, selection and change stream.
        // Clearing the search will reread the unfiltered folder.
        guard !searching else { return }
        watcher = nil
        needsRefresh = true
        selection = []
        rows = []
        ranked = nil
        excerpts = [:]
        inventory = unfilteredInventory
        viewport = []
        revision &+= 1
    }

    /// The last window can be reopened in place. Drop transient search,
    /// selection and navigation state just as a restored tab would.
    func suspendForReopen() {
        leave()
        pendingSelection = nil
        selection = []
        past.removeAll()
        future.removeAll()
        if searching || !query.isEmpty || !expanded.isEmpty || error != nil {
            spot = Location(root: root)
            expanded.removeAll()
            outline = nil
            ranked = nil
            excerpts = [:]
            rows = []
            revision &+= 1
            needsRefresh = true
        }
        scrollReset &+= 1
    }

    /// A hidden tab keeps its ready-to-display rows. Changes coalesce to a
    /// single refresh next time it appears, even during a build or bulk copy.
    func refresh(select: [URL]? = nil) {
        refreshTimer?.cancel()
        refreshTimer = nil
        // A parent refresh can arrive before the child monitor reports a
        // write. The child's directory timestamp may not change at all.
        if let item = firstSelected, item.isDirectory {
            owner?.library.history.invalidate(item.id)
        }
        guard displayed else {
            needsRefresh = true
            if let select { pendingSelection = select }
            return
        }
        reload(invalidate: true, select: select)
    }

    /// Showing hidden files or receiving a write can move a visible item by
    /// hundreds of rows. Follow it only if the user was still looking at it.
    private func selectionMovedOnScreen(to next: IndexSet) -> Bool {
        guard selection.count == 1, next.count == 1, let old = selection.first, let new = next.first,
            old != new, let view = listView
        else { return false }
        if let table = view as? NSTableView, old < table.numberOfRows {
            return table.visibleRect.intersects(table.rect(ofRow: old))
        }
        if let grid = view as? NSCollectionView {
            return grid.indexPathsForVisibleItems().contains(IndexPath(item: old, section: 0))
        }
        return false
    }

    /// Keep a moved tab in place, without synthesizing a new history entry or
    /// stealing focus from the window that initiated the operation.
    func follow(_ moves: FileRelocations) -> [URL]? {
        func update(_ locations: inout [Location]) {
            for index in locations.indices {
                if let path = moves.replacement(for: locations[index].root.path) {
                    locations[index].root = .folder(path)
                }
            }
        }
        if !past.isEmpty { update(&past) }
        if !future.isEmpty { update(&future) }
        let next = moves.replacement(for: root.path)
        let branches = Set(expanded.map { moves.replacement(for: $0) ?? $0 })
        let movedSelection =
            firstSelected.map { moves.replacement(for: $0.id) != nil }
            ?? pendingSelection?.contains { moves.replacement(for: $0.path) != nil } ?? false
        guard next != nil || branches != expanded || movedSelection else { return nil }
        let keep = (pendingSelection ?? selected.map(\.url)).map(moves.updated)
        expanded = branches
        outline = nil
        if let next {
            if let owner, owner.paletteVisible, owner.pane === self { owner.endPaletteForNavigation() }
            stop()
            spot.root = .folder(next)
            watcher = nil
            if displayed { watch() }
            // Stale rows may now identify different files after a swap.
            rows = []
            selection = []
            ranked = nil
            unfiltered = nil
            excerpts = [:]
            revision &+= 1
            owner?.sizes.untrack(id)
        }
        return keep
    }

    private func watch(_ existing: DirectoryMonitor? = nil) {
        nextCheck = nil
        watcher = existing ?? DirectoryMonitor(root)
        // Directory descriptors miss edits to the contents of existing files.
        let path = root.path
        let prefix = path == "/" ? "/" : path + "/"
        let alias = prefix.hasPrefix("/tmp/") || prefix.hasPrefix("/var/") || prefix.hasPrefix("/etc/")
        let physical = alias ? "/private" + prefix : prefix
        watcher?.onChange = { [weak self] paths in
            guard let self, self.root.path == path, !self.needsRefresh else { return }
            // A write to a dotfile directly under this root cannot affect
            // any visible row. A rename or deletion also sends a directory
            // event. Keep that event and any uncertain paths.
            if !self.hidden, self.watcher?.tracking == true, let paths, !paths.isEmpty,
                paths.allSatisfy({ event in
                    let start = alias && event.hasPrefix(physical) ? physical : prefix
                    guard event.hasPrefix(start) else { return false }
                    let name = event.dropFirst(start.count)
                    return name.first == "." && name != "." && name != ".." && !name.contains("/")
                })
            {
                return
            }
            TagBadges.shared.invalidate(paths: paths ?? [path])
            if self.searching && self.recursive
                || paths?.contains(where: { path in
                    if path == self.root.path { return true }
                    let start = alias && path.hasPrefix(physical) ? physical : prefix
                    guard path.hasPrefix(start) else { return false }
                    let relative = path.dropFirst(start.count)
                    guard let end = relative.lastIndex(of: "/") else { return true }
                    return !self.expanded.isEmpty && self.expanded.contains(prefix + relative[..<end])
                }) != false
            {
                if self.searching && self.recursive, let paths {
                    // Ignore writes in branches excluded by the recursive scanner.
                    guard
                        paths.isEmpty
                            || paths.contains(where: { event in
                                let file = alias && event.hasPrefix(physical) ? String(event.dropFirst(8)) : event
                                return FileIndex.canAffectRecursiveSearch(file, root: path, hidden: self.hidden)
                            })
                    else { return }
                }
                // A directory descriptor reports only the root for a sibling
                // insertion. File events identify the actual preview to reload.
                // Treat a lost batch or an unavailable watch as uncertain.
                if let id = self.firstSelected?.id {
                    let item = alias ? "/private" + id : id
                    if self.watcher?.tracking != true || paths?.isEmpty != false
                        || paths?.contains(where: {
                            $0 == id || $0 == item || $0.hasPrefix(id + "/") || $0.hasPrefix(item + "/")
                        }) == true
                    {
                        self.changedPreview = id
                    }
                }
                var file: String?
                if !self.searching || self.recursive, paths?.count == 1, let event = paths?.first {
                    let logical = alias && event.hasPrefix(physical) ? String(event.dropFirst(8)) : event
                    if logical.hasPrefix(prefix), self.recursive || !logical.dropFirst(prefix.count).contains("/") {
                        file = logical
                    }
                }
                self.changed(file: file)
            } else {
                // Invalidate the cached tree conservatively. Only wake an
                // open picker for a path its scanner can actually include.
                self.index.invalidateSubfolders()
                if let notify = self.indexChanged, let paths,
                    paths.contains(where: { event in
                        let file = alias && event.hasPrefix(physical) ? String(event.dropFirst(8)) : event
                        return FileIndex.canAffectRecursiveSearch(file, root: path, hidden: self.hidden)
                    })
                {
                    notify(true)
                }
                // Updating a file inside the selected child need not reload
                // the entire parent. Refresh just its immediate preview.
                if self.displayed, let selected = self.firstSelected, selected.isDirectory, let paths {
                    let child = selected.id + "/"
                    let resolved = alias ? "/private" + child : child
                    if paths.contains(where: { event in
                        let start = alias && event.hasPrefix(resolved) ? resolved : child
                        guard event.hasPrefix(start) else { return false }
                        return !event.dropFirst(start.count).contains("/")
                    }) {
                        self.owner?.library.history.invalidate(selected.id)
                        self.itemPreviewVersion &+= 1
                    }
                }
            }
        }
    }

    private func changed(file: String?) {
        guard displayed else {
            needsRefresh = true
            return
        }
        if searching && recursive && stoppedSearch {
            index.invalidate()
            unfiltered = nil
            return
        }
        // A root event, multiple names or an uncertain batch requires the
        // full reader. A repeated write to one known file can stay local.
        if !treeChanged { changedFile = file } else if changedFile != file { changedFile = nil }
        treeChanged = true
        scheduleWatchCheck()
    }

    private func resetWatchChanges() {
        refreshTimer?.cancel()
        refreshTimer = nil
        treeChanged = false
        checkingChanges = false
        changedFile = nil
        changedPreview = nil
        index.invalidate()
        unfiltered = nil
    }

    // Leave time for typing and other work between expensive walks. The
    // delay is measured from the first edit or the end of the current scan.
    nonisolated static func watchDelay(after cost: Duration, recursive: Bool) -> Duration {
        let minimum = Duration.milliseconds(recursive ? 650 : 200)
        let maximum = Duration.seconds(recursive ? 3 : 1)
        return min(maximum, max(minimum, cost * 8))
    }

    // A single, known file can skip the initial coalescing delay. The
    // worker must still verify the stamp, name and current metadata.
    private var pendingFileUpdate: (path: String, stamp: DirectoryWatch.Stamp)? {
        guard !searching, order == .name, mode != .list || expanded.isEmpty, outline == nil,
            unfiltered != nil, let changedFile, let stamp = watcher?.listingStamp
        else { return nil }
        return (changedFile, stamp)
    }

    nonisolated static func watchDeadline(
        now: ContinuousClock.Instant, recursive: Bool, singleFile: Bool,
        next: (recursive: Bool, time: ContinuousClock.Instant)?
    ) -> ContinuousClock.Instant {
        // Check a known file as soon as the event arrives. Subsequent
        // notifications still obey the same limit as a full directory read.
        let first = singleFile && !recursive ? now : now.advanced(by: watchDelay(after: .zero, recursive: recursive))
        guard let next, next.recursive == recursive else { return first }
        return max(first, next.time)
    }

    private func scheduleWatchCheck() {
        guard treeChanged, displayed, refreshTimer == nil, !loading, !checkingChanges else { return }
        let deep = searching && recursive
        // Back off only during sustained writes. A single change after idle
        // should never pay for an expensive walk that finished long ago.
        let deadline = Self.watchDeadline(
            now: .now, recursive: deep, singleFile: pendingFileUpdate != nil, next: nextCheck)
        // Do not restart the timer on subsequent events. A write during
        // a running check arms just one follow-up when the result arrives.
        refreshTimer = Task { [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.refreshTimer = nil
            guard self.treeChanged, self.displayed, !self.loading, !self.checkingChanges else { return }
            self.reload(invalidate: true, backgroundCheck: true)
        }
    }

    private struct SpringOrigin {
        let location: Location
        let mode: BrowserMode
        let selected: [URL]
        let expanded: Set<String>
    }
    private var spring: SpringOrigin?

    /// A spring-loaded pane keeps its NSDraggingDestination alive. Defer
    /// history, recent folders and per-folder layouts until a drop succeeds.
    func springOpen(_ folder: URL) {
        guard folder.path != root.path else { return }
        if spring == nil {
            spring = SpringOrigin(location: spot, mode: displayMode, selected: selected.map(\.url), expanded: expanded)
        }
        expanded.removeAll()
        outline = nil
        refreshTimer?.cancel()
        refreshTimer = nil
        spot = Location(root: folder)
        watch()
        reload(reset: true, invalidate: true)
    }

    func finishSpring(accepted: Bool) {
        guard let origin = spring else { return }
        spring = nil
        if accepted {
            past.append(origin.location)
            if past.count > 120 { past.removeFirst() }
            future.removeAll()
            searchOrder = .relevance
            owner?.record(root)
            if Preferences.shared.rememberFolderViews {
                restoreFolderView()
                reload(reset: true)
            }
        } else {
            refreshTimer?.cancel()
            refreshTimer = nil
            spot = origin.location
            expanded = origin.expanded
            outline = nil
            watch()
            reload(reset: true, invalidate: true, select: origin.selected)
        }
    }

    func go(_ target: URL, query: String = "", recursive: Bool = false, flat: Bool = false, select: [URL]? = nil) {
        let origin = spot
        set(
            Location(root: target, query: query, recursive: flat || (recursive && !query.isEmpty), flat: flat),
            select: select)
        if origin.root.path != target.path || origin.searching {
            past.append(origin)
            if past.count > 120 { past.removeFirst() }
        }
        future.removeAll()
    }

    private func set(_ target: Location, select: [URL]? = nil) {
        if let owner, owner.paletteVisible, owner.pane === self { owner.endPaletteForNavigation() }
        let changed = root.path != target.root.path
        var ready: DirectoryHistory.Snapshot?
        var opening: DirectoryHistory.Preparation?
        var shown = false
        if changed, !target.searching, !Preferences.shared.rememberFolderViews {
            let key = DirectoryHistory.Key(self, destination: target.root)
            if displayed { opening = owner?.library.history.claim(key) }
            if opening == nil { ready = owner?.library.history.take(key) }
        }
        let leaving = changed ? saveListing() : nil
        if let ready, displayed, !searching, !loading, expanded.isEmpty, outline == nil, displayMode == .list,
            let table = listView as? FileTable, let quick = quickSelection(ready, select: select)
        {
            if let leaving { shown = table.restore?(leaving, ready, quick) == true }
            if !shown { shown = table.transition?(ready.rows, quick) == true }
        }
        spring = nil
        spot = target
        searchOrder = .relevance
        if changed {
            expanded.removeAll()
            outline = nil
            restoreFolderView()
            refreshTimer?.cancel()
            refreshTimer = nil
            owner?.record(root)
            if opening == nil, !target.searching,
                let snapshot = ready ?? owner?.library.history.take(DirectoryHistory.Key(self))
            {
                restoreListing(snapshot, select: select, shown: shown)
                focus()
                return
            }
            watch(opening?.monitor)
            if let opening {
                let onChange = opening.monitor.onChange
                opening.monitor.onChange = { [weak opening] paths in
                    opening?.invalidate()
                    onChange?(paths)
                }
            }
        }
        reload(reset: true, invalidate: changed, select: select, opening: opening)
        focus()
    }

    var canKeepListing: Bool {
        displayed && !loading && !needsRefresh && !checkingChanges && !treeChanged
            && error == nil && !searching && !order.usesTotals
            && spring == nil && expanded.isEmpty && outline == nil && reordering == nil && refreshTimer == nil
            && watcher?.path == root.path && unfiltered != nil
    }

    private func saveListing() -> DirectoryHistory.Snapshot? {
        guard canKeepListing, let watcher, let owner, let unfiltered else { return nil }
        let snapshot = DirectoryHistory.Snapshot(
            key: .init(self), rows: unfiltered, index: index, inventory: unfilteredInventory,
            monitor: watcher, selection: selection)
        guard owner.library.history.store(snapshot) else { return nil }
        index = FileIndex()
        self.watcher = nil
        return snapshot
    }

    private func quickSelection(_ snapshot: DirectoryHistory.Snapshot, select: [URL]?) -> IndexSet? {
        guard let select, !select.isEmpty else { return [] }
        guard select.count == 1, snapshot.selection.count == 1, let old = snapshot.selection.first,
            snapshot.rows.indices.contains(old), snapshot.rows[old].id == select[0].path
        else { return nil }
        return snapshot.selection
    }

    private func restoreListing(_ snapshot: DirectoryHistory.Snapshot, select: [URL]?, shown: Bool) {
        stop()
        reordering?.cancel()
        reordering = nil
        sortID = UUID()
        sortAgain = false
        needsRefresh = false
        pendingSelection = nil
        index = snapshot.index
        watch(snapshot.monitor)
        unfiltered = snapshot.rows
        rows = snapshot.rows
        excerpts = [:]
        ranked = nil
        scanned = rows.count
        matched = rows.count
        skipped = 0
        error = nil
        if let quick = quickSelection(snapshot, select: select) {
            selection = quick
        } else {
            let keep = Set((select ?? []).map(\.path))
            selection = IndexSet(rows.indices.filter { keep.contains(rows[$0].id) })
        }
        if !selection.isEmpty { reveal &+= 1 }
        unfilteredInventory = snapshot.inventory
        prepareSizing(snapshot.inventory)
        revision &+= 1
        scrollReset &+= 1
        if !shown { presentList() }
    }

    /// On a fresh open, paint the complete list before publishing changes
    /// that also force layout of the inspector, footer and toolbar. Navigation
    /// has already reset scroll, while a restored listing increments it below.
    private func populateList(_ entries: [Entry], restoring: Bool) -> Bool {
        guard displayed, displayMode == .list, !searching, !progressVisible, !entries.isEmpty,
            rows.isEmpty, selection.isEmpty, expanded.isEmpty, excerpts.isEmpty, spring == nil,
            let table = listView as? FileTable, table.pane === self
        else { return false }
        return table.populate(entries, scrollReset: restoring ? scrollReset &+ 1 : scrollReset)
    }

    /// Publish the live table on the same turn as a navigation. The normal
    /// SwiftUI update then sees the matching revision and can skip the reload.
    private func presentList() {
        guard displayed, displayMode == .list, let table = listView as? FileTable,
            table.pane === self, let show = table.presentRows
        else { return }
        table.present(show)
    }

    func back(_ steps: Int = 1) {
        guard steps > 0, steps <= past.count else { return }
        var target = spot
        for _ in 0..<steps {
            future.append(target)
            target = past.removeLast()
        }
        set(target)
    }
    func forward(_ steps: Int = 1) {
        guard steps > 0, steps <= future.count else { return }
        var target = spot
        for _ in 0..<steps {
            past.append(target)
            target = future.removeLast()
        }
        set(target)
    }
    func up() {
        if searching {
            clearSearch()
        } else if root.path != "/" {
            let from = root
            go(from.deletingLastPathComponent(), select: [from])
        }
    }
    private func rememberBrowsingSelection() {
        browsingSelection = unfiltered != nil && !loading && refreshTimer == nil && !needsRefresh ? selection : []
    }

    func clearSearch() {
        guard searching || recursive || !query.isEmpty else {
            focus()
            return
        }
        spot.flat = false
        spot.recursive = false
        spot.query = ""
        reload(reset: true)
        focus()
    }
    func changeSort(_ value: Order, toggle: Bool = true) {
        let forward = (toggle && sort == value) ? !asc : !value.newestFirst
        if searching {
            searchOrder = value
            searchAscending = forward
        } else {
            order = value
            ascending = forward
        }
        configureSizes()
        resort()
    }
    func stop() {
        if treeChanged || checkingChanges { resetWatchChanges() }
        stoppedSearch = searching && recursive
        // Before the first answer any visible rows still describe the
        // previous query. Stop must never make that stale page actionable.
        if beforeFirstMatch {
            selectedRows = []
            if !rows.isEmpty {
                rows = []
                revision &+= 1
            }
            ranked = nil
            excerpts = [:]
            matched = 0
            scanned = 0
            skipped = 0
            prepareSizing(FolderInventory(paths: []))
        }
        resetSearchIntent()
        work?.cancel()
        requestID = UUID()
        loading = false
    }

    private func updateCounts(_ snapshot: SearchSnapshot) {
        if matched != snapshot.matched { matched = snapshot.matched }
        if scanned != snapshot.scanned { scanned = snapshot.scanned }
        if skipped != snapshot.skipped { skipped = snapshot.skipped }
    }

    private func resetSearchIntent() {
        beforeFirstMatch = false
        pendingArrows = 0
        submit = nil
    }

    /// The old rows can remain on screen during an asynchronous keystroke.
    /// Input received before the first matching snapshot belongs to the new
    /// request. Editing again, navigating or cancelling discards that input.
    func whenSearchReady(_ action: @escaping () -> Void) {
        if beforeFirstMatch && loading { submit = action } else { action() }
    }

    func moveResult(_ delta: Int) {
        if beforeFirstMatch && loading {
            pendingArrows = max(0, pendingArrows + delta)
            return
        }
        guard !rows.isEmpty else { return }
        let next = min(rows.count - 1, max(0, (selection.first ?? -1) + delta))
        selection = IndexSet(integer: next)
        reveal &+= 1
    }

    func reload(
        reset: Bool = false, typing: Bool = false, invalidate: Bool = false, select: [URL]? = nil,
        disclosure: Bool = false, delivery: SearchDelivery? = nil, opening: DirectoryHistory.Preparation? = nil,
        backgroundCheck: Bool = false
    ) {
        work?.cancel()
        stoppedSearch = false
        // A new query must not consume a stale cursor while a check is queued.
        if !invalidate && (treeChanged || checkingChanges) && (reset || (searching && recursive)) {
            resetWatchChanges()
        }
        checkingChanges = backgroundCheck
        let checkStart = backgroundCheck ? ContinuousClock.now : nil
        reordering?.cancel()
        reordering = nil
        sortID = UUID()
        sortAgain = false
        let token = UUID()
        requestID = token
        let location = spot
        if reset { noteSelectionIntent() }
        // A tab can be hidden again before its first read completes. Keep
        // deferred URLs until publication, but never carry them into navigation.
        let select = select ?? (reset ? nil : pendingSelection)
        if pendingSelection != nil { pendingSelection = rows.isEmpty && !location.searching ? select : nil }
        resetSearchIntent()
        beforeFirstMatch = location.searching && reset
        let index = index
        let showHidden = hidden
        let order = sort
        let totals = order.usesTotals ? owner?.sizes.totals ?? [:] : [:]
        let asc = asc
        let first = foldersFirst
        let folders = !location.searching && mode == .list ? expanded : []
        let cachedRoots = disclosure && !loading && unfiltered != nil ? (outline?.roots ?? unfiltered) : nil
        let cachedOutline = cachedRoots != nil ? outline : nil
        if disclosure { unfiltered = nil }
        let oneFile = backgroundCheck && invalidate ? pendingFileUpdate : nil
        if invalidate {
            refreshTimer?.cancel()
            refreshTimer = nil
            if !backgroundCheck {
                itemPreviewVersion &+= 1
            } else if let changedPreview, let item = firstSelected, item.id == changedPreview {
                if item.isDirectory { owner?.library.history.invalidate(item.id) }
                itemPreviewVersion &+= 1
            }
            treeChanged = false
            let nestedFile =
                backgroundCheck && location.searching && location.recursive && watcher?.listingStamp != nil
                ? changedFile : nil
            changedFile = nil
            changedPreview = nil
            owner?.library.history.invalidate(location.root.path)
            if oneFile != nil {
                index.invalidateSubfolders()
            } else {
                index.invalidate(recheckingFile: nestedFile)
            }
            unfiltered = nil
        }
        if !backgroundCheck { error = nil }
        if reset && select == nil && !location.searching && !treeChanged, let unfiltered {
            rows = unfiltered
            excerpts = [:]
            ranked = nil
            prepareSizing(unfilteredInventory)
            selection = refreshTimer == nil && !needsRefresh ? browsingSelection : []
            browsingSelection = []
            revision &+= 1
            scrollReset &+= 1
            loading = false
            if !selection.isEmpty { reveal &+= 1 }
            if sort.usesTotals { scheduleSizeSort() }
            return
        }
        let scan =
            opening == nil && cachedRoots == nil && (!location.searching || watcher?.needsWatch == true)
            ? watcher?.prepareScan() : nil
        let treeSearch = location.searching && location.recursive
        let incremental = reset && typing && location.searching && !invalidate
        if incremental {
            calculatingMatches = true
            // A slower query (for example file contents) still gets normal
            // progress and cancellation controls.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) { [weak self] in
                guard let self, self.requestID == token, self.calculatingMatches else { return }
                if treeSearch {
                    // Keep the list and inspector intact through a slow scan.
                    // Arrow keys and Return still target the incoming results.
                    if let text = self.pendingQuery { self.spot.query = text }
                    if !self.busy { self.busy = true }
                } else {
                    self.selection = []
                    self.scrollReset &+= 1
                    self.loading = true
                    self.scanned = 0
                    self.matched = 0
                    self.skipped = 0
                }
            }
        } else if reset {
            owner?.sizes.untrack(id)
            selection = []
            if !typing {
                rows = []
                revision &+= 1
            }
            scrollReset &+= 1
            matched = 0
            scanned = 0
            skipped = 0
        }
        if !incremental && !backgroundCheck { loading = true }
        if let opening {
            // The folder was opened while its inspector scan was still
            // running. Do not start a second read or block the main actor.
            work = Task { [weak self] in
                let snapshot = await opening.finishOpening()
                guard let self, !Task.isCancelled, self.requestID == token else { return }
                if let snapshot, snapshot.key == DirectoryHistory.Key(self) {
                    let shown = select == nil && self.populateList(snapshot.rows, restoring: true)
                    self.restoreListing(snapshot, select: select, shown: shown)
                } else {
                    // A change, replacement or preview limit disqualifies
                    // this cursor. Reconnect before doing a full read.
                    self.watch()
                    self.refresh(select: select)
                }
            }
            return
        }
        let compareListing = backgroundCheck && (location.searching || (folders.isEmpty && outline == nil))
        let prior = compareListing || ((incremental || treeSearch) && ranked != nil) ? rows : nil
        // A refinement with a good page already visible only needs the
        // final ranking. A 256-item progress page would truncate the current
        // list and cause a second layout as soon as the full ranking arrives.
        let keepPage = treeSearch && prior?.isEmpty == false
        let priorExcerpts = excerpts
        let priorRevision = revision
        let priorSelection = selectionVersion
        // Capture the value types once. Build the set of paths off the main
        // actor, even for Select All. A click during the scan still wins.
        let previous = !reset && select == nil && !selection.isEmpty ? (selection, rows) : nil
        let priorInventory = inventory
        let update: @Sendable (SearchSnapshot, Bool, FolderOutline?, DirectoryWatch.Connection?, Int?) -> Void = {
            [weak self] snapshot, done, tree, connection, changedRow in
            guard !Task.isCancelled else { return }
            let sorted: [Entry]
            if let tree {
                sorted = tree.visible
            } else if location.searching {
                sorted = order.sorted(snapshot.entries, ascending: asc, foldersFirst: first, totals: totals)
            } else {
                sorted = snapshot.entries
            }
            // Many prefixes produce exactly the same ordered results. Compare
            // including metadata before touching the live table.
            let same: Bool
            if let changedRow {
                same = prior?[changedRow] == sorted[changedRow]
            } else {
                same = done && prior == sorted && priorExcerpts == snapshot.excerpts
            }
            let inventory: FolderInventory
            if same {
                inventory = priorInventory
            } else if let changedRow, let prior,
                let updated = priorInventory.replacingDirectFile(prior[changedRow], with: sorted[changedRow])
            {
                inventory = updated
            } else {
                inventory = FolderInventory(entries: sorted, depths: tree?.depths ?? [], include: SizePolicy.automatic)
            }
            guard !Task.isCancelled else { return }
            @Sendable func selection(for keep: Set<String>) -> IndexSet {
                if keep.isEmpty {
                    return reset && !location.query.isEmpty && !sorted.isEmpty ? IndexSet(integer: 0) : []
                }
                return IndexSet(sorted.indices.filter { keep.contains(sorted[$0].id) })
            }
            let fixed = select.map { selection(for: Set($0.lazy.map(\.path))) }
            let remapped = previous.map { chosen, entries -> IndexSet in
                if same || changedRow != nil { return chosen }
                if chosen.count == 1, let row = chosen.first, entries.indices.contains(row) {
                    let path = entries[row].id
                    if sorted.indices.contains(row), sorted[row].id == path { return chosen }
                    return sorted.firstIndex { $0.id == path }.map { IndexSet(integer: $0) } ?? []
                }
                return selection(for: Set(chosen.compactMap { entries.indices.contains($0) ? entries[$0].id : nil }))
            }
            guard !Task.isCancelled else { return }
            let apply: SearchDelivery.Update = { [weak self] in
                guard let self, self.requestID == token, self.loading || self.checkingChanges else { return }
                // During a long search, publish the first usable matches once.
                // Further progress updates only the footer. Replacing the list
                // every 150 ms also replaces selection, thumbnails and inspector.
                if treeSearch && !done && (!self.beforeFirstMatch || self.submit != nil || sorted.isEmpty) {
                    self.updateCounts(snapshot)
                    return
                }
                if let connection { scan?.accept(connection) }
                // A click after the scan started belongs to the old rows. Map
                // those files into the new listing instead of using stale indexes.
                let requested = self.selectionVersion == priorSelection ? fixed : nil
                let keepSelection =
                    incremental && treeSearch && same && self.revision == priorRevision && !self.selectedRows.isEmpty
                let mapped = self.revision == priorRevision && self.selectionVersion == priorSelection ? remapped : nil
                let nextSelection =
                    requested ?? mapped
                    ?? (keepSelection ? self.selectedRows : selection(for: Set(self.selected.lazy.map(\.id))))
                let keepInView =
                    done && invalidate && !reset && requested == nil && self.selectionMovedOnScreen(to: nextSelection)
                // Refine a current-folder search in the existing table before the
                // inspector and status bar observe a new selection. Excerpts
                // and queued arrow keys need the normal layout.
                // After a partial result the visible page has at most 256
                // entries. Compare that small page here. The worker compared
                // the potentially much larger previous final page above.
                let reuse =
                    self.revision == priorRevision
                    ? same && (self.calculatingMatches || treeSearch || backgroundCheck)
                    : treeSearch && self.rows.count <= 256 && self.rows == sorted && self.excerpts == snapshot.excerpts
                let presentedSearch =
                    !reuse && done && self.calculatingMatches && self.pendingArrows == 0
                    && self.excerpts.isEmpty && snapshot.excerpts.isEmpty && self.displayed
                    && self.displayMode == .list
                    && (self.listView as? FileTable)?.transition?(sorted, nextSelection) == true
                let presentedFolder =
                    done && reset && !location.searching && !disclosure && tree == nil
                    && select == nil && nextSelection.isEmpty && self.populateList(sorted, restoring: false)
                if self.calculatingMatches {
                    self.loading = !done
                    if !reuse || !treeSearch { self.scrollReset &+= 1 }
                }
                self.ranked = location.searching ? snapshot.entries : nil
                if !location.searching {
                    self.unfiltered = reuse ? self.rows : sorted
                    self.unfilteredInventory = inventory
                    self.outline = tree
                    if let tree {
                        self.expanded = Set(tree.children.keys)
                        if let failure = tree.failure { self.owner?.flash(failure) }
                    }
                }
                if !reuse {
                    self.rows = sorted
                    self.excerpts = snapshot.excerpts
                    if let changedRow, self.revision == priorRevision {
                        // Only a regular file changed. Keep folder size jobs
                        // and the viewport, but publish the new byte count.
                        self.inventory = inventory
                        self.inventoryVersion &+= 1
                        self.fileUpdate = (priorRevision &+ 1, changedRow)
                    } else {
                        self.prepareSizing(inventory)
                    }
                    self.revision &+= 1
                }
                // A scan can publish partial results. That is not a new
                // selection by the user and must not cancel the next batch.
                if self.selectedRows != nextSelection { self.selectedRows = nextSelection }
                // A retained Gallery can receive a new listing before the
                // window is back on screen. Select only from the fresh rows.
                if done, self.displayed, !location.searching, select == nil {
                    self.selectGalleryItemIfNeeded()
                }
                self.updateCounts(snapshot)
                if self.beforeFirstMatch && (!sorted.isEmpty || done) {
                    self.beforeFirstMatch = false
                    if self.pendingArrows > 0 { self.moveResult(self.pendingArrows) }
                    self.pendingArrows = 0
                }
                if done {
                    self.pendingSelection = nil
                    self.checkingChanges = false
                    if let checkStart {
                        let now = ContinuousClock.now
                        let delay = Self.watchDelay(after: checkStart.duration(to: now), recursive: treeSearch)
                        self.nextCheck = (treeSearch, now.advanced(by: delay))
                        if self.error != nil { self.error = nil }
                    } else {
                        self.loading = false
                    }
                    self.scheduleWatchCheck()
                    if self.sortAgain && self.sort.usesTotals {
                        self.sortAgain = false
                        self.scheduleSizeSort()
                    }
                    if invalidate { self.indexChanged?(false) }
                    if requested != nil || keepInView { self.reveal &+= 1 }
                    if reset && !disclosure && !presentedSearch && !presentedFolder && !reuse { self.presentList() }
                    let opening = self.submit
                    self.submit = nil
                    opening?()
                }
            }
            if done, let delivery {
                delivery.post(apply)
            } else {
                Task { @MainActor in apply() }
            }
        }
        // Finish a bounded refinement during the key event. After a sparse
        // result, a broader edit still goes to the worker.
        if incremental, !treeSearch, delivery != nil, scan == nil, order == .relevance,
            let result = index.cachedNameSearch(
                location.root, query: location.query, hidden: showHidden,
                allowFullScan: prior.map { $0.count >= 128 } ?? true)
        {
            work = nil
            update(result, true, nil, nil, nil)
            return
        }
        work = Task.detached(priority: .userInitiated) { [weak self] in
            guard !Task.isCancelled else { return }
            let connection = await scan?.connection.value
            do {
                try Task.checkCancellation()
                if location.searching {
                    let result = try index.search(
                        location.root, query: location.query, hidden: showHidden,
                        recursive: location.recursive, reportProgress: !backgroundCheck && !keepPage
                    ) { update($0, false, nil, nil, nil) }
                    update(result, true, nil, connection, nil)
                } else {
                    func read(_ url: URL, with index: FileIndex) throws -> [Entry] {
                        if order == .name {
                            return try index.list(url, hidden: showHidden, nameOrder: (asc, first))
                        }
                        let entries = try index.list(url, hidden: showHidden)
                        try Task.checkCancellation()
                        return order.sorted(entries, ascending: asc, foldersFirst: first, totals: totals)
                    }
                    // Reuse the name index only for the same directory and
                    // stamp. Any uncertainty takes the normal listing path.
                    if let oneFile, connection?.stamp == oneFile.stamp, let prior,
                        let patch = index.refreshFile(oneFile.path, in: location.root, hidden: showHidden, rows: prior)
                    {
                        let count = patch.entries.count
                        update(
                            SearchSnapshot(entries: patch.entries, scanned: count, matched: count, skipped: 0),
                            true, nil, connection, patch.row)
                        return
                    }
                    let items = try cachedRoots ?? read(location.root, with: index)
                    try Task.checkCancellation()
                    let tree =
                        folders.isEmpty
                        ? nil
                        : try FolderOutline.read(
                            roots: items, expanded: folders, previous: cachedOutline,
                            readChildren: { try read($0, with: FileIndex()) })
                    update(
                        SearchSnapshot(entries: items, scanned: items.count, matched: items.count, skipped: 0), true,
                        tree, connection, nil)
                }
            } catch {
                if Task.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self, self.requestID == token else { return }
                    if let connection { scan?.accept(connection) }
                    self.rows = []
                    self.outline = nil
                    self.prepareSizing(FolderInventory(paths: []))
                    self.selection = []
                    self.revision &+= 1
                    self.ranked = nil
                    self.excerpts = [:]
                    self.error = Self.folderError(error, at: location.root)
                    self.pendingSelection = nil
                    self.resetSearchIntent()
                    self.checkingChanges = false
                    self.loading = false
                    self.scheduleWatchCheck()
                    if invalidate { self.indexChanged?(false) }
                }
            }
        }
    }
}

@Observable @MainActor
final class Page: Identifiable {
    nonisolated let id = UUID()
    var left: Pane
    var right: Pane?
    var placement: TabPlacement?
    var splitOrigin: SplitOrigin?
    @ObservationIgnored var splitConsoles: [UUID: UUID] = [:]
    // Zoom belongs to the live tab, outside the persisted split layout.
    // External folder requests can activate a pane without using the menu.
    var zoomed = false
    var active: Pane {
        didSet { if active !== oldValue { zoomed = false } }
    }
    var ratio: CGFloat = 0.5
    var splitLength: CGFloat = 0
    var stacked = false
    var comparing = false
    var sessions = [TerminalSession]()
    var consoleID: UUID?
    var consoleVisible = false
    var consoleHeight: CGFloat = 278
    var session: TerminalSession? { sessions.first { $0.id == consoleID } ?? sessions.last }
    var splitIcon: String { stacked ? "rectangle.split.1x2" : "rectangle.split.2x1" }
    var tabTitle: String {
        if let right, right.root != left.root { return left.root.displayName + "  ·  " + right.root.displayName }
        return active.root.displayName
    }
    convenience init(_ root: URL, owner: Workspace, grid: Bool? = nil, mode: BrowserMode? = nil) {
        self.init(pane: Pane(root, grid: grid, mode: mode), owner: owner)
    }
    init(pane: Pane, owner: Workspace) {
        left = pane
        active = pane
        pane.owner = owner
    }
    var other: Pane? { active === left ? right : left }
    var visibleOther: Pane? { zoomed ? nil : other }
    var panes: [Pane] { [left, right].compactMap { $0 } }
}

struct Bookmark: Codable, Identifiable {
    var id = UUID()
    var path: String
    let query: String
    let recursive: Bool
    let flat: Bool
    var url: URL { .folder(path) }
    var title: String { query.isEmpty ? (flat ? "All in " + url.displayName : url.displayName) : query }
}
