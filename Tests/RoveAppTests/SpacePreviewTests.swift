import AppKit
import RoveCore
import XCTest

@testable import Rove

final class SpacePreviewTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    private func entry(_ name: String, folder: Bool = false, cloud: Bool = false) -> Entry {
        Entry(
            url: root.appendingPathComponent(name, isDirectory: folder), isDirectory: folder, isLink: false,
            size: 12, modified: .distantPast, dataless: cloud)
    }

    @MainActor private func browser() -> (Workspace, RoveWindow) {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let window = RoveWindow(
            contentRect: .init(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled],
            backing: .buffered, defer: true)
        window.workspace = w
        w.window = window
        return (w, window)
    }

    @MainActor private func space(_ flags: NSEvent.ModifierFlags = [], held: Bool = false) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: held, keyCode: 49))
    }

    @MainActor func testSpaceTogglesOncePerPressInEveryMode() throws {
        let (w, window) = browser()
        let pane = w.pane
        let saved = (pane.mode, w.preferences.previewDocuments)
        defer { (pane.mode, w.preferences.previewDocuments) = saved }
        w.preferences.previewDocuments = true
        pane.rows = [entry("First.md"), entry("Selected.swift")]
        for mode in BrowserMode.allCases {
            pane.mode = mode
            pane.selection = [1]
            let list: NSView = mode == .list || mode == .columns ? FileTable() : NSCollectionView()
            window.contentView?.addSubview(list)
            pane.listView = list
            XCTAssertTrue(window.makeFirstResponder(list))
            window.sendEvent(try space())
            XCTAssertEqual(w.reader?.item, pane.rows[1])
            window.sendEvent(try space(held: true))
            XCTAssertNotNil(w.reader)
            window.sendEvent(try space())
            XCTAssertNil(w.reader)
            XCTAssertEqual(pane.selection, [1])
            window.sendEvent(try space(held: true))
            XCTAssertNil(w.reader)
            list.removeFromSuperview()
        }
    }

    @MainActor func testActiveSplitPaneWinsWhileFocusIsMovingAndPhotoSelectionSurvives() throws {
        let (w, window) = browser()
        let pane = w.pane
        let table = FileTable()
        pane.listView = table
        window.contentView?.addSubview(table)
        XCTAssertTrue(window.makeFirstResponder(table))
        let previous = w.preferences.systemQuickLook
        defer { w.preferences.systemQuickLook = previous }
        w.preferences.systemQuickLook = false
        w.split()
        w.pane.rows = [entry("one.jpg"), entry("two.png")]
        w.pane.selection = [0, 1]
        XCTAssertTrue(window.handlePreviewSpace(try space()))
        XCTAssertTrue(w.gallery?.source === w.pane)
        XCTAssertEqual(w.gallery?.item, w.pane.rows.first)
        XCTAssertTrue(window.handlePreviewSpace(try space(held: true)))
        XCTAssertNotNil(w.gallery)
        XCTAssertTrue(window.handlePreviewSpace(try space()))
        XCTAssertNil(w.gallery)
        XCTAssertEqual(w.pane.selection, [0, 1])
        XCTAssertTrue(pane.selection.isEmpty)
    }

    @MainActor func testSpaceLeavesEditorsControlsAndModifiedKeysAlone() throws {
        let (w, window) = browser()
        w.pane.rows = [entry("cloud.mov", cloud: true)]
        w.pane.selection = [0]
        for flags: NSEvent.ModifierFlags in [.command, .option, .shift, .control] {
            XCTAssertFalse(window.handlePreviewSpace(try space(flags)))
        }
        w.dialog = .rename
        XCTAssertFalse(window.handlePreviewSpace(try space()))
        w.dialog = nil
        let editor = NSTextView()
        window.contentView?.addSubview(editor)
        XCTAssertTrue(window.makeFirstResponder(editor))
        XCTAssertFalse(window.handlePreviewSpace(try space()))
        XCTAssertFalse(window.handlePreviewSpace(try space(held: true)))
        let button = KeyboardButton()
        window.contentView?.addSubview(button)
        XCTAssertTrue(window.makeFirstResponder(button))
        XCTAssertFalse(window.handlePreviewSpace(try space()))
        XCTAssertNil(w.reader)
        window.makeFirstResponder(nil)
        XCTAssertTrue(window.handlePreviewSpace(try space()))
        XCTAssertEqual(w.reader?.item, w.pane.firstSelected)
        XCTAssertFalse(w.preview.hasItems)
    }

    @MainActor func testLosingKeyWindowCancelsPendingResultPreview() throws {
        let (w, window) = browser()
        let field = SearchInput(frame: .init(x: 0, y: 0, width: 250, height: 28))
        window.contentView?.addSubview(field)
        w.searchField = field
        field.begin()
        field.navigateResults()
        XCTAssertTrue(field.navigatingResults)
        window.resignKey()
        XCTAssertFalse(field.navigatingResults)
        XCTAssertFalse(window.handlePreviewSpace(try space()))
    }

    @MainActor func testSearchSpaceAfterArrowsWaitsForResultsAndPreservesTyping() async throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["Report A.md", "Report B.md"] { try Data().write(to: root.appendingPathComponent(name)) }
        let (w, window) = browser()
        let previous = w.preferences.previewDocuments
        defer { w.preferences.previewDocuments = previous }
        w.preferences.previewDocuments = true
        let field = SearchInput(frame: .init(x: 0, y: 0, width: 250, height: 28))
        window.contentView?.addSubview(field)
        w.searchField = field
        field.stringValue = "Report"
        field.begin()
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        w.pane.query = field.stringValue
        XCTAssertFalse(window.handlePreviewSpace(try space()))
        XCTAssertFalse(window.handlePreviewSpace(try space(held: true)))
        field.navigateResults()
        w.pane.moveResult(1)
        XCTAssertTrue(window.handlePreviewSpace(try space()))
        try await eventually { w.reader != nil }
        XCTAssertEqual(w.pane.selection, [1])
        XCTAssertEqual(w.reader?.item, try XCTUnwrap(w.pane.rows.dropFirst().first))
        XCTAssertEqual(w.pane.query, "Report")
        XCTAssertFalse(window.firstResponder === editor)
        XCTAssertFalse(field.navigatingResults)
    }

    @MainActor func testReaderStepsAcrossFormatsAndHandsOffOnlyLocalFiles() {
        let w = Workspace(root: root)
        let pane = w.pane
        // There is no visible window, so the shared system panel stays closed.
        for target in [entry("notes.rtf"), entry("movie.mov"), entry("Folder", folder: true), entry("unknown.zzz")] {
            pane.rows = [entry("doc.md"), entry("photo.png"), entry("cloud.mov", cloud: true), target]
            pane.selection = [0]
            let reader = ReadingSession(pane)
            w.reader = reader
            reader.step(1)
            XCTAssertTrue(w.reader === reader)
            XCTAssertEqual(reader.item, pane.rows[1])
            reader.step(1)
            XCTAssertTrue(w.reader === reader)
            XCTAssertEqual(reader.item, pane.rows[2])
            reader.step(1)
            XCTAssertNil(w.reader)
            XCTAssertEqual(pane.firstSelected, target)
            XCTAssertFalse(w.preview.hasItems)
        }
    }

    @MainActor func testSystemPreviewPreservesOrderAndSkipsCloudPlaceholdersOnSpace() {
        let (w, _) = browser()
        let rows = [
            entry("file.bin"), entry("placeholder", cloud: true), entry("Folder", folder: true), entry("a.mp3"),
        ]
        w.pane.rows = rows
        w.pane.selection = [0, 1, 2, 3]
        XCTAssertEqual(Preview.files(in: w.pane, localOnly: true), [rows[0].url, rows[2].url, rows[3].url])
        XCTAssertEqual(Preview.files(in: w.pane, localOnly: false), rows.map(\.url))
        w.pane.selection = [1]
        XCTAssertTrue(Preview.files(in: w.pane, localOnly: true).isEmpty)
        w.pane.selection = []
        XCTAssertEqual(Preview.files(in: w.pane, localOnly: false), [root])
    }
}

private final class KeyboardButton: NSButton {
    override var acceptsFirstResponder: Bool { true }
}
