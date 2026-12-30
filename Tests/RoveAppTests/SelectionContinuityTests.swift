import AppKit
import RoveCore
import XCTest

@testable import Rove

extension BrowserTests {
    @MainActor func testSelectionAfterTransferRefreshWinsBeforeF6() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        w.split(folders[0], stacked: true)
        let right = try XCTUnwrap(w.page.right)
        for pane in w.page.panes { pane.start() }
        defer { for pane in w.page.panes { pane.leave() } }
        try await eventually { !right.loading && right.rows.count == 1 && !w.page.left.loading }
        let existing = try XCTUnwrap(right.rows.first)
        let incoming = folders[0].appendingPathComponent("001-Incoming.txt")
        try Data("Incoming".utf8).write(to: incoming)

        // The operation has committed. Its directory update is still in flight
        // when the user selects the previously visible row in this pane.
        right.refresh(select: [incoming])
        right.selection = [0]
        try await eventually { !right.loading && right.rows.count == 2 }
        XCTAssertEqual(right.firstSelected?.name, existing.name)
        let f6 = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .function, timestamp: 0, windowNumber: 0,
                context: nil, characters: "\u{f709}", charactersIgnoringModifiers: "\u{f709}", isARepeat: false,
                keyCode: 97))
        XCTAssertTrue(fileKey(f6, pane: right))
        try await eventually { w.activity == nil }
        XCTAssertTrue(FileManager.default.fileExists(atPath: incoming.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: existing.id))
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(existing.name)), Data(count: 105))
    }

    @MainActor func testSelectionDuringTransferWinsAtCommit() async throws {
        let w = Workspace(root: root)
        w.split(folders[0], stacked: false)
        let right = try XCTUnwrap(w.page.right)
        for pane in w.page.panes { pane.start() }
        defer { for pane in w.page.panes { pane.leave() } }
        try await eventually { !right.loading && right.rows.count == 1 && !w.page.left.loading }
        let existing = try XCTUnwrap(right.rows.first)
        let incoming = root.appendingPathComponent("Resume.md")
        w.drop([incoming], into: right.root, move: false)
        right.selection = [0]
        try await eventually { w.activity == nil && !right.loading && right.rows.count == 2 }
        XCTAssertEqual(right.firstSelected?.id, existing.id)
        XCTAssertEqual(
            try Data(contentsOf: right.root.appendingPathComponent(incoming.lastPathComponent)), Data(count: 12))
    }

    @MainActor func testSelectionOnSearchCancelReturnsToOriginalFile() async throws {
        // Finish the fixture's own file events before testing an unchanged
        // directory. The replacement test covers invalidation during a search.
        try await writeLastFixtureFile(Data(), to: folders[2].appendingPathComponent("Ready.txt"))
        let w = Workspace(root: root)
        let pane = w.pane
        pane.start()
        defer { pane.leave() }
        try await eventually { pane.canKeepListing && pane.rows.count == 4 }
        let original = try XCTUnwrap(pane.rows.firstIndex { $0.name == "Resume.md" })
        pane.selection = [original]
        pane.clearSearch()
        XCTAssertEqual(pane.selection, [original])
        pane.selection = [original]
        pane.editedQuery("Tiny")
        try await eventually { !pane.loading && pane.firstSelected?.name == "Tiny" }
        pane.clearSearch()
        XCTAssertEqual(pane.firstSelected?.name, "Resume.md")
        XCTAssertFalse(pane.loading)

        let selection = IndexSet([1, 3])
        pane.selection = selection
        pane.editedQuery("Bi")
        pane.editedQuery("Big")
        pane.editedQuery("")
        XCTAssertEqual(pane.selection, selection)
        XCTAssertFalse(pane.loading)
    }

    @MainActor func testSelectionOnSearchCancelDoesNotPickAReplacementRow() async throws {
        let w = Workspace(root: root)
        let pane = w.pane
        pane.start()
        defer { pane.leave() }
        try await eventually { !pane.loading && pane.rows.count == 4 }
        pane.selection = [0]
        let original = try XCTUnwrap(pane.firstSelected)
        pane.query = "Resume"
        try await eventually { !pane.loading && pane.rows.count == 1 }
        try FileManager.default.moveItem(at: original.url, to: root.appendingPathComponent("Moved"))
        pane.refresh()
        try await eventually { !pane.loading }
        pane.clearSearch()
        try await eventually { !pane.loading && pane.rows.count == 4 }
        XCTAssertTrue(pane.selection.isEmpty)
    }

    @MainActor func testSelectionCanBeClearedWhileTransferRowsAreLoading() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        p.start()
        defer { p.leave() }
        try await eventually { !p.loading && p.rows.count == 4 }
        p.selection = [0]
        let incoming = root.appendingPathComponent("Second.txt")
        try Data().write(to: incoming)
        p.refresh(select: [incoming])
        p.selection = []
        try await eventually { !p.loading && p.rows.count == 5 }
        XCTAssertTrue(p.selection.isEmpty)

        // With no further interaction, the normal selection of a new arrival still works.
        p.refresh(select: [incoming])
        try await eventually { !p.loading }
        XCTAssertEqual(p.firstSelected?.id, incoming.path)
    }

    @MainActor func testSelectionAcrossARefreshKeepsOnlySurvivingFiles() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        p.start()
        defer { p.leave() }
        try await eventually { !p.loading && p.rows.count == 4 }
        let removed = try XCTUnwrap(p.rows.first)
        let kept = p.rows[1]
        try FileManager.default.moveItem(at: removed.url, to: root.appendingPathComponent("Changed"))
        p.refresh(select: [root.appendingPathComponent("Resume.md")])
        p.selection = [0, 1]
        try await eventually { !p.loading }
        XCTAssertEqual(p.selected.map(\.id), [kept.id])
    }
}
