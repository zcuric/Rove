import AppKit
import XCTest

@testable import Rove

final class ToolbarTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var child: URL { root.appendingPathComponent("Notes", isDirectory: true) }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    @MainActor func testSelectedToolbarButtonResolvesItsOwnAppearance() throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let saved = w.inspector
        defer { w.inspector = saved }
        w.inspector = true
        let group = ToolbarActions(w, .inspector, placement: .init())
        let button = try XCTUnwrap(group.subviews.first as? NSButton)
        let light = try XCTUnwrap(NSAppearance(named: .aqua))
        let dark = try XCTUnwrap(NSAppearance(named: .darkAqua))
        for (requested, outside) in [(light, dark), (dark, light), (light, dark)] {
            outside.performAsCurrentDrawingAppearance {
                button.appearance = requested
                button.viewDidChangeEffectiveAppearance()
            }
            let actual = try XCTUnwrap(button.layer?.backgroundColor)
            requested.performAsCurrentDrawingAppearance {
                XCTAssertEqual(actual, NSColor.selection.cgColor)
            }
        }
    }

    @MainActor func testSingleButtonHasLiveVoiceOverLabelAndSystemFallback() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let saved = (w.inspector, w.preferences.quickTooltips)
        defer { (w.inspector, w.preferences.quickTooltips) = saved }
        w.inspector = false
        w.preferences.quickTooltips = true
        let group = ToolbarActions(w, .inspector, placement: .init())
        XCTAssertTrue(group.isAccessibilityElement())
        XCTAssertEqual(group.accessibilityRole(), .group)
        let button = try XCTUnwrap(group.subviews.first as? NSButton)
        XCTAssertEqual(button.accessibilityLabel(), "Show Inspector")
        XCTAssertEqual(button.accessibilityHelp(), "Show inspector (\(Action.inspector.hint))")
        XCTAssertNil(button.toolTip)
        button.performClick(nil)
        try await eventually { w.inspector && button.accessibilityLabel() == "Hide Inspector" }
        w.preferences.quickTooltips = false
        try await eventually { button.toolTip == "Hide inspector (\(Action.inspector.hint))" }
        XCTAssertEqual(button.accessibilityHelp(), button.toolTip)
        button.performClick(nil)
        try await eventually { !w.inspector && button.accessibilityLabel() == "Show Inspector" }
    }

    @MainActor func testNarrowSplitDisablesInspectorWithoutForgettingItsPreference() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let saved = (w.inspector, w.preferences.quickTooltips)
        defer { (w.inspector, w.preferences.quickTooltips) = saved }
        w.inspector = true
        w.preferences.quickTooltips = true
        let group = ToolbarActions(w, .inspector, placement: .init())
        let button = try XCTUnwrap(group.subviews.first as? NSButton)
        let width: CGFloat = 1024
        let browser = width - Shell.sideWidth(214, width: width)
        XCTAssertTrue(Shell.inspectorFits(browserWidth: browser, sideBySide: false))
        w.inspectorFits = Shell.inspectorFits(browserWidth: browser, sideBySide: true)
        try await eventually { !button.isEnabled }
        XCTAssertFalse(w.enabled(.inspector))
        XCTAssertFalse(w.inspectorVisible)
        XCTAssertEqual(w.label(.inspector), "Show Inspector")
        XCTAssertEqual(button.accessibilityLabel(), w.label(.inspector))
        XCTAssertEqual(button.accessibilityHelp(), "Widen the window or stack the panes to show the inspector")
        XCTAssertNil(button.toolTip)
        w.preferences.quickTooltips = false
        try await eventually { button.toolTip == button.accessibilityHelp() }
        w.perform(.inspector)
        XCTAssertTrue(w.inspector)
        XCTAssertTrue(defaults.bool(forKey: "inspector"))
        w.palette.show(.command, query: ">inspector")
        XCTAssertFalse(w.palette.results.contains { $0.title == "Show Inspector" || $0.title == "Hide Inspector" })
        w.palette.hide(focus: false)
        w.inspectorFits = Shell.inspectorFits(browserWidth: browser + 1, sideBySide: true)
        try await eventually { button.isEnabled && button.accessibilityLabel() == "Hide Inspector" }
        XCTAssertTrue(w.inspectorVisible)
        w.palette.show(.command, query: ">inspector")
        XCTAssertTrue(w.palette.results.contains { $0.title == "Hide Inspector" })
        w.palette.hide(focus: false)
        w.perform(.inspector)
        w.inspectorFits = false
        w.perform(.inspector)
        w.inspectorFits = true
        XCTAssertFalse(w.inspectorVisible)
    }

    @MainActor func testSplitControlsKeepTheActivePaneAndFollowSelection() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let saved = w.preferences.toolbar
        w.preferences.toolbar = Preferences.initialTools
        let original = w.pane
        defer {
            original.leave()
            w.pane.leave()
            w.preferences.toolbar = saved
        }
        let group = ToolbarActions(w, .split, placement: .init())
        let controls = group.subviews.compactMap { $0 as? NSButton }
        XCTAssertEqual(
            controls.compactMap { $0.accessibilityLabel() }, ["Split Right", "Split Down", "Panes and Tabs"])
        XCTAssertEqual(controls.last?.accessibilityRole(), .menuButton)
        let right = try XCTUnwrap(controls.first)
        let below = try XCTUnwrap(controls.dropFirst().first)
        original.start()
        try await eventually { !original.loading && original.rows.count == 1 }
        original.selection = [0]
        try await eventually { below.accessibilityLabel() == "Open Folder Below" }
        XCTAssertEqual(below.accessibilityHelp(), "Open folder below (\(Action.openBelow.hint))")
        below.performClick(nil)
        try await eventually { w.page.stacked && below.accessibilityLabel() == "Close Other Pane" }
        XCTAssertEqual(w.pane.root.path, child.path)
        let other = try XCTUnwrap(w.page.right)
        XCTAssertTrue(w.page.left === original)
        right.performClick(nil)
        try await eventually { !w.page.stacked && right.accessibilityLabel() == "Close Other Pane" }
        XCTAssertTrue(w.page.right === other)
        right.performClick(nil)
        try await eventually { w.page.right == nil && right.accessibilityLabel() == "Split Right" }
        XCTAssertTrue(w.pane === other)
        w.preferences.place(.stack, at: 1)
        try await eventually { group.subviews.count == 2 }
        XCTAssertEqual((group.subviews.last as? NSButton)?.accessibilityLabel(), "Panes and Tabs")
        w.preferences.hide(.stack)
        try await eventually { group.subviews.count == 3 }
        XCTAssertEqual((group.subviews[1] as? NSButton)?.accessibilityRole(), .button)
    }

    @MainActor func testOverflowMenusUseCurrentSelectionAndPreferredTerminal() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let prefs = w.preferences
        let saved = prefs.externalByDefault
        let pane = w.pane
        defer {
            pane.leave()
            prefs.externalByDefault = saved
        }
        pane.start()
        try await eventually { !pane.loading && pane.rows.count == 1 }
        let split = ToolbarActions(w, .split, placement: .init())
        let choices = try XCTUnwrap(split.overflowEntry().submenu)
        choices.delegate?.menuNeedsUpdate?(choices)
        XCTAssertEqual(choices.items.first?.title, w.label(.split))
        pane.selection = [0]
        choices.delegate?.menuNeedsUpdate?(choices)
        XCTAssertEqual(choices.items.first?.title, w.label(.openSide))
        XCTAssertEqual(choices.items.dropFirst().first?.title, w.label(.openBelow))
        pane.selection = []
        choices.delegate?.menuNeedsUpdate?(choices)
        XCTAssertEqual(choices.items.first?.title, w.label(.split))
        XCTAssertTrue(choices.delegate === split)
        let terminal = ToolbarActions(w, .console, placement: .init())
        let menu = try XCTUnwrap(terminal.overflowEntry().submenu)
        prefs.externalByDefault = true
        menu.delegate?.menuNeedsUpdate?(menu)
        XCTAssertEqual(menu.items.first?.title, w.label(.terminal))
        XCTAssertNotNil(menu.item(withTitle: "Inspect Folder with AI…"))
        let count = menu.numberOfItems
        prefs.externalByDefault = false
        menu.delegate?.menuNeedsUpdate?(menu)
        XCTAssertEqual(menu.items.first?.title, w.label(.console))
        XCTAssertEqual(menu.numberOfItems, count)
        XCTAssertTrue(menu.delegate === terminal)
    }

    @MainActor func testDropKeepsFilesAndCommandsSeparate() throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let saved = (w.preferences.toolbar, w.shelf)
        defer { (w.preferences.toolbar, w.shelf) = saved }
        w.preferences.toolbar = Preferences.initialTools
        w.shelf = []
        let split = ToolbarActions(w, .split, placement: .init())
        let shelf = ToolbarActions(w, .shelf, placement: .init())
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let type = NSPasteboard.PasteboardType(BarItem.type.identifier)
        board.setData(Data(Action.inspector.rawValue.utf8), forType: type)
        XCTAssertFalse(split.acceptDrop(board, local: false))
        XCTAssertEqual(w.preferences.toolbar, Preferences.initialTools)
        XCTAssertTrue(split.acceptDrop(board, local: true))
        XCTAssertEqual(w.preferences.toolbar, [.console, .inspector, .split, .shelf])
        board.clearContents()
        board.setData(Data(Action.trash.rawValue.utf8), forType: type)
        XCTAssertFalse(shelf.acceptDrop(board, local: true))
        XCTAssertTrue(w.shelf.isEmpty)
        board.clearContents()
        XCTAssertTrue(board.writeObjects([child as NSURL]))
        XCTAssertFalse(split.acceptDrop(board, local: false))
        XCTAssertTrue(shelf.acceptDrop(board, local: false))
        XCTAssertTrue(shelf.acceptDrop(board, local: true))
        XCTAssertTrue(w.shelfVisible)
        XCTAssertEqual(w.shelf.map(\.path), [child.path])
    }
}
