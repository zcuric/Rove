import AppKit
import RoveCore
import XCTest

@testable import Rove

final class SearchStabilityTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var child: URL { root.appendingPathComponent("Nested", isDirectory: true) }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        for file in ["First-song.aac", "Last-song.aac", "Background.log"] {
            try Data(count: 12).write(to: child.appendingPathComponent(file))
        }
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    @MainActor private func begin(_ p: Pane) async throws {
        p.start()
        try await eventually { !p.loading && p.rows.count == 1 }
        _ = p.editedQuery("song")
        p.recursive = true
        try await eventually { !p.loading && p.rows.count == 2 }
        p.selection = IndexSet(integer: 1)
    }

    @MainActor func testUnrelatedNestedWritesKeepVisibleResultsAndInspectorStable() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        defer { p.leave() }
        try await begin(p)
        // Fixture creation can arrive with the first FSEvents batch. Let
        // that initial scan settle before recording the steady state.
        try await Task.sleep(for: .milliseconds(1200))
        let version = p.revision
        let preview = p.itemPreviewVersion
        let focused = p.firstSelected?.id
        let reset = p.scrollReset
        let log = child.appendingPathComponent("Background.log")
        for size in 38...41 {
            try Data(count: size).write(to: log)
            try await Task.sleep(for: .milliseconds(485))
        }
        try await Task.sleep(for: .milliseconds(850))
        XCTAssertEqual(p.revision, version, "An unrelated write replaced unchanged search rows")
        XCTAssertEqual(p.itemPreviewVersion, preview, "An unrelated write restarted the selected preview")
        XCTAssertEqual(p.scrollReset, reset)
        XCTAssertEqual(p.firstSelected?.id, focused)
        // The quiet coalescer must still notice actual matches and changes.
        let added = child.appendingPathComponent("New-song.aac")
        try Data(count: 101).write(to: added)
        try await eventually(5) { p.rows.count == 3 && !p.loading }
        XCTAssertEqual(p.firstSelected?.id, focused)
        try Data(count: 219).write(to: added)
        try await eventually(5) { p.rows.contains { $0.id == added.path && $0.size == 219 } }
        try FileManager.default.removeItem(at: added)
        try await eventually(5) { p.rows.count == 2 }
        XCTAssertEqual(p.firstSelected?.id, focused)
    }

    @MainActor func testRefiningSameRecursiveResultsKeepsListInspectorAndScroll() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        defer { p.leave() }
        try await begin(p)
        let version = p.revision
        let original = p.rows
        let preview = p.itemPreviewVersion
        let reset = p.scrollReset
        let before = p.selectedRows
        let matches = p.matched
        for text in ["song.", "song.a", "song.aa", "song.aac", "song"] {
            let delivery = try XCTUnwrap(p.editedQuery(text))
            XCTAssertTrue(p.loading)
            XCTAssertTrue(p.selection.isEmpty, "A pending query must not act on old files")
            XCTAssertEqual(p.selectedRows, before, "Keep drawing the committed selection")
            XCTAssertEqual(p.matched, matches)
            XCTAssertEqual(p.rows, original)
            delivery.deliverIfReady()
            try await eventually { !p.loading }
            XCTAssertEqual(p.revision, version)
            XCTAssertEqual(p.scrollReset, reset)
            XCTAssertEqual(p.itemPreviewVersion, preview)
            XCTAssertEqual(p.rows, original)
            XCTAssertEqual(p.selection, before)
        }
    }

    @MainActor func testPendingRecursiveEditCannotOpenPreviousRowsAfterStop() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        defer { p.leave() }
        try await begin(p)
        let stale = try XCTUnwrap(p.editedQuery("totally-absent-fixture"))
        p.whenSearchReady { XCTFail("Opened the stopped query") }
        p.stop()
        stale.deliverIfReady()
        XCTAssertTrue(p.rows.isEmpty)
        XCTAssertTrue(p.selection.isEmpty)
        XCTAssertNil(p.firstSelected)
        XCTAssertEqual(p.matched, 0)
        XCTAssertFalse(p.loading)
        _ = p.editedQuery("song")
        p.moveResult(1)
        var opened = [String]()
        p.whenSearchReady { opened.append(p.firstSelected?.id ?? "") }
        try await eventually { !p.loading && p.rows.count == 2 }
        XCTAssertEqual(opened, [p.rows[1].id])
    }

    @MainActor func testScopeChangeIsAtomicAndNeverUsesDirectCursorForNestedEdit() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        defer { p.leave() }
        try await begin(p)
        let original = p.rows
        p.recursive = false
        XCTAssertEqual(p.rows, original)
        try await eventually { !p.loading && p.rows.isEmpty }
        p.recursive = true
        _ = p.editedQuery("First-song")
        try await eventually { !p.loading }
        XCTAssertEqual(p.rows.map(\.name), ["First-song.aac"])
        let new = root.appendingPathComponent("Direct-song.aac")
        try Data(count: 34).write(to: new)
        try await Task.sleep(for: .milliseconds(260))
        p.clearSearch()
        try await eventually { !p.loading && p.rows.contains { $0.id == new.path } }
        XCTAssertEqual(p.rows.count, 2)
        XCTAssertFalse(p.recursive)
    }

    @MainActor func testRecursiveEditUsesLatestIndexDuringWatchThrottle() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        defer { p.leave() }
        try await begin(p)
        let fresh = child.appendingPathComponent("Unique-recording.wav")
        try Data(count: 28).write(to: fresh)
        try await eventually { p.treeChanged }
        let delivery = try XCTUnwrap(p.editedQuery("Unique-recording"))
        var answer: String?
        p.whenSearchReady { answer = p.firstSelected?.name ?? "" }
        delivery.deliverIfReady()
        try await eventually { answer != nil }
        XCTAssertEqual(answer, fresh.lastPathComponent)
    }

    @MainActor func testReplacedRootKeepsRecursiveWatchAndOnlyIndexesNewContents() async throws {
        let w = Workspace(root: child)
        let p = w.pane
        defer { p.leave() }
        p.start()
        try await eventually { !p.loading && p.rows.count == 3 }
        p.query = "song"
        p.recursive = true
        try await eventually { !p.loading && p.rows.count == 2 }
        let previous = root.appendingPathComponent("Old", isDirectory: true)
        try FileManager.default.moveItem(at: child, to: previous)
        let replacement = child.appendingPathComponent("New", isDirectory: true)
        try FileManager.default.createDirectory(at: replacement, withIntermediateDirectories: true)
        let new = replacement.appendingPathComponent("New-song.aac")
        try Data(count: 12).write(to: new)
        try await eventually(5) { p.rows.map(\.id) == [new.path] }
        try Data(count: 83).write(to: new)
        try await eventually(5) { p.rows.first?.size == 83 }
        XCTAssertEqual(p.rows.map(\.id), [new.path])
    }

    @MainActor func testCancellingSpringNavigationRestoresLiveSearch() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        defer { p.leave() }
        try await begin(p)
        let selected = p.firstSelected
        p.springOpen(child)
        try await eventually { !p.loading && p.root == self.child }
        let fresh = child.appendingPathComponent("New-song.aac")
        try Data(count: 12).write(to: fresh)
        p.finishSpring(accepted: false)
        try await eventually { !p.loading && p.root == self.root && p.rows.count == 3 }
        XCTAssertEqual(p.firstSelected?.id, selected?.id)
        XCTAssertTrue(p.recursive)
        XCTAssertEqual(p.query, "song")
        try FileManager.default.removeItem(at: fresh)
        try await eventually(5) { p.rows.count == 2 }
    }

    @MainActor func testRepeatedSubfolderScopeDoesNotResetSearchOrSelection() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        defer { p.leave() }
        try await begin(p)
        let version = p.revision
        let row = p.firstSelected
        p.recursive = true
        try await eventually { !p.loading }
        XCTAssertEqual(p.firstSelected, row)
        XCTAssertEqual(p.revision, version)
    }
}
