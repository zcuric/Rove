import AppKit
import RoveCore
import XCTest

@testable import Rove

@MainActor private final class ProposedDrop: NSObject, NSDraggingInfo {
    let draggingDestinationWindow: NSWindow? = nil
    let draggingSourceOperationMask: NSDragOperation = .copy
    var draggingLocation = NSPoint(x: 55, y: 25)
    var draggedImageLocation: NSPoint { draggingLocation }
    nonisolated var draggedImage: NSImage? { nil }
    let draggingPasteboard = NSPasteboard.withUniqueName()
    let draggingSource: Any? = nil
    var draggingSequenceNumber = 1
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight = .standard

    func slideDraggedImage(to point: NSPoint) {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
    func resetSpringLoading() {}
}

private final class DropGrid: NSCollectionView {
    override func indexPathForItem(at point: NSPoint) -> IndexPath? { IndexPath(item: 0, section: 0) }
}

extension BrowserTests {
    private func dropFolder(_ url: URL) -> Entry {
        Entry(url: url, isDirectory: true, isLink: false, size: 0, modified: .distantPast)
    }

    @MainActor func testListDropRejectsReplacedRowAndAcceptsARevalidatedFolder() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let pane = w.pane
        let table = FileTable()
        table.pane = pane
        pane.listView = table
        let coordinator = FileList.Coordinator(pane)
        let drag = ProposedDrop()
        defer { drag.draggingPasteboard.releaseGlobally() }
        let file = root.appendingPathComponent("Resume.md")
        XCTAssertTrue(drag.draggingPasteboard.writeObjects([file as NSURL]))

        func publish(_ rows: [Entry]) {
            pane.rows = rows
            pane.revision &+= 1
            coordinator.rows = rows
            coordinator.revision = pane.revision
        }
        func validate() -> NSDragOperation {
            coordinator.tableView(table, validateDrop: drag, proposedRow: 0, proposedDropOperation: .on)
        }
        func accept() -> Bool {
            coordinator.tableView(table, acceptDrop: drag, row: 0, dropOperation: .on)
        }
        publish([dropFolder(folders[0])])
        XCTAssertEqual(validate(), .copy)
        publish([dropFolder(folders[1]), dropFolder(folders[0])])
        XCTAssertFalse(accept())
        XCTAssertNil(w.activity)
        XCTAssertEqual(validate(), .copy)
        // A metadata refresh with the same destination remains safe.
        publish([dropFolder(folders[1])])
        XCTAssertTrue(accept())
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folders[1].appendingPathComponent("Resume.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folders[0].appendingPathComponent("Resume.md").path))
    }

    @MainActor func testGridDropRejectsFolderBecomingBackgroundUntilRevalidated() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let pane = w.pane
        let grid = DropGrid(frame: .zero)
        pane.listView = grid
        let coordinator = FileGrid.Coordinator(pane)
        let drag = ProposedDrop()
        defer { drag.draggingPasteboard.releaseGlobally() }
        let file = root.appendingPathComponent("Resume.md")
        XCTAssertTrue(drag.draggingPasteboard.writeObjects([file as NSURL]))
        let index = IndexPath(item: 0, section: 0)
        var proposed = index as NSIndexPath
        var operation = NSCollectionView.DropOperation.before
        func validate() -> NSDragOperation {
            coordinator.collectionView(
                grid, validateDrop: drag, proposedIndexPath: &proposed, dropOperation: &operation)
        }
        pane.rows = [dropFolder(folders[0])]
        coordinator.rows = pane.rows
        coordinator.revision = pane.revision
        XCTAssertEqual(validate(), .copy)
        XCTAssertEqual(operation, .on)
        pane.rows = []
        pane.revision &+= 1
        coordinator.rows = pane.rows
        coordinator.revision = pane.revision
        XCTAssertFalse(coordinator.collectionView(grid, acceptDrop: drag, indexPath: index, dropOperation: operation))
        XCTAssertNil(w.activity)
        pane.rows = [dropFolder(folders[1])]
        coordinator.rows = pane.rows
        XCTAssertEqual(validate(), .copy)
        XCTAssertTrue(coordinator.collectionView(grid, acceptDrop: drag, indexPath: index, dropOperation: operation))
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folders[1].appendingPathComponent("Resume.md").path))
    }

    @MainActor func testDropHintTransfersToTheLatestViewAndCopiesOnRelease() async throws {
        _ = NSApplication.shared
        let browser = Workspace(root: root)
        let window = RoveWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: .borderless,
            backing: .buffered, defer: false)
        window.workspace = browser
        window.isReleasedWhenClosed = false
        let drag = ProposedDrop()
        defer {
            window.close()
            drag.draggingPasteboard.releaseGlobally()
            browser.pane.leave()
        }
        let source = root.appendingPathComponent("Resume.md")
        XCTAssertTrue(drag.draggingPasteboard.writeObjects([source as NSURL]))
        let table = FileTable()
        let label = FolderDropView(frame: NSRect(x: 0, y: 0, width: 150, height: 45))
        window.contentView?.addSubview(table)
        window.contentView?.addSubview(label)
        label.configure(browser, FileDropDestination(folder: folders[0]))
        var pending = DropValidation()
        XCTAssertEqual(pending.validate(drag, in: table, target: folders[1]), .copy)
        XCTAssertEqual(browser.fileDropHint?.owner, ObjectIdentifier(table))
        XCTAssertEqual(label.draggingEntered(drag), .copy)
        table.clearFileDropHint()
        XCTAssertEqual(browser.fileDropHint?.folder, folders[0])
        XCTAssertEqual(browser.fileDropHint?.count, 1)
        XCTAssertEqual(browser.fileDropHint?.operation, .copy)
        label.draggingExited(drag)
        XCTAssertNil(browser.fileDropHint)
        XCTAssertEqual(label.draggingEntered(drag), .copy)
        label.configure(browser, FileDropDestination(folder: folders[1]))
        XCTAssertFalse(label.prepareForDragOperation(drag))
        XCTAssertFalse(label.performDragOperation(drag))
        XCTAssertNil(browser.fileDropHint)
        XCTAssertEqual(label.draggingEntered(drag), .copy)
        XCTAssertTrue(label.prepareForDragOperation(drag))
        XCTAssertTrue(label.performDragOperation(drag))
        XCTAssertNil(browser.fileDropHint)
        try await eventually { browser.activity == nil }
        XCTAssertNil(browser.error)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folders[0].appendingPathComponent("Resume.md").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folders[1].appendingPathComponent("Resume.md").path))
    }

    @MainActor func testRealToolbarAndVerticalTabAcceptAFileDragAtTheVisibleLabel() async throws {
        _ = NSApplication.shared
        let browser = Workspace(root: root)
        let (sidebar, vertical, bar, sections) =
            (browser.sidebar, browser.verticalTabs, browser.preferences.showTabBar, browser.preferences.collapsed)
        let size = NSSize(width: 1320, height: 780)
        let window = RoveWindow(
            contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        let drag = ProposedDrop()
        let original = browser.page
        browser.sidebar = true
        browser.verticalTabs = false
        browser.preferences.showTabBar = true
        window.attach(browser)
        window.isReleasedWhenClosed = false
        let content = browser.makeContent(size)
        window.contentView = content
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
            drag.draggingPasteboard.releaseGlobally()
            for pane in browser.tabs.flatMap(\.panes) { pane.leave() }
            browser.verticalTabs = vertical
            browser.sidebar = sidebar
            browser.preferences.showTabBar = bar
            browser.preferences.collapsed = sections
        }
        let source = root.appendingPathComponent("Resume.md")
        XCTAssertTrue(drag.draggingPasteboard.writeObjects([source as NSURL]))
        let destination = folders[0]
        browser.newTab(destination)
        browser.switchTab(original)
        browser.recent = []
        let frame = try XCTUnwrap(content.superview)
        func targets(_ view: NSView) -> [FolderDropView] {
            if let target = view as? FolderDropView, !target.isHiddenOrHasHiddenAncestor,
                target.visibleRect.width >= 45, target.visibleRect.height >= 15
            {
                return [target]
            }
            return view.subviews.flatMap { targets($0) }
        }
        func hover(_ target: FolderDropView) -> Bool {
            let rect = target.bounds.intersection(target.visibleRect)
            drag.draggingLocation = target.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
            let accepted =
                target.draggingEntered(drag) == .copy && browser.fileDropHint?.folder.path == destination.path
            if !accepted { target.draggingExited(drag) }
            return accepted
        }
        for sidebarTab in [false, true] {
            browser.verticalTabs = sidebarTab
            try await eventually(3) {
                frame.layoutSubtreeIfNeeded()
                let labels = targets(frame)
                return labels.contains { item in
                    let box = item.convert(item.bounds.intersection(item.visibleRect), to: nil)
                    let matches = sidebarTab ? box.midX < 235 : box.midX > 235 && box.midY > size.height - 65
                    if matches, hover(item) {
                        item.draggingExited(drag)
                        return true
                    }
                    return false
                }
            }
        }
        let tab = try XCTUnwrap(targets(frame).first(where: { hover($0) }))
        let center = drag.draggingLocation
        drag.draggingLocation = tab.convert(NSPoint(x: -9, y: 10), to: nil)
        XCTAssertFalse(tab.prepareForDragOperation(drag))
        drag.draggingLocation = center
        XCTAssertTrue(tab.prepareForDragOperation(drag))
        XCTAssertTrue(tab.performDragOperation(drag))
        try await eventually { browser.activity == nil }
        XCTAssertNil(browser.error)
        XCTAssertTrue(browser.page === original)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("Resume.md").path))
    }

    @MainActor func testDropValidationRequiresTheSameSequenceAndDestination() {
        let drag = ProposedDrop()
        defer { drag.draggingPasteboard.releaseGlobally() }
        let view = NSView()
        var pending = DropValidation()
        XCTAssertFalse(pending.matches(drag, target: root))
        XCTAssertEqual(pending.validate(drag, in: view, target: root), .copy)
        drag.draggingSequenceNumber += 1
        XCTAssertFalse(pending.matches(drag, target: root))
        XCTAssertEqual(pending.validate(drag, in: view, target: root), .copy)
        XCTAssertFalse(pending.matches(drag, target: folders[0]))
        XCTAssertEqual(pending.validate(drag, in: view, target: folders[0]), .copy)
        XCTAssertTrue(pending.matches(drag, target: folders[0], springBackground: true))
        XCTAssertFalse(pending.matches(drag, target: folders[0]))
    }
}
