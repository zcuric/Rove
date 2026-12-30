import AppKit

/// Launch Services can send requests before the application finishes
/// launching. Keep folder checks ordered and off the main thread. A stat on
/// an unavailable volume must not block editing, navigation or termination.
@MainActor final class FolderRequests {
    enum Destination: Equatable, Sendable {
        case folders([URL])
        case files([URL])
    }

    private struct Batch: Sendable {
        var urls: [URL]
        let reveal: Bool
    }

    private let worker = DispatchQueue(label: "local.rove.desktop.open", qos: .userInitiated)
    private let validate: @Sendable ([URL]) -> [URL]
    private let deliver: @MainActor (Destination) -> Void
    private var waiting = [Batch]()
    private(set) var checking = false

    init(
        validate: @escaping @Sendable ([URL]) -> [URL] = { ServiceRequest.folders($0) },
        deliver: @escaping @MainActor (Destination) -> Void
    ) {
        self.validate = validate
        self.deliver = deliver
    }

    func append(_ urls: [URL], reveal: Bool = false) {
        guard !urls.isEmpty else { return }
        // Coalesce a launch batch. Each Finder selection has its own intent.
        if !reveal, waiting.last?.reveal == false {
            waiting[waiting.count - 1].urls.append(contentsOf: urls)
        } else {
            waiting.append(Batch(urls: urls, reveal: reveal))
        }
    }

    func start() {
        guard !checking, !waiting.isEmpty else { return }
        checking = true
        let batch = waiting.removeFirst()
        worker.async { [validate, weak self] in
            // A single directory opens in place. Multiple items are always
            // selected in their parent folders without statting every item.
            let folders = batch.reveal && batch.urls.count > 1 ? [] : validate(batch.urls)
            let result: Destination = batch.reveal && folders.isEmpty ? .files(batch.urls) : .folders(folders)
            DispatchQueue.main.async { [weak self] in self?.finish(result) }
        }
    }

    private func finish(_ destination: Destination) {
        // Do not open the saved page for an invalid first batch if a
        // subsequent launch request is already in flight.
        checking = false
        start()
        if !checking || destination != .folders([]) { deliver(destination) }
    }
}

enum ServiceRequest {
    /// Keep incoming folder requests local and ordered. Opening a document
    /// here must never recursively relaunch its default application.
    static func folders(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.compactMap { url in
            guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost",
                !url.path.isEmpty, seen.insert(url.path).inserted, url.directory
            else { return nil }
            return URL(fileURLWithPath: url.path, isDirectory: true)
        }
    }

    /// Services only accept local file references. Never execute the selection
    /// or infer a command or a URL from arbitrary pasteboard text.
    @MainActor static func urls(from board: NSPasteboard) -> [URL] {
        let legacy = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        let modern = fileURLs(board) ?? []
        let files =
            modern.isEmpty
            ? ((board.propertyList(forType: legacy) as? [String]) ?? []).filter {
                $0.hasPrefix("/") && !$0.contains("\0")
            }
            .map { URL(fileURLWithPath: $0, isDirectory: false) }
            : modern
        var seen = Set<String>()
        return files.filter { $0.isFileURL && seen.insert($0.path).inserted }
    }
}

extension Workspace {
    func revealFiles(_ urls: [URL]) {
        let groups = Dictionary(grouping: urls) { $0.deletingLastPathComponent().path }
        for path in groups.keys.sorted() {
            showFolder(.folder(path))
            if let items = groups[path] {
                pane.refresh(select: items)
            }
        }
    }

    func existingFolder(_ folder: URL) -> (page: Page, side: Pane)? {
        if pane.root.path == folder.path && !pane.searching { return (page, pane) }
        for tab in [page] + tabs.filter({ $0 !== page }) {
            if let side = tab.panes.first(where: { $0.root.path == folder.path && !$0.searching }) {
                return (tab, side)
            }
        }
        return nil
    }

    func showFolder(_ folder: URL) {
        if let match = existingFolder(folder) {
            match.page.active = match.side
            switchTab(match.page)
        } else {
            newTab(folder)
        }
    }
}
