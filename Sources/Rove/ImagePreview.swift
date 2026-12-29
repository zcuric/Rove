import AppKit
import ImageIO
import QuickLookThumbnailing
import RoveCore

extension Icons {
    nonisolated static func isImage(_ entry: Entry) -> Bool {
        guard !entry.isDirectory, !entry.isLink else { return false }
        switch entry.fileExtension.lowercased() {
        case "jpg", "jpeg", "jpe", "jfif", "png", "heic", "heif", "hif", "avif", "webp", "jxl",
            "tif", "tiff", "bmp", "gif", "ico", "icns", "jp2", "svg", "psd", "exr", "hdr",
            "raw", "arw", "dng", "cr2", "cr3", "nef", "nrw", "orf", "raf", "rw2", "pef", "srw":
            return true
        default:
            return false
        }
    }

    /// The best image already available, including a grid-sized placeholder while zooming in.
    static func cachedThumbnail(_ entry: Entry, size: CGFloat) -> NSImage? {
        thumbnailStatus(entry, size: size).image
    }

    /// Smaller cached previews can be displayed immediately while a larger
    /// rendition is decoded. Only skip the request for a sufficient hit.
    static func thumbnailStatus(_ entry: Entry, size: CGFloat) -> (image: NSImage?, ready: Bool) {
        guard !entry.isDirectory, !entry.isLink else { return (nil, false) }
        let pixels = ImageLoad.resolution(size)
        guard let hit = ImageLoad.cached(ImageLoad.key(entry), pixels: pixels) else { return (nil, false) }
        return (hit.image, hit.pixels >= pixels)
    }

    static func originalSize(_ entry: Entry) -> CGSize? {
        ImageLoad.cached(ImageLoad.key(entry), pixels: 4096)?.sourceSize
    }

    // Quick Look can give every audio file the same gray placeholder.
    // Keep file artwork in the browser. Space still opens Quick Look.
    nonisolated static func canThumbnail(_ entry: Entry) -> Bool {
        guard !entry.isDirectory, !entry.isLink, !entry.dataless else { return false }
        let ext = entry.fileExtension.lowercased()
        return ext != "app" && AudioFormat.identify(ext) == nil
    }

    static func thumbnail(_ entry: Entry, size: CGFloat) async -> NSImage? {
        guard canThumbnail(entry) else { return nil }
        return await ImageLoad.fetch(entry, size: size, priority: size > 200 ? .veryHigh : size > 80 ? .normal : .low)
    }

    static func preheat(_ entries: [Entry], size: CGFloat) async {
        // One speculative read at a time leaves the remaining workers free for visible images.
        for entry in entries where !entry.dataless && isImage(entry) {
            guard !Task.isCancelled, Preferences.shared.preloadPhotos else { break }
            _ = await ImageLoad.fetch(entry, size: size, priority: .veryLow)
        }
    }
}

/// Visible cells, inspector, and preview share work. Keep small placeholders available
/// even if a run of large gallery images fills the high-resolution cache.
@MainActor private final class ImageLoad {
    final class Rendition {
        let image: NSImage
        let pixels: Int
        let sourceSize: CGSize?
        init(_ bitmap: CGImage, pixels: Int, sourceSize: CGSize?) {
            self.sourceSize = sourceSize
            image = NSImage(
                cgImage: bitmap,
                size: NSSize(
                    width: CGFloat(bitmap.width) / 2,
                    height: CGFloat(bitmap.height) / 2))
            if let sourceSize, CGFloat(max(bitmap.width, bitmap.height)) >= max(sourceSize.width, sourceSize.height) {
                self.pixels = 4096
            } else {
                self.pixels = pixels
            }
        }
    }

    private static let small = PreviewCache<Rendition>(byteLimit: 24 * 1024 * 1024)
    private static let large = PreviewCache<Rendition>(byteLimit: 96 * 1024 * 1024)
    private static let pressure: DispatchSourceMemoryPressure = {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated {
                small.removeAllObjects()
                large.removeAllObjects()
            }
        }
        source.activate()
        return source
    }()

    static func resolution(_ size: CGFloat) -> Int { Int(min(4096, max(1, ceil(size * 2)))) }

    static func cached(_ key: NSString, pixels: Int) -> Rendition? {
        let smallHit = small.object(forKey: key)
        if let smallHit, smallHit.pixels >= pixels { return smallHit }
        return large.object(forKey: key) ?? smallHit
    }

    private static let workers: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "local.rove.desktop.image-decode"
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private static var pending = [NSString: [ImageLoad]]()

    static func key(_ entry: Entry) -> NSString {
        "\(entry.id)#\(entry.modified.timeIntervalSince1970)#\(entry.size)" as NSString
    }

    static func fetch(_ entry: Entry, size: CGFloat, priority: Operation.QueuePriority) async -> NSImage? {
        guard !Task.isCancelled else { return nil }
        _ = pressure
        let key = key(entry)
        let pixels = resolution(size)
        if let hit = cached(key, pixels: pixels), hit.pixels >= pixels { return hit.image }
        let load: ImageLoad
        if let existing = pending[key]?.first(where: { $0.pixels >= pixels }) {
            load = existing
            if let work = load.work, work.queuePriority.rawValue < priority.rawValue {
                work.queuePriority = priority
            }
        } else {
            load = ImageLoad(key: key, pixels: pixels)
            pending[key, default: []].append(load)
            if Icons.isImage(entry) { load.decode(entry.url, priority: priority) } else { load.quickLook(entry.url) }
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { load.waiters[id] = $0 }
        } onCancel: {
            Task { @MainActor in load.cancel(id) }
        }
    }

    let key: NSString
    let pixels: Int
    private var work: Operation?
    private var fallback: QLThumbnailGenerator.Request?
    private var waiters = [UUID: CheckedContinuation<NSImage?, Never>]()

    init(key: NSString, pixels: Int) {
        self.key = key
        self.pixels = pixels
    }

    /// Resampling a large JPEG to slightly over half its width costs more
    /// than decoding it at native size. Force the actual draw here, since
    /// CGImageSourceCreateImageAtIndex can otherwise defer it to AppKit.
    private nonisolated static func nativeJPEG(
        _ source: CGImageSource, width: Int, height: Int,
        pixels: Int, orientation: Int
    ) -> CGImage? {
        let longest = max(width, height)
        guard pixels >= 768, pixels > longest / 2, orientation == 1, longest <= 4096,
            width * height <= 8_388_608, CGImageSourceGetType(source) as String? == "public.jpeg"
        else { return nil }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, options),
            image.bitsPerComponent == 8, image.width == width, image.height == height,
            let space = image.colorSpace, space.model == .rgb
        else { return nil }
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: space, bitmapInfo: info)
        else { return nil }
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private func decode(_ url: URL, priority: Operation.QueuePriority) {
        let operation = BlockOperation { [weak self, pixels] in
            let decoded = autoreleasepool { () -> (CGImage?, CGSize?) in
                let options = [kCGImageSourceShouldCache: false] as CFDictionary
                guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else { return (nil, nil) }
                var original: CGSize?
                if let info = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
                    let width = info[kCGImagePropertyPixelWidth] as? Int,
                    let height = info[kCGImagePropertyPixelHeight] as? Int,
                    width > 0 && height > 0
                {
                    let orientation = info[kCGImagePropertyOrientation] as? Int ?? 1
                    original =
                        (5...8).contains(orientation)
                        ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
                    if let native = Self.nativeJPEG(
                        source, width: width, height: height, pixels: pixels, orientation: orientation)
                    {
                        return (native, original)
                    }
                }
                let sourceOption =
                    pixels <= 160
                    ? kCGImageSourceCreateThumbnailFromImageIfAbsent
                    : kCGImageSourceCreateThumbnailFromImageAlways
                let thumbnailOptions: [CFString: Any] = [
                    kCGImageSourceThumbnailMaxPixelSize: pixels,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    sourceOption: true,
                    kCGImageSourceShouldCacheImmediately: true,
                ]
                return (CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary), original)
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if decoded.0 == nil && !self.waiters.isEmpty {
                    self.quickLook(url)
                } else {
                    self.finish(decoded.0, sourceSize: decoded.1)
                }
            }
        }
        operation.queuePriority = priority
        work = operation
        Self.workers.addOperation(operation)
    }

    private func quickLook(_ url: URL) {
        let side = CGFloat(pixels) / 2
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: side, height: side),
            scale: 2, representationTypes: .thumbnail)
        fallback = request
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] result, _ in
            let bitmap = result?.cgImage
            Task { @MainActor in self?.finish(bitmap) }
        }
    }

    private func cancel(_ id: UUID) {
        guard let waiter = waiters.removeValue(forKey: id) else { return }
        waiter.resume(returning: nil)
        if waiters.isEmpty {
            // ImageIO cannot interrupt a running decode. A newly selected neighbor
            // can still join that in-flight read when SwiftUI cancels its preheat.
            if fallback == nil, let work, work.isExecuting || work.isFinished { return }
            work?.cancel()
            if let fallback { QLThumbnailGenerator.shared.cancel(fallback) }
            finish(nil)
        }
    }

    private func finish(_ bitmap: CGImage?, sourceSize: CGSize? = nil) {
        Self.pending[key]?.removeAll { $0 === self }
        if Self.pending[key]?.isEmpty == true { Self.pending[key] = nil }
        var image = Self.cached(key, pixels: pixels)
        if let bitmap, (image?.pixels ?? 0) < pixels {
            let item = Rendition(bitmap, pixels: pixels, sourceSize: sourceSize)
            let cache = pixels <= 512 ? Self.small : Self.large
            cache.setObject(item, forKey: key, cost: bitmap.bytesPerRow * bitmap.height)
            image = item
        }
        for waiter in waiters.values { waiter.resume(returning: image?.image) }
        waiters.removeAll()
    }
}
