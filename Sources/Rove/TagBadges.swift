import AppKit
import RoveCore

/// One small decoration per tagged path. Keep all names for accessibility,
/// even when there is room for only the first few colors.
struct TagMark: Equatable {
    let names: [String]
    let colors: [NSColor]

    @MainActor init(_ names: [String]) {
        self.names = names
        colors = names.prefix(3).map { SystemTags.shared.colors[FinderTag.key($0)] ?? .secondaryLabelColor }
    }

    /// The rightmost dot is centered at y. Return the horizontal space
    /// consumed, including the gap before the filename.
    @discardableResult func draw(right: CGFloat, y: CGFloat, available: CGFloat, vertical: Bool = false) -> CGFloat {
        let count = min(colors.count, Int(max(0, available) / 10))
        for i in 0..<count {
            let offset = CGFloat(i) * 10
            let rect = NSRect(
                x: right - 8 - (vertical ? 0 : offset), y: y - 4 - (vertical ? offset : 0), width: 8, height: 8)
            colors[i].setFill()
            NSBezierPath(ovalIn: rect).fill()
        }
        return count == 0 ? 0 : CGFloat(count * 10 + 2)
    }
}

/// A reusable view keeps its previous result across invalidation. An
/// unchanged read needs no new drawing, tooltip or accessibility update.
@MainActor final class TagIndicator {
    private weak var view: NSView?
    private var tooltip = ""
    private var accessibility = ""
    private(set) var path: String?
    private(set) var mark: TagMark?
    fileprivate var pending = false

    func bind(_ item: Entry, to view: NSView, tooltip: String, accessibility: String) {
        let next = TagBadges.eligible(item) ? item.id : nil
        if path != next {
            if let path { TagBadges.shared.recycled(path) }
            mark = nil
        }
        self.view = view
        path = next
        self.accessibility = accessibility
        self.tooltip = tooltip
        if let next {
            let cached = TagBadges.shared.bind(self, path: next)
            pending = cached == nil
            if let cached { mark = cached.names.isEmpty ? nil : cached }
        } else {
            pending = false
        }
        updateLabels()
    }

    func unbind() {
        if let path { TagBadges.shared.recycled(path) }
        path = nil
        pending = false
        mark = nil
    }

    // A cached table can be reattached without calling display again.
    func willDraw() {
        if pending { TagBadges.shared.wake() }
    }

    fileprivate var visible: Bool {
        guard let view, view.window?.isVisible == true, !view.isHiddenOrHasHiddenAncestor,
            view.enclosingScrollView?.alphaValue != 0
        else { return false }
        return !view.visibleRect.isEmpty
    }

    fileprivate func accept(_ result: TagMark) {
        pending = false
        let next = result.names.isEmpty ? nil : result
        guard next != mark else { return }
        mark = next
        updateLabels()
        view?.needsDisplay = true
    }

    private func updateLabels() {
        let suffix = mark.map { "\nTags: " + $0.names.joined(separator: ", ") } ?? ""
        view?.toolTip = tooltip + suffix
        view?.setAccessibilityValue(accessibility + suffix)
    }
}

/// One delayed reader across all windows. Only live, visible cells can
/// contribute work. A burst of scrolling or typing postpones the next batch.
@MainActor final class TagBadges {
    static let shared = TagBadges()
    private let cells = NSHashTable<TagIndicator>.weakObjects()
    private var cache = [String: TagMark]()
    // Ignore unrelated writes in constant time even when the cache is full.
    // The set can overestimate after eviction and is bounded with the cache.
    private var parents = Set<String>()
    private var deadline = ContinuousClock.now
    private var pump: Task<Void, Never>?
    private var reading: Task<[String: [String]], Never>?
    private var batch = Set<String>()

    nonisolated static func eligible(_ item: Entry) -> Bool {
        !item.isLink && !item.dataless && !item.id.hasPrefix("/Network/") && !item.id.hasPrefix("/net/")
            && !item.id.contains("/Library/CloudStorage/") && !item.id.hasSuffix("/Library/CloudStorage")
            && !item.id.contains("/Library/Mobile Documents/") && !item.id.hasSuffix("/Library/Mobile Documents")
    }

    fileprivate func bind(_ cell: TagIndicator, path: String) -> TagMark? {
        cells.add(cell)
        if let hit = cache[Self.key(path)] { return hit }
        deadline = .now.advanced(by: .milliseconds(90))
        wake()
        return nil
    }

    fileprivate func recycled(_ path: String) {
        if batch.contains(path) { reading?.cancel() }
    }

    fileprivate func wake() {
        guard pump == nil else { return }
        pump = Task { await run() }
    }

    private func run() async {
        defer { pump = nil }
        while true {
            if deadline > .now {
                try? await Task.sleep(until: deadline, clock: .continuous)
                continue
            }
            for cell in cells.allObjects where cell.pending && cell.visible {
                if let path = cell.path { batch.insert(path) }
                if batch.count == 16 { break }
            }
            guard !batch.isEmpty else { return }
            let task = Task.detached(priority: .utility) { [batch] in
                var result = [String: [String]]()
                for path in batch {
                    if Task.isCancelled { break }
                    result[path] = Self.read(path)
                }
                return result
            }
            reading = task
            let values = await task.value
            reading = nil
            batch.removeAll(keepingCapacity: true)
            guard !task.isCancelled else { continue }
            if cache.count + values.count > 2048 || parents.count > 4096 {
                cache.removeAll(keepingCapacity: true)
                parents.removeAll(keepingCapacity: true)
            }
            for (path, names) in values {
                let key = Self.key(path)
                cache[key] = TagMark(names)
                var parent = key
                while let slash = parent.lastIndex(of: "/"), slash != parent.startIndex {
                    parent.removeSubrange(slash...)
                    if !parents.insert(parent).inserted { break }
                }
            }
            for cell in cells.allObjects where cell.pending {
                if let path = cell.path, let result = cache[Self.key(path)] { cell.accept(result) }
            }
        }
    }

    nonisolated static func read(_ path: String) -> [String] {
        var metadata = stat()
        guard lstat(path, &metadata) == 0, metadata.st_flags & UInt32(SF_DATALESS) == 0,
            metadata.st_mode & S_IFMT == S_IFREG || metadata.st_mode & S_IFMT == S_IFDIR
        else { return [] }
        let url = URL(fileURLWithPath: path, isDirectory: metadata.st_mode & S_IFMT == S_IFDIR)
        guard let flags = try? url.resourceValues(forKeys: [.volumeIsLocalKey, .isUbiquitousItemKey]),
            flags.volumeIsLocal == true, flags.isUbiquitousItem != true, !Task.isCancelled
        else { return [] }
        return (try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
    }

    /// The event stream can report /private/tmp while a pane displays /tmp.
    private nonisolated static func key(_ path: String) -> String {
        guard path.hasPrefix("/private/") else { return path }
        let suffix = path.dropFirst("/private".count)
        if suffix == "/tmp" || suffix.hasPrefix("/tmp/") || suffix == "/var" || suffix.hasPrefix("/var/")
            || suffix == "/etc" || suffix.hasPrefix("/etc/")
        {
            return String(suffix)
        }
        return path
    }

    nonisolated static func affected(_ path: String, by changed: Set<String>) -> Bool {
        var parent = key(path)
        while true {
            if changed.contains(parent) { return true }
            guard let slash = parent.lastIndex(of: "/"), slash != parent.startIndex else {
                return changed.contains("/")
            }
            parent.removeSubrange(slash...)
        }
    }

    func invalidate(paths: [String]? = nil) {
        let changed = paths.map { Set($0.map(Self.key)) }
        func affected(_ path: String) -> Bool {
            guard let changed else { return true }
            return Self.affected(path, by: changed)
        }
        if let changed, !changed.contains("/") {
            if !changed.isDisjoint(with: parents) {
                for path in cache.keys where affected(path) { cache[path] = nil }
            } else {
                for path in changed { cache[path] = nil }
            }
        } else {
            cache.removeAll(keepingCapacity: true)
            parents.removeAll(keepingCapacity: true)
        }
        if batch.contains(where: affected) { reading?.cancel() }
        for cell in cells.allObjects {
            guard let path = cell.path, affected(path) else { continue }
            cell.pending = true
            wake()
        }
    }
}
