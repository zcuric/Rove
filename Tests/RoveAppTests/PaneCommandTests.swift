import AppKit
import RoveCore
import XCTest

@testable import Rove

extension BrowserTests {
    @MainActor func testPaneGuideRoutesOneKeyAndRespectsEditors() throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let window = RoveWindow(
            contentRect: .init(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled],
            backing: .buffered, defer: true)
        w.window = window
        window.workspace = w
        func key(_ value: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws -> Bool {
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                    context: nil, characters: value, charactersIgnoringModifiers: value, isARepeat: false,
                    keyCode: code))
            return window.handlePaletteKey(event)
        }
        XCTAssertFalse(try key("v", 9))
        XCTAssertTrue(try key("w", 13, .control))
        XCTAssertTrue(w.paneGuide)
        XCTAssertTrue(try key("v", 9))
        XCTAssertNotNil(w.page.right)
        XCTAssertFalse(w.paneGuide)
        XCTAssertTrue(try key("w", 13, .control))
        XCTAssertTrue(try key("h", 4))
        XCTAssertTrue(w.pane === w.page.left)
        XCTAssertTrue(try key("w", 13, .control))
        XCTAssertTrue(try key("", 53))
        XCTAssertFalse(w.paneGuide)

        let editor = NSTextView(frame: .init(x: 0, y: 0, width: 200, height: 60))
        window.contentView?.addSubview(editor)
        XCTAssertTrue(window.makeFirstResponder(editor))
        XCTAssertFalse(try key("w", 13, .control))
        XCTAssertFalse(w.paneGuide)
        XCTAssertFalse(try key("j", 38, .control))
        XCTAssertFalse(try key("p", 35, .control))
    }

    @MainActor func testTabDropZonesLeaveTheMiddleClear() {
        let size = CGSize(width: 920, height: 560)
        XCTAssertEqual(PaneEdge.target(CGPoint(x: 0, y: 163), in: size), .left)
        XCTAssertEqual(PaneEdge.target(CGPoint(x: 919, y: 260), in: size), .right)
        XCTAssertEqual(PaneEdge.target(CGPoint(x: 470, y: 4), in: size), .top)
        XCTAssertEqual(PaneEdge.target(CGPoint(x: 370, y: 558), in: size), .bottom)
        XCTAssertNil(PaneEdge.target(CGPoint(x: 480, y: 290), in: size))
        XCTAssertNil(PaneEdge.target(CGPoint(x: 50, y: 563), in: size))
        XCTAssertNil(PaneEdge.target(.zero, in: .zero))
    }

    @MainActor func testTabEdgeDropCopiesTheViewAndPreservesBothTabs() {
        for edge in PaneEdge.allCases {
            let w = Workspace(root: root)
            let target = w.page
            let original = w.pane
            let sourceFolder = folders[0]
            w.newTab(sourceFolder)
            let source = w.page
            source.active.query = "jpeg"
            let old = source.active.spot
            w.switchTab(target)
            XCTAssertTrue(w.dockTab(source.id, on: target.id, at: edge))
            XCTAssertTrue(w.page === target)
            XCTAssertEqual(w.tabs.map(\.id), [target.id, source.id])
            XCTAssertEqual(w.page.stacked, edge == .top || edge == .bottom)
            XCTAssertTrue(w.page.other === original)
            XCTAssertFalse(w.pane === source.active)
            XCTAssertEqual(w.pane.mode, source.active.mode)
            XCTAssertEqual(w.pane.query, "jpeg")
            XCTAssertEqual(w.pane.root, sourceFolder)
            XCTAssertTrue((w.pane === w.page.left) == (edge == .left || edge == .top))
            w.pane.go(folders[1])
            XCTAssertEqual(source.active.root, old.root)
            XCTAssertEqual(source.active.query, old.query)
            XCTAssertFalse(w.dockTab(source.id, on: target.id, at: edge))
            XCTAssertTrue(w.page.other === original)
        }
    }

    @MainActor func testDropFromMissingTabOrAfterSwitchingTabsIsIgnored() {
        let w = Workspace(root: root)
        let target = w.page
        w.newTab(folders[1])
        let source = w.page
        XCTAssertFalse(w.dockTab(source.id, on: target.id, at: .right))
        w.switchTab(target)
        w.close(source)
        XCTAssertFalse(w.dockTab(source.id, on: target.id, at: .left))
        XCTAssertFalse(w.dockTab(UUID(), on: target.id, at: .bottom))
        XCTAssertNil(target.right)
        XCTAssertTrue(w.dockTab(target.id, on: target.id, at: .right))
        XCTAssertEqual(w.page.left.root, w.page.right?.root)
        XCTAssertFalse(w.page.left === w.page.right)
    }

    @MainActor func testPaneCommandsUseTheSelectedFolderAndLeaveTheOtherViewIntact() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let first = w.pane
        first.start()
        defer { first.leave() }
        try await eventually { !first.loading && first.rows.contains { $0.id == self.folders[0].path } }
        first.selection = IndexSet(integer: try XCTUnwrap(first.rows.firstIndex { $0.id == self.folders[0].path }))
        w.perform(.openBelow)
        let second = w.pane
        XCTAssertEqual(second.root, folders[0])
        XCTAssertTrue(w.page.stacked)
        XCTAssertTrue(w.page.other === first)
        w.performPaneCommand(.up)
        XCTAssertTrue(w.pane === first)
        w.performPaneCommand(.down)
        XCTAssertTrue(w.pane === second)
        w.performPaneCommand(.vertical)
        XCTAssertFalse(w.page.stacked)
        w.performPaneCommand(.vertical)
        XCTAssertTrue(w.page.right === second)
        w.performPaneCommand(.left)
        XCTAssertTrue(w.pane === first)
        w.page.ratio = 0.3
        w.performPaneCommand(.equalize)
        XCTAssertEqual(w.page.ratio, 0.5)
        w.performPaneCommand(.swap)
        XCTAssertTrue(w.page.right === first)
        w.performPaneCommand(.only)
        XCTAssertNil(w.page.right)
        XCTAssertTrue(w.page.left === first)
        XCTAssertTrue(w.pane === first)
        XCTAssertEqual(first.firstSelected?.url.path, folders[0].path)
        w.performPaneCommand(.vertical)
        XCTAssertEqual(w.pane.root, folders[0])
    }
}
