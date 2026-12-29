import AppKit
import RoveCore

/// One picker belongs to the pane that opened it. File rows, the text field
/// and the overlay live in CommandPalette. Only this request state is new.
@MainActor final class QuickOpenSession {
    enum Action { case open, reveal, right, below }
    static let limit = 200

    let pane: Pane
    let root: URL
    private(set) var recursive = false
    private(set) var query = QuickOpenQuery("")
    private(set) var ready = false
    private(set) var loading = false
    var pendingMove = 0
    var pendingAction: Action?
    var moved = false

    private let prefixBytes: Int
    private var chosenSubfolders = false
    private var usedSubfolders = false
    private var generation = 0
    private var work: Task<Void, Never>?
    private let present: (SearchSnapshot?, Bool) -> Void

    init(_ pane: Pane, present: @escaping (SearchSnapshot?, Bool) -> Void) {
        self.pane = pane
        root = pane.root
        let path = root.path
        prefixBytes = path == "/" ? 1 : path.utf8.count + 1
        self.present = present
        pane.indexChanged = { [weak self] deep in
            guard let self, !deep || self.recursive else { return }
            guard self.root == self.pane.root else {
                self.present(nil, false)
                return
            }
            self.search(self.query.text, refresh: true)
        }
    }

    deinit { work?.cancel() }

    func close() {
        generation &+= 1
        work?.cancel()
        work = nil
        pane.indexChanged = nil
        guard usedSubfolders, !pane.recursive, pane.root == root else { return }
        if pane.displayed && DirectoryMonitor.canCache(root.path) {
            pane.index.finishQuickOpen()
        } else {
            pane.index.invalidateSubfolders()
        }
    }

    @discardableResult
    func search(_ text: String, subfolders: Bool? = nil, refresh: Bool = false) -> SearchDelivery? {
        work?.cancel()
        work = nil
        generation &+= 1
        let request = generation
        let next = QuickOpenQuery(text)
        // A slash widens the scope only while typing a path. Removing it
        // restores the user's choice from the segmented control or Tab.
        if let subfolders {
            chosenSubfolders = subfolders
            recursive = subfolders
        } else if next.includesPath != query.includesPath {
            recursive = next.includesPath || chosenSubfolders
        }
        query = next
        if recursive { usedSubfolders = true }
        if !refresh {
            pendingMove = 0
            pendingAction = nil
            moved = false
        }
        ready = false
        loading = true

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
                guard let self, request == self.generation, self.loading else { return }
                let continuing = self.ready
                self.ready = done || result?.entries.isEmpty == false
                if done {
                    self.loading = false
                    self.work = nil
                }
                self.present(result, refresh || continuing)
            }
            if done { delivery.post(apply) } else { DispatchQueue.main.async { apply() } }
        }
        let limit = Self.limit
        work = Task.detached(priority: .userInitiated) { [index = pane.index, root, hidden = pane.hidden, recursive] in
            let result = try? index.quickOpen(root, query: next, hidden: hidden, recursive: recursive, limit: limit) {
                receive($0, false)
            }
            if !Task.isCancelled { receive(result, true) }
        }
        return delivery
    }

    func folder(of entry: Entry) -> String {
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
