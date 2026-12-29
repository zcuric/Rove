import AppKit
import ImageIO
import RoveCore
import XCTest

@testable import Rove

final class ImageTests: XCTestCase {
    @MainActor func testInspectorNeverReusesDetailsForAnotherSelection() {
        let root = FileManager.default.temporaryDirectory
        let image = root.appendingPathComponent("First.jpg")
        let file = Entry(url: image, isDirectory: false, isLink: false, size: 12, modified: .distantPast)
        let updated = Entry(url: image, isDirectory: false, isLink: false, size: 34, modified: .now)
        let key = InspectorPreview.Subject(url: image, item: file, hidden: false, stage: false)
        let icon = NSImage(size: NSSize(width: 8, height: 8))
        let preview = InspectorPreview(subject: key, thumbnail: icon, tags: ["Review"])
        XCTAssertTrue(preview.matching(key)?.thumbnail === icon)
        XCTAssertEqual(preview.matching(key)?.tags, ["Review"])
        XCTAssertNil(preview.matching(.init(url: image, item: updated, hidden: false, stage: false)))
        XCTAssertNil(preview.matching(.init(url: image, item: file, hidden: false, stage: true)))
        XCTAssertNil(preview.matching(.init(url: root, item: nil, hidden: false, stage: false)))
        let folderKey = InspectorPreview.Subject(url: root, item: nil, hidden: true, stage: false)
        let folder = InspectorPreview(
            subject: folderKey, children: FolderPreview(count: 1, directBytes: 12, sample: [file]))
        XCTAssertEqual(folder.matching(folderKey)?.children?.sample, [file])
        XCTAssertNil(folder.matching(.init(url: root, item: nil, hidden: false, stage: false)))
        let next = root.appendingPathComponent("Another", isDirectory: true)
        XCTAssertNil(folder.matching(.init(url: next, item: nil, hidden: true, stage: false)))
    }

    @MainActor func testFramesStayWithinByteAndCountBudgetsInRecencyOrder() {
        let cache = PreviewCache<NSObject>(byteLimit: 10, countLimit: 2)
        let first = NSObject()
        let newest = NSObject()
        cache.setObject(first, forKey: "a", cost: 5)
        cache.setObject(NSObject(), forKey: "b", cost: 5)
        XCTAssertTrue(cache.object(forKey: "a") === first)
        cache.setObject(newest, forKey: "c", cost: 4)
        XCTAssertNil(cache.object(forKey: "b"))
        XCTAssertTrue(cache.object(forKey: "c") === newest)
        XCTAssertEqual(cache.bytesUsed, 9)
        cache.setObject(NSObject(), forKey: "c", cost: 6)
        XCTAssertNil(cache.object(forKey: "a"))
        XCTAssertFalse(cache.object(forKey: "c") === newest)
        XCTAssertEqual(cache.bytesUsed, 6)
        cache.setObject(NSObject(), forKey: "huge", cost: 11)
        XCTAssertNil(cache.object(forKey: "huge"))
        cache.setObject(first, forKey: "a", cost: 1)
        cache.setObject(newest, forKey: "b", cost: 1)
        XCTAssertNil(cache.object(forKey: "c"))
        XCTAssertEqual(cache.bytesUsed, 2)
        cache.removeAllObjects()
        XCTAssertNil(cache.object(forKey: "b"))
        XCTAssertEqual(cache.bytesUsed, 0)
        cache.setObject(first, forKey: "reset", cost: 10)
        XCTAssertTrue(cache.object(forKey: "reset") === first)
    }

    private func fixture(_ root: URL, name: String, orientation: Int, date: Date = .now) throws -> Entry {
        let url = root.appendingPathComponent(name)
        let context = try XCTUnwrap(
            CGContext(
                data: nil, width: 1280, height: 720, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.1, green: 0.4, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1280, height: 720))
        let file = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
        let image = try XCTUnwrap(context.makeImage())
        CGImageDestinationAddImage(file, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(file))
        return Entry(url: url, isDirectory: false, isLink: false, size: 13000, modified: date)
    }

    @MainActor func testSmallThumbnailStaysVisibleButStillUpgradesWhenTheGridGrows() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try fixture(root, name: "expand.jpg", orientation: 6)
        let small = await Icons.thumbnail(photo, size: 40)
        XCTAssertTrue(Icons.thumbnailStatus(photo, size: 40).ready)
        let placeholder = Icons.thumbnailStatus(photo, size: 280)
        XCTAssertTrue(placeholder.image === small)
        XCTAssertFalse(placeholder.ready)
        let large = await Icons.thumbnail(photo, size: 280)
        let result = Icons.thumbnailStatus(photo, size: 280)
        XCTAssertTrue(result.ready)
        XCTAssertTrue(result.image === large)
        XCTAssertGreaterThan(try XCTUnwrap(large).size.height, try XCTUnwrap(small).size.height)
    }

    @MainActor func testNativeJPEGIsZoomReadyAndOrientationFallsBackToImageIO() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let landscape = try fixture(root, name: "landscape.jpg", orientation: 1)
        let portrait = try fixture(root, name: "portrait.jpg", orientation: 6)
        let result = await Icons.thumbnail(landscape, size: 512)
        let native = try XCTUnwrap(result)
        XCTAssertEqual(native.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width, 1280)
        XCTAssertEqual(Icons.originalSize(landscape), CGSize(width: 1280, height: 720))
        let zoom = await Icons.thumbnail(landscape, size: 2048)
        XCTAssertTrue(native === zoom)
        let rotated = await Icons.thumbnail(portrait, size: 512)
        let transformed = try XCTUnwrap(rotated)
        XCTAssertLessThan(transformed.size.width, transformed.size.height)
        XCTAssertEqual(Icons.originalSize(portrait), CGSize(width: 720, height: 1280))
        let replacement = try fixture(root, name: "landscape.jpg", orientation: 8, date: .now.addingTimeInterval(10))
        XCTAssertNil(Icons.cachedThumbnail(replacement, size: 512))
        let updated = await Icons.thumbnail(replacement, size: 512)
        XCTAssertNotNil(updated)
        XCTAssertFalse(native === updated)
        XCTAssertEqual(Icons.originalSize(replacement), CGSize(width: 720, height: 1280))
    }

    @MainActor func testPrefetchCanBeTurnedOffAndSkipsCloudPlaceholders() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let item = try fixture(root, name: "warm.jpg", orientation: 1)
        let cloud = Entry(
            url: item.url, isDirectory: false, isLink: false, size: item.size, modified: item.modified, dataless: true)
        let prefs = Preferences.shared
        let old = prefs.preloadPhotos
        defer { prefs.preloadPhotos = old }
        prefs.preloadPhotos = false
        await Icons.preheat([item], size: 512)
        XCTAssertNil(Icons.cachedThumbnail(item, size: 512))
        prefs.preloadPhotos = true
        await Icons.preheat([cloud], size: 512)
        XCTAssertNil(Icons.cachedThumbnail(item, size: 512))
        await Icons.preheat([item], size: 512)
        XCTAssertNotNil(Icons.cachedThumbnail(item, size: 512))
    }
}
