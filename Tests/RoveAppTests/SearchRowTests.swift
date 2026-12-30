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

    @MainActor func testRefiningMaterializedRowsAndChangingTail() throws {
        _ = NSApplication.shared
        let root = URL(fileURLWithPath: "/Projects/Reports", isDirectory: true)
        let pane = Pane(root, mode: .list)
        let coordinator = FileList.Coordinator(pane)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 720, height: 320))
        let table = FileTable(frame: scroll.bounds)
        scroll.documentView = table
        defer { scroll.documentView = nil }
        table.style = .plain
        table.rowSizeStyle = .custom
        table.usesAutomaticRowHeights = false
        table.intercellSpacing = .zero
        table.headerView = FileHeader(frame: NSRect(x: 0, y: 0, width: 720, height: 30))
        for field in [Order.name, .size, .modified] {
            let column = NSTableColumn(identifier: .init(field.rawValue))
            column.width = 225
            table.addTableColumn(column)
        }
        table.delegate = coordinator
        table.dataSource = coordinator
        coordinator.columns = pane.columns
        coordinator.adaptive = pane.adaptiveColumns
        coordinator.order = pane.sort
        coordinator.ascending = pane.asc
        coordinator.previews = pane.listThumbnails
        coordinator.autoSize = pane.autoSize
        coordinator.appearance = FileAppearance(Preferences.shared)
        let layout = FileList.RowLayout.names(parent: root.compactPath)
        func item(_ i: Int, bytes: Int64 = 120) -> Entry {
            Entry(
                url: root.appendingPathComponent("Report-\(i).md", isDirectory: false),
                isDirectory: false, isLink: false, size: bytes,
                modified: Date(timeIntervalSince1970: Double(bytes)), dataless: true)
        }
        func verify(_ row: Int, _ entry: Entry) throws {
            let name = try XCTUnwrap(table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCell)
            XCTAssertEqual(name.accessibilityLabel(), entry.name)
            XCTAssertEqual(name.accessibilityValue() as? String, entry.name + " " + root.compactPath)
            XCTAssertEqual(name.toolTip, entry.url.compactPath)
            let size = try XCTUnwrap(table.view(atColumn: 1, row: row, makeIfNecessary: true) as? DetailCell)
            XCTAssertEqual(size.accessibilityValue() as? String, fileSize(entry.size))
            let date = try XCTUnwrap(table.view(atColumn: 2, row: row, makeIfNecessary: true) as? DetailCell)
            XCTAssertEqual(date.accessibilityValue() as? String, Dates.string(entry.modified))
        }
        var entries = (0..<80).map { item($0) }
        coordinator.install(entries, in: table, layout: layout)
        table.scrollToStart()
        scroll.layoutSubtreeIfNeeded()
        for row in 0..<8 {
            _ = try XCTUnwrap(table.rowView(atRow: row, makeIfNecessary: true))
            try verify(row, entries[row])
        }
        try verify(45, entries[45])  // Materialize an offscreen row, but leave 67 unseen.
        table.selectRowIndexes([1], byExtendingSelection: false)
        let retained = try XCTUnwrap(table.view(atColumn: 0, row: 0, makeIfNecessary: true))
        entries.swapAt(1, 2)
        entries.swapAt(45, 67)
        XCTAssertTrue(coordinator.refineNames(entries, in: table, layout: layout))
        XCTAssertTrue(table.view(atColumn: 0, row: 0, makeIfNecessary: true) === retained)
        XCTAssertEqual(table.selectedRowIndexes, [1])
        for row in [1, 2, 45, 67] { try verify(row, entries[row]) }

        entries[1] = item(2, bytes: 1_000_000)
        entries.removeLast(40)
        XCTAssertTrue(coordinator.refineNames(entries, in: table, layout: layout))
        XCTAssertEqual(table.numberOfRows, 40)
        try verify(1, entries[1])
        entries += (100..<155).map { item($0) }
        XCTAssertTrue(coordinator.refineNames(entries, in: table, layout: layout))
        XCTAssertEqual(table.numberOfRows, 95)
        for row in [45, 67, 94] { try verify(row, entries[row]) }

        // The last letter can leave a single hit that used to be offscreen.
        // Narrowing and deleting that letter must update every displayed field.
        table.selectRowIndexes([0], byExtendingSelection: false)
        XCTAssertTrue(coordinator.refineNames([entries[67]], in: table, layout: layout))
        XCTAssertEqual(table.numberOfRows, 1)
        XCTAssertEqual(table.selectedRowIndexes, [0])
        try verify(0, entries[67])
        if !coordinator.refineNames(entries, in: table, layout: layout) {
            coordinator.install(entries, in: table, layout: layout)
        }
        XCTAssertEqual(table.numberOfRows, 95)
        for row in [0, 1, 67, 94] { try verify(row, entries[row]) }

        let reversed = Array(entries.reversed())
        XCTAssertFalse(coordinator.refineNames(reversed, in: table, layout: layout))
        XCTAssertFalse(coordinator.refineNames(entries, in: table, layout: .names(parent: "/Other")))
        XCTAssertFalse(coordinator.refineNames(entries, in: table, layout: .details))
        coordinator.previews.toggle()
        XCTAssertFalse(coordinator.refineNames(entries, in: table, layout: layout))
        XCTAssertEqual(coordinator.rows, entries, "A rejected refinement must leave the data source untouched.")
        coordinator.install(reversed, in: table, layout: .details)
        XCTAssertEqual(coordinator.layout, .details)
        XCTAssertEqual(coordinator.rows, reversed)
    }
}
