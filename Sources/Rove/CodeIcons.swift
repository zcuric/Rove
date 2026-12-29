import AppKit

/// The bundled vscode-icons theme needs no editor installation or file access.
/// See Resources/CodeIcons/Credits.txt for attribution and script/import-icons.py to rebuild.
@MainActor
enum CodeIcons {
    // Use Swift dictionaries for frequent lookups. Keep the SVG data in
    // Foundation to avoid converting 1,270 compressed blocks at startup.
    private struct Catalog {
        let names, suffixes, folders, variants: [String: String]
        let images: NSDictionary

        init?(_ data: Data) {
            guard let source = try? PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary,
                let names = source["names"] as? [String: String],
                let suffixes = source["suffixes"] as? [String: String],
                let folders = source["folders"] as? [String: String],
                let variants = source["variants"] as? [String: String],
                let images = source["images"] as? NSDictionary
            else { return nil }
            self.names = names
            self.suffixes = suffixes
            self.folders = folders
            self.variants = variants
            self.images = images
        }

        func key(_ name: String, folder: Bool) -> String? {
            if folder { return folders[name] }
            if let exact = names[name] { return exact }
            // Longest suffix first, e.g. widget.test.ts before *.ts.
            var tail = name[...]
            while let dot = tail.firstIndex(of: ".") {
                tail = tail[tail.index(after: dot)...]
                if let match = suffixes[String(tail)] { return match }
            }
            return nil
        }

        func image(_ key: String) -> NSImage? {
            guard let packed = images[key] as? NSData,
                let svg = try? packed.decompressed(using: .zlib)
            else { return nil }
            return NSImage(data: svg as Data)
        }
    }

    private static let catalog: Catalog? = {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("CodeIcons/Icons.plist", isDirectory: false),
            let data = try? Data(contentsOf: url, options: .mappedIfSafe)
        else { return nil }
        return Catalog(data)
    }()

    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 384
        return cache
    }()

    static func icon(_ url: URL, folder: Bool) -> NSImage? {
        guard let catalog, let key = catalog.key(url.lastPathComponent.lowercased(), folder: folder) else {
            return nil
        }
        if let image = cache.object(forKey: key as NSString) { return image }
        guard let dark = catalog.image(key) else { return nil }
        let result: NSImage
        if let alternate = catalog.variants[key], let light = catalog.image(alternate) {
            result = NSImage(size: dark.size, flipped: false) { rect in
                let appearance = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua])
                (appearance == .darkAqua ? dark : light).draw(in: rect)
                return true
            }
        } else {
            result = dark
        }
        cache.setObject(result, forKey: key as NSString)
        return result
    }
}
