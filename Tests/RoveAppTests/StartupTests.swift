import AppKit
import XCTest

@testable import Rove

final class StartupTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var child: URL { root.appendingPathComponent("Documents", isDirectory: true) }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        try Data("Ready".utf8).write(to: child.appendingPathComponent("First.md"))
    }
    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    @MainActor func testQuittingWithOnlySettingsCannotOverwriteTheLastBrowser() throws {
        let prefs = Preferences.shared
        let previous = prefs.startup
        let saved = ["layouts", "tab", "tabs", "recent"].map { ($0, defaults.object(forKey: $0)) }
        defer {
            prefs.startup = previous
            for (key, value) in saved { defaults.set(value, forKey: key) }
        }
        let w = Workspace(root: root)
        w.newTab(child)
        w.split(root, stacked: true)
        w.save()
        let layouts = try XCTUnwrap(defaults.data(forKey: "layouts"))
        prefs.startup = .home
        let app = RoveApp()
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        XCTAssertEqual(defaults.data(forKey: "layouts"), layouts)
        prefs.startup = .restore
        let reopened = Workspace(sharing: w.library)
        XCTAssertEqual(reopened.tabs.count, 2)
        XCTAssertTrue(reopened.tabs.last === reopened.page)
        XCTAssertEqual(reopened.page.left.root.path, child.path)
        XCTAssertEqual(reopened.page.right?.root.path, root.path)
        XCTAssertTrue(reopened.page.stacked)
    }

    @MainActor func testLaunchAndOnAppearShareOneListing() async throws {
        let w = Workspace(root: child)
        let pane = w.pane
        defer { pane.leave() }
        let delivery = SearchDelivery()
        pane.start(delivery: delivery)
        let initial = pane.revision
        pane.start()
        XCTAssertEqual(pane.revision, initial)
        try await eventually { !pane.loading && pane.rows.count == 1 }
        XCTAssertEqual(pane.rows.first?.name, "First.md")
        let revision = pane.revision
        delivery.deliverIfReady()
        pane.start()
        XCTAssertEqual(pane.revision, revision)
        XCTAssertFalse(pane.loading)
    }

    @MainActor func testParkedGalleryRestoresItsStageWithoutReloadingTheFolder() async throws {
        let w = Workspace(root: child)
        let pane = w.pane
        let mode = pane.mode
        defer {
            pane.leave()
            pane.mode = mode
        }
        pane.mode = .gallery
        pane.start()
        // The creation event for First.md can still be queued after the
        // initial scan. Exercise reuse only with no pending invalidation.
        try await eventually { pane.canKeepListing && pane.rows.count == 1 }
        pane.selection = [0]
        let revision = pane.revision
        w.suspendForReopen()
        XCTAssertTrue(pane.selection.isEmpty)
        pane.start()
        XCTAssertEqual(pane.revision, revision)
        XCTAssertFalse(pane.loading)
        XCTAssertEqual(pane.firstSelected?.name, "First.md")
    }

    @MainActor func testParkedGalleryChoosesTheNewStageAfterAnInvalidation() async throws {
        let w = Workspace(root: child)
        let pane = w.pane
        let mode = pane.mode
        defer {
            pane.leave()
            pane.mode = mode
        }
        pane.mode = .gallery
        pane.start()
        try await eventually { !pane.loading && pane.firstSelected?.name == "First.md" }
        w.suspendForReopen()
        try FileManager.default.moveItem(
            at: child.appendingPathComponent("First.md"), to: child.appendingPathComponent("Updated.md"))
        pane.refresh()
        pane.start()
        XCTAssertTrue(pane.selection.isEmpty)
        try await eventually { !pane.loading && pane.firstSelected?.name == "Updated.md" }
        XCTAssertEqual(pane.rows.count, 1)
    }

    @MainActor func testReopeningRestoresBothPanesAndRefreshesChangedRows() async throws {
        let w = Workspace(root: root)
        w.split(child, stacked: true)
        let left = w.page.left
        let right = try XCTUnwrap(w.page.right)
        defer { for pane in w.page.panes { pane.leave() } }
        left.start()
        right.start()
        try await eventually { !left.loading && !right.loading && right.rows.count == 1 }
        left.selection = [0]
        right.query = "First"
        try await eventually { right.firstSelected?.name == "First.md" && !right.loading }
        w.paneGuide = true
        w.page.consoleVisible = true
        w.suspendForReopen()
        XCTAssertFalse(w.paneGuide)
        XCTAssertFalse(w.page.consoleVisible)
        XCTAssertTrue(w.page.stacked)
        XCTAssertTrue(w.pane === right)
        XCTAssertTrue(right.query.isEmpty)
        for pane in [left, right] {
            XCTAssertFalse(pane.displayed)
            XCTAssertTrue(pane.selection.isEmpty)
            XCTAssertFalse(pane.loading)
        }
        try Data().write(to: root.appendingPathComponent("New.txt"))
        try Data().write(to: child.appendingPathComponent("Another.txt"))
        // Coalesced file events should not restart work in a closed window.
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(left.rows.count, 1)
        XCTAssertFalse(left.loading)
        for pane in w.page.panes { pane.start() }
        try await eventually { left.rows.count == 2 && right.rows.count == 2 }
        XCTAssertEqual(Set(left.rows.map(\.name)), ["Documents", "New.txt"])
        XCTAssertEqual(Set(right.rows.map(\.name)), ["First.md", "Another.txt"])
        XCTAssertFalse(right.searching)
    }

    @MainActor func testClosingDuringFirstScanDoesNotApplyAnOldResultOnReopen() async throws {
        let w = Workspace(root: child)
        let old = SearchDelivery()
        let p = w.pane
        defer { p.leave() }
        p.start(delivery: old)
        w.suspendForReopen()
        try Data().write(to: child.appendingPathComponent("New.md"))
        p.start()
        try await eventually { !p.loading && p.rows.count == 2 }
        old.deliverIfReady()
        XCTAssertEqual(Set(p.rows.map(\.name)), ["First.md", "New.md"])
    }

    @MainActor func testReopeningRetriesAStoppedFirstListingAndAStoppedRefresh() async throws {
        let w = Workspace(root: child)
        let p = w.pane
        defer { p.leave() }
        p.start()
        p.stop()
        XCTAssertFalse(p.loading)
        w.suspendForReopen()
        p.start()
        try await eventually { !p.loading && p.rows.count == 1 }
        XCTAssertEqual(p.rows.first?.name, "First.md")

        try Data().write(to: child.appendingPathComponent(".hidden"))
        p.hidden = true
        p.stop()
        p.leave()
        p.start()
        try await eventually { !p.loading && p.rows.count == 2 }
        XCTAssertEqual(Set(p.rows.map(\.name)), ["First.md", ".hidden"])
    }

    @MainActor func testPaletteAccessBeforePrimingAttachesOnlyOnce() async {
        _ = NSApplication.shared
        let w = Workspace(root: child)
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 580))
        w.paletteHost = host
        XCTAssertFalse(w.paletteVisible)
        XCTAssertTrue(host.subviews.isEmpty)
        let palette = w.palette
        XCTAssertTrue(palette.superview === host)
        XCTAssertEqual(palette.frame, host.bounds)
        XCTAssertTrue(palette === w.palette)
        XCTAssertEqual(host.subviews.count, 1)
        let newHost = NSView(frame: NSRect(x: 0, y: 0, width: 1300, height: 855))
        w.paletteHost = newHost
        XCTAssertTrue(host.subviews.isEmpty)
        XCTAssertTrue(palette.superview === newHost)
        XCTAssertEqual(palette.frame, newHost.bounds)
    }

    @MainActor func testPreparingPaletteLeavesSearchEditorAndSelectedTextAlone() throws {
        _ = NSApplication.shared
        let w = Workspace(root: child)
        let rect = NSRect(x: -6000, y: -6000, width: 900, height: 580)
        let window = RoveWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = try XCTUnwrap(window.contentView)
        let field = SearchInput(frame: NSRect(x: 0, y: 0, width: 240, height: 30))
        host.addSubview(field)
        w.searchField = field
        w.paletteHost = host
        window.orderBack(nil)
        defer { window.close() }
        field.stringValue = "Rove Č 📁"
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        let selection = NSRange(location: 5, length: 1)
        editor.setSelectedRange(selection)
        w.palette.prepare()
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(editor.string, "Rove Č 📁")
        XCTAssertEqual(editor.selectedRange(), selection)
        XCTAssertFalse(w.paletteVisible)
        w.palette.show(.command)
        XCTAssertTrue(w.paletteVisible)
        w.palette.dismiss()
        XCTAssertTrue(window.firstResponder === field.currentEditor())
        XCTAssertEqual(field.currentEditor()?.selectedRange, selection)
    }

    @MainActor func testSearchFieldRemovesRestoredButtonsAndDoesNotSaveQueries() throws {
        _ = NSApplication.shared
        let frame = NSRect(x: 0, y: 0, width: 215, height: 24)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let search = SearchInput(frame: frame)
        let cell = try XCTUnwrap(search.cell as? NSSearchFieldCell)
        cell.resetSearchButtonCell()
        cell.resetCancelButtonCell()
        window.contentView?.addSubview(search)
        XCTAssertTrue(search.window === window)
        XCTAssertNil(cell.searchButtonCell)
        XCTAssertNil(cell.cancelButtonCell)
        XCTAssertTrue(search.sendsSearchStringImmediately)
        XCTAssertFalse(search.sendsWholeSearchString)
        XCTAssertNil(search.recentsAutosaveName)
        XCTAssertEqual(search.maximumRecents, 0)
    }

    @MainActor func testNativeToolbarKeepsSearchAndFrameDuringCustomizationAndPreview() throws {
        _ = NSApplication.shared
        let w = Workspace(root: child)
        let prefs = w.preferences
        let saved = (prefs.showTools, prefs.toolbar)
        defer { (prefs.showTools, prefs.toolbar) = saved }
        prefs.showTools = true
        prefs.toolbar = Preferences.initialTools
        let frame = NSRect(x: 0, y: 0, width: 880, height: 540)
        let window = RoveWindow(
            contentRect: frame, styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.minSize = frame.size
        defer { window.close() }
        window.attach(w)
        let controller = try XCTUnwrap(window.browserToolbar)
        let bar = try XCTUnwrap(window.toolbar)
        let first = try XCTUnwrap(bar.items.first)
        let original = window.frame
        let host = try XCTUnwrap(first.view)
        XCTAssertFalse(host.mouseDownCanMoveWindow, "A tab drag must not move the browser window")

        func update(_ glass: Bool) {
            controller.update(.init(w, sidebar: 190, glass: glass))
        }
        func verify(_ expected: [Action], file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(bar.items.first === first, file: file, line: line)
            XCTAssertTrue(first.view === host, file: file, line: line)
            XCTAssertEqual(
                bar.items.dropFirst().map(\.itemIdentifier.rawValue), expected.map(\.rawValue), file: file, line: line)
            XCTAssertEqual(
                bar.items.dropFirst().compactMap { $0.menuFormRepresentation?.representedObject as? String },
                expected.map(\.rawValue), file: file, line: line)
            XCTAssertEqual(window.frame, original, file: file, line: line)
        }

        verify(Preferences.initialTools)
        let shelf = try XCTUnwrap(bar.items.first { $0.itemIdentifier.rawValue == Action.shelf.rawValue })
        prefs.place(.console, at: prefs.toolbar.count)
        prefs.place(.hidden, at: 1)
        update(false)
        verify([.split, .hidden, .shelf, .inspector, .console])
        XCTAssertTrue(bar.items.contains { $0 === shelf })
        XCTAssertTrue(bar.items.allSatisfy { !$0.isBordered })
        w.reader = ReadingSession(w.pane)
        update(false)
        if #available(macOS 15, *) { XCTAssertTrue(bar.items.allSatisfy(\.isHidden)) }
        prefs.hide(.shelf)
        update(false)
        w.reader = nil
        controller.resume()
        if #available(macOS 15, *) { XCTAssertTrue(bar.items.allSatisfy { !$0.isHidden }) }
        verify([.split, .hidden, .inspector, .console])
        prefs.showTools = false
        update(false)
        verify([])
        prefs.showTools = true
        prefs.toolbar = Preferences.initialTools
        update(WindowStyle.supported)
        verify(Preferences.initialTools)
        XCTAssertFalse(first.isBordered)
        if WindowStyle.supported { XCTAssertTrue(bar.items.dropFirst().allSatisfy(\.isBordered)) }
    }

    @MainActor func testToolbarLabelsDescribeWhatClickingWillDo() async {
        let w = Workspace(root: child)
        w.shelfVisible = false
        XCTAssertEqual(w.label(.shelf), "Show Transfer Shelf")
        w.shelfVisible = true
        XCTAssertEqual(w.label(.shelf), "Hide Transfer Shelf")
        XCTAssertEqual(w.label(.inspector), w.inspector ? "Hide Inspector" : "Show Inspector")
        XCTAssertEqual(w.label(.sidebar), w.sidebar ? "Hide Sidebar" : "Show Sidebar")
        XCTAssertEqual(w.label(.hidden), w.pane.hidden ? "Hide Hidden Files" : "Show Hidden Files")
    }
}
