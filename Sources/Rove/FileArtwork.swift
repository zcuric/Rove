import RoveCore
import SwiftUI

/// Match the file list's native app icons without querying individual
/// bundles or custom folders synchronously during SwiftUI layout.
struct FileArtwork: View {
    private struct Request: Equatable {
        let path: String
        let modified: Date?
    }
    private let url: URL
    private let folder: Bool
    private let detailed: Bool
    private let modified: Date?
    private let local: Bool
    private let thumbnail: NSImage?
    @State private var fetched: (Request, NSImage)?

    init(_ item: Entry, detailed: Bool = false, thumbnail: NSImage? = nil) {
        self.init(
            item.url, folder: item.isDirectory, detailed: detailed, modified: item.modified, local: !item.dataless,
            thumbnail: thumbnail)
    }

    init(
        _ url: URL, folder: Bool, detailed: Bool = false, modified: Date? = nil, local: Bool = true,
        thumbnail: NSImage? = nil
    ) {
        self.url = url
        self.folder = folder
        self.detailed = detailed
        self.modified = modified
        self.local = local
        self.thumbnail = thumbnail
    }

    var body: some View {
        if let image = thumbnail ?? Icons.availableIcon(url, folder: folder, detailed: detailed, modified: modified) {
            artwork(image)
        } else {
            let request = Request(path: url.path, modified: modified)
            let current = fetched?.0 == request ? fetched?.1 : nil
            let placeholder = current ?? Icons.typeIcon(url.pathExtension.lowercased(), folder: folder)
            artwork(placeholder)
                .task(id: local ? request : nil) {
                    guard local, current == nil, !Task.isCancelled,
                        let image = await ApplicationIcons.load(request.path, modified: request.modified),
                        !Task.isCancelled
                    else { return }
                    fetched = (request, image)
                }
        }
    }

    private func artwork(_ image: NSImage) -> some View {
        Image(nsImage: image).resizable().interpolation(.high)
    }
}
