import AppKit
import RoveCore
import XCTest

@testable import Rove

final class ApplicationIconTests: XCTestCase {
    @MainActor private func pixels(_ image: NSImage, side: Int = 32) throws -> Data {
        let surface = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: side * 4, bitsPerPixel: 32))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: surface))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let box = NSRect(x: 0, y: 0, width: side, height: side)
        context.cgContext.clear(box)
        image.draw(in: box)
        let bytes = Data(bytes: try XCTUnwrap(surface.bitmapData), count: side * side * 4)
        XCTAssertTrue(bytes.contains { $0 != 0 })
        return bytes
    }

    private func app(_ name: String, modified: Date = .distantPast) -> Entry {
        let url = URL(fileURLWithPath: "/System/Applications/\(name).app", isDirectory: false)
        return Entry(url: url, isDirectory: false, isLink: false, size: 0, modified: modified, isPackage: true)
    }

    @MainActor func testNativeIconsFollowTheIndividualBundleWithAndWithoutTheTheme() async throws {
        _ = NSApplication.shared
        let prefs = Preferences.shared
        let old = prefs.themedIcons
        defer { prefs.themedIcons = old }
        let first = app("Calculator")
        let second = app("TextEdit")
        let nativeA = try pixels(NSWorkspace.shared.icon(forFile: first.id))
        let nativeB = try pixels(NSWorkspace.shared.icon(forFile: second.id))
        XCTAssertNotEqual(nativeA, nativeB)
        for enabled in [true, false] {
            prefs.themedIcons = enabled
            for (entry, expected) in [(first, nativeA), (second, nativeB)] {
                var painted: NSImage?
                await ApplicationIcons.display(entry) { painted = $0 }?.value
                let shown = try XCTUnwrap(painted)
                XCTAssertEqual(try pixels(shown), expected)
                XCTAssertTrue(Icons.icon(entry.url, folder: false) === shown)
                XCTAssertTrue(Icons.icon(entry.url, folder: true, detailed: true) === shown)
                XCTAssertTrue(ApplicationIcons.cached(entry.id, modified: entry.modified) === shown)
                XCTAssertNil(ApplicationIcons.cached(entry.id, modified: .distantFuture))
                let thumbnail = await Icons.thumbnail(entry, size: 128)
                XCTAssertNil(thumbnail)
            }
        }
    }

    @MainActor func testUncachedInspectorArtworkIsLoadedOffTheViewPathAndVersioned() async throws {
        _ = NSApplication.shared
        let entry = app("Calculator", modified: .now)
        XCTAssertNil(Icons.availableIcon(entry.url, folder: false, detailed: true, modified: entry.modified))
        let image = await ApplicationIcons.load(entry.id, modified: entry.modified)
        let current = Icons.availableIcon(entry.url, folder: false, detailed: true, modified: entry.modified)
        XCTAssertTrue(try XCTUnwrap(current) === image)
        XCTAssertNil(Icons.availableIcon(entry.url, folder: false, detailed: true, modified: .distantFuture))
        let path = "/Applications"
        let modified = Date()
        let applications = await ApplicationIcons.load(path, modified: modified)
        let hit = Icons.availableIcon(URL(fileURLWithPath: path), folder: true, detailed: true, modified: modified)
        XCTAssertTrue(try XCTUnwrap(hit) === applications)
    }

    @MainActor func testReusedAppRowNeverDisplaysAnEarlierRequest() async throws {
        _ = NSApplication.shared
        let cell = NameCell(frame: NSRect(x: 0, y: 0, width: 240, height: 32))
        let first = app("Calculator", modified: .now)
        let second = app("TextEdit", modified: .now)
        cell.display(first, search: false, previews: true)
        cell.prepareForReuse()
        cell.display(second, search: true, previews: false)
        let until = ContinuousClock.now.advanced(by: .seconds(3))
        while ApplicationIcons.cached(second.id, modified: second.modified) == nil, ContinuousClock.now < until {
            try await Task.sleep(for: .milliseconds(5))
        }
        let icon = try XCTUnwrap(ApplicationIcons.cached(second.id, modified: second.modified))
        XCTAssertTrue(cell.icon === icon)
        XCTAssertNil(ApplicationIcons.cached(first.id, modified: first.modified))
    }

    @MainActor func testGridAndInspectorNeverReplaceAudioArtworkWithAGenericThumbnail() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["Track.mp3", "Audio.WAV", "Piano.mid", "Layers.AiFf", "Session.flac", "Note.m4a"] {
            let url = root.appendingPathComponent(name)
            try Data().write(to: url)
            let entry = Entry(url: url, isDirectory: false, isLink: false, size: 0, modified: .now)
            XCTAssertFalse(Icons.canThumbnail(entry))
            let result = await Icons.thumbnail(entry, size: 96)
            XCTAssertNil(result)
            XCTAssertNil(Icons.cachedThumbnail(entry, size: 96))
            XCTAssertEqual(entry.kind, "Audio")
        }
        let pictures = Entry(
            url: root.appendingPathComponent("Photo.jpg"), isDirectory: false, isLink: false, size: 1, modified: .now)
        XCTAssertTrue(Icons.canThumbnail(pictures))
    }

    @MainActor func testAudioIconsAreSharedAndDistinctEvenAtCompactSize() throws {
        _ = NSApplication.shared
        let prefs = Preferences.shared
        let old = prefs.themedIcons
        prefs.themedIcons = true
        defer { prefs.themedIcons = old }
        func icon(_ name: String, folder: Bool = false) -> NSImage {
            Icons.icon(URL(fileURLWithPath: "/tmp/" + name, isDirectory: folder), folder: folder)
        }
        let music = icon("Track.MP3")
        let recording = icon("Take.wav")
        XCTAssertTrue(icon("Piano.MidI") === music)
        XCTAssertTrue(icon("Album.Track.flac") === music)
        XCTAssertTrue(icon("Bass.AiFf") === recording)
        XCTAssertTrue(icon("Field recording.caf") === recording)
        XCTAssertFalse(icon("Samples.wav", folder: true) === recording)
        XCTAssertFalse(icon("not.mp3.txt") === music)
        XCTAssertFalse(icon("Negative.raw") === recording)
        for side in [18, 30, 128] {
            XCTAssertNotEqual(try pixels(music, side: side), try pixels(recording, side: side))
        }
        prefs.themedIcons = false
        XCTAssertFalse(icon("Track.MP3") === music)
    }
}
