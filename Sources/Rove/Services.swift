import AppKit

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
    func revealInBrowser(_ urls: [URL]) {
        guard let first = urls.first else { return }
        if urls.count == 1 && first.directory {
            showFolder(first)
            return
        }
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
