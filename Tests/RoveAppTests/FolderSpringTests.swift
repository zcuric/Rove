import AppKit
import XCTest

@testable import Rove

@MainActor private final class FolderDrag: NSObject, NSDraggingInfo {
    let draggingDestinationWindow: NSWindow? = nil
    var draggingSourceOperationMask: NSDragOperation = [.copy, .move, .link]
    var draggingLocation = NSPoint(x: 70, y: 25)
    var draggedImageLocation: NSPoint { draggingLocation }
    nonisolated var draggedImage: NSImage? { nil }
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSource: Any?
    let draggingSequenceNumber = 1
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight = .standard
    var resets = 0

    func slideDraggedImage(to point: NSPoint) {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
    func resetSpringLoading() { resets += 1 }
}

extension BrowserTests {
    @MainActor func testTabDragEndingOverFileListKeepsReorderedTabs() throws {
        _ = NSApplication.shared
        let desktop = root.appendingPathComponent("Desktop", isDirectory: true)
        try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: false)
        let w = Workspace(root: desktop)
        w.newTab(folders[0])
        let active = w.page
        let table = FileTable()
        table.pane = active.active
        let drag = FolderDrag()
        defer { drag.draggingPasteboard.releaseGlobally() }
        let payload = try JSONEncoder().encode(DraggedTab(id: active.id))
        XCTAssertTrue(drag.draggingPasteboard.setData(payload, forType: .init(DraggedTab.type.identifier)))

        // AppKit can notify the list at the end of a drag even when the
        // tab bar handled the drop and no file operation was requested.
        w.moveTab(active, to: 0)
        table.draggingEnded(drag)
        XCTAssertTrue(w.page === active)
        XCTAssertEqual(w.tabs.map(\.active.root.path), [folders[0].path, desktop.path])
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: desktop.path).isEmpty)
    }

    @MainActor func testSpringLoadingCancelsWithoutChangingHistoryOrSearch() async throws {
        _ = NSApplication.shared
        let workspace = Workspace(root: root)
        let pane = workspace.pane
        let prefs = Preferences.shared
        let setting = prefs.springLoading
        defer { prefs.springLoading = setting }
        prefs.springLoading = true
        let drag = FolderDrag()
        let table = FileTable()
        let spring = table.spring
        pane.mode = .columns
        pane.start()
        defer {
            pane.leave()
            drag.draggingPasteboard.releaseGlobally()
        }
        let source = root.appendingPathComponent("Resume.md")
        XCTAssertTrue(drag.draggingPasteboard.writeObjects([source as NSURL]))
        pane.go(folders[2])
        pane.back()
        pane.query = "kind:folder"
        try await eventually { !pane.loading && pane.rows.count == 3 }
        XCTAssertEqual(pane.displayMode, .list)
        let initialSelection = pane.firstSelected?.id
        let history = workspace.recent
        let target = try XCTUnwrap(pane.rows.firstIndex { $0.id == self.folders[0].path })
        let next = try XCTUnwrap(pane.rows.firstIndex { $0.id == self.folders[1].path })
        spring.revision = pane.revision
        prefs.springLoading = false
        XCTAssertTrue(spring.update(drag, in: table, pane: pane, index: target).isEmpty)
        prefs.springLoading = true
        XCTAssertEqual(spring.update(drag, in: table, pane: pane, index: next), .enabled)
        XCTAssertEqual(spring.update(drag, in: table, pane: pane, index: target), .enabled)
        XCTAssertEqual(drag.resets, 1)
        spring.activate(drag, in: table, pane: pane, index: target)
        XCTAssertEqual(pane.root.path, folders[0].path)
        XCTAssertEqual(pane.displayMode, .list)
        XCTAssertTrue(spring.targetsBackground(at: drag.draggingLocation))
        XCTAssertFalse(spring.targetsBackground(at: NSPoint(x: 86, y: 25)))
        table.draggingEnded(drag)
        try await eventually { !pane.loading && pane.rows.count == 3 }
        XCTAssertEqual(pane.root.path, root.path)
        XCTAssertEqual(pane.firstSelected?.id, initialSelection)
        XCTAssertEqual(pane.query, "kind:folder")
        XCTAssertTrue(pane.past.isEmpty)
        XCTAssertEqual(pane.future.last?.root.path, folders[2].path)
        XCTAssertEqual(workspace.recent, history)
    }

    @MainActor func testSpringLoadedDropKeepsStationaryPointerInOpenedDirectory() async throws {
        _ = NSApplication.shared
        let child = folders[0].appendingPathComponent("Nested", isDirectory: true)
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: false)
        let workspace = Workspace(root: root)
        let pane = workspace.pane
        let prefs = Preferences.shared
        let setting = prefs.springLoading
        defer { prefs.springLoading = setting }
        prefs.springLoading = true
        let drag = FolderDrag()
        let table = FileTable()
        let spring = table.spring
        pane.mode = .list
        pane.start()
        defer {
            pane.leave()
            drag.draggingPasteboard.releaseGlobally()
        }
        let source = root.appendingPathComponent("Resume.md")
        XCTAssertTrue(drag.draggingPasteboard.writeObjects([source as NSURL]))
        try await eventually { !pane.loading && pane.rows.count == 4 }
        let target = try XCTUnwrap(pane.rows.firstIndex { $0.id == self.folders[0].path })
        spring.revision = pane.revision
        drag.draggingSource = table
        pane.selection = IndexSet(integer: target)
        XCTAssertTrue(spring.update(drag, in: table, pane: pane, index: target).isEmpty)
        drag.draggingSource = nil
        XCTAssertEqual(spring.update(drag, in: table, pane: pane, index: target), .enabled)
        spring.activate(drag, in: table, pane: pane, index: target)
        try await eventually { !pane.loading && pane.rows.count == 2 }
        let childRow = try XCTUnwrap(pane.rows.firstIndex { $0.id == child.path })
        let coordinator = FileList.Coordinator(pane)
        coordinator.rows = pane.rows
        coordinator.revision = pane.revision
        spring.revision = pane.revision
        table.pane = pane
        pane.listView = table
        XCTAssertTrue(spring.update(drag, in: table, pane: pane, index: childRow).isEmpty)

        // A replaced table can still receive a drop from the previous drag
        // session, even though its revision matches the live table.
        let detached = FileTable()
        detached.pane = pane
        detached.spring.revision = pane.revision
        XCTAssertFalse(coordinator.tableView(detached, acceptDrop: drag, row: childRow, dropOperation: .on))
        XCTAssertNil(workspace.activity)
        XCTAssertTrue(coordinator.tableView(table, acceptDrop: drag, row: childRow, dropOperation: .on))
        table.draggingEnded(drag)
        try await eventually { workspace.activity == nil }
        XCTAssertNil(workspace.error)
        XCTAssertEqual(pane.past.map(\.root.path), [root.path])
        XCTAssertEqual(pane.root.path, folders[0].path)
        XCTAssertEqual(try Data(contentsOf: folders[0].appendingPathComponent("Resume.md")).count, 12)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: child.appendingPathComponent("Resume.md").path))
    }
}
