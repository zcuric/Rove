import AppKit
import RoveCore
import XCTest

@testable import Rove

final class DocumentReaderTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func entry(_ name: String, data: Data) throws -> Entry {
        let url = root.appendingPathComponent(name)
        try data.write(to: url)
        return Entry(url: url, isDirectory: false, isLink: false, size: Int64(data.count), modified: .distantPast)
    }

    @MainActor func testSpacePreviewFollowsAndPreservesTheSelection() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let pane = w.pane
        let previous = w.preferences.previewDocuments
        w.preferences.previewDocuments = true
        defer { w.preferences.previewDocuments = previous }
        let a = try entry("a.md", data: Data("# Heading".utf8))
        let b = try entry("b.swift", data: Data("let x = 7".utf8))
        pane.rows = [a, b]
        pane.selection = [0]
        w.quickLook()
        let reader = try XCTUnwrap(w.reader)
        XCTAssertEqual(reader.item, a)
        reader.showPage(2, of: 3)
        reader.step(1)
        XCTAssertEqual(reader.item, b)
        XCTAssertEqual(reader.page, 1)
        XCTAssertEqual(reader.pages, 1)
        XCTAssertEqual(pane.selection, [1])
        let textView = NSTextView()
        reader.connect(textView)
        reader.syncSelection()
        XCTAssertTrue(reader.textView === textView)
        reader.step(1)
        XCTAssertEqual(pane.selection, [1])
        w.quickLook()
        XCTAssertNil(w.reader)
        XCTAssertEqual(pane.firstSelected, b)
    }

    func testReusesBoundedTextAndDetectsRewritesOfEqualLength() async throws {
        let file = try entry("main.blood", data: Data("pub fn main() { return 1 }".utf8))
        let first = await DocumentReader.load(file)
        let again = await DocumentReader.load(file, pixels: 740)
        XCTAssertTrue(first === again)
        guard case .text(let code) = first?.content else { return XCTFail("No source") }
        XCTAssertFalse(code.truncated)
        XCTAssertTrue(code.tokens.contains { $0.kind == .keyword })
        XCTAssertTrue(code.tokens.contains { $0.kind == .number })
        try Data("pub fn main() { return 2 }".utf8).write(to: file.url)
        let next = await DocumentReader.load(file)
        guard case .text(let current) = next?.content else { return XCTFail("Missing updated source") }
        XCTAssertFalse(first === next)
        XCTAssertTrue(current.text.contains("return 2"))
        try FileManager.default.removeItem(at: file.url)
        let removed = await DocumentReader.load(file)
        XCTAssertNil(removed)
    }

    func testBoundedPreviewHandlesLongLinesUTF8UTF16AndBinaryData() async throws {
        let long = try entry("long.log", data: Data(repeating: 97, count: 2_000_000))
        guard case .text(let clipped) = await DocumentReader.load(long)?.content else {
            return XCTFail("Expected a text preview")
        }
        XCTAssertEqual(clipped.text.count, ReadableText.columnLimit)
        XCTAssertTrue(clipped.truncated)

        var cut = Data(String(repeating: "stage\n", count: 100).utf8)
        cut.append(contentsOf: [0xf0, 0x9f, 0x98])
        let preview = try XCTUnwrap(ReadableText(cut, size: Int64(cut.count + 1), format: .text))
        XCTAssertFalse(preview.text.contains("\u{fffd}"))
        XCTAssertTrue(preview.truncated)
        XCTAssertNil(ReadableText(cut, size: Int64(cut.count), format: .text))
        let unicode = try XCTUnwrap("# Čestitke\nHello, 世界".data(using: .utf16))
        let text = try XCTUnwrap(ReadableText(unicode, size: Int64(unicode.count), format: .markdown))
        XCTAssertEqual(text.text, "# Čestitke\nHello, 世界")
        XCTAssertEqual(text.tokens.first?.kind, .heading)
        let binary = try entry("binary.txt", data: Data([65, 66, 0, 67]))
        let result = await DocumentReader.load(binary)
        XCTAssertNil(result)
    }

    func testBoundedExcerptsOnlyTrimAnIncompleteScalar() throws {
        func partial(_ suffix: [UInt8]) -> ReadableText? {
            let bytes = Data("Start ".utf8) + Data(suffix)
            return ReadableText(bytes, size: Int64(bytes.count + 3), format: .markdown)
        }
        for suffix: [UInt8] in [[0xc2], [0xe2, 0x82], [0xf0, 0x9f, 0x98]] {
            XCTAssertEqual(partial(suffix)?.text, "Start ")
        }
        for suffix: [UInt8] in [[0xff], [0x80], [0xc1], [0xe0, 0x88], [0xed, 0xa1], [0xf4, 0xa0], [0x81, 0xc3]] {
            XCTAssertNil(partial(suffix))
        }
        let text = try XCTUnwrap("Start 😀".data(using: .utf16))
        for count in 1...3 {
            let result = ReadableText(text.dropLast(count), size: Int64(text.count), format: .text)
            XCTAssertEqual(result?.text, "Start ")
        }
    }

    func testColumnLimitBeforeWindowsAndMacLineEndings() throws {
        let line = String(repeating: "a", count: ReadableText.columnLimit)
        for ending in ["\r", "\r\n", "\n"] {
            let input = line + ending + "End"
            let bytes = Data(input.utf8)
            let result = try XCTUnwrap(ReadableText(bytes, size: Int64(bytes.count), format: .text))
            XCTAssertEqual(result.text, input)
            XCTAssertFalse(result.truncated)
        }
        let lines = Array(repeating: "A", count: ReadableText.lineLimit).joined(separator: "\r\n")
        XCTAssertEqual(ReadableText(Data(lines.utf8), size: Int64(lines.utf8.count), format: .text)?.text, lines)
    }

    func testInspectorExcerptDoesNotTruncateTheFullReaderCache() async throws {
        let file = try entry("large.txt", data: Data(String(repeating: "A readable line\n", count: 800).utf8))
        let excerpt = await DocumentReader.excerpt(file)
        XCTAssertEqual(excerpt?.text.utf8.count, 2048)
        guard case .text(let full) = await DocumentReader.load(file)?.content else {
            return XCTFail("Missing text")
        }
        XCTAssertEqual(full.text.utf8.count, Int(file.size))
        XCTAssertFalse(full.truncated)
        let next = await DocumentReader.excerpt(file)
        XCTAssertEqual(next?.text, excerpt?.text)
    }

    func testSkipsLinksPlaceholdersPipesAndUnknownFormats() async throws {
        let file = try entry("readme", data: Data("Hello".utf8))
        XCTAssertEqual(DocumentFormat(file), .text)
        for flag in [true, false] {
            let item = Entry(
                url: file.url, isDirectory: false, isLink: flag, size: 5, modified: .now, dataless: !flag)
            XCTAssertNil(DocumentFormat(item))
        }
        let bytes = try entry("data.bin", data: Data([1, 2, 3]))
        XCTAssertNil(DocumentFormat(bytes))
        try FileManager.default.removeItem(at: file.url)
        try FileManager.default.createSymbolicLink(at: file.url, withDestinationURL: bytes.url)
        let link = await DocumentReader.load(file)
        XCTAssertNil(link)
        try FileManager.default.removeItem(at: file.url)
        XCTAssertEqual(mkfifo(file.id, 0o600), 0)
        let pipe = await DocumentReader.load(file)
        XCTAssertNil(pipe)
    }

    func testPDFRenderingIsPageSpecificAndBounded() async throws {
        let data = NSMutableData()
        let writer = try XCTUnwrap(CGDataConsumer(data: data))
        var bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        let ctx = try XCTUnwrap(CGContext(consumer: writer, mediaBox: &bounds, nil))
        for gray: CGFloat in [0.1, 0.9] {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(gray: gray, alpha: 1)
            ctx.fill(bounds)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        let file = try entry("spec.pdf", data: data as Data)
        let first = await DocumentReader.load(file, pixels: 870)
        let second = await DocumentReader.load(file, page: 2, pixels: 870)
        guard case .page(let bitmap, 1, 2) = first?.content,
            case .page(let other, 2, 2) = second?.content
        else { return XCTFail("Incorrect PDF pages") }
        XCTAssertEqual(bitmap.width, 870)
        XCTAssertEqual(bitmap.height, 435)
        let pixels = try XCTUnwrap(bitmap.dataProvider?.data as Data?)
        // This document is dark all the way to its outer edges.
        XCTAssertLessThan(pixels[bitmap.bytesPerRow * 10 + 40], 80)
        XCTAssertNotEqual(bitmap.dataProvider?.data as Data?, other.dataProvider?.data as Data?)
        let again = await DocumentReader.load(file, pixels: 870)
        XCTAssertTrue(first === again)
        let tooLarge = Entry(
            url: file.url, isDirectory: false, isLink: false, size: DocumentReader.pdfLimit + 1, modified: .now)
        XCTAssertNil(DocumentFormat(tooLarge))
    }
}
