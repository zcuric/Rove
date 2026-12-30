import XCTest

@testable import Rove

final class SettingsNavigationTests: XCTestCase {
    func testEveryPageHasOrderedUniqueSectionsWithSearchableTitles() {
        let expected: [SettingsPage: [SettingsSection]] = [
            .general: [.startup, .integration, .shelf, .history],
            .browsing: [.files, .previews, .listing, .columns],
            .appearance: [.theme, .density, .navigation],
            .sidebar: [.tabs, .locations, .favorites],
            .toolbar: [.buttons, .availableButtons],
            .terminal: [.terminal, .tools],
            .shortcuts: [.shortcuts],
            .advanced: [.folderViews, .dragging, .performance],
        ]
        let sections = SettingsSection.allCases
        XCTAssertEqual(Set(sections.map(\.id)).count, sections.count)
        for page in SettingsPage.allCases {
            XCTAssertEqual(sections.filter { $0.page == page }, expected[page])
        }
        for section in sections {
            XCTAssertEqual(SettingsSection.matches(section.title).first, section)
        }
    }

    func testSearchPrioritizesHeadingsAndFindsSettingsByTheWordsUsersType() {
        let pairs: [(String, SettingsSection)] = [
            ("tags", .locations), ("hidden", .files), ("GLASS", .theme), ("ghostty", .terminal),
            ("columns", .columns), ("term", .terminal), ("finder tags", .locations),
            ("show    hidden files", .files), ("folder sizes", .listing), ("vertical tabs", .tabs),
            ("sidebar vertical", .tabs), ("default folder app", .integration), ("row-spac", .density),
            ("quick look", .previews), ("ghostty panel", .terminal), ("search shortcuts", .shortcuts),
            ("folder views", .folderViews), ("reopen last window", .startup), ("spring loading", .dragging),
            ("preload photos", .performance), ("fávourites", .favorites), ("TOOLtips", .buttons),
        ]
        for (text, expected) in pairs {
            XCTAssertEqual(SettingsSection.matches(text).first, expected, text)
        }
        XCTAssertEqual(SettingsSection.matches("search"), [.availableButtons, .shortcuts])
        XCTAssertEqual(SettingsSection.matches("tags tags"), [.locations])
        for text in ["", "   \n", "glass ghostty", "does not exist"] {
            XCTAssertTrue(SettingsSection.matches(text).isEmpty)
        }
    }

    func testControlLabelsAndSupportedToolNamesOpenTheRightSection() {
        let labels: [(String, SettingsSection)] = [
            ("Open at launch", .startup), ("Keep Rove ready", .startup),
            ("Use Finder keyboard shortcuts", .integration), ("Show shelf in this window", .shelf),
            ("Use system Quick Look for images", .previews), ("Preview text, code and PDFs", .previews),
            ("Markdown previews", .previews), ("Show image thumbnails in lists", .listing),
            ("Window material", .theme), ("List rows", .density), ("Show path bar", .navigation),
            ("Tab position", .tabs), ("Show recent folders", .locations), ("Favorite tags", .locations),
            ("Remember each folder’s view", .folderViews), ("Saved folder views", .folderViews),
            ("Between Rove folders", .dragging), ("Terminal button", .terminal),
            ("iTerm2", .terminal), ("Automatic", .terminal), ("GitHub Copilot", .tools),
        ]
        for (text, section) in labels {
            XCTAssertEqual(SettingsSection.matches(text).first, section, text)
        }
        for field in SettingsField.allCases {
            XCTAssertEqual(SettingsSection.matches(field.rawValue).first, field.section, field.rawValue)
        }
        for terminal in ExternalTerminal.allCases {
            XCTAssertEqual(SettingsSection.matches(terminal.name).first, .terminal, terminal.name)
        }
        for (command, name) in ToolDiscovery.known {
            XCTAssertTrue(SettingsSection.matches(command).contains(.tools), command)
            XCTAssertTrue(SettingsSection.matches(name).contains(.tools), name)
        }
    }

    func testBackAndForwardRestoreSectionsAsWellAsPages() {
        var navigation = SettingsNavigation(page: .general)
        navigation.back()
        XCTAssertFalse(navigation.canGoBack)
        XCTAssertFalse(navigation.canGoForward)
        navigation.show(.general, section: .history)
        navigation.show(.general, section: .history)
        navigation.show(.browsing, section: .files)
        navigation.show(.browsing, section: .columns)
        navigation.back()
        XCTAssertEqual(navigation.page, .browsing)
        XCTAssertEqual(navigation.section, .files)
        navigation.show(.browsing, section: .files)
        XCTAssertTrue(navigation.canGoForward)
        navigation.back()
        XCTAssertEqual(navigation.section, .history)
        navigation.back()
        XCTAssertEqual(navigation.page, .general)
        XCTAssertNil(navigation.section)
        XCTAssertFalse(navigation.canGoBack)
        navigation.forward()
        XCTAssertEqual(navigation.section, .history)
        navigation.show(.general)
        XCTAssertNil(navigation.section)
        XCTAssertFalse(navigation.canGoForward)
        navigation.show(.appearance, section: .files)
        XCTAssertEqual(navigation.page, .general)
        XCTAssertNil(navigation.section)
    }

    func testNavigationHistoryHasABoundInBothDirections() {
        var navigation = SettingsNavigation(page: .general)
        for i in 0..<100 {
            navigation.show(i.isMultiple(of: 2) ? .appearance : .sidebar)
        }
        for _ in 0..<32 { navigation.back() }
        XCTAssertFalse(navigation.canGoBack)
        XCTAssertTrue(navigation.canGoForward)
        for _ in 0..<32 { navigation.forward() }
        XCTAssertFalse(navigation.canGoForward)
        XCTAssertEqual(navigation.page, .sidebar)
    }
}
