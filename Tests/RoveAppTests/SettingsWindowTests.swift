import AppKit
import XCTest

@testable import Rove

final class SettingsWindowTests: XCTestCase {
    @MainActor func testSearchUsesCurrentResultsAndHistoryWithoutWritingPreferences() throws {
        let model = SettingsPanel(page: .general)
        let before = defaults.string(forKey: "settingsPage")
        model.query = "folder"
        XCTAssertGreaterThan(model.matches.count, 1)
        model.move(1)
        XCTAssertEqual(model.cursor, 1)
        model.move(-2)
        XCTAssertEqual(model.cursor, 0)
        model.query = "ghostty"
        model.commit()
        XCTAssertEqual(model.navigation.page, .terminal)
        XCTAssertEqual(model.navigation.section, .terminal)
        XCTAssertTrue(model.query.isEmpty)
        model.query = "hidden"
        model.commit()
        XCTAssertEqual(model.navigation.page, .browsing)
        XCTAssertEqual(model.navigation.section, .files)
        model.query = "unlikely-to-be-a-setting"
        model.commit()
        XCTAssertTrue(model.filtering)
        XCTAssertEqual(model.navigation.section, .files)
        model.back()
        XCTAssertTrue(model.query.isEmpty)
        XCTAssertEqual(model.navigation.section, .terminal)
        model.forward()
        XCTAssertEqual(model.navigation.section, .files)
        XCTAssertEqual(defaults.string(forKey: "settingsPage"), before)
    }

    @MainActor func testTypedKeyCombinationOpensTheFilteredGuideAndSurvivesNavigation() {
        let panel = SettingsPanel(page: .appearance)
        for text in ["cmd p", "command + p", "⌘P"] {
            panel.query = text
            XCTAssertEqual(panel.matches, [.shortcuts])
            XCTAssertEqual(panel.shortcut, "Quick Open · This Mac")
            panel.commit()
            XCTAssertEqual(panel.navigation.page, .shortcuts)
            XCTAssertEqual(panel.navigation.shortcutFilter, text)
            XCTAssertEqual(panel.query, "")
            panel.show(.general)
            XCTAssertEqual(panel.navigation.shortcutFilter, "")
            panel.back()
            XCTAssertEqual(panel.navigation.shortcutFilter, text)
        }
        panel.query = "ctrl p"
        XCTAssertEqual(panel.shortcut, "2 matching shortcuts")
        panel.query = "command palette"
        XCTAssertTrue(panel.matches.contains(.shortcuts))
        XCTAssertNil(panel.shortcut)
    }

    @MainActor func testSettingsWindowRetainsItsHostsAndRestoresLastPage() async throws {
        _ = NSApplication.shared
        let saved = defaults.string(forKey: "settingsPage")
        defer { defaults.set(saved, forKey: "settingsPage") }
        defaults.set(SettingsPage.general.rawValue, forKey: "settingsPage")
        let browser = Workspace(root: FileManager.default.temporaryDirectory)
        let controller = SettingsController(browser)
        let window = try XCTUnwrap(controller.window as? SettingsWindow)
        window.setFrameOrigin(.init(x: -6000, y: -6000))
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.close()
        }
        let split = try XCTUnwrap(window.contentViewController as? NSSplitViewController)
        let hostIDs = split.splitViewItems.map { ObjectIdentifier($0.viewController) }
        XCTAssertEqual(hostIDs.count, 2)
        let panel = controller.panel
        try await eventually { window.search != nil }
        XCTAssertEqual(window.title, "General")
        func shortcut(_ char: String, _ key: UInt16) throws -> Bool {
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .command,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: char,
                    charactersIgnoringModifiers: char, isARepeat: false, keyCode: key))
            return window.performKeyEquivalent(with: event)
        }
        XCTAssertTrue(try shortcut("f", 3))
        XCTAssertTrue(window.firstResponder === window.search?.currentEditor())
        panel.query = "columns"
        panel.commit()
        XCTAssertEqual(window.title, "Browsing")
        XCTAssertNil(window.search?.currentEditor())
        XCTAssertTrue(try shortcut("[", 33))
        XCTAssertEqual(panel.navigation.page, .general)
        XCTAssertTrue(try shortcut("]", 30))
        XCTAssertEqual(panel.navigation.section, .columns)
        XCTAssertEqual(split.splitViewItems.map { ObjectIdentifier($0.viewController) }, hostIDs)
        window.makeFirstResponder(nil)

        let sizes: [CGSize] = [CGSize(width: 740, height: 520), window.contentMinSize]
        for (index, size) in sizes.enumerated() {
            window.setContentSize(size)
            window.appearance = NSAppearance(named: index == 0 ? .darkAqua : .aqua)
            window.setFrameOrigin(.init(x: -6000, y: -6000))
            for page in SettingsPage.allCases {
                panel.show(page)
                try await Task.sleep(for: .milliseconds(40))
                window.contentView?.layoutSubtreeIfNeeded()
                XCTAssertEqual(window.title, page.rawValue)
                let views = split.splitViewItems.map { $0.viewController.view }
                XCTAssertGreaterThanOrEqual(views[0].bounds.width, 193)
                XCTAssertGreaterThanOrEqual(views[1].bounds.width, 463)
                XCTAssertEqual(window.frame.width, size.width, accuracy: 1)
                let frames = views.map { $0.convert($0.bounds, to: split.splitView) }
                XCTAssertEqual(frames[0].maxX, frames[1].minX, accuracy: 2)
            }
        }
        XCTAssertEqual(defaults.string(forKey: "settingsPage"), SettingsPage.advanced.rawValue)
        let reopened = SettingsController(browser)
        XCTAssertEqual(reopened.window?.title, "Advanced")
        XCTAssertFalse(reopened.panel.navigation.canGoBack)
        reopened.close()
    }
}
