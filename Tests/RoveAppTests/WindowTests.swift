import AppKit
import GhosttyTerminal
import RoveCore
import XCTest

@testable import Rove

/// Opt-in local visual checks use a scratch folder and an isolated, offscreen
/// window. No requests for screen recording or accessibility access.
final class WindowTests: XCTestCase {
    @MainActor func testFirstMatchStaysBelowTheHeader() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ROVE_UI_FIXTURE"] != nil)
        _ = NSApplication.shared
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        for i in 0..<72 { try Data().write(to: root.appendingPathComponent("Example-\(i).md")) }
        let w = Workspace(root: root)
        let pane = w.pane
        pane.mode = .list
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
            pane.leave()
        }
        try await eventually(5) { pane.listView is FileTable && pane.rows.count == 72 && !pane.loading }
        let table = try XCTUnwrap(pane.listView as? FileTable)
        let header = try XCTUnwrap(table.headerView)
        let scroll = try XCTUnwrap(table.enclosingScrollView)
        let browseHeight = table.rowHeight
        func checkTop() {
            window.contentView?.layoutSubtreeIfNeeded()
            let first = table.convert(table.rect(ofRow: 0), to: scroll)
            let title = header.convert(header.bounds, to: scroll)
            XCTAssertEqual(first.minY, title.maxY, accuracy: 1)
            XCTAssertEqual(table.selectedRowIndexes, pane.selection)
        }
        table.scrollRowToVisible(71)
        XCTAssertGreaterThan(table.visibleRect.minY, 0)
        let detailedHeight = max(43, browseHeight + 15)
        // Adding and removing a filter below keeps the same ordered match.
        // The table must still update its geometry and the recycled cell.
        let searches = [
            ("Example", 72, browseHeight), ("Example-", 72, browseHeight), ("Example-61", 1, browseHeight),
            ("Example-61 ext:md", 1, detailedHeight), ("Example-61", 1, browseHeight),
            ("Example", 72, browseHeight), ("", 72, browseHeight),
        ]
        for (query, count, expectedHeight) in searches {
            if query == "Example-" {
                // Refining to the same rows must still restore the first result.
                table.scrollRowToVisible(71)
                XCTAssertGreaterThan(table.visibleRect.minY, 0)
            }
            pane.query = query
            try await eventually {
                !pane.loading && pane.rows.count == count && table.numberOfRows == count
                    && table.selectedRowIndexes == pane.selection && table.rowHeight == expectedHeight
                    && table.visibleRect.minY <= 0
            }
            checkTop()
            if !query.isEmpty { XCTAssertEqual(pane.selection, [0]) }
            let column = try XCTUnwrap(table.tableColumns.firstIndex { $0.field == .name })
            let cell = try XCTUnwrap(table.view(atColumn: column, row: 0, makeIfNecessary: true) as? NameCell)
            XCTAssertEqual(cell.hasPath, expectedHeight == detailedHeight)
            let item = try XCTUnwrap(pane.rows.first)
            XCTAssertEqual(cell.toolTip, item.url.compactPath)
            XCTAssertEqual(
                cell.accessibilityValue() as? String, query.isEmpty ? item.name : item.name + " " + root.compactPath)
        }
    }

    @MainActor func testNativeWindow() async throws {
        guard let path = ProcessInfo.processInfo.environment["ROVE_UI_FIXTURE"] else {
            throw XCTSkip("Set ROVE_UI_FIXTURE to a local test directory for visual checks")
        }
        let root = URL.folder(path)
        let images = root.deletingLastPathComponent().appendingPathComponent("Screens", isDirectory: true)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        _ = NSApplication.shared
        let w = Workspace(root: root)
        w.recent = []
        w.pane.grid = false
        w.pane.hidden = false
        w.pane.autoSize = true
        w.pane.resetColumns()
        w.sidebar = true
        w.inspector = true
        let size = NSSize(width: 1280, height: 812)
        let view = w.makeContent(size)
        let window = RoveWindow(
            contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.attach(w)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = view
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
            w.pane.leave()
        }
        func shot(_ label: String) async throws {
            try await Task.sleep(for: .milliseconds(150))
            // The titlebar is a sibling of the browser content.
            let surface = try XCTUnwrap(view.superview)
            surface.layoutSubtreeIfNeeded()
            surface.displayIfNeeded()
            let bitmap = try XCTUnwrap(surface.bitmapImageRepForCachingDisplay(in: surface.bounds))
            surface.cacheDisplay(in: surface.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: images.appendingPathComponent(label + ".png"))
        }
        try await eventually(5) { w.pane.listView != nil && !w.pane.rows.isEmpty && !w.pane.loading }
        let p = w.pane
        let table = try XCTUnwrap(p.listView as? FileTable)
        try await eventually(5) { !w.sizes.totals.isEmpty && !p.viewport.isEmpty }
        let search = try XCTUnwrap(w.searchField)
        func searchFrame() -> NSRect { search.convert(search.bounds, to: nil) }
        try await shot("12-search-idle")
        let initialSelection = p.selection
        let weekly = try XCTUnwrap(p.rows.firstIndex { $0.name == "Report-A.md" })
        let monthly = try XCTUnwrap(p.rows.firstIndex { $0.name == "Report-B.md" })
        for index in [weekly, monthly, weekly, monthly] {
            p.selection = IndexSet(integer: index)
            try await Task.sleep(for: .milliseconds(16))
        }
        try await shot("12b-inspector-monthly")
        XCTAssertEqual(p.firstSelected?.name, "Report-B.md")
        p.selection = initialSelection
        func headerFrame() throws -> NSRect {
            let header = try XCTUnwrap(table.headerView)
            return header.convert(header.bounds, to: nil)
        }
        let idleHeader = try headerFrame()
        let idleFrame = searchFrame()
        w.perform(.search)
        try await shot("13-search-focus")
        let focusedFrame = searchFrame()
        let editor = try XCTUnwrap(search.currentEditor() as? NSTextView)
        editor.insertText("Report", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await eventually { p.query == "Report" && !p.loading }
        try await shot("14-search-type")
        let typingFrame = searchFrame()
        XCTAssertEqual(p.rows.count, 2)
        XCTAssertFalse(p.recursive)
        XCTAssertEqual(search.stringValue, "Report")
        XCTAssertEqual(try headerFrame(), idleHeader)
        window.setContentSize(NSSize(width: 930, height: size.height))
        try await shot("14b-search-narrow")
        XCTAssertEqual(try headerFrame().maxY, idleHeader.maxY, accuracy: 1)
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(search.stringValue, "Report")
        window.setContentSize(size)
        try await shot("14c-search-restored")
        XCTAssertEqual(try headerFrame(), idleHeader)
        // Exercise the real field editor and AppKit views. A correct data source
        // can still leave a recycled cell showing the previous match.
        func checkResults(_ query: String, _ names: Set<String>) async throws {
            editor.insertText(query, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
            try await eventually {
                p.query == query && !p.loading && table.numberOfRows == names.count
                    && table.selectedRowIndexes == p.selection
            }
            XCTAssertEqual(Set(p.rows.map(\.name)), names)
            XCTAssertEqual(p.hasNoRows, names.isEmpty)
            XCTAssertEqual(p.selection, names.isEmpty ? [] : IndexSet(integer: 0))
            XCTAssertTrue(window.firstResponder === editor)
            let column = try XCTUnwrap(table.tableColumns.firstIndex { $0.field == .name })
            let size = try XCTUnwrap(table.tableColumns.firstIndex { $0.field == .size })
            for (row, item) in p.rows.enumerated() {
                let cell = try XCTUnwrap(table.view(atColumn: column, row: row, makeIfNecessary: true) as? NameCell)
                XCTAssertEqual(cell.name.stringValue, item.label(hideExtensions: w.preferences.hideExtensions))
                XCTAssertEqual(cell.accessibilityLabel(), item.name)
                let value = try XCTUnwrap(cell.accessibilityValue() as? String)
                XCTAssertTrue(value.hasPrefix(item.name))
                if let excerpt = p.excerpts[item.id] { XCTAssertTrue(value.contains(excerpt)) }
                let detail = try XCTUnwrap(table.view(atColumn: size, row: row, makeIfNecessary: true) as? DetailCell)
                XCTAssertEqual(detail.accessibilityLabel(), Order.size.rawValue)
                XCTAssertEqual(detail.accessibilityValue() as? String, fileSize(item.size))
                XCTAssertEqual(detail.toolTip, "\(item.size.formatted()) bytes")
            }
        }
        try await checkResults("Report-", ["Report-A.md", "Report-B.md"])
        editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
        try await eventually { table.selectedRow == 1 }
        XCTAssertNil(search.previewAfter)
        try await checkResults("Report-B", ["Report-B.md"])
        try await checkResults("Report-A", ["Report-A.md"])
        try await checkResults("text:Weekly", ["Report-A.md"])
        try await checkResults("Report-XYZ", [])
        // A filter or saved search can replace the expression while the
        // native editor is still active. Typing afterwards must replace it.
        p.query = "Report-B"
        try await eventually {
            !p.loading && editor.string == p.query && search.stringValue == p.query
                && p.firstSelected?.name == "Report-B.md"
        }
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertGreaterThan(typingFrame.width, 90)
        try await checkResults("Report", ["Report-A.md", "Report-B.md"])
        editor.setSelectedRange(NSRange(location: 1, length: 3))
        w.palette.show(.command)
        w.palette.dismiss()
        XCTAssertTrue(window.firstResponder === search.currentEditor())
        XCTAssertEqual(search.currentEditor()?.selectedRange, NSRange(location: 1, length: 3))
        window.makeFirstResponder(table)
        XCTAssertNil(search.previewAfter)
        try await shot("15-search-blur")
        XCTAssertEqual(idleFrame, focusedFrame)
        XCTAssertEqual(idleFrame, typingFrame)
        XCTAssertEqual(idleFrame, searchFrame())
        p.clearSearch()
        try await eventually { !p.loading && !p.searching && p.rows.count > 2 }
        let photos = try XCTUnwrap(p.rows.firstIndex { $0.name == "Photos" })
        p.selection = IndexSet(integer: photos)
        try await shot("01-list")
        let folderCell = try XCTUnwrap(table.view(atColumn: 0, row: photos, makeIfNecessary: true) as? NameCell)
        let button = try XCTUnwrap(folderCell.subviews.compactMap { $0 as? NSButton }.first)
        button.performClick(nil)
        try await eventually(5) { p.rows.count == 18 && p.expanded.count == 1 }
        try await shot("22-expanded")
        p.selection = IndexSet(integersIn: 0...6)
        try await shot("23-multiple")
        p.selection = IndexSet(integer: photos)
        w.perform(.collapseFolders)
        try await eventually(5) { !p.loading && p.rows.count == 6 }
        XCTAssertEqual(p.selected.first?.name, "Photos")
        let prefs = w.preferences
        let saved = (prefs.style, prefs.density, prefs.hideExtensions, prefs.tabIcons, prefs.toolbar)
        prefs.density = .compact
        prefs.hideExtensions = true
        prefs.style = .classic
        prefs.toolbar = [.folder, .console, .split, .shelf, .ai, .hidden, .inspector]
        w.recent = [root.path + "/Projects", root.path + "/Photos"]
        w.verticalTabs = true
        prefs.verticalPosition = .locations
        prefs.tabIcons = .symbols
        try await eventually { table.rowHeight == 26 }
        try await shot("16-classic")
        XCTAssertTrue(p.listView === table)
        let report = try XCTUnwrap(p.rows.firstIndex(where: { $0.name == "Report-A.md" }))
        let nameColumn = try XCTUnwrap(table.tableColumns.firstIndex { $0.field == .name })
        let cell = try XCTUnwrap(table.view(atColumn: nameColumn, row: report, makeIfNecessary: true) as? NameCell)
        XCTAssertEqual(cell.name.stringValue, "Report-A")
        prefs.density = .roomy
        prefs.hideExtensions = false
        prefs.style = saved.0
        prefs.tabIcons = saved.3
        prefs.pathBar = false
        prefs.statusBar = false
        try await eventually { table.rowHeight == 42 }
        try await shot("17-glass")
        XCTAssertEqual(
            (table.view(atColumn: nameColumn, row: report, makeIfNecessary: true) as? NameCell)?.name.stringValue,
            "Report-A.md")
        prefs.density = saved.1
        prefs.hideExtensions = saved.2
        prefs.toolbar = saved.4
        prefs.verticalPosition = .top
        prefs.pathBar = true
        prefs.statusBar = true
        w.verticalTabs = false
        try await eventually { table.rowHeight == 34 }
        XCTAssertTrue(table.tableColumns.contains { $0.field == .size })
        XCTAssertNotNil(w.sizes.totals[p.rows[photos].id])
        let header = try XCTUnwrap(table.headerView)
        let sizeIndex = try XCTUnwrap(table.tableColumns.firstIndex { $0.field == .size })
        let rect = header.headerRect(ofColumn: sizeIndex)
        let point = header.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        let now = ProcessInfo.processInfo.systemUptime
        let up = try XCTUnwrap(
            NSEvent.mouseEvent(
                with: .leftMouseUp, location: point, modifierFlags: [],
                timestamp: now + 0.01, windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 1,
                pressure: 0))
        let down = try XCTUnwrap(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: point, modifierFlags: [],
                timestamp: now, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
                pressure: 1))
        NSApp.postEvent(up, atStart: true)
        header.mouseDown(with: down)
        XCTAssertEqual(p.sort, .size)
        let choices = try XCTUnwrap(header.menu(for: down))
        let create = try XCTUnwrap(choices.item(withTitle: Order.created.rawValue))
        XCTAssertEqual(create.state, .off)
        choices.performActionForItem(at: choices.index(of: create))
        try await eventually { p.reordering == nil && table.tableColumns.contains { $0.field == .created } }
        try await shot("02-columns")
        let original = table.tableColumns.map(\.field)
        table.moveColumn(original.count - 1, toColumn: 1)
        XCTAssertEqual(p.columns[1], .created)
        p.resetColumns()
        w.palette.prepare()
        let key = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.command],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: "k", charactersIgnoringModifiers: "k", isARepeat: false, keyCode: 40))
        var timings = [Double]()
        for _ in 0..<24 {
            let start = CFAbsoluteTimeGetCurrent()
            XCTAssertTrue(window.performKeyEquivalent(with: key))
            XCTAssertTrue(w.palette.visible)
            XCTAssertTrue(window.firstResponder is NSTextView)
            w.palette.displayIfNeeded()
            timings.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
            XCTAssertTrue(window.performKeyEquivalent(with: key))
            XCTAssertFalse(w.palette.visible)
        }
        print("Palette open + draw ms, median \(timings.sorted()[12]), p95 \(timings.sorted()[22])")
        w.palette.show(.command, query: "new")
        try await shot("03-palette")
        w.palette.dismiss()
        func pickerKey(_ name: String, _ keyCode: UInt16) throws -> NSEvent {
            try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [.control],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, characters: name, charactersIgnoringModifiers: name, isARepeat: false,
                    keyCode: keyCode))
        }
        let openPicker = try pickerKey("p", 35)
        w.perform(.search)
        XCTAssertTrue(window.firstResponder is NSTextView)
        XCTAssertFalse(window.handlePaletteKey(openPicker))
        window.makeFirstResponder(table)
        XCTAssertTrue(window.handlePaletteKey(openPicker))
        XCTAssertTrue(w.palette.visible)
        XCTAssertEqual(w.palette.picker?.scope, .mac)
        let pickerEditor = try XCTUnwrap(window.firstResponder as? NSTextView)
        XCTAssertEqual(pickerEditor.string, "")
        pickerEditor.doCommand(by: #selector(NSResponder.insertBacktab(_:)))
        XCTAssertEqual(w.palette.picker?.scope, .subfolders)
        pickerEditor.insertText("ph/ .jpg$", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await eventually { w.palette.picker?.ready == true && w.palette.results.count == 12 }
        XCTAssertTrue(w.palette.results.allSatisfy { $0.hint == "Photos" })
        XCTAssertTrue(window.handlePaletteKey(try pickerKey("n", 45)))
        XCTAssertEqual(w.palette.selectedRow, 1)
        XCTAssertTrue(window.handlePaletteKey(openPicker))
        XCTAssertEqual(w.palette.selectedRow, 0)
        XCTAssertTrue(window.handlePaletteKey(try pickerKey("j", 38)))
        XCTAssertEqual(w.palette.selectedRow, 1)
        XCTAssertTrue(window.handlePaletteKey(try pickerKey("k", 40)))
        XCTAssertEqual(w.palette.selectedRow, 0)
        try await shot("03-quick-open")
        pickerEditor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        try await eventually { w.palette.picker?.ready == true && w.palette.picker?.scope == .mac }
        XCTAssertTrue(w.palette.results.isEmpty)
        pickerEditor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        try await eventually { w.palette.picker?.ready == true && w.palette.picker?.scope == .here }
        XCTAssertTrue(w.palette.results.isEmpty)
        pickerEditor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        try await eventually { w.palette.picker?.ready == true && w.palette.results.count == 12 }
        XCTAssertTrue(window.firstResponder === pickerEditor)
        // Replacing a single result can leave the row count and selection
        // unchanged. The actual visible cell must still show the new name.
        func resultTable(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            for child in view.subviews {
                if let table = resultTable(in: child) { return table }
            }
            return nil
        }
        let matches = try XCTUnwrap(resultTable(in: w.palette))
        let targets = w.palette.results.prefix(2).map(\.title)
        XCTAssertEqual(targets.count, 2)
        for title in targets {
            let previous = NSRange(location: 0, length: pickerEditor.string.utf16.count)
            pickerEditor.insertText("\"Photos/\(title)\"", replacementRange: previous)
            try await eventually {
                w.palette.picker?.ready == true && w.palette.results.map(\.title) == [title]
            }
            window.displayIfNeeded()
            XCTAssertEqual(matches.numberOfRows, 1)
            XCTAssertEqual(matches.selectedRow, 0)
            let cell = try XCTUnwrap(matches.view(atColumn: 0, row: 0, makeIfNecessary: true))
            XCTAssertEqual(cell.accessibilityLabel(), "\(title) Photos")
        }
        w.palette.dismiss()
        XCTAssertTrue(window.firstResponder === table)
        w.split(root.appendingPathComponent("Photos", isDirectory: true))
        try await shot("04-split")
        w.collect([root.appendingPathComponent("Report-A.md"), root.appendingPathComponent("Report-B.md")])
        try await shot("04-shelf")
        w.shelfVisible = false
        w.duplicate(w.page)
        w.verticalTabs = true
        w.split(stacked: true)
        w.page.comparing = true
        try await shot("05-stacked")
        XCTAssertTrue(w.page.stacked)
        XCTAssertNotNil(w.page.right)
        w.swapPanes()
        try await shot("06-swap")
        w.page.comparing = false
        w.split()
        w.verticalTabs = false
        w.catalog.refresh()
        try await eventually(5) { !w.catalog.scanning }
        print("Installed terminals", w.catalog.available.map(\.name), "automatic", w.catalog.preferredTerminal.name)
        print("Installed CLIs", w.catalog.agents.map(\.name))
        w.inspect()
        try await shot("07-assistant")
        w.assistant = nil
        let spec = TerminalLaunch(
            title: "Test shell", folder: root, executable: "/bin/zsh",
            arguments: ["-f", "-c", "pwd; ls; printf '\\nRove PTY test\\n'"], path: "/bin:/usr/bin")
        w.launch(spec)
        try await eventually(5) { w.page.session?.screenText?.contains("Rove PTY test") == true }
        let buffer = try XCTUnwrap(w.page.session?.screenText)
        XCTAssertTrue(buffer.contains("Rove PTY test"), buffer)
        let first = try XCTUnwrap(w.page.session)
        let secondFolder = w.pane.root
        let second = TerminalLaunch(
            title: "Test session", folder: secondFolder, executable: "/bin/sh",
            arguments: ["-c", #"printf 'ready\n'; read x; printf 'received: %s\n' "$x"; pwd"#],
            path: "/bin:/usr/bin", agent: true)
        w.launch(second)
        let live = try XCTUnwrap(w.page.session)
        try await eventually(5) { live.screenText?.contains("ready") == true }
        XCTAssertTrue(first.view.isHidden)
        XCTAssertEqual(live.location.path, secondFolder.path)
        XCTAssertTrue(w.terminalFocused)
        XCTAssertFalse(window.handlePaletteKey(openPicker))
        XCTAssertFalse(w.palette.visible)
        XCTAssertEqual(w.page.sessions.count, 2)
        w.palette.show(.command, query: "Test session")
        XCTAssertTrue(w.palette.results.contains { $0.hint == "Terminal" })
        w.palette.dismiss()
        XCTAssertTrue(window.firstResponder === live.view)
        try await shot("08-terminal")
        w.toggleConsole()
        try await eventually { live.view.isHidden }
        XCTAssertNotNil(live.view.window)
        XCTAssertTrue(live.view.paste(text: "Rove check"))
        _ = live.view.sendKey(TerminalKeyPress(.enter))
        try await eventually(5) { live.screenText?.contains("received: Rove check") == true }
        w.showSession(first)
        try await eventually { !first.view.isHidden && live.view.isHidden }
        XCTAssertTrue(first.screenText?.contains("Rove PTY test") == true)
        w.showSession(live)
        try await eventually { first.view.isHidden && !live.view.isHidden }
        XCTAssertTrue(live.screenText?.contains(secondFolder.lastPathComponent) == true)
        w.toggleConsole()
        first.terminate()
        live.terminate()
        w.closeSession(first)
        w.closeSession(live)
        XCTAssertTrue(w.page.sessions.isEmpty)
        let photosPane = w.pane
        XCTAssertEqual(photosPane.root.lastPathComponent, "Photos")
        photosPane.selection = IndexSet(integer: 0)
        let current = try XCTUnwrap(photosPane.selected.first)
        let start = CFAbsoluteTimeGetCurrent()
        let full = try await image(current)
        let decodeTime = (CFAbsoluteTimeGetCurrent() - start) * 1000
        let hitStart = CFAbsoluteTimeGetCurrent()
        let hit = try await image(current)
        let hitTime = (CFAbsoluteTimeGetCurrent() - hitStart) * 1000
        XCTAssertTrue(full === hit)
        print("Photo decode \(decodeTime) ms, warm hit \(hitTime) ms")
        w.showPhotos(autoplay: true)
        try await eventually(5) { w.gallery?.entries.count == 12 && w.gallery?.dimensions != nil }
        let gallery = try XCTUnwrap(w.gallery)
        XCTAssertTrue(gallery.playing)
        gallery.togglePlayback()
        gallery.filmstrip = true
        try await eventually(5) { Icons.cachedThumbnail(gallery.entries[1], size: 1280) != nil }
        try await shot("09-gallery")
        gallery.step(1)
        XCTAssertEqual(gallery.item.name, photosPane.rows[1].name)
        gallery.toggleControls()
        try await shot("10-immersive")
        gallery.close()
        XCTAssertEqual(photosPane.selection, IndexSet(integer: 1))
        photosPane.selection = [2, 4, 7]
        w.quickLook()
        try await eventually { w.gallery?.entries.count == 3 }
        w.gallery?.close()
        XCTAssertEqual(photosPane.selection, [2, 4, 7])
        photosPane.selection = [2]
        w.perform(.columnsView)
        try await eventually {
            photosPane.listView is FileTable && (photosPane.listView as? FileTable)?.headerView == nil
        }
        XCTAssertEqual((photosPane.listView as? FileTable)?.tableColumns.count, 1)
        try await shot("18-columns-mode")
        let currentID = photosPane.rows[2].id
        photosPane.up()
        try await eventually { !photosPane.loading && photosPane.selected.first?.name == "Photos" }
        try await shot("19-folder-columns")
        w.openSelection()
        try await eventually { !photosPane.loading && photosPane.root.lastPathComponent == "Photos" }
        XCTAssertEqual(photosPane.rows[2].id, currentID)
        w.perform(.galleryView)
        try await eventually { photosPane.listView is NSCollectionView && photosPane.selection == [0] }
        let strip = try XCTUnwrap(photosPane.listView as? NSCollectionView)
        try await shot("20-gallery-mode")
        XCTAssertGreaterThan(strip.visibleItems().count, 1)
        let arrow = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: "\u{f703}", charactersIgnoringModifiers: "\u{f703}", isARepeat: false,
                keyCode: 124))
        for _ in 0..<11 { strip.keyDown(with: arrow) }
        XCTAssertEqual(photosPane.selection, [11])
        try await shot("21-gallery-last")
        let last = IndexPath(item: 11, section: 0)
        let frame = try XCTUnwrap(strip.collectionViewLayout?.layoutAttributesForItem(at: last)?.frame)
        XCTAssertTrue(strip.visibleRect.contains(frame))
        XCTAssertTrue(strip.indexPathsForVisibleItems().contains(last))
        XCTAssertEqual(TabState(w.page).restore(in: w)?.active.mode, .gallery)
        let priorWidth = strip.visibleRect.width
        XCTAssertNil(w.page.right)
        w.split()
        try await shot("24-resized-strip")
        let resizedStrip = try XCTUnwrap(photosPane.listView as? NSCollectionView)
        XCTAssertLessThan(resizedStrip.visibleRect.width, priorWidth)
        XCTAssertTrue(resizedStrip.visibleRect.contains(frame))
        XCTAssertEqual(photosPane.selection, [11])
        w.activate(photosPane)
        w.split()
        window.appearance = NSAppearance(named: .aqua)
        photosPane.grid = true
        try await shot("11-light")
    }
    @MainActor private func image(_ entry: RoveCore.Entry) async throws -> NSImage {
        let photo = await Icons.thumbnail(entry, size: 1280)
        return try XCTUnwrap(photo)
    }
}
