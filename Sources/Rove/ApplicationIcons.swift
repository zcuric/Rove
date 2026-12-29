import AppKit
import RoveCore

/// Look up only the bundles that are on screen. The native icon includes
/// custom artwork and all the resolutions supplied by macOS.
@MainActor
enum ApplicationIcons {
    // NSWorkspace supports icon(forFile:) off the main thread. A single
    // reader avoids piling up Icon Services requests during fast scrolling.
    private actor Reader {
        func load(_ entry: Entry) -> Icon? {
            guard !Task.isCancelled else { return nil }
            return Icon(path: entry.id, modified: entry.modified)
        }
    }

    /// The reader hands the image to AppKit once and never draws or mutates it.
    private final class Icon: @unchecked Sendable {
        let image: NSImage
        let modified: Date?
        init(path: String, modified: Date?) {
            self.modified = modified
            image = NSWorkspace.shared.icon(forFile: path)
        }
    }

    private static let reader = Reader()
    private static let cache: NSCache<NSString, Icon> = {
        let cache = NSCache<NSString, Icon>()
        cache.countLimit = 256
        return cache
    }()
    private static let placeholder = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: "Application")

    static func cached(_ path: String, modified: Date? = nil) -> NSImage? {
        guard let hit = cache.object(forKey: path as NSString), modified == nil || modified == hit.modified else {
            return nil
        }
        return hit.image
    }

    /// Individual items in the inspector and shelf share the list cache.
    static func icon(_ path: String, modified: Date? = nil) -> NSImage {
        if let hit = cached(path, modified: modified) { return hit }
        let icon = Icon(path: path, modified: modified)
        cache.setObject(icon, forKey: path as NSString)
        return icon.image
    }

    static func display(_ entry: Entry, update: @escaping (NSImage?) -> Void) -> Task<Void, Never>? {
        if let image = cached(entry.id, modified: entry.modified) {
            update(image)
            return nil
        }
        update(placeholder)
        guard !entry.dataless else { return nil }
        return Task {
            guard !Task.isCancelled, let icon = await reader.load(entry), !Task.isCancelled else { return }
            if let hit = cached(entry.id, modified: entry.modified) {
                update(hit)
            } else {
                cache.setObject(icon, forKey: entry.id as NSString)
                update(icon.image)
            }
        }
    }
}

extension Entry {
    var isApplication: Bool { (isPackage || isLink) && fileExtension.lowercased() == "app" }
}
