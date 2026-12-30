import AppKit
import RoveCore
import XCTest

@testable import Rove

final class SearchScrollerTests: XCTestCase {
    @MainActor private final class List {
        let root = URL(fileURLWithPath: "/Generated", isDirectory: true)
        let pane: Pane
        let coordinator: FileList.Coordinator
        let page: FileList.Page
        let records: [Entry]
        var table: FileTable { page.files }
        var width: CGFloat { page.contentView.bounds.width }
        var fields: [Order] { table.tableColumns.map(\.field) }

        init(_ style: NSScroller.Style, width: CGFloat = 648) {
            _ = NSApplication.shared
            let folder = root
            records = (0..<80).map { i in
                Entry(
                    url: folder.appendingPathComponent("Item \(i).md"),
                    isDirectory: false, isLink: false, size: Int64(i), modified: .distantPast, dataless: true)
            }
            pane = Pane(folder, mode: .list)
            coordinator = FileList.Coordinator(pane)
            page = FileList.Page(coordinator)
            page.frame = NSRect(x: 0, y: 0, width: width, height: 384)
            page.scrollerStyle = style
            page.hasVerticalScroller = true
            page.hasHorizontalScroller = true
            page.autohidesScrollers = true
            page.automaticallyAdjustsContentInsets = false
            table.style = .plain
            table.rowSizeStyle = .custom
            table.usesAutomaticRowHeights = false
            table.intercellSpacing = .zero
            table.headerView = FileHeader(frame: NSRect(x: 0, y: 0, width: 0, height: 30))
            table.columnAutoresizingStyle = .noColumnAutoresizing
            table.delegate = coordinator
            table.dataSource = coordinator
            page.documentView = table
            table.autoresizingMask = []
            coordinator.attach(table, page)
            coordinator.activate()
            coordinator.columns = [.name, .modified, .kind, .size]
            coordinator.adaptive = true
            coordinator.fit(reset: true)
        }

        func show(_ count: Int, search: Bool = true) {
            let layout = search ? FileList.RowLayout.names(parent: root.compactPath) : .browsing
            coordinator.install(Array(records.prefix(count)), in: table, layout: layout)
            page.layoutSubtreeIfNeeded()
            coordinator.fit()
            page.layoutSubtreeIfNeeded()
        }
    }

    @MainActor func testRefiningResultsKeepsExistingGutterAndAdaptiveColumns() {
        let list = List(.legacy)
        list.show(80, search: false)
        let width = list.width
        let fields = list.fields
        XCTAssertLessThan(width, 640)
        XCTAssertFalse(fields.contains(.kind))
        for count in [34, 1, 0, 62, 1] {
            list.show(count)
            XCTAssertEqual(list.table.numberOfRows, count)
            XCTAssertEqual(list.width, width, accuracy: 0.1)
            XCTAssertEqual(list.fields, fields)
        }
        list.show(1, search: false)
        XCTAssertTrue(list.page.autohidesScrollers)
        XCTAssertGreaterThan(list.width, width)
        XCTAssertTrue(list.fields.contains(.kind))
    }

    @MainActor func testClearingSearchKeepsAdaptiveColumnsDuringTheTransition() {
        for width in [484.0, 648.0] {
            let list = List(.legacy, width: width)
            list.show(80, search: false)
            list.show(1)
            let previous = list.table.tableColumns
            list.show(80, search: false)
            XCTAssertEqual(list.table.tableColumns, previous, "Clearing search replaced the columns at \(width) pt")
            XCTAssertTrue(list.page.autohidesScrollers)
        }
    }

    @MainActor func testHorizontalOverflowAndResizeWhileSearching() {
        let list = List(.legacy, width: 920)
        list.show(80, search: false)
        list.show(1)
        XCTAssertFalse(list.page.autohidesScrollers)
        XCTAssertFalse(list.page.hasHorizontalScroller)
        list.coordinator.adaptive = false
        list.coordinator.columns = [.name, .modified, .created, .added, .accessed, .kind, .size, .parent]
        list.coordinator.fit(reset: true)
        list.show(2)
        XCTAssertTrue(list.page.hasHorizontalScroller)
        XCTAssertGreaterThan(list.table.frame.width, list.width)
        list.page.setFrameSize(NSSize(width: 2100, height: 384))
        list.show(2)
        XCTAssertFalse(list.page.hasHorizontalScroller)
        list.page.scrollerStyle = .overlay
        list.show(1)
        XCTAssertTrue(list.page.autohidesScrollers)
        XCTAssertTrue(list.page.hasHorizontalScroller)
    }

    @MainActor func testWideningNameInAFilteredListKeepsTheChosenWidth() throws {
        let saved = defaults.object(forKey: "column.Name")
        defer { defaults.set(saved, forKey: "column.Name") }
        let list = List(.legacy, width: 920)
        list.show(80, search: false)
        list.show(1)
        let column = try XCTUnwrap(list.table.tableColumns.first { $0.field == .name })
        let original = column.width
        column.width = original + 108
        list.page.layoutSubtreeIfNeeded()
        XCTAssertEqual(column.width, original + 108, accuracy: 0.1)
        XCTAssertTrue(list.page.hasHorizontalScroller)
        XCTAssertGreaterThan(list.table.frame.width, list.width)
        column.width = original
        list.page.layoutSubtreeIfNeeded()
        XCTAssertEqual(column.width, original, accuracy: 0.1)
        XCTAssertFalse(list.page.hasHorizontalScroller)
        list.show(80, search: false)
        XCTAssertTrue(list.page.autohidesScrollers)
        XCTAssertTrue(list.page.hasHorizontalScroller)
    }

    @MainActor func testSmallListsAndOverlaysRetainAutomaticScrollers() {
        for style in [NSScroller.Style.legacy, .overlay] {
            let list = List(style)
            list.show(style == .legacy ? 4 : 80, search: false)
            list.show(1)
            XCTAssertTrue(list.page.autohidesScrollers)
            XCTAssertTrue(list.page.hasHorizontalScroller)
        }
    }
}
