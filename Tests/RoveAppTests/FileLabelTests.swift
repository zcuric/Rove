import AppKit
import RoveCore
import XCTest

@testable import Rove

final class FileLabelTests: XCTestCase {
    @MainActor func testHiddenNamesAndMetadataStayDrawableWhenCellsAreReused() throws {
        _ = NSApplication.shared
        let frame = NSRect(x: 0, y: 0, width: 220, height: 34)
        let pane = Pane(FileManager.default.temporaryDirectory, mode: .list)
        let name = NameCell(frame: frame)
        let details = [Order.modified, .kind, .size].map { DetailCell(field: $0) }
        for cell in details { cell.frame = frame }
        for file in ["First.md", ".DS_Store", ".localized", ".žuti.md", "Last.md"] {
            let entry = Entry(
                url: pane.root.appendingPathComponent(file), isDirectory: false, isLink: false,
                size: 504, modified: .now)
            name.display(entry, search: false, previews: false, outline: pane)
            for cell in details { cell.display(entry, pane: pane) }
            for view in [name as NSTableCellView] + details {
                // NSTableView can skip translucent subviews when painting
                // all columns into a single layer. Check both parts.
                XCTAssertEqual(view.alphaValue, 1, file)
                let painted = try extent(1) { view.draw(frame) }
                XCTAssertGreaterThan(painted.width, 2, file)
                if view === name { XCTAssertGreaterThan(painted.maxX, 52, file) }
                view.prepareForReuse()
            }
        }
    }

    @MainActor func testLabelsKeepAppKitAlignmentAndTruncationOnReuse() throws {
        _ = NSApplication.shared
        let view = NSTableCellView(frame: NSRect(x: 0, y: 0, width: 220, height: 40))
        for scale in [1, 2] {
            for size: CGFloat in [11, 12, 12.5, 13] {
                let right = size == 12
                let font: NSFont =
                    right ? .monospacedDigitSystemFont(ofSize: size, weight: .regular) : .systemFont(ofSize: size)
                let mode: NSLineBreakMode = right ? .byTruncatingTail : .byTruncatingMiddle
                let label = FileLabel(font, .white, right: right, truncation: mode)
                let native = labelCell(size, .white)
                native.font = font
                native.alignment = right ? .right : .left
                native.lineBreakMode = mode
                for text in ["1 KB", "10,352 bytes", "K", "報告書 📂.md", "Zürich", "خريطة", "Notes.txt"] {
                    native.stringValue = text
                    label.stringValue = text
                    for width: CGFloat in [200, 39, 200] {
                        let rect = NSRect(x: 10, y: 11, width: width, height: size == 11 ? 16 : 18)
                        let expected = try extent(scale) { native.draw(withFrame: rect, in: view) }
                        let actual = try extent(scale) { label.draw(withFrame: rect, in: view) }
                        let step = "Text \(text), \(size) pt, \(scale)×, width \(width)"
                        XCTAssertEqual(actual.minX, expected.minX, accuracy: 1, step)
                        XCTAssertEqual(actual.maxX, expected.maxX, accuracy: 1, step)
                        XCTAssertEqual(actual.minY, expected.minY, accuracy: 1, step)
                        XCTAssertEqual(actual.maxY, expected.maxY, accuracy: 1, step)
                    }
                }
            }
        }
    }

    /// Compare the visible glyph bounds with the local system font at both
    /// scales. No screen access or machine-specific reference images required.
    @MainActor private func extent(_ scale: Int, draw: () -> Void) throws -> CGRect {
        let surface = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 220 * scale, pixelsHigh: 40 * scale,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: surface))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        context.cgContext.clear(CGRect(x: 0, y: 0, width: 220, height: 40))
        draw()
        let pixels = try XCTUnwrap(surface.bitmapData)
        var bounds = CGRect.null
        for y in 0..<surface.pixelsHigh {
            let row = pixels + y * surface.bytesPerRow
            for x in 0..<surface.pixelsWide where row[x * 4 + 3] > 16 {
                bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        XCTAssertFalse(bounds.isNull)
        return bounds
    }
}
