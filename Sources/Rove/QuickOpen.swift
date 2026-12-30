import AppKit
import RoveCore

/// One picker belongs to the pane that opened it. File rows, the text field
/// and the overlay live in CommandPalette. Only this request state is new.
@MainActor final class QuickOpenSession {
    enum Action { case open, reveal, right, below }
    enum Scope: Int, CaseIterable {
        case here, subfolders, mac

        func next(backwards: Bool = false) -> Self {
            let count = Self.allCases.count
            let i = (rawValue + (backwards ? count - 1 : 1)) % count
            return Self.allCases[i]
        }
    }

    static let limit = 200

    let pane: Pane
    let root: URL
    private(set) var scope = Scope.here
    var recursive: Bool { scope == .subfolders }
    var scopeTitle: String { scope == .mac ? "This Mac" : root.displayName }
    private(set) var query = QuickOpenQuery("")
    private(set) var ready = false
    private(set) var loading = false
    private(set) var incomplete = false
    var pendingMove = 0
    var pendingAction: Action?
    var moved = false

    private let prefixBytes: Int
    private var chosenScope = Scope.here
    private var spotlight: (any SpotlightSearching)?
    private var spotlightPage: SearchSnapshot?
    private var refreshTask: Task<Void, Never>?
    private var needsRefresh = false
    private var nextRefresh = ContinuousClock.now
    private var hidden = false
    private var usedSubfolders = false
    private var generation = 0
    private var work: Task<Void, Never>?
    private let present: (SearchSnapshot?, Bool) -> Void

    init(
        _ pane: Pane, spotlight: (any SpotlightSearching)? = nil,
        present: @escaping (SearchSnapshot?, Bool) -> Void
    ) {
        self.pane = pane
        self.spotlight = spotlight
        root = pane.root
        let path = root.path
        prefixBytes = path == "/" ? 1 : path.utf8.count + 1
        self.present = present
        hidden = pane.hidden
        pane.indexChanged = { [weak self] deep in
            guard let self, !deep || self.recursive else { return }
            guard self.root == self.pane.root else {
                self.present(nil, false)
                return
            }
            if self.hidden != self.pane.hidden {
                self.search(self.query.text, refresh: true)
            } else if self.scope != .mac {
                self.needsRefresh = true
                self.scheduleRefresh()
            }
        }
    }

    private func scheduleRefresh() {
        guard needsRefresh, !loading, refreshTask == nil else { return }
        let earliest = nextRefresh
        if earliest <= .now {
            search(query.text, refresh: true)
            return
        }
        refreshTask = Task { [weak self] in
            do { try await Task.sleep(until: earliest, clock: .continuous) } catch { return }
            guard let self, !Task.isCancelled, self.needsRefresh else { return }
            self.refreshTask = nil
            self.search(self.query.text, refresh: true)
        }
    }

    deinit {
        work?.cancel()
        refreshTask?.cancel()
    }

    func close() {
        generation &+= 1
        work?.cancel()
        work = nil
        spotlight?.cancel()
        spotlightPage = nil
        refreshTask?.cancel()
        refreshTask = nil
        needsRefresh = false
        pane.indexChanged = nil
        guard usedSubfolders, !pane.recursive, pane.root == root else { return }
        if pane.displayed && DirectoryMonitor.canCache(root.path) {
            pane.index.finishQuickOpen()
        } else {
            pane.index.invalidateSubfolders()
        }
    }

    @discardableResult
    func search(_ text: String, scope choice: Scope? = nil, refresh: Bool = false) -> SearchDelivery? {
        work?.cancel()
        work = nil
        refreshTask?.cancel()
        refreshTask = nil
        needsRefresh = false
        // A background refresh of the same visible query keeps its selected
        // URL actionable. Never queue Return against a replacement row.
        let currentPage = refresh && ready && hidden == pane.hidden
        hidden = pane.hidden
        if refresh { nextRefresh = .now.advanced(by: .milliseconds(500)) }
        generation &+= 1
        spotlight?.cancel()
        spotlightPage = nil
        incomplete = false
        let request = generation
        let next = QuickOpenQuery(text)
        // A slash widens the scope only while typing a path. Removing it
        // restores the user's choice from the segmented control or Tab.
        if let choice {
            chosenScope = choice
            scope = choice
        } else if chosenScope != .mac && next.includesPath != query.includesPath {
            scope = next.includesPath ? .subfolders : chosenScope
        }
        query = next
        if recursive { usedSubfolders = true }
        if !refresh {
            pendingMove = 0
            pendingAction = nil
            moved = false
        }
        ready = currentPage
        loading = true

        // A system-wide query is opt-in. The common path never starts
        // Spotlight or asks macOS for metadata outside the current folder.
        if scope == .mac {
            let files = spotlight ?? SpotlightFiles()
            spotlight = files
            files.search(text, hidden: hidden, limit: Self.limit) { [weak self] result, done in
                self?.accept(result, done: done, request: request, refresh: refresh)
            }
            return nil
        }

        // Reuse the pane's sorted rows for the first frame. An expanded list
        // or a loading pane can instead ask the index for the direct children.
        if next.isEmpty, !recursive, !pane.loading, let rows = pane.unfiltered, pane.outline == nil {
            ready = true
            loading = false
            let snapshot = SearchSnapshot(
                entries: Array(rows.prefix(Self.limit)), scanned: rows.count, matched: rows.count, skipped: 0)
            present(snapshot, refresh)
            return nil
        }

        let delivery = SearchDelivery()
        let receive: @Sendable (SearchSnapshot?, Bool) -> Void = { [weak self] result, done in
            let apply: SearchDelivery.Update = { [weak self] in
                self?.accept(result, done: done, request: request, refresh: refresh)
            }
            if done { delivery.post(apply) } else { DispatchQueue.main.async { apply() } }
        }
        let limit = Self.limit
        work = Task.detached(priority: .userInitiated) { [index = pane.index, root, hidden = pane.hidden, recursive] in
            let result = try? index.quickOpen(
                root, query: next, hidden: hidden, recursive: recursive, limit: limit, reportProgress: !refresh
            ) {
                receive($0, false)
            }
            if !Task.isCancelled { receive(result, true) }
        }
        return delivery
    }

    private func accept(_ result: SearchSnapshot?, done: Bool, request: Int, refresh: Bool) {
        guard request == generation, loading else { return }
        var page = result
        if scope == .mac {
            if done {
                // A failed wider query may leave a useful, verified page from
                // this request. A successful empty result always supersedes it.
                if result == nil {
                    pendingMove = 0
                    pendingAction = nil
                    page = spotlightPage
                    incomplete = page != nil
                }
                spotlightPage = nil
            } else if let result, !result.entries.isEmpty {
                spotlightPage = result
            }
        }
        // Never replace a visible result with an incomplete page from the
        // same query. Keep the first useful page stable until ranking ends.
        guard done || (!refresh && !ready && result?.entries.isEmpty == false) else { return }
        let continuing = ready
        ready = true
        if done {
            loading = false
            work = nil
        }
        present(page, refresh || continuing)
        if done { scheduleRefresh() }
    }

    func folder(of entry: Entry) -> String {
        if scope == .mac { return entry.url.deletingLastPathComponent().compactPath }
        guard recursive else { return "" }
        // The index assembles the ID from these same UTF-8 bytes.
        let bytes = entry.id.utf8
        let count = bytes.count - prefixBytes - entry.name.utf8.count - 1
        guard count > 0 else { return "" }
        return String(decoding: bytes.dropFirst(prefixBytes).prefix(count), as: UTF8.self)
    }
}

extension QuickOpenQuery {
    @MainActor static func label(
        _ text: String, highlights: [NSRange], size: CGFloat, secondary: Bool = false
    ) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        style.alignment = secondary ? .right : .left
        let label = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: size), .foregroundColor: secondary ? NSColor.muted : NSColor.ink,
                .paragraphStyle: style,
            ])
        guard !highlights.isEmpty else { return label }
        let emphasis: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: NSColor.accent,
        ]
        for range in highlights { label.addAttributes(emphasis, range: range) }
        return label
    }
}
