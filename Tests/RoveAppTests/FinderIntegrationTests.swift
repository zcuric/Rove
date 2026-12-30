import AppKit
import RoveCore
import XCTest

@testable import Rove

final class FinderIntegrationTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var child: URL { root.appendingPathComponent("Nested", isDirectory: true) }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        for file in ["First.md", "Nested/Field.md"] {
            try Data(count: 12).write(to: root.appendingPathComponent(file))
        }
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    @MainActor private func start() async throws -> Workspace {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        w.pane.start()
        try await eventually { !w.pane.loading && w.pane.rows.count == 2 }
        return w
    }

    @MainActor func testClosingThisMacBeforeSearchingHereKeepsBrowserState() async throws {
        let w = try await start()
        let p = w.pane
        defer { p.leave() }
        let palette = w.palette
        p.selection = IndexSet(integer: 1)
        let selected = p.firstSelected
        palette.show(.quickOpen, scope: .mac)
        XCTAssertEqual(palette.picker?.scope, .mac)
        XCTAssertEqual(palette.picker?.loading, false)
        XCTAssertTrue(palette.results.isEmpty)
        palette.filter("Nested/Field")
        XCTAssertEqual(palette.picker?.scope, .mac)
        XCTAssertTrue(palette.results.isEmpty)
        palette.filter("TextEdit.app")
        XCTAssertEqual(palette.picker?.loading, true)
        palette.dismiss()
        palette.show(.quickOpen, query: "First", scope: .here)
        try await eventually { palette.picker?.ready == true }
        try await Task.sleep(for: .milliseconds(130))
        XCTAssertEqual(palette.picker?.scope, .here)
        XCTAssertEqual(palette.results.map(\.title), ["First.md"])
        palette.dismiss()
        XCTAssertNil(p.indexChanged)
        XCTAssertEqual(p.firstSelected, selected)
        XCTAssertEqual(p.query, "")
        XCTAssertEqual(p.root, root)
    }

    @MainActor func testStackedPanesKeepIndependentSelectionsAcrossFinderTagHistory() async throws {
        let w = try await start()
        let upper = w.pane
        w.split(root, stacked: true)
        let lower = try XCTUnwrap(w.page.right)
        lower.start()
        defer {
            lower.leave()
            upper.leave()
        }
        try await eventually { !lower.loading && lower.rows.count == 2 }
        func select(_ name: String, in p: Pane) throws {
            p.selection = IndexSet(integer: try XCTUnwrap(p.rows.firstIndex(where: { $0.name == name })))
        }
        try select("Nested", in: upper)
        try select("First.md", in: lower)
        w.activate(lower)
        let names = w.preferences.sidebarTags
        defer { w.preferences.sidebarTags = names }
        w.preferences.sidebarTags = ["Release review"]
        let target = root.appendingPathComponent("First.md")
        func assertPanes(tagged: Bool) async throws {
            try await eventually { w.activity == nil && !lower.loading && !upper.loading }
            let values = try URL(fileURLWithPath: target.path).resourceValues(forKeys: [.tagNamesKey])
            XCTAssertEqual(values.tagNames ?? [], tagged ? ["Release review"] : [])
            XCTAssertTrue(w.page.stacked)
            XCTAssertTrue(w.pane === lower)
            XCTAssertEqual(upper.firstSelected?.name, "Nested")
            XCTAssertEqual(lower.firstSelected?.name, "First.md")
            XCTAssertNil(w.error)
        }
        XCTAssertFalse(w.keyboardTag(2))
        XCTAssertTrue(w.keyboardTag(1))
        try await assertPanes(tagged: true)
        w.perform(.undo)
        try await assertPanes(tagged: false)
        w.perform(.redo)
        try await assertPanes(tagged: true)
        XCTAssertTrue(w.keyboardTag(0))
        try await assertPanes(tagged: false)
    }

    @MainActor func testPShortcutsRespectFinderLayoutAndTextEditing() async throws {
        let w = try await start()
        let window = RoveWindow(
            contentRect: .init(x: -6000, y: -6000, width: 900, height: 600),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        w.window = window
        window.workspace = w
        let host = try XCTUnwrap(window.contentView)
        w.paletteHost = host
        let saved = w.preferences.finderKeys
        defer {
            w.palette.dismiss()
            w.preferences.finderKeys = saved
            window.close()
            w.pane.leave()
        }
        let editor = NSTextView(frame: host.bounds)
        host.addSubview(editor)
        window.orderBack(nil)
        func key(_ flags: NSEvent.ModifierFlags) throws -> Bool {
            let text = flags.contains(.shift) ? "P" : "p"
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                    windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text,
                    isARepeat: false, keyCode: 35))
            return window.handlePaletteKey(event)
        }
        for finder in [false, true] {
            w.preferences.finderKeys = finder
            XCTAssertTrue(window.makeFirstResponder(editor))
            XCTAssertTrue(window.firstResponder === editor)
            XCTAssertFalse(try key(.control))
            XCTAssertFalse(try key(.shift))
            XCTAssertFalse(try key(.command))
            XCTAssertTrue(window.makeFirstResponder(nil))
            XCTAssertFalse(try key(.shift))
            XCTAssertFalse(try key([.command, .option]))
            XCTAssertTrue(try key(.command))
            XCTAssertEqual(w.palette.picker?.scope, .mac)
            XCTAssertTrue(try key(.command))
            XCTAssertFalse(w.paletteVisible)
            window.makeFirstResponder(nil)
            XCTAssertTrue(try key(.control))
            XCTAssertEqual(w.palette.picker?.scope, .mac)
            w.palette.dismiss()
            window.makeFirstResponder(nil)
            XCTAssertEqual(try key([.command, .shift]), !finder)
            XCTAssertEqual(w.paletteVisible, !finder)
            XCTAssertNil(w.palette.picker)
            w.palette.dismiss()
        }
    }

    @MainActor func testQuickOpenAndSearchMacCarryTheToolbarQueryAndLeaveItsScopeIntact() async throws {
        let w = try await start()
        defer {
            w.palette.dismiss()
            w.pane.leave()
        }
        // A path exercises handoff of the full text without querying the system index.
        let text = "Nested/Field"
        w.pane.query = text
        w.pane.recursive = true
        try await eventually { !w.pane.loading }
        for action in [Action.quickOpen, .searchMac] {
            w.perform(action)
            XCTAssertEqual(w.palette.picker?.scope, .mac)
            XCTAssertEqual(w.palette.picker?.query.text, text)
            w.palette.dismiss()
            XCTAssertTrue(w.pane.recursive)
            XCTAssertEqual(w.pane.query, text)
            XCTAssertEqual(w.pane.root, root)
        }
    }

    // The system application lives on the read-only system volume. Exercise
    // the separate writable Data volume with a known, installed app as well.
    @MainActor func testIndexedUserApplicationCanBeRevealed() async throws {
        guard ProcessInfo.processInfo.environment["ROVE_TEST_INSTALLED_ROVE"] == "1" else {
            throw XCTSkip("Set ROVE_TEST_INSTALLED_ROVE=1 with ~/Applications/Rove.app indexed")
        }
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        let path = folder.appendingPathComponent("Rove.app").path
        let w = try await start()
        defer {
            w.palette.dismiss()
            w.pane.leave()
        }
        w.perform(.quickOpen)
        let palette = w.palette
        XCTAssertEqual(palette.picker?.scope, .mac)
        for text in ["Rove.app", "rove app", "APP ROVE"] {
            palette.filter(text)
            try await eventually(15) { palette.picker?.loading == false }
            let rows = palette.results.indices.filter { index in
                guard case .file(let entry) = palette.results[index].target else { return false }
                return entry.id == path && entry.isPackage
            }
            XCTAssertEqual(rows.count, 1)
        }
        let row = try XCTUnwrap(
            palette.results.firstIndex { option in
                guard case .file(let entry) = option.target else { return false }
                return entry.id == path
            })
        palette.choose(row, action: .reveal)
        try await eventually { !w.pane.loading && w.pane.firstSelected?.id == path }
        XCTAssertFalse(palette.visible)
        XCTAssertEqual(w.pane.root.path, folder.path)
    }

    // Opt in on a Mac with Spotlight indexing enabled. CI and fresh macOS
    // installs can have an empty system index. No personal files are needed.
    @MainActor func testIndexedSystemApplication() async throws {
        guard ProcessInfo.processInfo.environment["ROVE_TEST_SPOTLIGHT"] == "1" else {
            throw XCTSkip("Set ROVE_TEST_SPOTLIGHT=1 on a Mac with TextEdit indexed")
        }
        let w = try await start()
        defer {
            w.palette.dismiss()
            w.pane.leave()
        }
        let palette = w.palette
        palette.show(.quickOpen, query: "TextEdit.app", scope: .mac)
        try await eventually(15) { palette.picker?.loading == false }
        let item = try XCTUnwrap(
            palette.results.first { option in
                if case .file(let entry) = option.target { return entry.id == "/System/Applications/TextEdit.app" }
                return false
            })
        guard case .file(let entry) = item.target else { return XCTFail("Expected TextEdit") }
        XCTAssertFalse(entry.isDirectory)
        XCTAssertTrue(entry.isPackage)
        for text in ["TextEdit.", "TextEdit app", "Text Edit .app", "extEdit.app"] {
            palette.filter(text)
            try await eventually(15) { palette.picker?.loading == false }
            XCTAssertTrue(palette.results.contains { $0.title == "TextEdit.app" })
        }
        XCTAssertEqual(palette.picker?.scope, .mac)
        XCTAssertEqual(w.pane.root, root)
    }
}
