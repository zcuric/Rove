import AppKit
import SwiftUI
import XCTest

@testable import Rove

final class TagUndoTests: XCTestCase {
    @MainActor func testBrowserUndoAndRedoAfterClearingTagsLeaveTextUndoAlone() async throws {
        _ = NSApplication.shared
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fs.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fs.removeItem(at: root) }
        let file = root.appendingPathComponent("Note.md")
        try Data().write(to: file)
        try (file as NSURL).setResourceValue(["Sample"], forKey: .tagNamesKey)
        let w = Workspace(root: root)
        let window = RoveWindow(
            contentRect: NSRect(x: -6000, y: -6000, width: 900, height: 600), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        w.window = window
        window.workspace = w
        window.contentView = NSHostingView(rootView: FileList(pane: w.pane))
        window.orderBack(nil)
        w.pane.start()
        defer { w.pane.leave() }
        try await eventually { !w.pane.loading && w.pane.rows.count == 1 && w.pane.listView != nil }
        let table = try XCTUnwrap(w.pane.listView as? FileTable)
        w.pane.selection = IndexSet(integer: 0)
        try await eventually { table.selectedRow == 0 }
        XCTAssertTrue(window.makeFirstResponder(table))

        func key(_ text: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) throws -> Bool {
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                    context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
            return window.handlePaletteKey(event)
        }
        func names() throws -> [String] {
            try URL(fileURLWithPath: file.path).resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
        }

        XCTAssertTrue(window.firstResponder === table)
        XCTAssertTrue(w.pane.listView === table)
        XCTAssertTrue(w.enabled(.tags))
        XCTAssertFalse(w.terminalFocused)
        XCTAssertFalse(w.paletteVisible)
        XCTAssertEqual(w.pane.selected.map(\.id), [file.path])
        guard try key("0", 29, .control) else { return XCTFail("Ctrl-0 dropped while the table was focused") }
        try await eventually { w.enabled(.undo) }
        XCTAssertTrue(try names().isEmpty)
        let editor = NSTextView(frame: .init(x: 0, y: 0, width: 200, height: 60))
        table.addSubview(editor)
        XCTAssertTrue(window.makeFirstResponder(editor))
        XCTAssertFalse(try key("z", 6, .command))
        XCTAssertTrue(window.makeFirstResponder(table))
        XCTAssertTrue(try key("z", 6, .command))
        try await eventually { w.enabled(.redo) }
        XCTAssertEqual(try names(), ["Sample"])
        XCTAssertTrue(try key("Z", 6, [.command, .shift]))
        try await eventually { w.enabled(.undo) }
        XCTAssertTrue(try names().isEmpty)
        XCTAssertEqual(w.pane.selected.map(\.id), [file.path])
        XCTAssertNil(w.error)
    }
}
