import AppKit
import XCTest

@testable import Rove

final class PreferenceTests: XCTestCase {
    func testDragModifiersRespectSourceAndNeverMoveExternalFiles() {
        let mask: NSDragOperation = [.copy, .move, .link]
        XCTAssertEqual(fileDropOperation(local: true, allowed: mask, keys: [], copyByDefault: false), .move)
        XCTAssertEqual(fileDropOperation(local: true, allowed: mask, keys: [], copyByDefault: true), .copy)
        XCTAssertEqual(fileDropOperation(local: true, allowed: mask, keys: [.command], copyByDefault: true), .move)
        XCTAssertEqual(fileDropOperation(local: false, allowed: mask, keys: [.command], copyByDefault: true), .copy)
        XCTAssertEqual(fileDropOperation(local: true, allowed: mask, keys: [.option], copyByDefault: false), .copy)
        XCTAssertEqual(
            fileDropOperation(local: true, allowed: mask, keys: [.command, .option], copyByDefault: false), .link)
        XCTAssertEqual(
            fileDropOperation(local: true, allowed: .move, keys: [.command, .option], copyByDefault: false), [])
        XCTAssertEqual(fileDropOperation(local: false, allowed: .move, keys: [], copyByDefault: false), [])
    }

    func testPathClipboardFormatsHandleQuotesAndNestedItems() {
        let base = URL(fileURLWithPath: "/tmp/Folder", isDirectory: true)
        let file = base.appendingPathComponent("a/b's notes.txt", isDirectory: false)
        XCTAssertEqual(PathFormat.relative(base).text([file]), "a/b's notes.txt")
        XCTAssertEqual(PathFormat.relative(base).text([base]), ".")
        XCTAssertEqual(PathFormat.shell.text([file, base]), #"'/tmp/Folder/a/b'\''s notes.txt' '/tmp/Folder'"#)
    }

    func testFilterDraftPreservesUneditedTermsAndRanges() {
        let query =
            #""Meeting notes" tag:"Private Drafts" text:"Quarterly target" modified:<9h size:>2kb size:<3mb -archive"#
        var draft = FilterDraft(query)
        XCTAssertEqual(draft.tag, "Private Drafts")
        XCTAssertEqual(draft.dateField, "modified")
        XCTAssertEqual(draft.date, "<9h")
        XCTAssertEqual(draft.excluding, "archive")
        draft.dateField = "created"
        draft.excluding = "older copy"
        let next = FilterDraft(draft.query)
        XCTAssertEqual(next.tag, "Private Drafts")
        XCTAssertEqual(next.contents, "Quarterly target")
        XCTAssertEqual(next.dateField, "created")
        XCTAssertEqual(next.excluding, "older copy")
        XCTAssertTrue(draft.query.contains(#""Meeting notes""#))
        XCTAssertTrue(draft.query.contains("size:>2kb"))
        XCTAssertTrue(draft.query.contains("size:<3mb"))
    }

    @MainActor func testCommandSymbols() {
        for action in Action.allCases {
            XCTAssertNotNil(
                NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil),
                action.rawValue + " " + action.symbol)
        }
    }

    @MainActor func testServerParsing() {
        XCTAssertEqual(
            ConnectDialog.server("domain.local/team folder")?.absoluteString, "smb://domain.local/team%20folder")
        XCTAssertNil(ConnectDialog.server("file:///"))
        XCTAssertNil(ConnectDialog.server("smb://test:password@example.org"))
        XCTAssertNil(ConnectDialog.server("smb://"))
    }

    @MainActor func testEveryKeymapHasDistinctKeysIncludingSettings() {
        let p = Preferences.shared
        let saved = p.finderKeys
        defer { p.finderKeys = saved }
        for finder in [true, false] {
            p.finderKeys = finder
            var shortcuts = [String: Action]()
            for a in Action.allCases where !a.shortcut.0.isEmpty {
                XCTAssertNil(shortcuts.updateValue(a, forKey: a.hint), "Duplicate \(a.hint) for \(a.rawValue)")
            }
            XCTAssertEqual(shortcuts["⌘K"], .palette)
            XCTAssertEqual(shortcuts["⌘P"], .quickOpen)
            XCTAssertEqual(shortcuts["⌘F"], .search)
            XCTAssertEqual(shortcuts["⌥⌘F"], .searchMac)
            XCTAssertEqual(shortcuts["⌃⌘Y"], .photos)
            XCTAssertEqual(shortcuts["⌥⌘P"], .pathbar)
            XCTAssertEqual(shortcuts["⇧⌘P"], finder ? .inspector : nil)
            XCTAssertNil(shortcuts["⇧P"])
            XCTAssertEqual(shortcuts["⌃⌘L"], .tags)
            XCTAssertEqual(shortcuts["⌘,"], .settings)
            XCTAssertEqual(shortcuts["⌘N"], finder ? .newWindow : .file)
            XCTAssertEqual(shortcuts["⇧⌘D"], finder ? .desktop : .pin)
            XCTAssertEqual(shortcuts["⌘J"], .console)
        }
    }

    @MainActor func testMovementPersistenceAndRemovalOfToolbarItems() {
        let p = Preferences.shared
        let old = p.toolbar
        defer { p.toolbar = old }
        p.toolbar = Preferences.initialTools
        p.place(.hidden, at: 1)
        p.place(.console, at: p.toolbar.count)
        XCTAssertEqual(p.toolbar, [.hidden, .split, .shelf, .inspector, .console])
        p.place(.shelf, at: -1)
        p.place(.trash, at: 0)
        XCTAssertEqual(p.toolbar.first, .shelf)
        XCTAssertEqual(p.toolbar.count, 5)
        p.hide(.hidden)
        XCTAssertEqual(Preferences().toolbar, [.shelf, .split, .inspector, .console])
        p.toolbar = []
        XCTAssertEqual(Preferences().toolbar, [])
    }

    @MainActor func testHistoryAndShelfAcrossWindowsAndPrivateBrowsing() {
        let p = Preferences.shared
        let original = (p.rememberRecent, p.rememberShelf)
        defer {
            p.rememberRecent = original.0
            p.rememberShelf = original.1
        }
        p.rememberRecent = true
        p.rememberShelf = false
        let fixture = URL.folder("/tmp/Rove Sample")
        let first = Workspace(root: fixture)
        let second = Workspace(root: fixture, sharing: first.library)
        XCTAssertTrue(first.sizes === second.sizes)
        first.record(fixture)
        for i in 1...40 { first.record(fixture.appendingPathComponent(String(i), isDirectory: true)) }
        first.record(fixture)
        XCTAssertEqual(second.recent.first, fixture.path)
        XCTAssertEqual(Set(second.recent).count, 30)
        let file = fixture.appendingPathComponent("file #1.txt", isDirectory: false)
        first.collect([file, file])
        XCTAssertEqual(second.shelf.map(\.path), [file.path])
        XCTAssertNil(defaults.object(forKey: "shelf"))
        p.rememberShelf = true
        first.library.saveShelf()
        XCTAssertEqual(WorkspaceLibrary(restore: true).shelf.map(\.path), [file.path])
        second.collect([fixture])
        XCTAssertTrue(WorkspaceLibrary(restore: true).shelf.last?.hasDirectoryPath == true)
        p.rememberShelf = false
        p.rememberRecent = false
        first.recent = []
        second.record(fixture)
        XCTAssertEqual(first.recent, [])
        XCTAssertNil(defaults.object(forKey: "recent"))
        XCTAssertNil(defaults.object(forKey: "shelf"))
        XCTAssertTrue(WorkspaceLibrary(restore: true).shelf.isEmpty)
    }
}
