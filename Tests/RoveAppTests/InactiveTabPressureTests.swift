import RoveCore
import XCTest

@testable import Rove

extension BrowserTests {
    @MainActor func testPressureReclaimsDormantRowsAndRestoresPendingSelectionOnDemand() async throws {
        let w = Workspace(root: root)
        let tab = w.page
        let old = w.pane
        let recent = defaults.object(forKey: "recent")
        defer {
            for pane in w.tabs.flatMap(\.panes) { pane.leave() }
            defaults.set(recent, forKey: "recent")
        }
        old.start()
        // Events from creating the fixture may arrive just after the initial
        // listing. Leaving during a refresh intentionally drops the index.
        // Establish a settled, cached listing before testing memory pressure.
        try await eventually {
            !old.loading && !old.treeChanged && !old.checkingChanges && old.rows.count == 4
        }
        old.selection = [0]
        old.leave()
        XCTAssertNotNil(old.index.cachedNameSearch(root, query: "resume", hidden: old.hidden))
        w.newTab(folders[0])
        w.split(folders[1])
        for pane in w.page.panes { pane.start() }
        try await eventually { w.page.panes.allSatisfy { !$0.loading && $0.rows.count == 1 } }
        // The current page must survive even during a SwiftUI remount.
        w.page.left.selection = []
        w.page.left.leave()
        let incoming = root.appendingPathComponent("Transfer.txt")
        old.refresh(select: [incoming])
        w.trimInactiveTabs()
        w.trimInactiveTabs()
        XCTAssertTrue(w.page.panes.allSatisfy { $0.rows.count == 1 })
        XCTAssertTrue(old.rows.isEmpty)
        XCTAssertNil(old.unfiltered)
        XCTAssertTrue(old.inventory.isEmpty)
        XCTAssertNil(old.index.cachedNameSearch(root, query: "resume", hidden: old.hidden))
        XCTAssertFalse(old.loading)
        try Data().write(to: incoming)
        w.switchTab(tab)
        old.start()
        try await eventually { !old.loading && old.rows.count == 5 }
        XCTAssertEqual(old.firstSelected?.id, incoming.path)
    }

    @MainActor func testPressureRestoresSelectionAndKeepsAnInactiveSearch() async throws {
        let w = Workspace(root: root)
        let tab = w.page
        let left = w.pane
        let recent = defaults.object(forKey: "recent")
        defer {
            for pane in w.tabs.flatMap(\.panes) { pane.leave() }
            defaults.set(recent, forKey: "recent")
        }
        w.split(root)
        let right = w.pane
        for pane in tab.panes { pane.start() }
        try await eventually { tab.panes.allSatisfy { !$0.loading && $0.rows.count == 4 } }
        left.selection = [0]
        let selected = try XCTUnwrap(left.firstSelected)
        right.query = "contents"
        right.recursive = true
        try await eventually { !right.loading && right.rows.count == 3 }
        right.selection = [1]
        let match = try XCTUnwrap(right.firstSelected)
        for pane in tab.panes { pane.leave() }
        w.newTab(folders[0])
        w.trimInactiveTabs()
        XCTAssertTrue(left.rows.isEmpty)
        XCTAssertTrue(left.selection.isEmpty)
        let copied = Pane(copying: left)
        copied.start()
        defer { copied.leave() }
        try await eventually { !copied.loading }
        XCTAssertEqual(copied.firstSelected?.id, selected.id)
        XCTAssertNil(left.index.cachedNameSearch(root, query: "resume", hidden: left.hidden))
        XCTAssertEqual(right.firstSelected?.id, match.id)
        XCTAssertEqual(right.query, "contents")
        XCTAssertTrue(right.recursive)
        XCTAssertEqual(right.rows.count, 3)
        XCTAssertNil(right.unfiltered)
        w.switchTab(tab)
        for pane in tab.panes { pane.start() }
        try await eventually { !left.loading && !right.loading }
        XCTAssertEqual(left.firstSelected?.id, selected.id)
        XCTAssertEqual(right.firstSelected?.id, match.id)
        right.clearSearch()
        try await eventually { !right.loading && right.rows.count == 4 }
    }

    @MainActor func testReclaimedTabRestoresSurvivingURLsAfterAnInterruptedRead() async throws {
        let w = Workspace(root: root)
        let tab = w.page
        let p = w.pane
        let recent = defaults.object(forKey: "recent")
        let session = TerminalSession(.shell(in: root, path: "/usr/bin:/bin"))
        tab.sessions = [session]
        tab.consoleID = session.id
        tab.consoleVisible = true
        defer {
            session.terminate()
            p.leave()
            defaults.set(recent, forKey: "recent")
        }
        p.start()
        try await eventually { !p.loading && p.rows.count == 4 }
        let wanted = Set(folders.map(\.path))
        p.selection = IndexSet(p.rows.indices.filter { wanted.contains(p.rows[$0].id) })
        p.leave()
        w.newTab(root)
        let current = w.page
        XCTAssertEqual(p.selected.count, 3)
        XCTAssertEqual(p.rows.count, 4)
        w.trimInactiveTabs()
        XCTAssertTrue(p.rows.isEmpty)
        XCTAssertTrue(tab.consoleVisible)
        XCTAssertTrue(tab.session === session)
        XCTAssertFalse(session.finished)
        try FileManager.default.removeItem(at: folders[1])
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Aardvark"), withIntermediateDirectories: false)
        w.switchTab(tab)
        p.start()
        p.leave()
        w.switchTab(current)
        w.trimInactiveTabs()
        w.switchTab(tab)
        p.start()
        try await eventually { !p.loading && p.rows.count == 4 }
        XCTAssertEqual(Set(p.selected.map(\.id)), [folders[0].path, folders[2].path])
        XCTAssertTrue(tab.session === session)
    }

    @MainActor func testPressureDoesNotMaterializeAnUnboundedSelectAll() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        let recent = defaults.object(forKey: "recent")
        defer {
            p.leave()
            defaults.set(recent, forKey: "recent")
        }
        p.start()
        try await eventually { !p.loading && p.rows.count == 4 }
        p.leave()
        w.newTab(root)
        let count = Pane.retainedSelectionLimit + 1
        let row = try XCTUnwrap(p.rows.first)
        p.rows = Array(repeating: row, count: count)
        p.selection = IndexSet(integersIn: 0..<count)
        w.trimInactiveTabs()
        XCTAssertEqual(p.rows.count, count)
        XCTAssertEqual(p.selection.count, count)
        XCTAssertNil(p.index.cachedNameSearch(root, query: "resume", hidden: p.hidden))
    }

    @MainActor func testColdTabFollowsFolderRenameAndUndo() async throws {
        let w = Workspace(root: folders[0])
        let tab = w.page
        let p = w.pane
        let recent = defaults.object(forKey: "recent")
        defer {
            for pane in w.tabs.flatMap(\.panes) { pane.leave() }
            defaults.set(recent, forKey: "recent")
        }
        p.start()
        try await eventually { !p.loading && p.rows.count == 1 }
        p.selection = []
        p.leave()
        w.newTab(root)
        w.trimInactiveTabs()
        let moved = root.appendingPathComponent("Moved", isDirectory: true)
        w.run(.rename([(folders[0], moved.lastPathComponent)]), "Renaming")
        try await eventually { w.activity == nil }
        XCTAssertEqual(p.root.path, moved.path)
        w.run(nil, "Undo")
        try await eventually { w.activity == nil }
        XCTAssertEqual(p.root.path, folders[0].path)
        w.switchTab(tab)
        p.start()
        try await eventually { !p.loading && p.rows.count == 1 }
        XCTAssertEqual(p.rows.first?.id, folders[0].appendingPathComponent("contents.bin").path)
    }
}
