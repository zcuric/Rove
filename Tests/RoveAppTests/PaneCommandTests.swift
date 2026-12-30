import AppKit
import RoveCore
import XCTest

@testable import Rove

extension BrowserTests {
    @MainActor func testZoomKeepsTheSplitAndItsSelectionsWhileSwitchingTabs() async throws {
        let w = Workspace(root: root)
        let tab = w.page
        let left = w.pane
        w.split(folders[0], stacked: true)
        let right = try XCTUnwrap(tab.right)
        for pane in tab.panes { pane.start() }
        defer { for pane in tab.panes { pane.leave() } }
        try await eventually { left.rows.count == 4 && right.rows.count == 1 }
        left.selection = [1]
        right.selection = [0]
        tab.ratio = 0.63
        tab.comparing = true
        let menu = NSMenu()
        w.fillSplitMenu(menu)
        XCTAssertNotNil(menu.item(withTitle: "Zoom Pane"))
        w.performPaneCommand(.zoom)
        XCTAssertTrue(tab.zoomed)
        XCTAssertNil(tab.visibleOther)
        XCTAssertTrue(tab.other === left)
        XCTAssertTrue(w.pane === right)
        XCTAssertEqual(w.label(.zoomPane), "Restore Split")
        XCTAssertFalse(w.enabled(.compare))
        menu.removeAllItems()
        w.fillSplitMenu(menu)
        XCTAssertNotNil(menu.item(withTitle: "Restore Split"))
        XCTAssertNil(menu.item(withTitle: Action.moveAcross.rawValue))
        w.newTab(folders[1])
        XCTAssertFalse(w.page.zoomed)
        XCTAssertFalse(w.enabled(.zoomPane))
        w.switchTab(tab)
        XCTAssertTrue(tab.zoomed)
        XCTAssertTrue(w.pane === right)
        w.perform(.zoomPane)
        XCTAssertFalse(tab.zoomed)
        XCTAssertTrue(tab.visibleOther === left)
        XCTAssertTrue(tab.right === right)
        XCTAssertTrue(tab.stacked)
        XCTAssertTrue(tab.comparing)
        XCTAssertEqual(tab.ratio, 0.63)
        XCTAssertEqual(left.selection, [1])
        XCTAssertEqual(right.selection, [0])
        XCTAssertEqual(left.root, root)
        XCTAssertEqual(right.root, folders[0])
    }

    @MainActor func testZoomRestoresBeforeSwitchAndSwapAndOnlyMergesOnRequest() throws {
        let w = Workspace(root: root)
        let left = w.pane
        w.split(folders[0], stacked: false)
        let right = try XCTUnwrap(w.page.right)
        w.page.ratio = 0.36
        w.perform(.zoomPane)
        w.perform(.switchPane)
        XCTAssertFalse(w.page.zoomed)
        XCTAssertTrue(w.pane === left)
        w.perform(.zoomPane)
        w.perform(.swap)
        XCTAssertFalse(w.page.zoomed)
        XCTAssertTrue(w.page.left === right)
        XCTAssertTrue(w.page.right === left)
        XCTAssertTrue(w.pane === left)
        XCTAssertEqual(w.page.ratio, 0.64, accuracy: 0.001)
        w.perform(.zoomPane)
        w.perform(.split)
        XCTAssertFalse(w.page.zoomed)
        XCTAssertTrue(w.page.right === left)
        w.perform(.zoomPane)
        w.performPaneCommand(.only)
        XCTAssertFalse(w.page.zoomed)
        XCTAssertNil(w.page.right)
        XCTAssertTrue(w.page.left === left)
        w.perform(.zoomPane)
        XCTAssertFalse(w.page.zoomed)
    }

    @MainActor func testZoomNeverTransfersToTheCoveredPaneOrStartsRename() throws {
        let w = Workspace(root: root)
        let source = w.pane
        w.split(folders[0])
        w.activate(source)
        source.rows = [
            Entry(
                url: root.appendingPathComponent("Resume.md"), isDirectory: false, isLink: false,
                size: 12, modified: .distantPast)
        ]
        source.selection = [0]
        w.perform(.zoomPane)
        for (code, value) in [(96, "\u{f708}"), (97, "\u{f709}")] {
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .function, timestamp: 0, windowNumber: 0,
                    context: nil, characters: value, charactersIgnoringModifiers: value, isARepeat: false,
                    keyCode: UInt16(code)))
            XCTAssertTrue(fileKey(event, pane: source))
        }
        for action in [Action.copyAcross, .moveAcross] {
            XCTAssertFalse(w.enabled(action))
            w.perform(action)
        }
        XCTAssertNil(w.activity)
        XCTAssertNil(w.dialog)
        XCTAssertTrue(w.page.zoomed)
        w.perform(.zoomPane)
        XCTAssertTrue(w.enabled(.copyAcross))
        XCTAssertTrue(w.enabled(.moveAcross))
    }

    @MainActor func testOpeningAHiddenFolderRestoresTheSplitAndClosingKeepsBothPaths() throws {
        let w = Workspace(root: root)
        w.split(folders[0])
        let tab = w.page
        let left = tab.left
        w.perform(.zoomPane)
        w.showFolder(root)
        XCTAssertTrue(w.pane === left)
        XCTAssertFalse(tab.zoomed)
        w.perform(.zoomPane)
        w.newTab(folders[1])
        w.close(tab)
        w.reopen()
        XCTAssertFalse(w.page.zoomed)
        XCTAssertEqual(w.page.left.root, root)
        XCTAssertEqual(w.page.right?.root, folders[0])
        XCTAssertTrue(w.page.active === w.page.left)
    }

    func testSplitResizingHonorsBothMinimumsAndGivesEveryPointToAPane() {
        for stacked in [false, true] {
            for length in [0.0, 0.5, 1, 200, 290, 291, 292, 474, 475, 476, 521.5, 790, 1_279, 2_340] as [CGFloat] {
                for ratio in [-0.5, 0.2, 0.25, 0.49, 0.5, 0.69, 0.8, 1.2] as [CGFloat] {
                    let divider = PaneDivider(length: length, stacked: stacked, ratio: ratio)
                    XCTAssertEqual(divider.first + divider.second, max(0, length - 1), accuracy: 0.0001)
                    let minimum = min(stacked ? 145 : 237, divider.span / 2)
                    XCTAssertGreaterThanOrEqual(min(divider.first, divider.second), minimum)
                    XCTAssertTrue(divider.range.contains(0.5))
                    XCTAssertEqual(divider.fraction(at: -99), divider.range.lowerBound)
                    XCTAssertEqual(divider.fraction(at: length + 99), divider.range.upperBound)
                    XCTAssertTrue(divider.range.lowerBound >= 0.2)
                    XCTAssertTrue(divider.range.upperBound <= 0.8)
                    let opposite = PaneDivider(length: length, stacked: stacked, ratio: 1 - ratio)
                    XCTAssertEqual(opposite.second, divider.first, accuracy: 1)
                    if divider.range.lowerBound < 0.5 {
                        let n = (0.5 - divider.range.lowerBound) / divider.step
                        XCTAssertEqual(n.rounded(), n, accuracy: 0.0001)
                    }
                }
            }
        }
    }

    @MainActor func testResizeChordTargetsTheVisiblePaneAndReversesFromAClampedEdge() {
        let w = Workspace(root: root)
        let tab = w.page
        w.performPaneCommand(.grow)
        XCTAssertEqual(tab.ratio, 0.5)
        for stacked in [false, true] {
            w.split(folders[0], stacked: stacked)
            w.activate(tab.left)
            tab.splitLength = 1 + (stacked ? 145 : 237) / CGFloat(0.39)
            tab.ratio = 0.2
            w.performPaneCommand(.grow)
            XCTAssertEqual(tab.ratio, 0.44, accuracy: 0.0001)
            w.performPaneCommand(.shrink)
            XCTAssertEqual(tab.ratio, 0.39, accuracy: 0.0001)
            w.performPaneCommand(.next)
            w.performPaneCommand(.grow)
            XCTAssertEqual(tab.ratio, 0.39, accuracy: 0.0001)
            w.performPaneCommand(.equalize)
            w.performPaneCommand(.grow)
            XCTAssertEqual(tab.ratio, 0.45, accuracy: 0.0001)
            w.performPaneCommand(.shrink)
            XCTAssertEqual(tab.ratio, 0.5, accuracy: 0.0001)
            if !stacked {
                // Both 70% and the upper bound render at 554 points.
                tab.splitLength = 792
                tab.ratio = 0.7
                XCTAssertNil(tab.resizedRatio(growing: false))
                XCTAssertNotNil(tab.resizedRatio(growing: true))
            }
            tab.ratio = 0.5
            tab.splitLength = 201
            w.performPaneCommand(.shrink)
            XCTAssertEqual(tab.ratio, 0.5)
            w.activate(tab.left)
            w.performPaneCommand(.only)
            XCTAssertNil(tab.right)
        }
    }

    @MainActor func testTabRespectsTheSystemKeyLoopInBothSplitDirections() throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let tab = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
        let first = w.pane
        XCTAssertFalse(fileKey(tab, pane: first, fullKeyboardAccess: false))
        w.split()
        defer { for pane in w.page.panes { pane.leave() } }
        let other = try XCTUnwrap(w.page.right)
        for stacked in [false, true] {
            w.page.stacked = stacked
            w.activate(first)
            XCTAssertFalse(fileKey(tab, pane: first, fullKeyboardAccess: true))
            XCTAssertTrue(w.pane === first)
            XCTAssertTrue(fileKey(tab, pane: first, fullKeyboardAccess: false))
            XCTAssertTrue(w.pane === other)
            w.performPaneCommand(.next)
            XCTAssertTrue(w.pane === first)
        }
    }

    @MainActor func testF5NeverChangesToRenameInABusySplit() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let source = w.pane
        source.start()
        defer { for pane in w.page.panes { pane.leave() } }
        try await eventually { !source.loading && source.rows.count == 4 }
        let name = "Resume.md"
        source.selection = IndexSet(integer: try XCTUnwrap(source.rows.firstIndex { $0.name == name }))
        let f5 = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .function, timestamp: 0, windowNumber: 0,
                context: nil, characters: "\u{f708}", charactersIgnoringModifiers: "\u{f708}", isARepeat: false,
                keyCode: 96))
        XCTAssertTrue(fileKey(f5, pane: source))
        XCTAssertEqual(w.dialog, .rename)
        w.dialog = nil

        w.split(folders[0], stacked: true)
        w.activate(source)
        let copy = folders[0].appendingPathComponent(name)
        w.activity = "Copying"
        XCTAssertTrue(fileKey(f5, pane: source))
        XCTAssertNil(w.dialog)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
        XCTAssertEqual(w.activity, "Copying")

        w.activity = nil
        XCTAssertTrue(fileKey(f5, pane: source))
        try await eventually { w.activity == nil && FileManager.default.fileExists(atPath: copy.path) }
        XCTAssertNil(w.dialog)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(name)), try Data(contentsOf: copy))
    }

    @MainActor func testTransferKeysUseTheReceivingPaneAndIgnoreDetachedTables() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let left = w.pane
        w.split(folders[0], stacked: true)
        let right = try XCTUnwrap(w.page.right)
        for pane in w.page.panes { pane.start() }
        defer { for pane in w.tabs.flatMap(\.panes) { pane.leave() } }
        try await eventually { left.rows.count == 4 && right.rows.count == 1 }
        let selected = try XCTUnwrap(left.rows.firstIndex { $0.name == "Resume.md" })
        left.selection = [selected]
        right.selection = [0]
        func key(_ code: UInt16) throws -> NSEvent {
            let text = code == 96 ? "\u{f708}" : "\u{f709}"
            return try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .function, timestamp: 0, windowNumber: 0,
                    context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
        }
        // Keyboard or accessibility focus can enter a table without a click.
        w.activate(left)
        XCTAssertTrue(fileKey(try key(97), pane: right))
        let moved = root.appendingPathComponent("contents.bin")
        try await eventually { w.activity == nil }
        XCTAssertTrue(w.pane === right)
        XCTAssertTrue(FileManager.default.fileExists(atPath: moved.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Resume.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folders[0].appendingPathComponent("Resume.md").path))
        w.newTab(folders[1])
        let active = w.pane
        XCTAssertFalse(fileKey(try key(96), pane: left))
        XCTAssertFalse(fileKey(try key(97), pane: right))
        XCTAssertTrue(w.pane === active)
        XCTAssertNil(w.dialog)
    }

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
        XCTAssertFalse(try key("-", 27))
        XCTAssertTrue(try key("w", 13, .control))
        XCTAssertTrue(w.paneGuide)
        XCTAssertTrue(try key("v", 9))
        XCTAssertNotNil(w.page.right)
        XCTAssertFalse(w.paneGuide)
        XCTAssertTrue(try key("w", 13, .control))
        XCTAssertTrue(try key("h", 4))
        XCTAssertTrue(w.pane === w.page.left)
        XCTAssertTrue(try key("w", 13, .control))
        XCTAssertTrue(try key("z", 6))
        XCTAssertTrue(w.page.zoomed)
        XCTAssertFalse(w.paneGuide)
        XCTAssertTrue(try key("w", 13, .control))
        XCTAssertTrue(try key("z", 6))
        XCTAssertFalse(w.page.zoomed)
        XCTAssertTrue(w.pane === w.page.left)
        w.page.splitLength = 1_001
        XCTAssertTrue(try key("w", 13, .control))
        XCTAssertTrue(try key("+", 24, .shift))
        XCTAssertEqual(w.page.ratio, 0.55, accuracy: 0.0001)
        XCTAssertTrue(try key("w", 13, .control))
        XCTAssertTrue(try key("<", 43, .shift))
        XCTAssertEqual(w.page.ratio, 0.5, accuracy: 0.0001)
        XCTAssertTrue(try key("w", 13, .control))
        w.page.ratio = 0.6
        XCTAssertTrue(try key("=", 24, .shift))
        XCTAssertEqual(w.page.ratio, 0.5)
        XCTAssertTrue(try key("w", 13, .control))
        XCTAssertFalse(try key("+", 24, [.command, .shift]))
        XCTAssertEqual(w.page.ratio, 0.5, accuracy: 0.0001)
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
