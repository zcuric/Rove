import AppKit
import RoveCore
import XCTest

@testable import Rove

final class FileDropTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var source: URL { root.appendingPathComponent("Album", isDirectory: true) }
    var folder: URL { root.appendingPathComponent("SSD", isDirectory: true) }
    var sample: URL { source.appendingPathComponent("Šuma – live mix.m4a") }
    var target: URL { folder.appendingPathComponent(sample.lastPathComponent) }
    let bytes = Data([12, 45, 37, 52, 1, 0, 3, 0])

    override func setUpWithError() throws {
        for url in [source, folder] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        try bytes.write(to: sample)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    @MainActor private func opened() async throws -> Workspace {
        _ = NSApplication.shared
        let browser = Workspace(root: source)
        browser.pane.start()
        try await eventually { browser.pane.rows.count == 1 && !browser.pane.loading }
        browser.pane.selection = [0]
        return browser
    }

    @MainActor func testFilesDropOnInactiveTabAndUndoWithoutSwitching() async throws {
        let w = try await opened()
        defer { for pane in w.tabs.flatMap(\.panes) { pane.leave() } }
        let first = w.page
        w.newTab(folder)
        let other = w.page
        w.switchTab(first)
        let destination = FileDropDestination(tab: other)
        XCTAssertTrue(destination.accept([sample], in: w, operation: .copy))
        XCTAssertFalse(destination.accept([sample], in: w, operation: .copy))
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        XCTAssertEqual(try Data(contentsOf: sample), bytes)
        XCTAssertEqual(try Data(contentsOf: target), bytes)
        XCTAssertEqual(w.notice, "Copied 1 item to SSD")
        XCTAssertTrue(w.noticeOffersUndo)
        XCTAssertTrue(w.page === first)
        w.perform(.undo)
        try await eventually { w.activity == nil }
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        XCTAssertEqual(try Data(contentsOf: sample), bytes)
    }

    @MainActor func testPasteAfterSwitchingTabsUsesTheNewRootAndDoesNotOverwrite() async throws {
        let w = try await opened()
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            for pane in w.tabs.flatMap(\.panes) { pane.leave() }
        }
        try Data([18]).write(to: target)
        w.copy(false, to: board)
        XCTAssertEqual(w.library.files?.prompt, "1 item ready to copy")
        XCTAssertEqual(fileURLs(board)?.map(\.path), [sample.path])
        w.newTab(folder)
        w.paste(from: board)
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        XCTAssertNil(w.library.files)
        XCTAssertEqual(try Data(contentsOf: sample), bytes)
        XCTAssertEqual(try Data(contentsOf: target), Data([18]))
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("Šuma – live mix copy.m4a")), bytes)
    }

    @MainActor func testDropRejectsClosedTabOrChangedActiveSideOrMissingDestination() async throws {
        let w = try await opened()
        defer { for pane in w.tabs.flatMap(\.panes) { pane.leave() } }
        w.newTab(root)
        w.split(folder, stacked: true)
        let destination = FileDropDestination(tab: w.page)
        XCTAssertEqual(destination.folder.path, folder.path)
        w.activate(w.page.left)
        XCTAssertFalse(destination.accept([sample], in: w, operation: .copy))
        let left = FileDropDestination(tab: w.page)
        w.close(w.page)
        XCTAssertFalse(left.accept([sample], in: w, operation: .move))
        XCTAssertFalse(FileDropDestination(folder: root.appendingPathComponent(".Trash")).accepts(in: w))
        XCTAssertFalse(FileDropDestination(folder: folder).accept([], in: w, operation: .copy))
        XCTAssertEqual(try Data(contentsOf: sample), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    @MainActor func testPlainTextNeverReplaysTheOldFilesAndExplicitLegacyFilesPaste() async throws {
        let w = try await opened()
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            for pane in w.tabs.flatMap(\.panes) { pane.leave() }
        }
        w.copy(true, to: board)
        board.clearContents()
        board.setString(sample.path, forType: .string)
        w.paste(from: board, into: folder)
        XCTAssertNil(w.activity)
        XCTAssertNil(w.library.files)
        XCTAssertEqual(w.noticeIcon, "info.circle")
        board.clearContents()
        board.setPropertyList([sample.path], forType: .init("NSFilenamesPboardType"))
        w.paste(from: board, into: folder)
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        XCTAssertEqual(try Data(contentsOf: target), bytes)
        XCTAssertEqual(try Data(contentsOf: sample), bytes)
    }

    @MainActor func testNoOpMoveNeverOffersUndoForAnEarlierCopy() async throws {
        let w = try await opened()
        defer { for pane in w.tabs.flatMap(\.panes) { pane.leave() } }
        w.drop([sample], into: folder, move: false)
        try await eventually { w.activity == nil }
        XCTAssertEqual(try Data(contentsOf: target), bytes)
        let previous = try XCTUnwrap(w.undoTitle)
        w.drop([sample], into: source, move: true)
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        XCTAssertEqual(w.notice, "Already in this folder")
        XCTAssertFalse(w.noticeOffersUndo)
        XCTAssertEqual(w.undoTitle, previous)
        XCTAssertEqual(try Data(contentsOf: target), bytes)
        XCTAssertEqual(try Data(contentsOf: sample), bytes)
    }

    @MainActor func testPasteHereMustMatchTheClipboardVersionOnTheButton() async throws {
        let w = try await opened()
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            for pane in w.tabs.flatMap(\.panes) { pane.leave() }
        }
        w.copy(true, to: board)
        let prompt = try XCTUnwrap(w.library.files)
        XCTAssertTrue(prompt.cut)
        w.newTab(folder)
        board.clearContents()
        XCTAssertTrue(board.writeObjects([sample as NSURL]))
        w.paste(from: board, expecting: prompt.version)
        XCTAssertNil(w.activity)
        XCTAssertNil(w.library.files)
        XCTAssertTrue(w.notice?.contains("clipboard changed") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        w.paste(from: board)
        try await eventually { w.activity == nil }
        XCTAssertEqual(try Data(contentsOf: sample), bytes)
        XCTAssertEqual(try Data(contentsOf: target), bytes)
    }

    @MainActor func testOneForeignHostInvalidatesTheEntireTransfer() async throws {
        let w = try await opened()
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            for pane in w.tabs.flatMap(\.panes) { pane.leave() }
        }
        let foreign = try XCTUnwrap(URL(string: "file://elsewhere" + sample.path(percentEncoded: true)))
        XCTAssertFalse(foreign.isLocalFileReference)
        let invalid = try XCTUnwrap(URL(string: "file:///tmp/test%00extra"))
        XCTAssertFalse(invalid.isLocalFileReference)
        XCTAssertFalse(FileDropDestination(folder: folder).accept([sample, foreign], in: w, operation: .move))
        XCTAssertTrue(board.writeObjects([sample, foreign] as [NSURL]))
        XCTAssertNil(fileURLs(board))
        w.paste(move: true, from: board, into: folder)
        XCTAssertNil(w.activity)
        XCTAssertEqual(try Data(contentsOf: sample), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    @MainActor func testSlideshowDoesNotClaimShiftPInEitherLayout() {
        let p = Preferences.shared
        let initial = p.finderKeys
        defer { p.finderKeys = initial }
        for finder in [true, false] {
            p.finderKeys = finder
            for action in [Action.photos, .slideshow, .preview, .systemPreview] {
                let key = action.shortcut
                XCTAssertFalse(key.0.lowercased() == "p" && key.1.contains(.shift))
            }
            XCTAssertEqual(Action.slideshow.hint, "⌥⌘Y")
        }
    }
}
