import AppKit
import XCTest

@testable import Rove

final class PlaceListTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var child: URL { root.appendingPathComponent("Files", isDirectory: true) }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    @MainActor func testNativeRowsKeepOrderAndIdentityWhenAFavoriteIsHidden() throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let stack = PlaceList.Stack(frame: NSRect(x: 0, y: 0, width: 184, height: 63))
        let entries = [
            Place(url: root, name: "First", symbol: "folder"),
            Place(url: child, name: "Second", symbol: "doc.text"),
        ]
        stack.display(PlaceList(workspace: w, places: entries, section: .favorites, active: root.path))
        XCTAssertEqual(PlaceList.height(entries), 63)
        XCTAssertEqual(
            stack.buttons.map(\.frame),
            [
                NSRect(x: 0, y: 0, width: 184, height: 31),
                NSRect(x: 0, y: 32, width: 184, height: 31),
            ])
        XCTAssertEqual(stack.buttons.compactMap { $0.accessibilityLabel() }, ["First", "Second"])
        let button = try XCTUnwrap(stack.buttons.last)
        XCTAssertEqual(button.accessibilityRole(), .button)
        XCTAssertEqual(button.accessibilityHelp(), child.compactPath)
        XCTAssertEqual(button.toolTip, child.compactPath)
        let parent = NSView(frame: stack.frame)
        parent.addSubview(stack)
        // NSView.hitTest takes a point in the superview’s coordinate system.
        let point = stack.convert(NSPoint(x: 17, y: 46), to: parent)
        XCTAssertTrue(stack.hitTest(point) === button)
        XCTAssertTrue(stack.hitTest(stack.convert(NSPoint(x: 17, y: 15), to: parent)) === stack.buttons.first)

        stack.display(PlaceList(workspace: w, places: [entries[1]], section: .favorites, active: child.path))
        XCTAssertEqual(stack.subviews.count, 1)
        XCTAssertTrue(stack.buttons.first === button)
        XCTAssertEqual(button.frame.minY, 0)
        stack.setFrameSize(NSSize(width: 230, height: 31))
        XCTAssertEqual(button.frame.width, 230)
    }

    @MainActor func testRecentNamesKeepParentDetailsAndTheirOwnMenu() throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let other = root.appendingPathComponent("Elsewhere/files", isDirectory: true)
        let entries = PlaceList.recent([child.path, root.path, other.path])
        XCTAssertEqual(entries.map(\.id), [child.path, root.path, other.path])
        XCTAssertEqual(entries.map(\.detail), [root.compactPath, nil, other.deletingLastPathComponent().compactPath])
        XCTAssertEqual(PlaceList.height(entries), 117)
        let stack = PlaceList.Stack(frame: NSRect(x: 0, y: 0, width: 180, height: 117))
        stack.display(PlaceList(workspace: w, places: entries, section: .recent, active: nil))
        XCTAssertEqual(stack.buttons.map { $0.frame.minY }, [0, 43, 75])
        let first = try XCTUnwrap(stack.buttons.first)
        XCTAssertEqual(first.accessibilityValue() as? String, root.compactPath)
        let menu = try XCTUnwrap(first.locationMenu())
        XCTAssertNotNil(menu.item(withTitle: "Remove from Recent Folders"))
        XCTAssertNotNil(menu.item(withTitle: "Clear Recent Folders"))
        XCTAssertNil(menu.item(withTitle: "Hide in Sidebar"))
    }

    @MainActor func testMenusReflectCurrentPinStateAndSection() throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let saved = defaults.object(forKey: "bookmarks")
        defer { defaults.set(saved, forKey: "bookmarks") }
        let stack = PlaceList.Stack(frame: .zero)
        let disk = Place(url: child, name: "Disk", symbol: "externaldrive")
        let trash = Place(url: root, name: "Trash", symbol: "trash")
        stack.display(PlaceList(workspace: w, places: [disk, trash], section: .locations, active: nil))
        let button = try XCTUnwrap(stack.buttons.first)
        let menu = try XCTUnwrap(button.locationMenu())
        XCTAssertNotNil(menu.item(withTitle: "Eject…"))
        XCTAssertNil(menu.item(withTitle: "Hide in Sidebar"))
        XCTAssertNotNil(menu.item(withTitle: FolderTransfers(w: w, folder: child).title)?.submenu)
        let pin = try XCTUnwrap(menu.item(withTitle: "Pin Folder") as? BlockItem)
        pin.invoke()
        XCTAssertTrue(w.pinned(child))
        XCTAssertNotNil(button.locationMenu()?.item(withTitle: "Unpin Folder"))
        let trashMenu = try XCTUnwrap(stack.buttons.last?.locationMenu())
        XCTAssertNil(trashMenu.item(withTitle: FolderTransfers(w: w, folder: root).title))
        XCTAssertNil(trashMenu.item(withTitle: "Eject…"))
    }

    @MainActor func testModifierClicksAndKeyboardActivation() throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let saved = defaults.object(forKey: "recent")
        defer {
            for pane in w.tabs.flatMap(\.panes) { pane.stop() }
            defaults.set(saved, forKey: "recent")
        }
        let stack = PlaceList.Stack(frame: .zero)
        let item = Place(url: child, name: "Files", symbol: "folder")
        stack.display(PlaceList(workspace: w, places: [item], section: .favorites, active: nil))
        let button = try XCTUnwrap(stack.buttons.first)
        button.activate([.command, .option])
        XCTAssertEqual(w.tabs.count, 2)
        XCTAssertEqual(w.pane.root.path, child.path)
        w.switchTab(w.tabs[0])
        button.activate(.option)
        XCTAssertEqual(w.page.right?.root.path, child.path)
        XCTAssertNil(w.page.left.selection.first)
        w.activate(w.page.left)
        button.performClick(nil)
        XCTAssertEqual(w.page.left.root.path, child.path)
        w.page.left.go(root)
        let other = w.page.right
        button.isEnabled = false
        XCTAssertFalse(button.accessibilityPerformPress())
        XCTAssertEqual(w.page.left.root.path, root.path)
        button.isEnabled = true
        XCTAssertTrue(button.accessibilityPerformPress())
        XCTAssertEqual(w.page.left.root.path, child.path)
        XCTAssertTrue(w.page.right === other)
        XCTAssertTrue(w.pane === w.page.left)
        XCTAssertEqual(w.tabs.count, 2)
    }
}
