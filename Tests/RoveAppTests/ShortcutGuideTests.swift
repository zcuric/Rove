import XCTest

@testable import Rove

final class ShortcutGuideTests: XCTestCase {
    @MainActor private func items(_ query: String = "") -> [ShortcutGroup.Item] {
        ShortcutGroup.list(finderKeys: Preferences.shared.finderKeys, matching: query).flatMap(\.items)
    }

    @MainActor func testEveryMenuHintAppearsOnceInBothPresets() throws {
        let prefs = Preferences.shared
        let saved = prefs.finderKeys
        defer { prefs.finderKeys = saved }
        for finder in [false, true] {
            prefs.finderKeys = finder
            let sections = ShortcutGroup.list(finderKeys: finder)
            XCTAssertEqual(Set(sections.map(\.id)).count, sections.count)
            for section in sections {
                XCTAssertFalse(section.items.isEmpty)
                XCTAssertEqual(Set(section.items.map(\.id)).count, section.items.count, section.title)
            }
            let rows = sections.flatMap(\.items)
            XCTAssertEqual(rows.compactMap(\.action).count, Action.allCases.filter { !$0.hint.isEmpty }.count)
            for action in Action.allCases where !action.hint.isEmpty {
                let found = rows.filter { $0.action == action }
                XCTAssertEqual(found.count, 1, action.rawValue)
                XCTAssertEqual(found.first?.keys.first, action.hint, action.rawValue)
            }

            let shifted = items("command shift p")
            XCTAssertEqual(shifted.count, 1)
            let paletteOrInspector = try XCTUnwrap(shifted.first)
            XCTAssertEqual(paletteOrInspector.keys, ["⇧⌘P"])
            if finder {
                XCTAssertEqual(paletteOrInspector.action, .inspector)
            } else {
                XCTAssertTrue(paletteOrInspector.title.localizedCaseInsensitiveContains("command palette"))
            }
            XCTAssertEqual(rows.first { $0.action == .rename }?.keys, [finder ? "↩" : "⌘R", "F2"])
            XCTAssertEqual(
                rows.first { $0.title.contains("expand a folder") }?.keys, finder ? ["←", "→"] : ["⌥←", "⌥→"])
            XCTAssertEqual(items("cmd n").first?.action, finder ? .newWindow : .file)
        }
    }

    @MainActor func testNamesSymbolsAndSpokenModifiersSelectTheSameKeys() {
        for query in ["cmd p", "Command P", "   Cmd + P  ", "⌘P"] {
            XCTAssertEqual(items(query).compactMap(\.action), [.quickOpen], query)
            XCTAssertEqual(items(query).count, 1, query)
        }
        for query in ["command shift p", "SHIFT + CMD + P", "⇧⌘P", "⌘⇧P"] {
            XCTAssertEqual(items(query).flatMap(\.keys), ["⇧⌘P"], query)
        }
        XCTAssertEqual(items("cmd option f").first?.action, .searchMac)
        XCTAssertTrue(items("control 5").contains { $0.keys.contains("⌃1–7") })
        XCTAssertTrue(items("rEnAmE").contains { $0.action == .rename })
        XCTAssertEqual(items(" \t ").count, items().count)
        XCTAssertTrue(items("no such shortcut").isEmpty)
    }

    @MainActor func testBrowsingAndQuickOpenNavigationRetainDifferentMeanings() throws {
        let controlP = items("ctrl p")
        XCTAssertEqual(controlP.count, 2)
        XCTAssertTrue(controlP.contains { $0.title.contains("browsing") })
        XCTAssertTrue(controlP.contains { $0.keys == ["⌃P", "⌃K"] })
        let next = try XCTUnwrap(items("control j").first)
        XCTAssertEqual(next.keys, ["⌃N", "⌃J"])
        XCTAssertEqual(next.spokenKeys, "Control N, or Control J")
        let commandReturn = items("cmd return")
        XCTAssertTrue(commandReturn.contains { $0.action == .openTab })
        let reveal = try XCTUnwrap(commandReturn.first { $0.title.contains("Reveal") })
        XCTAssertEqual(reveal.spokenKeys, "Command Return")
        XCTAssertEqual(items("ctrl w z").first?.spokenKeys, "Control W, then Z")
    }
}
