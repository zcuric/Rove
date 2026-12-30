import AppKit
import RoveCore
import XCTest

@testable import Rove

final class QuickOpenSessionTests: XCTestCase {
    /// Keep cancelled callbacks so tests can deliver them out of order.
    @MainActor private final class SpotlightStub: SpotlightSearching {
        private var deliveries = [@MainActor (SearchSnapshot?, Bool) -> Void]()
        let root: URL

        init(_ root: URL) { self.root = root }
        func cancel() {}

        func search(
            _ text: String, hidden: Bool, limit: Int, deliver: @escaping @MainActor (SearchSnapshot?, Bool) -> Void
        ) {
            deliveries.append(deliver)
        }

        func send(_ names: [String]?, done: Bool, request: Int? = nil) {
            let result = names.map { names in
                let entries = names.map {
                    Entry(
                        url: root.appendingPathComponent($0, isDirectory: false), isDirectory: false,
                        isLink: false, size: 0, modified: .distantPast)
                }
                return SearchSnapshot(entries: entries, scanned: names.count, matched: names.count, skipped: 0)
            }
            deliveries[request ?? (deliveries.count - 1)](result, done)
        }
    }

    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var source: URL { root.appendingPathComponent("Sources", isDirectory: true) }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        for file in ["First.md", "Field.md", ".config", "Sources/First.md", "Sources/QuickOpen.swift"] {
            try Data().write(to: root.appendingPathComponent(file))
        }
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    @MainActor private func start() async throws -> Workspace {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        w.pane.hidden = false
        w.pane.start()
        try await eventually { !w.pane.loading && w.pane.rows.count == 3 }
        return w
    }

    @MainActor func testLosingExplicitSpotlightChoiceCancelsQueuedActionAcrossRefreshes() async throws {
        let w = try await start()
        let source = SpotlightStub(root)
        let palette = CommandPalette(w, spotlight: source)
        defer {
            palette.dismiss()
            w.pane.leave()
        }
        palette.show(.quickOpen, query: "Fi", scope: .mac)
        let picker = try XCTUnwrap(palette.picker)
        func down() {
            XCTAssertTrue(
                palette.control(NSTextField(), textView: NSTextView(), doCommandBy: #selector(NSResponder.moveDown(_:)))
            )
        }
        down()
        palette.choose(palette.selectedRow, action: .reveal)
        source.send(["First.md", "Field.md"], done: false)
        XCTAssertEqual(palette.selectedRow, 1)
        XCTAssertNotNil(picker.pendingAction)
        source.send(["First.md", "Final.md"], done: true)
        XCTAssertTrue(palette.visible)
        XCTAssertEqual(palette.selectedRow, -1)
        XCTAssertNil(picker.pendingAction)
        // Even a returning match must wait for deliberate navigation.
        picker.search("Fi", refresh: true)
        source.send(["First.md", "Field.md"], done: true)
        XCTAssertEqual(palette.selectedRow, -1)
        down()
        XCTAssertEqual(palette.selectedRow, 0)
        picker.search("Fi", refresh: true)
        source.send(["Field.md", "First.md"], done: true)
        XCTAssertEqual(palette.selectedRow, 1)
    }

    @MainActor func testFailedSpotlightPassKeepsVerifiedPageWithoutOpeningIt() async throws {
        let w = try await start()
        let source = SpotlightStub(root)
        let palette = CommandPalette(w, spotlight: source)
        defer {
            palette.dismiss()
            w.pane.leave()
        }
        palette.show(.quickOpen, query: "First", scope: .mac)
        let picker = try XCTUnwrap(palette.picker)
        palette.choose(palette.selectedRow, action: .reveal)
        source.send(["First.md"], done: false)
        source.send(nil, done: true)
        XCTAssertTrue(palette.visible)
        XCTAssertTrue(picker.ready)
        XCTAssertFalse(picker.loading)
        XCTAssertTrue(picker.incomplete)
        XCTAssertNil(picker.pendingAction)
        XCTAssertEqual(palette.results.map(\.title), ["First.md"])
        // A successful empty answer supersedes a partial result.
        palette.filter("Field")
        source.send(["Field.md"], done: false)
        source.send([], done: true)
        XCTAssertFalse(picker.incomplete)
        XCTAssertTrue(palette.results.isEmpty)
    }

    @MainActor func testPartialSpotlightPageCannotLeakAcrossQueriesOrScopes() async throws {
        let w = try await start()
        let source = SpotlightStub(root)
        let palette = CommandPalette(w, spotlight: source)
        defer {
            palette.dismiss()
            w.pane.leave()
        }
        palette.show(.quickOpen, query: "First", scope: .mac)
        let picker = try XCTUnwrap(palette.picker)
        source.send(["First.md"], done: false)
        palette.filter("Field")
        source.send(nil, done: true, request: 0)
        XCTAssertTrue(picker.loading)
        source.send(nil, done: true)
        XCTAssertFalse(picker.incomplete)
        XCTAssertTrue(palette.results.isEmpty)
        palette.filter("First")
        source.send(["First.md"], done: false)
        picker.search("", scope: .here)
        try await eventually { !picker.loading }
        source.send(nil, done: true)
        XCTAssertEqual(picker.scope, .here)
        XCTAssertFalse(picker.incomplete)
        XCTAssertEqual(palette.results.map(\.title), w.pane.rows.map(\.name))
    }

    @MainActor func testQuickOpenPreviewIsOptInAndTracksNewResultsAtTheSameIndex() async throws {
        let w = try await start()
        defer { w.pane.leave() }
        let picker = w.palette
        let key = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0, windowNumber: 0, context: nil,
                characters: "/", charactersIgnoringModifiers: "/", isARepeat: false, keyCode: 44))
        picker.show(.quickOpen, query: "first.md")
        try await eventually { picker.picker?.ready == true }
        XCTAssertNil(picker.previewEntry)
        XCTAssertTrue(picker.handleKey(key, flags: .control))
        XCTAssertEqual(picker.previewEntry?.name, "First.md")
        picker.filter("src/qo")
        try await eventually { picker.previewEntry?.name == "QuickOpen.swift" }
        picker.filter("nothing-matches")
        try await eventually { picker.picker?.ready == true && picker.previewEntry == nil }
        picker.dismiss()
        picker.show(.command)
        XCTAssertFalse(picker.handleKey(key, flags: .control))
        picker.dismiss()
        picker.show(.quickOpen)
        XCTAssertNil(picker.previewEntry)
        picker.dismiss()
    }

    @MainActor func testQuickOpenSplitQueuingAndFileRevealPreserveTheOrigin() async throws {
        let w = try await start()
        let origin = w.pane
        defer { origin.leave() }
        origin.selection = IndexSet(integer: 1)
        let previous = origin.firstSelected
        let picker = w.palette
        picker.show(.quickOpen, query: "src/qo")
        picker.choose(picker.selectedRow, action: .right)
        try await eventually { !picker.visible && w.page.right != nil }
        let other = w.pane
        XCTAssertTrue(w.page.left === origin)
        XCTAssertTrue(w.page.right === other)
        XCTAssertFalse(w.page.stacked)
        XCTAssertEqual(other.root.path, source.path)
        other.start()
        defer { other.leave() }
        try await eventually { !other.loading && other.firstSelected?.name == "QuickOpen.swift" }
        XCTAssertEqual(origin.firstSelected, previous)
        XCTAssertEqual(origin.root, root)

        // Re-use the other side. The original picker pane stays on top.
        picker.show(.quickOpen, query: "first")
        picker.choose(picker.selectedRow, action: .below)
        try await eventually { !picker.visible && !w.pane.loading && w.pane.firstSelected?.name == "First.md" }
        XCTAssertTrue(w.page.stacked)
        XCTAssertTrue(w.page.left === other)
        XCTAssertTrue(w.page.right === origin)
        XCTAssertTrue(w.pane === origin)
        XCTAssertEqual(other.firstSelected?.name, "QuickOpen.swift")
        XCTAssertEqual(origin.past.last?.root.path, root.path)
        XCTAssertEqual(w.tabs.count, 1)
    }

    @MainActor func testQuickOpenSplitFolderAndCancellation() async throws {
        let w = try await start()
        let origin = w.pane
        defer { origin.leave() }
        let picker = w.palette
        picker.show(.quickOpen, query: "src/qo")
        picker.choose(-1, action: .right)
        picker.dismiss()
        picker.show(.quickOpen, query: "Sources")
        try await eventually { picker.picker?.ready == true }
        XCTAssertNil(w.page.right)
        let key = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0, windowNumber: 0, context: nil,
                characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7))
        XCTAssertTrue(picker.handleKey(key, flags: .control))
        XCTAssertTrue(w.page.stacked)
        XCTAssertEqual(w.pane.root.path, source.path)
        XCTAssertTrue(w.page.left === origin)
        XCTAssertFalse(picker.visible)
    }

    @MainActor func testQuickOpenStartsOnThisMacAndCanNarrowWithoutChangingThePane() async throws {
        let w = try await start()
        let p = w.pane
        defer { p.leave() }
        p.selection = IndexSet(integer: 1)
        let selected = p.firstSelected
        w.perform(.quickOpen)
        let palette = w.palette
        XCTAssertTrue(palette.visible)
        XCTAssertEqual(palette.picker?.scope, .mac)
        XCTAssertTrue(palette.results.isEmpty)
        XCTAssertTrue(
            palette.control(NSTextField(), textView: NSTextView(), doCommandBy: #selector(NSResponder.insertTab(_:))))
        XCTAssertEqual(palette.picker?.scope, .here)
        XCTAssertEqual(palette.results.map(\.title), p.rows.map(\.name))
        XCTAssertEqual(palette.picker?.recursive, false)
        XCTAssertEqual(palette.selectedRow, 0)
        palette.filter("fst")
        try await eventually { palette.picker?.ready == true }
        XCTAssertEqual(palette.results.map(\.title), ["First.md"])
        palette.filter("src/qo")
        try await eventually { palette.picker?.ready == true }
        XCTAssertEqual(palette.results.map(\.title), ["QuickOpen.swift"])
        XCTAssertEqual(palette.results.first?.hint, "Sources")
        palette.dismiss()
        XCTAssertNil(p.indexChanged)
        XCTAssertEqual(p.firstSelected, selected)
        XCTAssertEqual(p.query, "")
        XCTAssertEqual(p.root, root)

        p.query = "Field"
        try await eventually { !p.loading && p.firstSelected?.name == "Field.md" }
        for action in [Action.quickOpen, .searchMac] {
            w.perform(action)
            XCTAssertEqual(palette.picker?.scope, .mac)
            XCTAssertEqual(palette.picker?.query.text, "Field")
            palette.dismiss()
        }
        // A file event during the pane search can discard the unfiltered
        // listing. Here reuses a complete list immediately, otherwise it
        // asks the index for the unfiltered children asynchronously.
        let warm = p.unfiltered != nil
        palette.show(.quickOpen, scope: .here)
        XCTAssertEqual(palette.picker?.scope, .here)
        if warm { XCTAssertTrue(palette.picker?.ready == true) }
        try await eventually { palette.picker?.ready == true }
        XCTAssertEqual(palette.results.count, 3)
        XCTAssertEqual(Set(palette.results.map(\.title)), ["Field.md", "First.md", "Sources"])
        palette.dismiss()
        XCTAssertEqual(p.query, "Field")
        XCTAssertEqual(p.firstSelected?.name, "Field.md")
    }

    @MainActor func testTabAndBacktabCycleTheThreeScopesWithoutChangingThePane() async throws {
        let w = try await start()
        let p = w.pane
        let palette = w.palette
        defer {
            palette.dismiss()
            p.leave()
        }
        palette.show(.quickOpen)
        let field = NSTextField()
        let editor = NSTextView()
        XCTAssertEqual(palette.picker?.scope, .here)
        for expected in [QuickOpenSession.Scope.subfolders, .mac, .here] {
            XCTAssertTrue(palette.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:))))
            try await eventually { palette.picker?.loading == false }
            XCTAssertEqual(palette.picker?.scope, expected)
        }
        for expected in [QuickOpenSession.Scope.mac, .subfolders, .here] {
            XCTAssertTrue(
                palette.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertBacktab(_:))))
            try await eventually { palette.picker?.loading == false }
            XCTAssertEqual(palette.picker?.scope, expected)
        }
        palette.dismiss()
        p.query = "Field"
        try await eventually { !p.loading }
        w.perform(.searchMac)
        XCTAssertEqual(palette.picker?.scope, .mac)
        XCTAssertEqual(palette.picker?.query.text, "Field")
        palette.dismiss()
        XCTAssertFalse(p.recursive)
        XCTAssertEqual(p.root, root)
        XCTAssertEqual(p.query, "Field")
        XCTAssertEqual(p.firstSelected?.name, "Field.md")
    }

    @MainActor func testReturnDuringBackgroundRefreshRevealsDisplayedFile() async throws {
        let w = try await start()
        let p = w.pane
        let palette = w.palette
        defer {
            palette.dismiss()
            p.leave()
        }
        palette.show(.quickOpen, query: "first", scope: .subfolders)
        try await eventually { palette.picker?.loading == false && palette.results.count == 2 }
        XCTAssertEqual(palette.results[palette.selectedRow].hint, "")
        let picker = try XCTUnwrap(palette.picker)
        p.index.invalidateSubfolders()
        picker.search("first", refresh: true)
        XCTAssertTrue(picker.loading)
        XCTAssertTrue(picker.ready)
        palette.choose(palette.selectedRow, action: .reveal)
        XCTAssertFalse(palette.visible)
        XCTAssertNil(picker.pendingAction)
        XCTAssertEqual(p.root, root)
        XCTAssertEqual(p.firstSelected?.id, root.appendingPathComponent("First.md").path)
    }

    @MainActor func testTabChangesScopeAndPendingReturnRevealsLatestHit() async throws {
        let w = try await start()
        let p = w.pane
        defer { p.leave() }
        let palette = w.palette
        palette.show(.quickOpen, query: "first")
        try await eventually { palette.picker?.ready == true }
        XCTAssertEqual(palette.results.count, 1)
        let field = NSTextField()
        let editor = NSTextView()
        XCTAssertTrue(palette.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:))))
        try await eventually { palette.picker?.ready == true }
        XCTAssertEqual(palette.results.count, 2)
        XCTAssertEqual(palette.results.map(\.hint), ["", "Sources"])
        palette.filter("no match")
        palette.filter("quick")
        palette.choose(palette.selectedRow, action: .reveal)
        try await eventually { !palette.visible && !p.loading }
        XCTAssertEqual(p.root.path, source.path)
        XCTAssertEqual(p.firstSelected?.name, "QuickOpen.swift")
    }

    @MainActor func testCancellingDiscardsQueuedNavigationAndRestoresScope() async throws {
        let w = try await start()
        let p = w.pane
        defer { p.leave() }
        let palette = w.palette
        palette.show(.quickOpen, query: "src/qo")
        palette.choose(-1, action: .reveal)
        palette.dismiss()
        palette.show(.quickOpen, query: ".md$")
        let field = NSTextField()
        let editor = NSTextView()
        XCTAssertTrue(palette.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:))))
        try await eventually { palette.picker?.ready == true }
        XCTAssertEqual(palette.selectedRow, 1)
        let chosen = palette.results[1].title
        palette.choose(1, action: .reveal)
        XCTAssertFalse(palette.visible)
        XCTAssertEqual(p.root, root)
        XCTAssertEqual(p.firstSelected?.name, chosen)
    }

    @MainActor func testHiddenPolicyAndRefreshWhilePicking() async throws {
        let w = try await start()
        let p = w.pane
        defer { p.leave() }
        let palette = w.palette
        palette.show(.quickOpen, query: "config")
        try await eventually { palette.picker?.ready == true }
        XCTAssertTrue(palette.results.isEmpty)
        p.hidden = true
        try await eventually { palette.results.first?.title == ".config" }
        palette.filter("new file")
        try await eventually { palette.picker?.ready == true }
        XCTAssertTrue(palette.results.isEmpty)
        try Data().write(to: root.appendingPathComponent("New file.wav"))
        p.refresh()
        try await eventually { palette.results.first?.title == "New file.wav" }
        palette.show(.command)
        XCTAssertNil(palette.picker)
        XCTAssertTrue(palette.visible)
        palette.filter(">fzf")
        XCTAssertEqual(palette.results.first?.title, Action.quickOpen.rawValue)
        palette.choose(0)
        XCTAssertTrue(palette.picker?.ready == true)
        palette.dismiss()
    }

    @MainActor func testDeletingPathRestoresChosenScope() async throws {
        let w = try await start()
        let p = w.pane
        defer { p.leave() }
        let palette = w.palette
        palette.show(.quickOpen, query: "src/first")
        let picker = try XCTUnwrap(palette.picker)
        XCTAssertTrue(picker.recursive)
        palette.filter("first")
        try await eventually { picker.ready }
        XCTAssertFalse(picker.recursive)
        XCTAssertEqual(palette.results.count, 1)
        picker.search("first", scope: .subfolders)
        palette.filter("src/first")
        palette.filter("first")
        try await eventually { picker.ready }
        XCTAssertTrue(picker.recursive)
        XCTAssertEqual(palette.results.count, 2)
        palette.dismiss()
    }

    @MainActor func testReopeningAfterScopeChangeChecksOldDescendants() async throws {
        let w = try await start()
        let p = w.pane
        defer { p.leave() }
        let palette = w.palette
        palette.show(.quickOpen, query: "src/qo")
        try await eventually { palette.picker?.loading == false }
        XCTAssertEqual(palette.results.map(\.title), ["QuickOpen.swift"])
        let picker = try XCTUnwrap(palette.picker)
        picker.search("first", scope: .here)
        try await eventually { !picker.loading }
        palette.dismiss()
        try Data().write(to: source.appendingPathComponent("QuickOption.swift"))
        palette.show(.quickOpen, query: "src/qo")
        try await eventually { palette.picker?.loading == false }
        XCTAssertEqual(Set(palette.results.map(\.title)), ["QuickOpen.swift", "QuickOption.swift"])
        palette.dismiss()
    }

    @MainActor func testRefreshKeepsDeliberateSelectionAndUnicodeFolders() async throws {
        let nested = root.appendingPathComponent("🎶 Café/東京")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        for file in ["Long title.wav", "Recording.wav"] {
            try Data().write(to: nested.appendingPathComponent(file))
        }
        let w = Workspace(root: nested.deletingLastPathComponent())
        let p = w.pane
        p.start()
        defer { p.leave() }
        try await eventually { !p.loading && p.rows.count == 1 }
        let palette = w.palette
        palette.show(.quickOpen, query: "東京/ .wav$")
        try await eventually { palette.picker?.loading == false }
        XCTAssertEqual(palette.results.map(\.hint), ["東京", "東京"])
        XCTAssertTrue(
            palette.control(NSTextField(), textView: NSTextView(), doCommandBy: #selector(NSResponder.moveDown(_:))))
        let chosen = palette.results[palette.selectedRow].title
        try Data().write(to: nested.appendingPathComponent("A.wav"))
        p.index.invalidateSubfolders()
        p.indexChanged?(true)
        try await eventually { palette.picker?.loading == false && palette.results.count == 3 }
        XCTAssertEqual(palette.results.count, 3)
        XCTAssertEqual(palette.results[palette.selectedRow].title, chosen)
        palette.dismiss()
    }
}
