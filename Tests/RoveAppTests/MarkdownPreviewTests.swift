import AppKit
import RoveCore
import XCTest

@testable import Rove

final class MarkdownPreviewTests: XCTestCase {
    func testBlocksRestoreSpacingListsAndTables() throws {
        let source = """
            # Hello **🚀**

            First line
            wrapped.

            - Outer
              - [x] Nested
              - [ ] Pending
            - Last

            3. Third

               Continued
            4. Fourth

            > Quoted

            ```swift
            let x = 1
            print(x)
            ```

            | Name | Value |
            | ---- | ----- |
            | Red  | **One** |
            | Blue | Two |
            """
        let preview = try XCTUnwrap(MarkdownPreview(source))
        XCTAssertEqual(
            preview.text,
            """
            Hello 🚀
            First line wrapped.
            •\tOuter
            ☑\tNested
            ☐\tPending
            •\tLast
            3.\tThird
            Continued
            4.\tFourth
            Quoted
            let x = 1
            print(x)
            Name\tValue
            Red\tOne
            Blue\tTwo
            """)
        XCTAssertTrue(preview.spans.contains { $0.style.listDepth == 2 })
        XCTAssertTrue(preview.spans.contains { $0.style.quoted })
        XCTAssertTrue(preview.spans.contains { $0.style.block == .tableHeader })
    }

    func testListContinuationAndLiteralTaskMarkers() throws {
        let preview = try XCTUnwrap(MarkdownPreview("- [x]\n\n  Continued *here*\n\n- `[ ]` literal\n\n![](a)![](a)"))
        XCTAssertTrue(preview.text.hasPrefix("☑\t\nContinued here\n•\t[ ] literal"))
        XCTAssertFalse(preview.text.contains("\u{fffc}"))
        let continuation = (preview.text as NSString).range(of: "Continued here")
        for span in preview.spans where NSIntersectionRange(span.range, continuation).length > 0 {
            XCTAssertTrue(span.style.continuation)
        }
    }

    func testUnicodeRunBoundariesAndRetainedCacheCost() throws {
        let preview = try XCTUnwrap(MarkdownPreview("**🇭**🇷\n\n**a**\u{301}\n\n世界"))
        XCTAssertEqual(preview.text, "🇭🇷\na\u{301}\n世界")
        var offset = 0
        for span in preview.spans {
            XCTAssertEqual(span.range.location, offset)
            offset += span.range.length
        }
        XCTAssertEqual(offset, preview.text.utf16.count)
        let spanBytes = MemoryLayout<MarkdownPreview.Span>.stride * preview.spans.capacity
        XCTAssertGreaterThanOrEqual(preview.cost, spanBytes + preview.text.utf8.count)
    }

    @MainActor func testNativeStylesScaleAndNeverExposeActiveContent() throws {
        _ = NSApplication.shared
        let preview = try XCTUnwrap(
            MarkdownPreview(
                """
                ## Živjeli 🌍

                Plain *italic* **bold** ~~removed~~ `code` [local](file:///tmp/x)

                ![description](https://example.invalid/image.jpg)

                <script>alert(1)</script>
                """))
        let text = preview.attributedString(size: 14)
        let enlarged = preview.attributedString(size: 20)
        func attribute(_ key: NSAttributedString.Key, _ substring: String) throws -> Any? {
            let range = try XCTUnwrap(text.string.range(of: substring))
            let location = NSRange(range, in: text.string).location
            return text.attribute(key, at: location, effectiveRange: nil)
        }
        let heading = try XCTUnwrap(text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        XCTAssertEqual(try (attribute(.paragraphStyle, "Živjeli") as? NSParagraphStyle)?.headerLevel, 2)
        let bigger = try XCTUnwrap(enlarged.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        XCTAssertGreaterThan(heading.pointSize, 14)
        XCTAssertGreaterThan(bigger.pointSize, heading.pointSize)
        XCTAssertEqual(try (attribute(.font, "Plain") as? NSFont)?.pointSize, 14)
        XCTAssertTrue(try XCTUnwrap(attribute(.font, "code") as? NSFont).isFixedPitch)
        XCTAssertNotNil(try attribute(.strikethroughStyle, "removed"))
        XCTAssertEqual(try attribute(.foregroundColor, "Plain") as? NSColor, .ink)
        XCTAssertEqual(try attribute(.backgroundColor, "code") as? NSColor, .rail)
        XCTAssertEqual(try attribute(.foregroundColor, "description") as? NSColor, .muted)
        XCTAssertEqual(try attribute(.foregroundColor, "local") as? NSColor, .accent)
        XCTAssertTrue(text.string.contains("description"))
        XCTAssertFalse(text.string.contains("example.invalid"))
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, _ in
            XCTAssertNil(attributes[.attachment])
            XCTAssertNil(attributes[.link])
        }
    }

    func testSourceSurvivesComplexFormattingAndTruncation() throws {
        XCTAssertNil(MarkdownPreview(String(repeating: "> ", count: 100) + "Deep quote"))
        XCTAssertNil(MarkdownPreview(String(repeating: "- 1. ", count: 300) + "Deep list"))
        let dense = String(repeating: String(repeating: "*x* ", count: 240) + "\n", count: 15)
        XCTAssertNil(MarkdownPreview(dense))
        // Below the preflight limits, but produces more than 2,400 runs.
        let noisy = String(repeating: String(repeating: "*a*b ", count: 100) + "\n", count: 16)
        let bytes = Data(noisy.utf8)
        let text = try XCTUnwrap(ReadableText(bytes, size: Int64(bytes.count), format: .markdown))
        XCTAssertNil(text.markdown)
        XCTAssertEqual(text.text, noisy)
        let long = Data(("# Heading\n" + String(repeating: "A", count: 4096)).utf8)
        let clipped = try XCTUnwrap(ReadableText(long, size: Int64(long.count), format: .markdown))
        XCTAssertTrue(clipped.truncated)
        XCTAssertEqual(clipped.markdown?.text, "Heading\n" + String(repeating: "A", count: ReadableText.columnLimit))
        XCTAssertNil(ReadableText(long, size: Int64(long.count), format: .text)?.markdown)
    }

    func testSourceAndFormattingShareTheVersionedCache() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).MD")
        let bytes = Data("# Before".utf8)
        try bytes.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = Entry(url: url, isDirectory: false, isLink: false, size: Int64(bytes.count), modified: .distantPast)
        let first = await DocumentReader.load(file)
        let repeatRead = await DocumentReader.load(file, pixels: 960)
        XCTAssertTrue(first === repeatRead)
        guard case .text(let copy) = first?.content else { return XCTFail("Missing Markdown") }
        XCTAssertEqual(copy.text, "# Before")
        XCTAssertEqual(copy.markdown?.text, "Before")
        XCTAssertGreaterThan(try XCTUnwrap(first).cost, try XCTUnwrap(copy.markdown).cost)
        let excerpt = await DocumentReader.excerpt(file)
        XCTAssertEqual(excerpt?.text, "# Before")
        XCTAssertEqual(excerpt?.markdown?.text, "Before")
        try Data("# Update".utf8).write(to: url)
        guard case .text(let updated) = await DocumentReader.load(file)?.content else {
            return XCTFail("Missing updated Markdown")
        }
        XCTAssertEqual(updated.markdown?.text, "Update")
        let updatedExcerpt = await DocumentReader.excerpt(file)
        XCTAssertEqual(updatedExcerpt?.markdown?.text, "Update")
    }
}
