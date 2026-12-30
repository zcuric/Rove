import AppKit
import RoveCore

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
            let urls = batch.reveal ? ServiceRequest.localURLs(batch.urls) : batch.urls
            let folders = batch.reveal && urls.count > 1 ? [] : validate(urls)
            let result: Destination = batch.reveal && folders.isEmpty ? .files(urls) : .folders(folders)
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
    private static func validPath(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.utf8.contains(0)
    }

    // A file URL can name a different host. Never turn its path into a
    // local selection, or let a percent-encoded NUL truncate a path.
    static func localURLs(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.filter { url in
            url.isLocalFileReference && seen.insert(url.path).inserted
        }
    }

    static func legacyURLs(_ paths: [String]) -> [URL] {
        localURLs(paths.filter(validPath).map { URL(fileURLWithPath: $0, isDirectory: $0.hasSuffix("/")) })
    }

    /// Keep incoming folder requests local and ordered. Opening a document
    /// here must never recursively relaunch its default application.
    static func folders(_ urls: [URL]) -> [URL] {
        localURLs(urls).compactMap { url in
            var info = stat()
            if stat(url.path, &info) == 0 {
                guard info.st_mode & S_IFMT == S_IFDIR else { return nil }
            } else {
                // A failed lookup isn't proof of a document. Keep explicit
                // directory requests and access failures so the pane can
                // show the requested path and offer its normal retry action.
                let failure = errno
                guard url.hasDirectoryPath || (failure != ENOENT && failure != ENOTDIR) else { return nil }
            }
            return URL(fileURLWithPath: url.path, isDirectory: true)
        }
    }

    /// Services only accept local file references. Never execute the selection
    /// or infer a command or a URL from arbitrary pasteboard text.
    @MainActor static func urls(from board: NSPasteboard) -> [URL] {
        let legacy = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        if let modern = fileReferences(board) { return localURLs(modern) }
        return legacyURLs(board.propertyList(forType: legacy) as? [String] ?? [])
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
