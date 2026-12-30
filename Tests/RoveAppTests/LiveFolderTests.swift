import AppKit
import RoveCore
import XCTest

@testable import Rove

/// These are real directory events, including the fast descriptor stream that
/// can indefinitely postpone a trailing debounce during a sustained import.
final class LiveFolderTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var selected: URL { root.appendingPathComponent("Selected", isDirectory: true) }
    var log: URL { root.appendingPathComponent("Activity.log") }
    var hidden: URL { root.appendingPathComponent(".partial") }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: selected, withIntermediateDirectories: true)
        for file in [log, hidden] { try Data([0]).write(to: file) }
    }
    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    @MainActor private func open(_ pane: Pane, extra: Int = 0) async throws {
        if pane.hidden { pane.hidden = false }
        pane.start()
        try await eventually(10) { !pane.loading && pane.rows.count == 2 + extra }
        // Wait for a real post-open file event, including any earlier
        // setup events. A fixed sleep is unreliable on a busy test machine.
        try Data(count: 8).write(to: log)
        try await eventually(5) {
            !pane.loading && !pane.treeChanged && !pane.checkingChanges
                && pane.rows.contains { $0.id == self.log.path && $0.size == 8 }
        }
        pane.selection = IndexSet(integer: try XCTUnwrap(pane.rows.firstIndex { $0.id == selected.path }))
    }

    func testScanCostAdjustsBackoffWithinBounds() {
        for deep in [false, true] {
            let floor = Duration.milliseconds(deep ? 650 : 200)
            let cap = Duration.seconds(deep ? 3 : 1)
            XCTAssertEqual(Pane.watchDelay(after: .milliseconds(5), recursive: deep), floor)
            XCTAssertEqual(Pane.watchDelay(after: .milliseconds(110), recursive: deep), .milliseconds(880))
            XCTAssertEqual(Pane.watchDelay(after: .seconds(9), recursive: deep), cap)
        }
    }

    func testSingleFileCanRunImmediatelyButAStreamCannotBypassTheLimit() {
        let now = ContinuousClock.now
        let later = now.advanced(by: .milliseconds(500))
        XCTAssertEqual(Pane.watchDeadline(now: now, recursive: false, singleFile: true, next: nil), now)
        XCTAssertEqual(Pane.watchDeadline(now: now, recursive: false, singleFile: true, next: (false, later)), later)
        XCTAssertEqual(Pane.watchDeadline(now: now, recursive: false, singleFile: true, next: (true, later)), now)
        XCTAssertEqual(
            Pane.watchDeadline(now: now, recursive: false, singleFile: false, next: nil),
            now.advanced(by: .milliseconds(200)))
        XCTAssertEqual(
            Pane.watchDeadline(now: now, recursive: true, singleFile: true, next: nil),
            now.advanced(by: .milliseconds(650)))
    }

    @MainActor func testQueryDuringPendingImportSeesTheNewFile() async throws {
        let p = Pane(root)
        defer { p.leave() }
        try await open(p)
        let added = root.appendingPathComponent("Harbor.md")
        try Data([1]).write(to: added)
        try await eventually { p.treeChanged }
        let delivery = try XCTUnwrap(p.editedQuery("harbor"))
        delivery.deliverIfReady()
        try await eventually { !p.loading }
        XCTAssertEqual(p.firstSelected?.id, added.path)
        p.clearSearch()
        try await eventually { !p.loading && p.rows.count == 3 }
    }

    @MainActor func testSimultaneousChangesAndSortingDoNotUseSingleFileUpdate() async throws {
        let other = root.appendingPathComponent("Neighbor.txt")
        try Data(count: 2).write(to: other)
        let p = Pane(root)
        defer { p.leave() }
        try await open(p, extra: 1)
        p.selection = IndexSet(integer: try XCTUnwrap(p.rows.firstIndex { $0.id == log.path }))
        try Data(count: 20).write(to: log)
        try Data(count: 12).write(to: other)
        try await eventually(5) {
            p.firstSelected?.size == 20 && p.rows.contains { $0.id == other.path && $0.size == 12 }
        }
        XCTAssertEqual(p.inventory.directBytes, 32)
        p.changeSort(.size)
        try await eventually { p.reordering == nil && !p.checkingChanges }
        let oldPosition = p.selection
        try Data(count: 26).write(to: other)
        try await eventually(5) { p.selection != oldPosition && p.firstSelected?.id == self.log.path }
        XCTAssertEqual(p.inventory.directBytes, 46)
        XCTAssertNotEqual(p.fileUpdate?.revision, p.revision)
    }

    @MainActor func testImportPublishesDuringWritesAndKeepsTheSelectedFolder() async throws {
        let p = Pane(root)
        defer { p.leave() }
        try await open(p)
        let preview = p.itemPreviewVersion
        let scroll = p.scrollReset
        var sawProgress = false
        for i in 1...32 {
            try Data([1]).write(to: root.appendingPathComponent("Track \(i).md"))
            try await Task.sleep(for: .milliseconds(45))
            if p.rows.count > 2 && p.rows.count < 34 { sawProgress = true }
        }
        try await eventually(5) { p.rows.count == 34 && !p.loading }
        XCTAssertTrue(sawProgress, "No new file appeared until the import stopped")
        XCTAssertEqual(p.firstSelected?.id, selected.path)
        XCTAssertEqual(p.itemPreviewVersion, preview, "A sibling import restarted the selected preview")
        XCTAssertEqual(p.scrollReset, scroll)
        XCTAssertEqual(
            Set(p.rows.map(\.name)),
            Set(try FileManager.default.contentsOfDirectory(atPath: root.path)).subtracting([".partial"]))
    }

    @MainActor func testWriteToHiddenHardLinkUpdatesVisibleFile() async throws {
        let alternate = root.appendingPathComponent(".other-name")
        try FileManager.default.linkItem(at: log, to: alternate)
        let p = Pane(root)
        defer { p.leave() }
        try await open(p)
        p.selection = IndexSet(integer: try XCTUnwrap(p.rows.firstIndex { $0.id == log.path }))
        let previous = p.itemPreviewVersion
        try Data(count: 47).write(to: alternate)
        try await eventually(5) {
            p.firstSelected?.size == 47 && p.itemPreviewVersion != previous
        }
        XCTAssertEqual(p.inventory.directBytes, 47)
        XCTAssertEqual(p.firstSelected?.id, log.path)
        XCTAssertFalse(p.rows.contains { $0.id == alternate.path })
    }

    @MainActor func testUnrelatedHiddenWritesKeepTableAndInspectorStable() async throws {
        let p = Pane(root)
        defer { p.leave() }
        try await open(p)
        let version = p.revision
        let preview = p.itemPreviewVersion
        let inventory = p.inventoryVersion
        for size in 2...5 {
            try Data(count: size).write(to: hidden)
            try await Task.sleep(for: .milliseconds(255))
        }
        // A new hidden name also sends an unqualified directory event.
        try Data().write(to: root.appendingPathComponent(".other"))
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(p.revision, version)
        XCTAssertEqual(p.itemPreviewVersion, preview)
        XCTAssertEqual(p.inventoryVersion, inventory)
        p.hidden = true
        try await eventually { !p.loading && p.rows.contains { $0.id == self.hidden.path && $0.size == 5 } }
        try Data(count: 12).write(to: hidden)
        try await eventually(5) { p.rows.contains { $0.id == self.hidden.path && $0.size == 12 } }
        XCTAssertEqual(p.firstSelected?.id, selected.path)
    }

    @MainActor func testChangingFileUpdatesTheDisplayedSizeAndKeepsTheOtherRow() async throws {
        _ = NSApplication.shared
        let browser = Workspace(root: root)
        let p = browser.pane
        let original = p.mode
        p.mode = .list
        let size = NSSize(width: 1280, height: 720)
        let window = RoveWindow(
            contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.attach(browser)
        window.isReleasedWhenClosed = false
        window.contentView = browser.makeContent(size)
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
            p.mode = original
            p.leave()
        }
        try await open(p)
        try await eventually { p.listView is FileTable }
        let table = try XCTUnwrap(p.listView as? FileTable)
        let sizeColumn = try XCTUnwrap(table.tableColumns.firstIndex { $0.field == .size })
        let row = try XCTUnwrap(p.rows.firstIndex { $0.id == log.path })
        let other = try XCTUnwrap(p.selection.first)
        func displayedSize() -> String? {
            let cell = table.view(atColumn: sizeColumn, row: row, makeIfNecessary: true) as? DetailCell
            return cell?.accessibilityValue() as? String
        }
        try await eventually { displayedSize() == fileSize(8) && table.selectedRow == other }
        let selectedRow = try XCTUnwrap(table.rowView(atRow: other, makeIfNecessary: true))
        try Data(count: 1234).write(to: log)
        try await eventually(5) { p.rows[row].size == 1234 && displayedSize() == fileSize(1234) }
        XCTAssertEqual(p.firstSelected?.id, selected.path)
        XCTAssertEqual(table.selectedRow, other)
        if p.fileUpdate?.revision == p.revision {
            XCTAssertEqual(p.fileUpdate?.row, row)
            XCTAssertTrue(selectedRow === table.rowView(atRow: other, makeIfNecessary: false))
        }
    }

    @MainActor func testGrowingSiblingUpdatesRowsWithoutRestartingSelectedPreview() async throws {
        let p = Pane(root)
        defer { p.leave() }
        try await open(p)
        let preview = p.itemPreviewVersion
        try Data(count: 43).write(to: log)
        try await eventually(5) { p.rows.contains { $0.id == self.log.path && $0.size == 43 } }
        XCTAssertEqual(p.firstSelected?.id, selected.path)
        XCTAssertEqual(p.itemPreviewVersion, preview)
        XCTAssertEqual(p.inventory.directBytes, 43)
        XCTAssertEqual(p.index.cachedNameSearch(root, query: "activity", hidden: false)?.entries.first?.size, 43)
        p.selection = IndexSet(integer: try XCTUnwrap(p.rows.firstIndex { $0.id == log.path }))
        let changed = p.itemPreviewVersion
        try Data(count: 112).write(to: log)
        try await eventually(5) {
            p.firstSelected?.size == 112 && p.itemPreviewVersion != changed
        }
        XCTAssertEqual(p.firstSelected?.id, log.path)
        XCTAssertEqual(p.inventory.directBytes, 112)
    }
}
