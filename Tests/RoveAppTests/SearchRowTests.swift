import AppKit
import RoveCore
import XCTest

@testable import Rove

final class SearchRowTests: XCTestCase {
    @MainActor func testSingleLineOnlyForPlainNamesInTheCurrentFolder() {
        let root = URL(fileURLWithPath: "/Projects/Reports", isDirectory: true)
        func layout(
            _ query: String, recursive: Bool = false, flat: Bool = false, excerpts: Bool = false
        ) -> FileList.RowLayout {
            let location = Location(root: root, query: query, recursive: recursive, flat: flat)
            return .results(for: location, hasExcerpts: excerpts)
        }
        XCTAssertEqual(layout("Report-2026"), .names(parent: root.compactPath))
        XCTAssertEqual(layout("Žuti brod"), .names(parent: root.compactPath))
        XCTAssertEqual(layout("report", recursive: true), .details)
        XCTAssertEqual(layout("", flat: true), .details)
        XCTAssertEqual(layout("report", excerpts: true), .details)
        for query in ["report kind:file", "text:annual", "tag:Blue", "report -old", "*.md", "r?port", "\"annual\""] {
            XCTAssertEqual(layout(query), .details, query)
        }
    }

    @MainActor func testReusedNameCellUpdatesPathExcerptAndAccessibility() {
        _ = NSApplication.shared
        func item(_ path: String) -> Entry {
            Entry(
                url: URL(fileURLWithPath: path, isDirectory: false), isDirectory: false, isLink: false,
                size: 12, modified: .now)
        }
        let first = item("/Projects/One/Report.md")
        let second = item("/Projects/Two/Report.md")
        let cell = NameCell(frame: NSRect(x: 0, y: 0, width: 240, height: 34))
        cell.display(first, search: true, previews: false, excerpt: "annual report")
        XCTAssertTrue(cell.hasPath)
        XCTAssertEqual(cell.accessibilityValue() as? String, "Report.md annual report")
        cell.prepareForReuse()
        cell.display(second, search: true, previews: false, sharedParent: "/Projects/Two")
        XCTAssertFalse(cell.hasPath)
        XCTAssertEqual(cell.accessibilityLabel(), second.name)
        XCTAssertEqual(cell.accessibilityValue() as? String, "Report.md /Projects/Two")
        XCTAssertEqual(cell.toolTip, second.url.compactPath)
        cell.prepareForReuse()
        cell.display(first, search: true, previews: false)
        XCTAssertTrue(cell.hasPath)
        XCTAssertEqual(cell.accessibilityValue() as? String, "Report.md /Projects/One")
        XCTAssertEqual(cell.toolTip, first.url.compactPath)
        cell.display(first, search: false, previews: false)
        XCTAssertFalse(cell.hasPath)
        XCTAssertEqual(cell.accessibilityValue() as? String, first.name)
    }
}
