import AppKit
import RoveCore
import XCTest

@testable import Rove

final class InteractionTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var child: URL { root.appendingPathComponent("Places", isDirectory: true) }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        for file in ["First.md", "Field.md", "First.txt", "Places/First.md", "Places/Other.txt"] {
            try Data(file.utf8).write(to: root.appendingPathComponent(file))
        }
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    @MainActor private func start() async throws -> Workspace {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        w.pane.start()
        try await eventually { !w.pane.loading && w.pane.rows.count == 4 }
        return w
    }

    @MainActor func testLoadingIndicatorCannotOutliveItsRequest() async throws {
        let w = try await start()
        let pane = w.pane
        defer { pane.leave() }
        pane.loading = true
        XCTAssertFalse(pane.progressVisible)
        pane.stop()
        try await Task.sleep(for: .milliseconds(210))
        XCTAssertFalse(pane.progressVisible)
        pane.loading = true
        try await eventually { pane.progressVisible }
        pane.stop()
        XCTAssertFalse(pane.progressVisible)
    }

    @MainActor func testPathTailAndMenusReflectCurrentPaneState() async throws {
        let w = try await start()
        let pane = w.pane
        defer { pane.leave() }
        XCTAssertEqual(pane.pathTail(1), [root])
        let paths = pane.pathTail(64)
        XCTAssertEqual(paths.first?.path, "/")
        XCTAssertEqual(paths.last, root)
        XCTAssertEqual(pane.pathTail(2), Array(paths.suffix(2)))
        let up = pane.pathMenu(.ancestors, in: w)
        XCTAssertEqual(up.items.map(\.title), paths.reversed().map(\.displayName))
        let orders = pane.pathMenu(.sort, in: w)
        XCTAssertNil(orders.item(withTitle: Order.relevance.rawValue))
        let columns = try XCTUnwrap(orders.item(withTitle: "Show Columns")?.submenu)
        XCTAssertEqual(columns.item(withTitle: "Name")?.isEnabled, false)
        XCTAssertEqual(columns.item(withTitle: "Name")?.state, .on)
        let active = try XCTUnwrap(orders.item(withTitle: pane.sort.rawValue))
        XCTAssertNotNil(active.image)
        let group = w.label(.group)
        XCTAssertEqual(pane.pathMenu(.more, in: w).item(withTitle: group)?.isEnabled, false)
        pane.selection = [0]
        XCTAssertEqual(pane.pathMenu(.more, in: w).item(withTitle: group)?.isEnabled, true)
        pane.query = "First"
        try await eventually { !pane.loading && pane.rows.count == 2 }
        let searching = pane.pathMenu(.sort, in: w)
        XCTAssertNotNil(searching.item(withTitle: Order.relevance.rawValue))
        let item = try XCTUnwrap(searching.item(withTitle: Order.created.rawValue) as? BlockItem)
        item.invoke()
        XCTAssertEqual(pane.sort, .created)
        pane.go(child)
        try await eventually { !pane.loading && pane.rows.count == 2 }
        XCTAssertEqual(pane.pathMenu(.ancestors, in: w).items.first?.title, child.lastPathComponent)
    }

    @MainActor func testSplitMenusKeepShortcutsAndTargetTheChosenPane() async throws {
        let w = try await start()
        let left = w.pane
        w.split(child, stacked: false)
        let right = try XCTUnwrap(w.page.right)
        right.start()
        let previous = (left.mode, right.mode)
        defer {
            right.leave()
            left.leave()
            right.mode = previous.1
            left.mode = previous.0
        }
        try await eventually { !right.loading && right.rows.count == 2 }
        right.activate()
        right.mode = .list
        let more = right.pathMenu(.more, in: w)
        let submenu = try XCTUnwrap(more.item(withTitle: "Sort and Columns")?.submenu)
        XCTAssertNotNil(submenu.item(withTitle: "Show Columns")?.submenu)
        XCTAssertEqual(more.item(withTitle: w.label(.list))?.state, .on)
        let views = right.pathMenu(.view(.list), in: w)
        XCTAssertEqual(views.numberOfItems, BrowserMode.allCases.count)
        XCTAssertEqual(views.item(withTitle: w.label(.list))?.state, .on)
        let columns = try XCTUnwrap(views.item(withTitle: w.label(.columnsView)) as? BlockItem)
        XCTAssertEqual(columns.keyEquivalent, "3")
        XCTAssertTrue(columns.keyEquivalentModifierMask.contains(.command))
        columns.invoke()
        XCTAssertEqual(right.mode, .columns)
        XCTAssertEqual(left.mode, previous.0)
        right.query = "First"
        XCTAssertEqual(right.mode, .columns)
        XCTAssertEqual(right.displayMode, .list)
        for menu in [right.pathMenu(.view(.list), in: w), right.pathMenu(.more, in: w)] {
            XCTAssertEqual(menu.item(withTitle: w.label(.list))?.state, .on)
            XCTAssertEqual(menu.item(withTitle: w.label(.columnsView))?.state, .off)
        }
        right.query = ""
        XCTAssertEqual(right.displayMode, .columns)
        XCTAssertEqual(right.pathMenu(.view(.columns), in: w).item(withTitle: w.label(.columnsView))?.state, .on)
    }

    @MainActor func testEscapeDismissesAssistantUnlessQuestionIsBeingComposed() async throws {
        let w = try await start()
        let rect = NSRect(x: -6000, y: -6000, width: 900, height: 580)
        let window = RoveWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.workspace = w
        defer {
            window.close()
            w.pane.leave()
        }
        let editor = NSTextView(frame: rect)
        window.contentView = editor
        XCTAssertTrue(window.makeFirstResponder(editor))
        let escape = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "\u{1B}",
                charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        w.inspect()
        XCTAssertTrue(w.browserCovered)
        editor.setMarkedText(
            "ni", selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.hasMarkedText())
        XCTAssertFalse(window.handlePaletteKey(escape))
        XCTAssertNotNil(w.assistant)
        editor.unmarkText()
        XCTAssertTrue(window.handlePaletteKey(escape))
        XCTAssertFalse(w.browserCovered)
        XCTAssertNil(w.assistant)
        XCTAssertFalse(window.handlePaletteKey(escape))
    }

    @MainActor func testSwitchingPaneOrTabClosesPendingFileResults() async throws {
        let w = try await start()
        let left = w.pane
        var opened = [left]
        defer { for pane in opened { pane.leave() } }
        let palette = w.palette
        palette.show(.command, query: "@Fi")
        XCTAssertTrue(palette.visible)
        w.split(child, stacked: true)
        let right = try XCTUnwrap(w.page.right)
        right.start()
        opened.append(right)
        XCTAssertFalse(palette.visible)
        palette.show(.quickOpen, query: "Fi")
        left.activate()
        XCTAssertFalse(palette.visible)
        XCTAssertNil(palette.picker)
        palette.show(.command, query: "@Fi")
        try await eventually { palette.results.count >= 2 }
        right.go(root)
        XCTAssertTrue(palette.visible)
        left.go(child)
        XCTAssertFalse(palette.visible)
        palette.show(.command, query: "@Other")
        try await eventually { palette.results.first?.title == "Other.txt" }
        w.newTab(root)
        opened.append(w.pane)
        XCTAssertFalse(palette.visible)
        XCTAssertEqual(left.root.path, child.path)
        XCTAssertEqual(w.pane.root.path, root.path)
    }

    @MainActor func testArrowsBeforeTheFirstCommandFileBatchStillPrecedeReturn() async throws {
        let matches = root.appendingPathComponent("Matches", isDirectory: true)
        for name in ["Plan A", "Plan B", "Plan C"] {
            try FileManager.default.createDirectory(
                at: matches.appendingPathComponent(name, isDirectory: true),
                withIntermediateDirectories: true)
        }
        let w = Workspace(root: matches)
        let p = w.pane
        let tabs = w.preferences.foldersInTabs
        w.preferences.foldersInTabs = false
        p.start()
        defer {
            p.leave()
            w.preferences.foldersInTabs = tabs
        }
        try await eventually { !p.loading && p.rows.count == 3 }
        let palette = w.palette
        palette.show(.command, query: "@Plan")
        try await eventually { palette.results.count == 3 }
        guard case .file(let expected) = palette.results[1].target else { return XCTFail("Missing second folder") }
        let text = NSTextView()
        let field = NSControl()
        for mode in [CommandPalette.Mode.quickOpen, .command] {
            palette.show(mode, query: mode == .command ? "@Plan" : "Plan")
            let picker = palette.picker
            XCTAssertTrue(palette.control(field, textView: text, doCommandBy: #selector(NSResponder.moveDown(_:))))
            XCTAssertTrue(palette.control(field, textView: text, doCommandBy: #selector(NSResponder.insertNewline(_:))))
            if let picker {
                XCTAssertEqual(picker.pendingMove, 1)
                XCTAssertNotNil(picker.pendingAction)
            }
            // Resigning key or clicking the editor clears both queued keys.
            palette.resumeEditing()
            try await eventually { palette.results.count == 3 && picker?.ready != false }
            XCTAssertNil(picker?.pendingAction)
            XCTAssertTrue(palette.visible)
            XCTAssertEqual(p.root.path, matches.path)
        }
        palette.filter("@Plan")
        XCTAssertTrue(palette.results.isEmpty)
        for command in [
            #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)),
            #selector(NSResponder.insertNewline(_:)),
        ] {
            XCTAssertTrue(palette.control(field, textView: text, doCommandBy: command))
        }
        try await eventually { !palette.visible }
        XCTAssertEqual(p.root.path, expected.id)
    }

    @MainActor func testRenamingAnOpenFolderDismissesPendingFileResults() async throws {
        let w = Workspace(root: child)
        let p = w.pane
        p.start()
        defer { p.leave() }
        try await eventually { !p.loading && p.rows.count == 2 }
        let change = try await FileOperations().execute(.apply(.rename([(child, "Renamed")])))
        let palette = w.palette
        palette.show(.command, query: "@First")
        XCTAssertTrue(palette.visible)
        _ = p.follow(change.relocations)
        XCTAssertEqual(p.root.lastPathComponent, "Renamed")
        XCTAssertFalse(palette.visible)
    }

    @MainActor func testPickerRefreshIncludesChangedFileIdentity() {
        let file = Entry(
            url: root.appendingPathComponent("First.app"), isDirectory: false, isLink: false, size: 5,
            modified: .distantPast)
        let next = Entry(url: file.url, isDirectory: false, isLink: false, size: 5, modified: .now)
        let other = Entry(
            url: child.appendingPathComponent("First.app"), isDirectory: false, isLink: false, size: 5,
            modified: .distantPast)
        func row(_ value: Entry) -> PaletteOption {
            PaletteOption(value.name, "doc", "", .file(value))
        }
        XCTAssertTrue(row(file).matchesRow(row(file)))
        XCTAssertFalse(row(file).matchesRow(row(next)))
        XCTAssertFalse(row(file).matchesRow(row(other)))
    }

    @MainActor func testSpaceAfterNavigationPreviewsPickerResultsButNeverTakesSpacesWhileEditing() async throws {
        let w = try await start()
        let rect = NSRect(x: -6000, y: -6000, width: 900, height: 580)
        let window = RoveWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.workspace = w
        w.paletteHost = try XCTUnwrap(window.contentView)
        window.orderBack(nil)
        let palette = w.palette
        defer {
            palette.dismiss()
            window.close()
            w.pane.leave()
        }
        let space = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
        for mode in [CommandPalette.Mode.quickOpen, .command] {
            palette.show(mode, query: mode == .command ? "@Fi" : "Fi")
            try await eventually { palette.results.count >= 2 && palette.picker?.ready != false }
            let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
            let original = editor.string
            if mode == .command {
                // Return to the same query and issue an arrow and Select
                // All before yielding the main thread to the lookup.
                palette.filter(original)
                XCTAssertTrue(palette.results.isEmpty)
                editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
                editor.selectAll(nil)
                let selected = editor.selectedRange()
                try await eventually { palette.results.count >= 2 && palette.selectedRow == 1 }
                XCTAssertEqual(editor.selectedRange(), selected)
                XCTAssertFalse(window.handlePaletteKey(space))
                editor.doCommand(by: #selector(NSResponder.moveRight(_:)))
            }
            XCTAssertFalse(window.handlePaletteKey(space))
            let toggle = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .control,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    characters: "/", charactersIgnoringModifiers: "/", isARepeat: false, keyCode: 44))
            XCTAssertTrue(window.handlePaletteKey(toggle))
            XCTAssertEqual(palette.previewEntry?.name, palette.results[palette.selectedRow].title)
            XCTAssertTrue(window.handlePaletteKey(toggle))
            XCTAssertNil(palette.previewEntry)
            editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
            XCTAssertTrue(window.handlePaletteKey(space))
            XCTAssertEqual(palette.previewEntry?.name, palette.results[palette.selectedRow].title)
            editor.doCommand(by: #selector(NSResponder.moveUp(_:)))
            XCTAssertEqual(palette.previewEntry?.name, palette.results[palette.selectedRow].title)
            XCTAssertTrue(window.handlePaletteKey(space))
            XCTAssertNil(palette.previewEntry)
            XCTAssertEqual(editor.string, original)
            editor.doCommand(by: #selector(NSResponder.moveLeft(_:)))
            XCTAssertFalse(window.handlePaletteKey(space))
            editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
            editor.selectAll(nil)
            XCTAssertFalse(window.handlePaletteKey(space))
            editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
            editor.setMarkedText(
                "ni", selectedRange: NSRange(location: 2, length: 0),
                replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertTrue(editor.hasMarkedText())
            XCTAssertFalse(window.handlePaletteKey(space))
            let placeholder = NSControl()
            let row = palette.selectedRow
            for command in [
                #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertNewline(_:)),
                #selector(NSResponder.cancelOperation(_:)),
            ] {
                XCTAssertFalse(palette.control(placeholder, textView: editor, doCommandBy: command))
            }
            XCTAssertEqual(row, palette.selectedRow)
            XCTAssertTrue(w.paletteVisible)
            editor.unmarkText()
            XCTAssertFalse(window.handlePaletteKey(space))
            palette.dismiss()

            // Keep the side preview open in Quick Open. Even when that
            // panel is empty, the user must be able to type a space.
            palette.show(mode, query: mode == .command ? "@Fi" : "Fi")
            try await eventually { palette.results.count >= 2 && palette.picker?.ready != false }
            let active = try XCTUnwrap(window.firstResponder as? NSTextView)
            active.doCommand(by: #selector(NSResponder.moveDown(_:)))
            XCTAssertTrue(window.handlePaletteKey(space))
            let missing = mode == .command ? "@NoSuchFile" : "NoSuchFile"
            active.insertText(missing, replacementRange: NSRange(location: 0, length: active.string.utf16.count))
            try await eventually { palette.results.isEmpty && palette.picker?.ready != false }
            active.doCommand(by: #selector(NSResponder.moveDown(_:)))
            XCTAssertFalse(window.handlePaletteKey(space))
            active.selectAll(nil)
            let range = active.selectedRange()
            XCTAssertEqual(range.length, missing.utf16.count)
            active.doCommand(by: #selector(NSResponder.moveDown(_:)))
            XCTAssertEqual(active.selectedRange(), range)
            XCTAssertFalse(window.handlePaletteKey(space))
            palette.dismiss()
        }
    }

    @MainActor func testSpaceFollowsFileRowsInMixedCommandsAndStopsAtACommand() async throws {
        let w = try await start()
        let rect = NSRect(x: -6000, y: -6000, width: 900, height: 580)
        let window = RoveWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.workspace = w
        w.paletteHost = try XCTUnwrap(window.contentView)
        window.orderBack(nil)
        let palette = w.palette
        defer {
            palette.dismiss()
            window.close()
            w.pane.leave()
        }
        let space = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
        palette.show(.command, query: "Fi")
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        func isFile(_ option: PaletteOption) -> Bool {
            if case .file = option.target { return true }
            return false
        }
        try await eventually { palette.results.filter { isFile($0) }.count >= 2 }
        let first = try XCTUnwrap(palette.results.firstIndex { isFile($0) })
        XCTAssertGreaterThan(first, 0)
        XCTAssertFalse(window.handlePaletteKey(space))
        for _ in 0..<first { editor.doCommand(by: #selector(NSResponder.moveDown(_:))) }
        XCTAssertEqual(palette.selectedRow, first)
        XCTAssertTrue(window.handlePaletteKey(space))
        XCTAssertEqual(palette.previewEntry?.name, palette.results[first].title)
        editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(palette.previewEntry?.name, palette.results[first + 1].title)
        editor.doCommand(by: #selector(NSResponder.moveUp(_:)))
        editor.doCommand(by: #selector(NSResponder.moveUp(_:)))
        XCTAssertNil(palette.previewEntry)
        XCTAssertFalse(window.handlePaletteKey(space))
        editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
        XCTAssertTrue(window.handlePaletteKey(space))
        editor.selectAll(nil)
        XCTAssertFalse(window.handlePaletteKey(space))
        editor.insertText(">New Folder", replacementRange: editor.selectedRange())
        XCTAssertNil(palette.previewEntry)
        XCTAssertFalse(window.handlePaletteKey(space))
        XCTAssertEqual(editor.string, ">New Folder")
    }

    @MainActor func testPathCompletionsLeaveSpaceInTheTextEditor() async throws {
        let w = try await start()
        let rect = NSRect(x: -6000, y: -6000, width: 900, height: 580)
        let window = RoveWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.workspace = w
        w.paletteHost = try XCTUnwrap(window.contentView)
        window.orderBack(nil)
        let palette = w.palette
        defer {
            palette.dismiss()
            window.close()
            w.pane.leave()
        }
        let space = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
        for mode in [CommandPalette.Mode.jump, .command] {
            palette.show(mode, query: "./")
            let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
            try await eventually { palette.results.count >= 2 }
            editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
            guard case .file(let hit) = palette.results[palette.selectedRow].target else {
                return XCTFail("Expected a folder completion")
            }
            XCTAssertTrue(hit.isDirectory)
            XCTAssertFalse(window.handlePaletteKey(space))
            XCTAssertNil(palette.previewEntry)
            editor.insertText(" ", replacementRange: editor.selectedRange())
            XCTAssertEqual(editor.string, "./ ")
            palette.dismiss()
        }
    }

    @MainActor func testPendingMixedArrowsPrecedeReturnAndCancelWithEditing() async throws {
        _ = NSApplication.shared
        let term = "tailwind665199"
        for name in [term + "1", term + "2"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        let w = Workspace(root: root)
        w.pane.start()
        try await eventually { !w.pane.loading && w.pane.rows.count == 6 }
        let rect = NSRect(x: -6000, y: -6000, width: 900, height: 580)
        let window = RoveWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.workspace = w
        w.paletteHost = try XCTUnwrap(window.contentView)
        window.orderBack(nil)
        let palette = w.palette
        defer {
            palette.dismiss()
            window.close()
            w.pane.leave()
        }
        palette.show(.command, query: term)
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        try await eventually { palette.results.count == 2 }
        guard case .file(let expected) = palette.results[1].target, expected.isDirectory else {
            return XCTFail("Expected two folder matches")
        }
        // Keep the main actor until all three keys have been handled.
        func typeBurst() {
            palette.filter(term)
            XCTAssertTrue(palette.results.isEmpty)
            editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        }
        typeBurst()
        palette.resumeEditing()
        try await eventually { palette.results.count == 2 }
        XCTAssertEqual(palette.selectedRow, 0)
        XCTAssertTrue(palette.visible)
        typeBurst()
        palette.filter(term + "1")
        try await eventually { palette.results.count == 1 }
        XCTAssertTrue(palette.visible)
        XCTAssertEqual(w.pane.root, root)

        typeBurst()
        try await eventually { w.pane.root.path == expected.url.path }
        XCTAssertFalse(palette.visible)
    }

    @MainActor func testFolderSearchLeavesCompositionAndEmptyResultsToTheEditor() async throws {
        let w = try await start()
        let window = RoveWindow(
            contentRect: .init(x: -6000, y: -6000, width: 900, height: 580), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.workspace = w
        w.window = window
        let field = SearchInput(frame: .init(x: 0, y: 0, width: 250, height: 28))
        window.contentView?.addSubview(field)
        w.searchField = field
        defer {
            window.close()
            w.pane.leave()
        }
        let coordinator = SearchField.Coordinator(w, .constant(false))
        field.stringValue = "NoSuchFile"
        w.pane.query = field.stringValue
        try await eventually { w.pane.rows.isEmpty && !w.pane.loading }
        field.begin()
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        let range = editor.selectedRange()
        XCTAssertGreaterThan(range.length, 0)
        XCTAssertTrue(coordinator.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:))))
        XCTAssertEqual(range, editor.selectedRange())
        XCTAssertFalse(field.navigatingResults)
        field.navigateResults()
        editor.setMarkedText(
            "ni", selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.hasMarkedText())
        for command in [
            #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertNewline(_:)),
            #selector(NSResponder.cancelOperation(_:)),
        ] {
            XCTAssertFalse(coordinator.control(field, textView: editor, doCommandBy: command))
        }
        editor.unmarkText()
        XCTAssertFalse(field.navigatingResults)
        XCTAssertEqual(w.pane.query, "NoSuchFile")
    }

    @MainActor func testReloadMatchesRequestedSelectionAndPreservesChangesDuringAnOrdinaryRefresh() async throws {
        let w = try await start()
        let p = w.pane
        defer { p.leave() }
        let targets = ["First.txt", "Field.md"].map { root.appendingPathComponent($0) }
        p.reload(invalidate: true, select: targets + [targets[1], root.appendingPathComponent("Unknown")])
        try await eventually { !p.loading }
        XCTAssertEqual(Set(p.selected.map(\.id)), Set(targets.map(\.path)))
        let row = try XCTUnwrap(p.rows.firstIndex(where: { $0.name == "First.md" }))
        p.reload(invalidate: true)
        p.selection = IndexSet(integer: row)
        try await eventually { !p.loading }
        XCTAssertEqual(p.selected.map(\.name), ["First.md"])
        p.reload(invalidate: true, select: [])
        try await eventually { !p.loading }
        XCTAssertTrue(p.selection.isEmpty)
    }

    @MainActor func testExpandedChildrenFollowTheRootSortAndHiddenPolicyOnFreshReads() async throws {
        for name in ["File 2", "File 10", ".hidden"] {
            try Data(name.utf8).write(to: child.appendingPathComponent(name))
        }
        let w = try await start()
        let p = w.pane
        defer { p.leave() }
        p.mode = .list
        let first = try XCTUnwrap(p.rows.firstIndex(where: { $0.id == self.child.path }))
        p.selection = IndexSet(integer: first)
        XCTAssertTrue(p.disclosureKey(right: true))
        try await eventually { !p.loading && p.rows.count == 8 }
        let ascending = try XCTUnwrap(p.visibleOutline?.children[child.path])
        XCTAssertEqual(ascending.map(\.name), ["File 2", "File 10", "First.md", "Other.txt"])
        let revision = p.revision
        p.changeSort(.name)
        try await eventually { p.revision != revision }
        p.reload(invalidate: true)
        try await eventually { !p.loading }
        XCTAssertEqual(p.visibleOutline?.children[child.path]?.map(\.name), Array(ascending.map(\.name).reversed()))
        p.hidden = true
        try await eventually { !p.loading && p.rows.count == 9 }
        XCTAssertTrue(p.visibleOutline?.children[child.path]?.contains(where: { $0.name == ".hidden" }) == true)
        p.query = "File 2"
        try await eventually { !p.loading && p.rows.isEmpty }
        XCTAssertFalse(p.recursive)
    }
}
