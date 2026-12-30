import AppKit
import GhosttyTerminal
import RoveCore
import XCTest

@testable import Rove

/// Exercise the actual AppKit views. A correct index alone does not ensure
/// that the visible rows, keyboard focus and accessible table match it.
final class HistoryWindowTests: XCTestCase {
    @MainActor private func withLists(
        _ exercise: (Workspace, URL, RoveWindow) async throws -> Void
    ) async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ROVE_UI_FIXTURE"] != nil)
        _ = NSApplication.shared
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let child = root.appendingPathComponent("Album", isDirectory: true)
        try fm.createDirectory(at: child, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let payload = Data(count: 10)
        for i in 0..<71 {
            try payload.write(to: child.appendingPathComponent("Example-\(i).txt"))
        }
        try await writeLastFixtureFile(payload, to: child.appendingPathComponent("Example-71.txt"))
        let prefs = Preferences.shared
        let preload = prefs.preloadFolders
        let remember = prefs.rememberFolderViews
        prefs.preloadFolders = true
        prefs.rememberFolderViews = false
        let w = Workspace(root: root)
        let p = w.pane
        let oldColumns = p.columns
        let adaptive = p.adaptiveColumns
        let sizes = p.autoSize
        let inspector = w.inspector
        w.inspector = false
        p.mode = .list
        if p.hidden { p.hidden = false }
        p.columns = [.name, .size]
        p.adaptiveColumns = false
        p.autoSize = false
        let size = NSSize(width: 1050, height: 630)
        let window = RoveWindow(
            contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.attach(w)
        window.contentView = w.makeContent(size)
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
            p.leave()
            w.inspector = inspector
            p.columns = oldColumns
            p.adaptiveColumns = adaptive
            p.autoSize = sizes
            prefs.preloadFolders = preload
            prefs.rememberFolderViews = remember
        }
        try await eventually(5) {
            (p.listView as? FileTable)?.numberOfRows == 1 && p.canKeepListing
        }
        let parent = try XCTUnwrap(p.listView as? FileTable)
        parent.selectRowIndexes([0], byExtendingSelection: false)
        let item = try XCTUnwrap(p.firstSelected)
        XCTAssertEqual(item.id, child.path)
        let preview = await w.library.history.preview(item, pane: p)
        XCTAssertEqual(preview?.count, 72)
        XCTAssertEqual(w.library.history.count, 1)
        XCTAssertTrue(window.makeFirstResponder(parent))
        try await exercise(w, child, window)
    }

    @MainActor func testSearchTypingUsesTheActiveFieldEditorAndPreservesNativeCommands() async throws {
        try await withLists { w, _, window in
            @MainActor func key(
                _ text: String, _ code: UInt16 = 0, flags: NSEvent.ModifierFlags = [], repeating: Bool = false
            ) throws -> NSEvent {
                try XCTUnwrap(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: flags,
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: repeating,
                        keyCode: code))
            }
            let caret = NSRange(location: NSNotFound, length: 0)
            let search = try XCTUnwrap(w.searchField)
            search.begin()
            let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
            XCTAssertTrue(editor.delegate === search)
            let letter = try key("l", 37)
            XCTAssertFalse(SearchInput.interpretTyping(letter, in: editor))
            editor.insertText("A", replacementRange: caret)
            XCTAssertTrue(SearchInput.interpretTyping(letter, in: editor))
            XCTAssertEqual(w.pane.query, "Al")
            editor.setSelectedRange(NSRange(location: 1, length: 1))
            XCTAssertTrue(SearchInput.interpretTyping(try key("B", 11, flags: .shift), in: editor))
            XCTAssertEqual(editor.string, "AB")
            XCTAssertEqual(editor.selectedRange(), NSRange(location: 2, length: 0))
            for other in [
                try key("k", 40, flags: .command), try key("p", 35, flags: .control), try key("´", 14, flags: .option),
                try key("", 14), try key("\u{F701}", 125), try key("\r", 36), try key("\t", 48),
                try key("\u{7F}", 51), try key("a", repeating: true), try key("c\u{30C}", 8),
            ] {
                XCTAssertFalse(SearchInput.interpretTyping(other, in: editor))
            }
            XCTAssertEqual(w.pane.query, "AB")
            editor.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: caret)
            XCTAssertTrue(editor.hasMarkedText())
            XCTAssertFalse(SearchInput.interpretTyping(letter, in: editor))
            editor.insertText("č", replacementRange: caret)
            XCTAssertEqual(w.pane.query, "ABč")
            XCTAssertTrue(SearchInput.interpretTyping(try key(" ", 49), in: editor))
            XCTAssertEqual(w.pane.query, "ABč ")
            try await Task.sleep(for: .milliseconds(185))
            XCTAssertFalse(SearchInput.interpretTyping(letter, in: editor))
            w.palette.show(.quickOpen)
            let picker = try XCTUnwrap(window.firstResponder as? NSTextView)
            XCTAssertFalse(picker.delegate === search)
            XCTAssertFalse(SearchInput.interpretTyping(letter, in: picker))
            picker.insertText("A", replacementRange: caret)
            XCTAssertTrue(SearchInput.interpretTyping(letter, in: picker))
            XCTAssertEqual(picker.string, "Al")
            XCTAssertEqual(w.pane.query, "ABč ")
            w.palette.dismiss()
            XCTAssertTrue(window.firstResponder === search.currentEditor())
            XCTAssertFalse(SearchInput.interpretTyping(letter, in: editor))
        }
    }

    @MainActor func testWindowUpdateCanDeliverAFinishedSearchBeforeTheNextMainQueueTurn() async throws {
        try await withLists { _, _, window in
            let result = SearchDelivery()
            window.pendingSearch = result
            window.update()
            var applied = 0
            result.post { applied += 1 }
            XCTAssertEqual(applied, 0)
            window.update()
            XCTAssertEqual(applied, 1)
            window.update()
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
            XCTAssertEqual(applied, 1)
        }
    }

    @MainActor func testSwitchingPanesFromAControlMovesListFocusWithoutChangingSelections() async throws {
        try await withLists { w, child, window in
            let parent = w.pane
            w.split(child, stacked: true)
            let other = w.pane
            defer { other.leave() }
            try await eventually(5) { other.listView != nil && !other.loading }
            let left = try XCTUnwrap(parent.listView as? FileTable)
            let right = try XCTUnwrap(other.listView as? FileTable)
            parent.activate()
            XCTAssertTrue(window.makeFirstResponder(left))
            let selection = parent.selection
            other.activate()
            XCTAssertTrue(window.firstResponder === right)
            XCTAssertTrue(w.pane === other)
            XCTAssertEqual(parent.selection, selection)
            parent.activate()
            XCTAssertTrue(window.firstResponder === left)
            XCTAssertEqual(parent.selection, selection)
            let editable = SearchInput(frame: NSRect(x: 0, y: 0, width: 180, height: 24))
            window.contentView?.addSubview(editable)
            editable.begin()
            let editor = try XCTUnwrap(editable.currentEditor())
            other.activate()
            XCTAssertTrue(window.firstResponder === editor)
        }
    }

    @MainActor func testHiddenFilesInStackedPanesAndAfterSwapping() async throws {
        try await withLists { w, child, window in
            let stored = defaults.object(forKey: "hidden")
            defer { defaults.set(stored, forKey: "hidden") }
            let upper = w.pane
            try Data(count: 12).write(to: upper.root.appendingPathComponent(".localized"))
            try Data(count: 34).write(to: child.appendingPathComponent(".DS_Store"))
            let flagged = child.appendingPathComponent("Invisible")
            try Data(count: 56).write(to: flagged)
            XCTAssertEqual(chflags(flagged.path, UInt32(UF_HIDDEN)), 0)
            w.split(child, stacked: true)
            let lower = w.pane
            defer { lower.leave() }
            if lower.hidden { lower.hidden = false }
            try await eventually(5) { lower.rows.count == 72 && !lower.loading }
            w.toggleHidden()
            try await eventually(5) {
                upper.rows.count == 2 && lower.rows.count == 74
                    && (lower.listView as? FileTable)?.numberOfRows == 74
            }
            XCTAssertEqual(upper.rows.filter(\.isHidden).map(\.name), [".localized"])
            XCTAssertEqual(Set(lower.rows.filter(\.isHidden).map(\.name)), [".DS_Store", "Invisible"])
            for pass in 0..<2 {
                if pass == 1 {
                    w.swapPanes()
                    try await eventually(5) {
                        guard let top = lower.listView, let bottom = upper.listView else { return false }
                        let topY = top.convert(top.visibleRect, to: nil).midY
                        return topY > bottom.convert(bottom.visibleRect, to: nil).midY
                    }
                    XCTAssertTrue(upper.displayed && lower.displayed)
                }
                for (pane, filename) in [(upper, ".localized"), (lower, ".DS_Store"), (lower, "Invisible")] {
                    let row = try XCTUnwrap(pane.rows.firstIndex { $0.name == filename })
                    let table = try XCTUnwrap(pane.listView as? FileTable)
                    table.selectRowIndexes([row], byExtendingSelection: false)
                    table.scrollRowToVisible(row)
                    window.contentView?.layoutSubtreeIfNeeded()
                    XCTAssertEqual(table.selectedRow, row)
                    XCTAssertTrue(table.canDrawSubviewsIntoLayer)
                    for column in table.tableColumns.indices {
                        let cell = try XCTUnwrap(table.view(atColumn: column, row: row, makeIfNecessary: true))
                        XCTAssertEqual(cell.alphaValue, 1)
                        XCTAssertFalse(cell.isHidden)
                        if let name = cell as? NameCell { XCTAssertEqual(name.name.stringValue, pane.rows[row].name) }
                    }
                }
            }
            w.toggleHidden()
            try await eventually(5) { upper.rows.count == 1 && lower.rows.count == 72 }
        }
    }

    @MainActor func testJoiningLiveTabsAndSeparatingAfterSwapKeepsTheActiveNativeSelection() async throws {
        try await withLists { w, child, window in
            let parent = w.page
            let left = parent.left
            w.newTab(child)
            let files = w.page
            let right = files.left
            defer { right.leave() }
            try await eventually(5) {
                (right.listView as? FileTable)?.numberOfRows == 72 && !right.loading
            }
            let initial = try XCTUnwrap(right.listView as? FileTable)
            initial.selectRowIndexes([34, 47], byExtendingSelection: false)
            w.switchTab(parent)
            try await eventually(5) { !right.displayed && left.displayed && left.listView?.window === window }
            XCTAssertTrue(w.joinTabs(parent, files))
            try await eventually(5) {
                window.contentView?.layoutSubtreeIfNeeded()
                return right.displayed && left.displayed && (right.listView as? FileTable)?.numberOfRows == 72
                    && window.firstResponder === right.listView
            }
            let table = try XCTUnwrap(right.listView as? FileTable)
            XCTAssertEqual(table.selectedRowIndexes, [34, 47])
            XCTAssertEqual((left.listView as? FileTable)?.selectedRowIndexes, [0])
            w.setSplit(parent, stacked: true)
            w.swapPanes()
            try await eventually(5) { parent.stacked && parent.left === right && window.firstResponder === table }
            w.separateTabs(parent)
            try await eventually(5) {
                window.contentView?.layoutSubtreeIfNeeded()
                return !left.displayed && right.displayed && window.firstResponder === right.listView
            }
            XCTAssertTrue(right.listView === table)
            XCTAssertEqual(table.selectedRowIndexes, [34, 47])
            XCTAssertTrue(w.pane === right)
            XCTAssertEqual(left.firstSelected?.id, child.path)
        }
    }

    @MainActor func testLiveTerminalsFollowTheirPanesAcrossTabAndWindowMoves() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ROVE_GHOSTTY_PROBE"] == "1")
        try await withLists { w, child, source in
            @MainActor func start(_ label: String) async throws -> TerminalSession {
                w.launch(
                    TerminalLaunch(
                        title: label, folder: w.pane.root, executable: "/bin/sh",
                        arguments: ["-c", #"printf 'ready\n'; read x; printf 'received: %s\n' "$x""#],
                        path: "/bin:/usr/bin"))
                let session = try XCTUnwrap(w.page.session)
                try await eventually(5) { session.screenText?.contains("ready") == true }
                return session
            }
            let parent = w.page
            let first = try await start("Parent")
            defer { first.terminate() }
            w.newTab(child)
            let files = w.page
            let second = try await start("Files")
            defer { second.terminate() }
            w.switchTab(parent)
            XCTAssertTrue(w.joinTabs(parent, files))
            try await eventually(5) { w.page.session === second && !second.view.isHidden && first.view.isHidden }
            XCTAssertTrue(first.running && second.running)
            w.swapPanes()
            w.separateTabs(parent)
            try await eventually(5) { w.page.session === second && parent.session === first }
            let other = Workspace(root: child, sharing: w.library)
            XCTAssertTrue(w.moveTab(w.page, toWindow: other, replacingPlaceholder: true))
            let size = source.frame.size
            let target = RoveWindow(
                contentRect: .init(origin: .init(x: -6000, y: -6000), size: size),
                styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            target.isReleasedWhenClosed = false
            target.attach(other)
            target.contentView = other.makeContent(size)
            target.orderBack(nil)
            defer {
                target.orderOut(nil)
                target.contentView = nil
                other.pane.leave()
            }
            try await eventually(5) {
                first.view.window === source && second.view.window === target
                    && !first.view.isHidden && !second.view.isHidden
            }
            XCTAssertTrue(first.running && second.running)
            XCTAssertTrue(first.view.paste(text: "first tab"))
            _ = first.view.sendKey(TerminalKeyPress(.enter))
            XCTAssertTrue(second.view.paste(text: "second tab"))
            _ = second.view.sendKey(TerminalKeyPress(.enter))
            try await eventually(5) {
                first.screenText?.contains("received: first tab") == true
                    && second.screenText?.contains("received: second tab") == true
            }
            XCTAssertFalse(first.screenText?.contains("second tab") == true)
            XCTAssertFalse(second.screenText?.contains("first tab") == true)
        }
    }

    @MainActor func testMovingAnActiveSplitToAnotherWindowReattachesBothBrowsers() async throws {
        try await withLists { w, child, source in
            w.newTab()
            let tab = w.page
            w.split(child, stacked: true)
            let first = tab.left
            let second = try XCTUnwrap(tab.right)
            try await eventually(5) {
                first.listView?.window === source && second.listView?.window === source && second.rows.count == 72
            }
            let table = try XCTUnwrap(second.listView as? FileTable)
            table.selectRowIndexes([31], byExtendingSelection: false)
            let next = Workspace(root: child, sharing: w.library)
            XCTAssertTrue(w.moveTab(tab, toWindow: next, replacingPlaceholder: true))
            let size = source.frame.size
            let window = RoveWindow(
                contentRect: .init(origin: .init(x: -6000, y: -6000), size: size),
                styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.attach(next)
            _ = next.startVisiblePanes()
            window.contentView = next.makeContent(size)
            window.orderBack(nil)
            defer {
                window.orderOut(nil)
                window.contentView = nil
                first.leave()
                second.leave()
            }
            try await eventually(5) {
                window.contentView?.layoutSubtreeIfNeeded()
                source.contentView?.layoutSubtreeIfNeeded()
                return w.pane.listView?.window === source && first.listView?.window === window
                    && second.listView?.window === window && !second.loading
            }
            XCTAssertTrue(first.displayed && second.displayed && w.pane.displayed)
            XCTAssertTrue(next.page === tab && next.page.stacked && next.pane === second)
            XCTAssertEqual((second.listView as? FileTable)?.selectedRowIndexes, [31])
            second.refresh()
            try await eventually(5) { !second.loading && second.rows.count == 72 }
            XCTAssertEqual(second.selection, [31])
        }
    }

    @MainActor func testZoomKeepsTheNativeTablesAndTheirScrollPositions() async throws {
        try await withLists { w, child, window in
            let first = w.pane
            first.go(child)
            try await eventually { !first.loading && first.rows.count == 72 }
            w.split(child, stacked: false)
            let second = w.pane
            defer { second.leave() }
            try await eventually(5) {
                window.contentView?.layoutSubtreeIfNeeded()
                return (second.listView as? FileTable)?.numberOfRows == 72
            }
            let left = try XCTUnwrap(first.listView as? FileTable)
            let right = try XCTUnwrap(second.listView as? FileTable)
            let leftClip = try XCTUnwrap(left.enclosingScrollView?.contentView)
            let rightClip = try XCTUnwrap(right.enclosingScrollView?.contentView)
            left.selectRowIndexes([34], byExtendingSelection: false)
            right.selectRowIndexes([47], byExtendingSelection: false)
            left.scrollRowToVisible(34)
            right.scrollRowToVisible(47)
            let before = rightClip.bounds.width
            let leftY = leftClip.bounds.minY
            let rightY = rightClip.bounds.minY
            XCTAssertGreaterThan(leftY, 0)
            XCTAssertGreaterThan(rightY, 0)
            w.perform(.zoomPane)
            try await eventually(5) {
                window.contentView?.layoutSubtreeIfNeeded()
                return rightClip.bounds.width > before + 100 && window.firstResponder === right
            }
            XCTAssertTrue(first.listView === left)
            XCTAssertTrue(second.listView === right)
            XCTAssertTrue(first.displayed && second.displayed)
            w.perform(.zoomPane)
            try await eventually(5) {
                window.contentView?.layoutSubtreeIfNeeded()
                return abs(rightClip.bounds.width - before) <= 1 && window.firstResponder === right
            }
            XCTAssertTrue(first.listView === left)
            XCTAssertTrue(second.listView === right)
            XCTAssertEqual(leftClip.bounds.minY, leftY, accuracy: 1)
            XCTAssertEqual(rightClip.bounds.minY, rightY, accuracy: 1)
            XCTAssertEqual(first.selection, [34])
            XCTAssertEqual(second.selection, [47])
        }
    }

    @MainActor func testEscapeReturnsToTheBrowsedSelectionInAllViews() async throws {
        try await withLists { w, child, window in
            let p = w.pane
            defer { p.mode = .list }
            p.go(child)
            try await eventually { !p.loading && p.rows.count == 72 }
            let row = 68
            let original = p.rows[row]
            let target = p.rows[1]
            let search = try XCTUnwrap(w.searchField)
            for mode in BrowserMode.allCases {
                p.mode = mode
                p.selection = [row]
                p.reveal &+= 1
                @MainActor func originalHasFocus() -> Bool {
                    window.contentView?.layoutSubtreeIfNeeded()
                    guard let view = p.listView as? FileSelectionView, view.showsSelection(of: p),
                        p.firstSelected?.id == original.id, view.window === window, window.firstResponder === view
                    else { return false }
                    if let table = view as? FileTable {
                        guard mode == .list || mode == .columns else { return false }
                        return table.visibleRect.contains(table.rect(ofRow: row))
                    }
                    guard mode == .gallery || mode == .grid, let grid = view as? NSCollectionView,
                        let frame = grid.item(at: IndexPath(item: row, section: 0))?.view.frame
                    else { return false }
                    return grid.visibleRect.contains(frame)
                }
                // An immediate second search in the same event would race
                // the pane's deferred first-responder update.
                try await eventually(5) { originalHasFocus() }
                for filter in [true, false] {
                    search.begin()
                    let editor = try XCTUnwrap(search.currentEditor() as? NSTextView)
                    if filter {
                        editor.insertText(target.name, replacementRange: NSRange(location: NSNotFound, length: 0))
                        try await eventually(5) { !p.loading && p.searching && p.firstSelected?.id == target.id }
                    }
                    editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
                    try await eventually(5) { !p.searching && !p.loading && originalHasFocus() }
                    XCTAssertEqual(p.displayMode, mode)
                }
            }
        }
    }

    @MainActor func testSplitTransfersRequireTheVisibleSelectionAndListing() async throws {
        try await withLists { w, child, window in
            let p = w.pane
            defer { p.mode = .list }
            p.go(child)
            try await eventually { !p.loading && p.rows.count == 72 }
            w.split(child.deletingLastPathComponent(), stacked: false)
            w.activate(p)
            let other = try XCTUnwrap(w.page.other)
            try await eventually { !other.loading && other.listView != nil }
            for mode in BrowserMode.allCases {
                p.mode = mode
                p.selection = [1]
                try await eventually(5) {
                    window.contentView?.layoutSubtreeIfNeeded()
                    let isTable = mode == .list || mode == .columns
                    guard isTable == (p.listView is NSTableView), let view = p.listView as? FileSelectionView else {
                        return false
                    }
                    return view.showsSelection(of: p) && view.window === window
                }
                let view = try XCTUnwrap(p.listView as? FileSelectionView)
                // No run loop turn between publication and a keyboard event.
                p.selection = [2]
                XCTAssertFalse(view.showsSelection(of: p))
                w.sendToOther(move: true)
                XCTAssertNil(w.activity)
                p.selection = [1]
                XCTAssertTrue(view.showsSelection(of: p))
                p.revision &+= 1
                XCTAssertFalse(view.showsSelection(of: p))
                w.sendToOther(move: false)
                XCTAssertNil(w.activity)
                try await eventually(5) { view.showsSelection(of: p) }
            }
        }
    }

    @MainActor func testRevealingHiddenRowsKeepsTheVisibleSelectionInView() async throws {
        try await withLists { w, child, window in
            let p = w.pane
            defer { p.mode = .list }
            for i in 0..<48 {
                try Data().write(to: child.appendingPathComponent(".before-\(i)"))
            }
            p.go(child)
            try await eventually(5) { p.rows.count == 72 && !p.loading }
            p.selection = [0]
            let selected = try XCTUnwrap(p.firstSelected?.id)
            @MainActor func isVisible(_ index: Int, mode: BrowserMode) -> Bool {
                window.contentView?.layoutSubtreeIfNeeded()
                if mode == .list, let table = p.listView as? NSTableView {
                    return table.selectedRow == index && table.visibleRect.contains(table.rect(ofRow: index))
                }
                guard mode != .list, let view = p.listView as? NSCollectionView,
                    (view.collectionViewLayout is NSCollectionViewFlowLayout) == (mode == .grid),
                    let frame = view.collectionViewLayout?.layoutAttributesForItem(
                        at: IndexPath(item: index, section: 0))?.frame
                else { return false }
                return view.selectionIndexes.contains(index) && view.visibleRect.contains(frame)
            }
            for mode in [BrowserMode.gallery, .grid, .list] {
                p.mode = mode
                p.reveal &+= 1
                try await eventually(5) { isVisible(0, mode: mode) }
                for show in [true, false] {
                    p.hidden = show
                    try await eventually(5) { !p.loading && p.rows.count == (show ? 120 : 72) }
                    XCTAssertEqual(p.firstSelected?.id, selected)
                    let row = try XCTUnwrap(p.selection.first)
                    XCTAssertEqual(row, show ? 48 : 0)
                    try await eventually(5) {
                        if let table = p.listView as? NSTableView { return table.numberOfRows == p.rows.count }
                        return (p.listView as? NSCollectionView)?.numberOfItems(inSection: 0) == p.rows.count
                    }
                    try await eventually(5) { isVisible(row, mode: mode) }
                }
            }
            let list = try XCTUnwrap(p.listView as? NSTableView)
            list.scrollRowToVisible(71)
            XCTAssertFalse(isVisible(0, mode: .list))
            let token = p.reveal
            p.hidden = true
            try await eventually(5) { !p.loading && p.selection.first == 48 }
            XCTAssertEqual(p.reveal, token, "A user who scrolled away should not jump back to the selection")
        }
    }

    @MainActor func testClickDuringRefreshIsAcceptedOnlyForTheSameFile() async throws {
        try await withLists { w, child, _ in
            let p = w.pane
            let table = try XCTUnwrap(p.listView as? FileTable)
            table.deselectAll(nil)
            p.revision &+= 1
            table.selectRowIndexes([0], byExtendingSelection: false)
            XCTAssertEqual(p.firstSelected?.id, child.path)
            p.selection = []
            table.deselectAll(nil)
            let original = p.rows
            p.rows = [
                Entry(
                    url: child.appendingPathComponent("Unrelated"), isDirectory: false,
                    isLink: false, size: 0, modified: .now)
            ]
            p.revision &+= 1
            table.selectRowIndexes([0], byExtendingSelection: false)
            XCTAssertTrue(p.selection.isEmpty)
            p.rows = original
        }
    }

    @MainActor func testOpeningFromAnEmptyListKeepsRowsScrollAndKeyboardInSync() async throws {
        try await withLists { w, child, window in
            let p = w.pane
            let table = try XCTUnwrap(p.listView as? FileTable)
            let page = try XCTUnwrap(table.enclosingScrollView as? FileList.Page)
            let entry = try XCTUnwrap(p.firstSelected)
            let history = w.library.history
            history.purge()
            let gate = SuspendedFolderRead()
            defer { gate.resume() }
            let preview = Task {
                await history.preview(entry, pane: p) { index, url, hidden, limit, order in
                    let result = try index.preparePreview(url, hidden: hidden, limit: limit, nameOrder: order)
                    await gate.wait(index)
                    return result
                }
            }
            try await eventually { gate.index != nil }
            p.go(child)
            preview.cancel()
            try await eventually { p.loading && table.numberOfRows == 0 && page.owner.canSwitch }
            gate.resume()
            _ = await preview.value
            try await eventually { !p.loading && table.numberOfRows == 72 && page.owner.canSwitch }
            XCTAssertTrue(gate.index === p.index)
            XCTAssertTrue(window.firstResponder === table)
            XCTAssertTrue(table.selectedRowIndexes.isEmpty)
            XCTAssertEqual(page.owner.reset, p.scrollReset)
            for row in [0, 71] {
                table.scrollRowToVisible(row)
                table.layoutSubtreeIfNeeded()
                let cell = try XCTUnwrap(table.view(atColumn: 0, row: row, makeIfNecessary: false) as? NameCell)
                XCTAssertEqual(cell.name.stringValue, p.rows[row].name)
                XCTAssertEqual(cell.accessibilityValue() as? String, p.rows[row].name)
            }
            table.selectRowIndexes([71], byExtendingSelection: false)
            XCTAssertEqual(p.selection, [71])
            p.up()
            try await eventually { !p.loading && p.firstSelected?.id == child.path }
            let target = child.appendingPathComponent("Example-53.txt")
            history.purge()
            p.go(child, select: [target])
            try await eventually { !p.loading && p.firstSelected?.id == target.path }
            let current = try XCTUnwrap(p.listView as? FileTable)
            let selected = try XCTUnwrap(p.selection.first)
            XCTAssertEqual(current.selectedRow, selected)
            XCTAssertTrue(current.visibleRect.contains(current.rect(ofRow: selected)))
        }
    }

    @MainActor func testReturnRestoresLiveRowsFocusAndUpdatedSizes() async throws {
        try await withLists { w, child, window in
            let p = w.pane
            let parent = try XCTUnwrap(p.listView as? FileTable)
            let page = try XCTUnwrap(parent.enclosingScrollView as? FileList.Page)
            let host = try XCTUnwrap(page.superview as? FileList.Host)
            let cell = try XCTUnwrap(parent.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NameCell)
            XCTAssertEqual(cell.name.stringValue, "Album")
            let detail = try XCTUnwrap(parent.view(atColumn: 1, row: 0, makeIfNecessary: true) as? DetailCell)
            XCTAssertEqual(detail.accessibilityValue() as? String, "—")
            p.go(child)
            let contents = try XCTUnwrap(p.listView as? FileTable)
            XCTAssertFalse(contents === parent)
            XCTAssertTrue(window.firstResponder === contents)
            XCTAssertEqual(contents.numberOfRows, 72)
            XCTAssertEqual(host.subviews.count, 2)
            XCTAssertFalse(parent.acceptsFirstResponder)
            XCTAssertNil(page.hitTest(NSPoint(x: 50, y: 80)))
            XCTAssertTrue(host.accessibilityChildren()?.first as? NSView === contents.enclosingScrollView)
            XCTAssertEqual(host.accessibilityChildren()?.count, 1)
            let meter = w.sizes.meter(for: child)
            await meter.update()
            XCTAssertEqual(meter.result?.bytes, 720)
            contents.selectRowIndexes([71], byExtendingSelection: false)
            contents.scrollRowToVisible(71)
            XCTAssertEqual(p.selection, [71])
            XCTAssertGreaterThan(contents.visibleRect.minY, 0)
            for _ in 0..<4 {
                p.up()
                XCTAssertTrue(p.listView === parent)
                XCTAssertTrue(window.firstResponder === parent)
                XCTAssertEqual(parent.selectedRowIndexes, [0])
                XCTAssertEqual(p.firstSelected?.id, child.path)
                XCTAssertTrue(parent.view(atColumn: 0, row: 0, makeIfNecessary: false) === cell)
                XCTAssertEqual(detail.accessibilityValue() as? String, fileSize(720))
                XCTAssertTrue(host.accessibilityChildrenInNavigationOrder()?.first as? NSView === page)
                XCTAssertTrue(
                    host.hitTest(NSPoint(x: host.frame.midX, y: host.frame.midY))?.isDescendant(of: page) == true)
                p.go(child)
                XCTAssertTrue(p.listView === contents)
                XCTAssertTrue(window.firstResponder === contents)
                XCTAssertTrue(contents.selectedRowIndexes.isEmpty)
                XCTAssertLessThanOrEqual(contents.visibleRect.minY, 0)
            }
            XCTAssertEqual(host.subviews.count, 2)
            w.library.history.purge()
            XCTAssertTrue(page.owner.rows.isEmpty)
            p.editedQuery("Example-61")
            try await eventually { !p.loading && contents.numberOfRows == 1 }
            XCTAssertEqual(p.firstSelected?.name, "Example-61.txt")
            XCTAssertEqual(contents.selectedRowIndexes, [0])
        }
    }

    @MainActor func testInactivePageDoesNotOverrideEditsOrColumnSettings() async throws {
        try await withLists { w, child, window in
            let p = w.pane
            let parent = try XCTUnwrap(p.listView as? FileTable)
            p.go(child)
            let contents = try XCTUnwrap(p.listView as? FileTable)
            XCTAssertFalse(contents === parent)
            p.toggleColumn(.created)
            window.setContentSize(NSSize(width: 936, height: 610))
            try await eventually { contents.tableColumns.map(\.field) == [.name, .size, .created] }
            p.up()
            XCTAssertTrue(p.listView === parent)
            XCTAssertEqual(parent.tableColumns.map(\.field), [.name, .size, .created])
            let newFile = child.appendingPathComponent("A new file.md")
            try Data(count: 257).write(to: newFile)
            try await eventually(5) { w.library.history.count == 0 }
            p.go(child)
            try await eventually {
                p.canKeepListing && p.rows.count == 73 && (p.listView as? FileTable)?.numberOfRows == 73
            }
            let visible = try XCTUnwrap(p.listView as? FileTable)
            let row = try XCTUnwrap(p.rows.firstIndex(where: { $0.id == newFile.path }))
            let cell = try XCTUnwrap(visible.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCell)
            XCTAssertEqual(cell.name.stringValue, newFile.lastPathComponent)
            XCTAssertEqual(p.rows[row].size, 257)
            XCTAssertEqual(visible.tableColumns.map(\.field), [.name, .size, .created])
        }
    }

    @MainActor func testSwitchingThreeFoldersReusesOnlyTwoTablesAndHonorsHiddenFiles() async throws {
        try await withLists { w, child, _ in
            let fm = FileManager.default
            let other = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try fm.createDirectory(at: other, withIntermediateDirectories: false)
            defer { try? fm.removeItem(at: other) }
            try Data(count: 4).write(to: other.appendingPathComponent("Outside.txt"))
            try Data(count: 7).write(to: other.appendingPathComponent(".hidden"))
            let p = w.pane
            let original = p.root
            let hidden = p.hidden
            defer { p.hidden = hidden }
            let host = try XCTUnwrap(p.listView?.enclosingScrollView?.superview as? FileList.Host)
            p.go(child)
            let pages = Set(host.subviews.map(ObjectIdentifier.init))
            XCTAssertEqual(pages.count, 2)
            for url in [other, child, original, other, original, child, other] {
                p.go(url)
                try await eventually {
                    p.canKeepListing && p.root == url && p.rows.count == (url == child ? 72 : 1)
                        && (p.listView as? FileTable)?.numberOfRows == p.rows.count
                }
                let table = try XCTUnwrap(p.listView as? FileTable)
                let cell = try XCTUnwrap(table.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NameCell)
                XCTAssertEqual(cell.name.stringValue, p.rows[0].name)
                XCTAssertEqual(Set(host.subviews.map(ObjectIdentifier.init)), pages)
            }
            p.go(original)
            try await eventually { p.canKeepListing }
            p.hidden = true
            try await eventually { p.canKeepListing }
            p.go(other)
            try await eventually { p.canKeepListing && p.rows.count == 2 }
            XCTAssertEqual(Set(p.rows.map(\.name)), Set(["Outside.txt", ".hidden"]))
            XCTAssertEqual(host.active.files.numberOfRows, 2)
        }
    }

    @MainActor func testReturnedFolderStillHasAccessibleExpandAndCollapseActions() async throws {
        try await withLists { w, child, _ in
            let p = w.pane
            let old = try XCTUnwrap(p.listView as? FileTable)
            p.go(child)
            p.up()
            XCTAssertTrue(p.listView === old)
            @MainActor func disclosure() throws -> NSButton {
                let name = try XCTUnwrap(old.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NameCell)
                return try XCTUnwrap(name.subviews.compactMap { $0 as? NSButton }.first)
            }
            let button = try disclosure()
            XCTAssertEqual(button.accessibilityLabel(), "Expand Album")
            let collapsed = try XCTUnwrap(button.image)
            button.performClick(nil)
            try await eventually { p.expanded.contains(child.path) && old.numberOfRows == 73 }
            let expanded = try disclosure()
            XCTAssertEqual(expanded.accessibilityLabel(), "Collapse Album")
            XCTAssertFalse(expanded.image === collapsed)
            expanded.performClick(nil)
            try await eventually { p.expanded.isEmpty && old.numberOfRows == 1 }
            XCTAssertEqual(try disclosure().accessibilityLabel(), "Expand Album")
        }
    }
}
