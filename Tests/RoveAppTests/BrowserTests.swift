import AppKit
import RoveCore
import XCTest

@testable import Rove

@MainActor
func eventually(_ seconds: TimeInterval = 2, until condition: () -> Bool) async throws {
    let end = Date().addingTimeInterval(seconds)
    while !condition() && Date() < end { try await Task.sleep(for: .milliseconds(16)) }
    if !condition() { throw TestWaitError.timeout }
}

enum TestWaitError: Error { case timeout }

final class BrowserTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var folders: [URL] { ["Images", "Big", "Tiny"].map { root.appendingPathComponent($0, isDirectory: true) } }
    @MainActor func testServicesRevealFilesAndIgnorePlainText() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let first = root.appendingPathComponent("Resume.md")
        let second = root.appendingPathComponent("Other Notes.md")
        try Data().write(to: second)
        board.setString(first.path, forType: .string)
        XCTAssertTrue(ServiceRequest.urls(from: board).isEmpty)
        board.clearContents()
        XCTAssertTrue(board.writeObjects([first as NSURL, second as NSURL]))
        let received = ServiceRequest.urls(from: board)
        XCTAssertEqual(received.map(\.path), [first.path, second.path])
        let w = Workspace(root: root)
        let requests = FolderRequests { target in
            switch target {
            case .folders(let folders): for folder in folders { w.showFolder(folder) }
            case .files(let items): w.revealFiles(items)
            }
        }
        requests.append(received, reveal: true)
        requests.start()
        try await eventually { !requests.checking }
        w.pane.start()
        defer { for pane in w.tabs.flatMap(\.panes) { pane.leave() } }
        try await eventually { w.pane.selection.count == 2 }
        XCTAssertEqual(w.tabs.count, 1)
        requests.append([folders[0]], reveal: true)
        requests.start()
        try await eventually { !requests.checking }
        XCTAssertEqual(w.tabs.count, 2)
        XCTAssertEqual(w.pane.root.path, folders[0].path)
        requests.append([root], reveal: true)
        requests.start()
        try await eventually { !requests.checking }
        XCTAssertEqual(w.tabs.count, 2)
        XCTAssertEqual(w.pane.root.path, root.path)
        board.clearContents()
        board.setPropertyList([first.path, "relative", first.path], forType: .init("NSFilenamesPboardType"))
        XCTAssertEqual(ServiceRequest.urls(from: board).map(\.path), [first.path])
    }

    @MainActor func testSidebarTagFiltersOnlyThisFolderAndSupportsUndo() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let prefs = w.preferences
        let oldTags = prefs.sidebarTags
        let oldValue = prefs.showTags
        let oldSections = prefs.collapsed
        defer {
            prefs.sidebarTags = oldTags
            prefs.showTags = oldValue
            prefs.collapsed = oldSections
            w.pane.leave()
        }
        let name = "Review \"High\" Priority"
        prefs.sidebarTags = []
        prefs.addTag(name)
        prefs.addTag(name.uppercased())
        prefs.addTag("*")
        XCTAssertTrue(prefs.showTags)
        XCTAssertEqual(prefs.favoriteTags, [name])
        let first = root.appendingPathComponent("Resume.md")
        let nested = folders[0].appendingPathComponent("contents.bin")
        w.pane.start()
        try await eventually { !w.pane.loading }
        XCTAssertFalse(w.applyTag(name, to: [URL(string: "https://example.org")!]))
        XCTAssertTrue(w.applyTag(name, to: [first, nested]))
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        w.findTag(name)
        try await eventually { !w.pane.loading }
        XCTAssertFalse(w.pane.recursive)
        XCTAssertEqual(w.pane.rows.map(\.id), [first.path])
        XCTAssertEqual(FilterDraft(w.pane.query).tag, name)
        w.findTag(name, recursive: true)
        try await eventually { !w.pane.loading }
        XCTAssertEqual(Set(w.pane.rows.map(\.id)), [first.path, nested.path])
        prefs.hideTag(name)
        XCTAssertTrue(prefs.favoriteTags.isEmpty)
        XCTAssertTrue(try first.resourceValues(forKeys: [.tagNamesKey]).tagNames?.contains(name) == true)
        w.perform(.undo)
        try await eventually { w.activity == nil && !w.pane.loading }
        XCTAssertNil(w.error)
        XCTAssertEqual(w.pane.rows.count, 0)
    }

    @MainActor func testOpenManyPhotosCreatesOneOrderedSetAndPreservesSelection() async throws {
        let w = Workspace(root: root)
        let prefs = w.preferences
        let prior = prefs.openPhotos
        prefs.openPhotos = true
        defer { prefs.openPhotos = prior }
        let photos = (0..<32).map { n in
            Entry(
                url: root.appendingPathComponent("image-\(n).jpg"), isDirectory: false, isLink: false,
                size: 12, modified: .now)
        }
        w.pane.rows = photos
        var indexes = IndexSet(integersIn: 1..<31)
        indexes.remove(14)
        w.pane.selection = indexes
        w.openSelection()
        let viewer = try XCTUnwrap(w.gallery)
        XCTAssertEqual(viewer.item, photos[1])
        try await eventually { w.galleryWork == nil }
        XCTAssertTrue(viewer === w.gallery)
        XCTAssertNil(w.error)
        XCTAssertEqual(viewer.entries, indexes.map { photos[$0] })
        viewer.step(1)
        XCTAssertEqual(viewer.item, photos[2])
        viewer.close()
        XCTAssertEqual(w.pane.selection, indexes)
        XCTAssertNil(w.gallery)
    }

    @MainActor func testQuickLookFollowsOneSelectionInVisibleOrderOnly() async throws {
        let workspace = Workspace(root: root)
        let pane = workspace.pane
        pane.start()
        defer { pane.leave() }
        try await eventually { !pane.loading && pane.rows.count == 4 }
        let first = pane.rows[0].url
        let second = pane.rows[1].url
        pane.selection = IndexSet(integer: 0)
        XCTAssertEqual(Preview.step(-1, in: pane, from: first), first)
        XCTAssertEqual(Preview.step(1, in: pane, from: first), second)
        XCTAssertEqual(pane.selection, [1])
        XCTAssertNil(Preview.step(1, in: pane, from: first))
        XCTAssertEqual(Preview.step(-1, in: pane, from: second), first)
        pane.selection = [0, 1]
        XCTAssertNil(Preview.step(1, in: pane, from: first))
        XCTAssertEqual(pane.selection, [0, 1])
        pane.selection = [0]
        workspace.newTab(folders[0])
        XCTAssertNil(Preview.step(1, in: pane, from: first))
        XCTAssertEqual(pane.selection, [0])
    }

    @MainActor func testFileCutFollowsTheClipboardAcrossWindows() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let source = Workspace(root: root)
        let destination = Workspace(root: folders[0], sharing: source.library)
        source.pane.start()
        destination.pane.start()
        defer {
            source.pane.leave()
            destination.pane.leave()
        }
        try await eventually { !source.pane.loading && !destination.pane.loading && source.pane.rows.count == 4 }
        let file = root.appendingPathComponent("Resume.md")
        let index = try XCTUnwrap(source.pane.rows.firstIndex { $0.url.path == file.path })
        source.pane.selection = IndexSet(integer: index)
        source.copy(true, to: board)
        let version = ClipboardVersion(board)
        XCTAssertEqual(destination.library.cut, version)

        // Moving an unrelated selection through another route keeps the cut.
        let unrelated = folders[2].appendingPathComponent("contents.bin")
        destination.drop([unrelated], into: root, move: true)
        try await eventually { destination.activity == nil }
        XCTAssertNil(destination.error)
        XCTAssertEqual(destination.library.cut, version)
        destination.paste(from: board)
        try await eventually { destination.activity == nil }
        XCTAssertNil(destination.error)
        XCTAssertNil(source.library.cut)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try Data(contentsOf: folders[0].appendingPathComponent("Resume.md")).count, 12)
    }

    @MainActor func testClipboardReplacementCancelsCutWithoutMovingNewFiles() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let source = Workspace(root: root)
        let destination = Workspace(root: folders[0], sharing: source.library)
        source.pane.start()
        destination.pane.start()
        defer {
            source.pane.leave()
            destination.pane.leave()
        }
        try await eventually { !source.pane.loading && !destination.pane.loading && source.pane.rows.count == 4 }
        source.pane.selection = IndexSet(integer: 0)
        source.copy(true, to: board)
        let file = root.appendingPathComponent("Resume.md")
        board.clearContents()
        XCTAssertTrue(board.writeObjects([file as NSURL]))
        XCTAssertNotEqual(destination.library.cut, ClipboardVersion(board))
        destination.paste(from: board)
        try await eventually { destination.activity == nil }
        XCTAssertNil(destination.error)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try Data(contentsOf: folders[0].appendingPathComponent("Resume.md")).count, 12)
    }

    @MainActor func testJumpThroughHistoryWithoutIntermediateReloads() async throws {
        let w = Workspace(root: root)
        let pane = w.pane
        pane.start()
        defer { pane.leave() }
        for item in folders { pane.go(item) }
        pane.back(3)
        XCTAssertEqual(pane.root.path, root.path)
        XCTAssertEqual(pane.future.count, 3)
        pane.forward(2)
        XCTAssertEqual(pane.root.path, folders[1].path)
        pane.forward()
        XCTAssertEqual(pane.root.path, folders[2].path)
        pane.back(12)
        XCTAssertEqual(pane.root.path, folders[2].path)
    }

    override func setUpWithError() throws {
        for (i, url) in folders.enumerated() {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(count: [105, 400, 6][i]).write(to: url.appendingPathComponent("contents.bin"))
        }
        try Data(count: 12).write(to: root.appendingPathComponent("Resume.md"))
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    @MainActor func testDisclosureKeepsSearchAndSortingScopedToTheRightDirectory() async throws {
        let deeper = folders[0].appendingPathComponent("Nested")
        let nestedFile = deeper.appendingPathComponent("deep.txt")
        try FileManager.default.createDirectory(at: deeper, withIntermediateDirectories: false)
        try Data().write(to: nestedFile)
        let w = Workspace(root: root)
        let p = w.pane
        p.mode = .list
        p.start()
        defer { p.leave() }
        try await eventually { !p.loading && p.rows.count == 4 }
        let first = try XCTUnwrap(p.rows.firstIndex(where: { $0.id == self.folders[0].path }))
        p.selection = IndexSet(integer: first)
        XCTAssertTrue(p.disclosureKey(right: true))
        try await eventually { !p.loading && p.rows.count == 6 }
        XCTAssertEqual(p.topLevelRows.count, 4)
        XCTAssertEqual(p.inventory.directBytes, 12)
        XCTAssertEqual(p.rows[first + 1].name, "Nested")
        XCTAssertTrue(p.disclosureKey(right: true))
        XCTAssertEqual(p.selected.first?.name, "Nested")
        XCTAssertTrue(p.disclosureKey(right: true))
        try await eventually { !p.loading && p.rows.count == 7 }
        XCTAssertEqual(p.visibleOutline?.depths[first + 2], 2)
        XCTAssertTrue(p.disclosureKey(right: true))
        XCTAssertEqual(p.selected.first?.name, "deep.txt")
        let before = p.revision
        p.changeSort(.name)
        try await eventually { p.revision > before }
        let child = try XCTUnwrap(p.selection.first)
        XCTAssertEqual(p.rows[child].id, nestedFile.path)
        XCTAssertEqual(p.rows[child - 1].id, deeper.path)
        XCTAssertEqual(p.rows[child - 2].id, folders[0].path)
        let comparison = PaneComparison(p.rows, p.topLevelRows, leftDepths: p.visibleOutline?.depths ?? [])
        XCTAssertTrue(comparison.left.unique.isEmpty)
        p.query = "deep.txt"
        try await eventually { !p.loading }
        XCTAssertTrue(p.rows.isEmpty)
        XCTAssertFalse(p.recursive)
        p.clearSearch()
        try await eventually { p.rows.count == 7 }
        p.selection = IndexSet(integer: child)
        XCTAssertTrue(p.disclosureKey(right: false))
        XCTAssertEqual(p.selected.first?.id, deeper.path)
        try Data().write(to: deeper.appendingPathComponent("new.txt"))
        try await eventually(6) { p.rows.contains { $0.name == "new.txt" } }
        p.setExpanded(try XCTUnwrap(p.topLevelRows.first(where: { $0.id == self.folders[0].path })), false)
        try await eventually { p.rows.count == 4 && !p.loading }
        XCTAssertEqual(p.selected.first?.id, folders[0].path)
        XCTAssertTrue(p.expanded.isEmpty)
        XCTAssertNil(p.outline)
    }

    @MainActor func testLeavingListAndNavigatingClearsDisclosure() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        p.mode = .list
        p.start()
        defer { p.leave() }
        try await eventually { p.rows.count == 4 }
        let folder = try XCTUnwrap(p.rows.first(where: \.isDirectory))
        p.setExpanded(folder, true)
        try await eventually { p.rows.count == 5 }
        p.mode = .grid
        try await eventually { !p.loading && p.rows.count == 4 }
        XCTAssertNil(p.visibleOutline)
        p.mode = .list
        p.setExpanded(folder, true)
        try await eventually { p.rows.count == 5 }
        p.go(folder.url)
        try await eventually { !p.loading && p.rows.count == 1 }
        XCTAssertTrue(p.expanded.isEmpty)
        XCTAssertNil(p.outline)
        XCTAssertEqual(p.rows.first?.name, "contents.bin")
    }

    @MainActor func testCompletedSearchCanDisplayBeforeTheQueuedCallbackExactlyOnce() async {
        let delivery = SearchDelivery()
        var updates = 0
        delivery.post {
            updates += 1
            delivery.deliverIfReady()  // Reentrant drawing must not apply the same rows twice.
        }
        XCTAssertEqual(updates, 0)
        delivery.deliverIfReady()
        XCTAssertEqual(updates, 1)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        XCTAssertEqual(updates, 1)
    }

    @MainActor func testWorkerCanFinishBeforeDuringOrAfterKeyHandling() async {
        let deliveries = (0..<256).map { _ in SearchDelivery() }
        var updates = [Int](repeating: 0, count: deliveries.count)
        let actions = deliveries.indices.map { index -> SearchDelivery.Update in
            { updates[index] += 1 }
        }
        // The first group finishes handling input before the worker starts.
        // Race the remaining calls against the worker in reverse order.
        for delivery in deliveries.prefix(64) { delivery.deliverIfReady() }
        let worker = Task.detached {
            for index in deliveries.indices { deliveries[index].post(actions[index]) }
        }
        for delivery in deliveries.dropFirst(64).reversed() { delivery.deliverIfReady() }
        await worker.value
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        XCTAssertEqual(updates, [Int](repeating: 1, count: deliveries.count))
    }

    @MainActor func testPendingKeyCannotOpenAReplacedOrCancelledResult() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        p.start()
        defer { p.leave() }
        try await eventually { p.rows.count == 4 && !p.loading }

        let stale = try XCTUnwrap(p.editedQuery("Tiny"))
        p.whenSearchReady { XCTFail("Opened the previous query") }
        let current = try XCTUnwrap(p.editedQuery("kind:folder"))
        var opened = [String]()
        p.moveResult(1)
        p.whenSearchReady { opened.append(p.firstSelected?.name ?? "") }
        stale.deliverIfReady()
        current.deliverIfReady()
        try await eventually { !p.loading && p.rows.count == 3 }
        XCTAssertEqual(p.selection, [1])
        XCTAssertEqual(opened, [p.rows[1].name])

        let cancelled = try XCTUnwrap(p.editedQuery("Images"))
        p.whenSearchReady { XCTFail("Opened a cancelled query") }
        p.clearSearch()
        cancelled.deliverIfReady()
        try await eventually { !p.loading && !p.searching && p.rows.count == 4 }
        XCTAssertTrue(p.selection.isEmpty)
    }

    @MainActor func testNativeEditsCanBeReplacedBeforeResultsArrive() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        p.start()
        defer { p.leave() }
        try await eventually { p.rows.count == 4 && !p.loading }

        p.editedQuery("Imag")
        XCTAssertTrue(p.searching)
        XCTAssertEqual(p.query, "Imag")
        XCTAssertEqual(p.spot.query, "Imag")
        p.whenSearchReady { XCTFail("An earlier edit should not run") }
        p.editedQuery("Images")
        XCTAssertEqual(p.query, "Images")
        p.moveResult(1)
        var opened: String?
        p.whenSearchReady { opened = p.firstSelected?.name }
        try await eventually { !p.loading && opened == "Images" }
        XCTAssertEqual(p.query, "Images")

        p.editedQuery("Big")
        p.query = "Tiny"
        try await eventually { !p.loading && p.firstSelected?.name == "Tiny" }
        XCTAssertEqual(p.spot.query, "Tiny")
        p.editedQuery("Imag")
        p.editedQuery("")
        try await eventually { !p.loading && p.rows.count == 4 }
        XCTAssertFalse(p.searching)
        XCTAssertEqual(p.query, "")
        p.editedQuery("Images")
        p.go(folders[0])
        try await eventually { !p.loading && p.root == self.folders[0] }
        XCTAssertFalse(p.searching)
        XCTAssertEqual(p.query, "")
        p.back()
        try await eventually { !p.loading && p.firstSelected?.name == "Images" }
        XCTAssertEqual(p.query, "Images")
    }

    @MainActor func testTypingAndImmediatelyPressingArrowAndReturnUsesNewResults() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        p.start()
        defer { p.leave() }
        try await eventually { p.rows.count == 4 }
        var result: String?
        p.query = "kind:folder"
        p.moveResult(1)
        p.whenSearchReady { result = p.selected.first?.name }
        XCTAssertNil(result)
        try await eventually { result != nil }
        XCTAssertEqual(p.selection, [1])
        XCTAssertEqual(result, p.rows[1].name)
        p.query = "Resume"
        p.whenSearchReady { XCTFail("Obsolete query opened an item") }
        p.query = "Images"
        p.whenSearchReady { result = p.selected.first?.name }
        try await eventually { !p.loading }
        XCTAssertEqual(result, "Images")
        p.query = "Tiny"
        p.whenSearchReady { XCTFail("A cancelled search opened an item") }
        p.clearSearch()
        try await eventually { p.rows.count == 4 && !p.loading }
    }

    @MainActor func testSelectionUsesSameTotalsAndDoesNotDoubleCountDescendants() async throws {
        let w = Workspace(root: root)
        let roots = try FileIndex().list(root, hidden: false)
        let nested = try FileIndex().list(folders[0], hidden: false)
        let rows = roots + nested
        let inventory = try SelectionInventory(
            rows: rows, selection: IndexSet(integersIn: rows.indices),
            nested: true, includeBroad: false)
        XCTAssertEqual(inventory.folders, 3)
        XCTAssertEqual(inventory.covered, 1)
        XCTAssertEqual(inventory.bytes, 12)
        let counter = SelectionSizes(inventory, root: root, cache: w.sizes, automatic: true)
        defer { counter.stop() }
        try await eventually { counter.result.finished == 3 }
        XCTAssertEqual(counter.result.bytes, 523)
        XCTAssertEqual(w.sizes.meter(for: folders[0]).result?.bytes, 105)
        try Data(count: 500).write(to: folders[0].appendingPathComponent("contents.bin"))
        // A second filesystem event can invalidate a freshly calculated
        // total before the throttled selection display has published the
        // change. Test the synchronous path with a genuinely warm cache.
        try await eventually(5) {
            counter.result.finished == 3 && counter.result.bytes == 918
                && inventory.paths.allSatisfy { w.sizes.totals[$0] != nil }
        }
        let warm = SelectionSizes(inventory, root: root, cache: w.sizes, automatic: false)
        defer { warm.stop() }
        XCTAssertEqual(warm.result.finished, 3)
        XCTAssertEqual(warm.result.bytes, 918)
    }

    @MainActor func testInactiveTabsRefreshOnDemandAndRetainTransferSelection() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        p.start()
        defer { p.leave() }
        try await eventually { p.rows.count == 4 && !p.loading }
        p.leave()
        let version = p.revision
        let next = root.appendingPathComponent("Now.txt")
        try Data(count: 12).write(to: next)
        w.refresh(targets: [next])
        w.refresh()
        try await Task.sleep(for: .milliseconds(520))
        XCTAssertFalse(p.loading)
        XCTAssertEqual(p.revision, version)
        XCTAssertEqual(p.rows.count, 4)
        p.start()
        try await eventually { p.rows.count == 5 && !p.loading }
        XCTAssertEqual(p.selected.map(\.id), [next.path])
    }

    @MainActor func testNewRecursiveSearchSeesEditsBeforeWatchDelivery() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        // Build both indexes without starting a monitor, as if macOS were
        // still holding the change batch when the user searched again.
        p.reload()
        defer { p.leave() }
        try await eventually { !p.loading && p.rows.count == 4 }
        let index = p.index
        p.query = "fresh"
        p.recursive = true
        try await eventually { !p.loading && p.rows.isEmpty }
        p.clearSearch()
        try Data(count: 35).write(to: folders[0].appendingPathComponent("Fresh.txt"))
        p.query = "fresh"
        try await eventually { !p.loading }
        XCTAssertTrue(p.rows.isEmpty)
        XCTAssertTrue(p.index === index)
        p.recursive = true
        try await eventually { !p.loading }
        XCTAssertEqual(p.rows.map(\.name), ["Fresh.txt"])
    }

    @MainActor func testNestedEditAfterLeavingRecursiveSearch() async throws {
        let nested = folders[0].appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
        let w = Workspace(root: root)
        let p = w.pane
        p.start()
        defer { p.leave() }
        try await eventually { p.rows.count == 4 && !p.loading }
        p.query = "fresh"
        p.recursive = true
        try await eventually { !p.loading && p.rows.isEmpty }
        p.clearSearch()
        XCTAssertFalse(p.recursive)
        try Data(count: 35).write(to: nested.appendingPathComponent("Fresh.txt"))
        try await Task.sleep(for: .milliseconds(880))
        p.query = "fresh"
        try await eventually { !p.loading }
        XCTAssertTrue(p.rows.isEmpty)
        p.recursive = true
        try await eventually { !p.loading }
        XCTAssertEqual(p.rows.map(\.name), ["Fresh.txt"])
    }

    @MainActor func testVolumeRootsOnlyCountAfterAnExplicitRequest() {
        for path in [
            "/", "/System", "/System/Volumes", "/System/Volumes/Data", "/System/Volumes/Preboot",
            "/System/Volumes/Data/Users", "/System/Volumes/Data" + home.path, "/Volumes", "/Volumes/Backup",
        ] {
            XCTAssertFalse(SizePolicy.automatic(path), path)
        }
        for path in [
            "/System/Volumes/Data/Applications", "/Volumes/Backup/Project", home.path + "/Projects",
        ] {
            XCTAssertTrue(SizePolicy.automatic(path), path)
        }
    }

    @MainActor func testMoveAndUndoUpdateSharedSizeSortAndInspector() async throws {
        let large = folders[1]
        let tiny = folders[2]
        let file = large.appendingPathComponent("clip.mov")
        try Data(count: 4_000).write(to: file)
        let editor = Workspace(root: root)
        let other = Workspace(root: root, sharing: editor.library)
        let p = other.pane
        editor.pane.start()
        p.start()
        defer {
            editor.pane.leave()
            p.leave()
        }
        try await eventually { !editor.pane.loading && !p.loading && editor.sizes.totals.count == 3 }
        let meter = other.sizes.meter(for: tiny)
        XCTAssertEqual(meter.result?.bytes, 6)
        p.selection = IndexSet(integer: try XCTUnwrap(p.rows.firstIndex { $0.id == tiny.path }))
        p.changeSort(.size)
        try await eventually { p.reordering == nil && p.rows.first?.id == large.path }
        editor.run(.move([file], tiny), "Move")
        try await eventually(5) {
            editor.activity == nil && meter.result?.bytes == 4006
                && editor.sizes.totals[large.path]?.bytes == 400 && p.rows.first?.id == tiny.path
        }
        XCTAssertNil(editor.error)
        XCTAssertEqual(p.selected.first?.id, tiny.path)
        editor.run(nil, "Undo")
        try await eventually(5) {
            editor.activity == nil && meter.result?.bytes == 6
                && editor.sizes.totals[large.path]?.bytes == 4400 && p.rows.first?.id == large.path
        }
        XCTAssertNil(editor.error)
        XCTAssertEqual(p.selected.first?.id, tiny.path)
    }

    @MainActor func testSizeSortPreservesSelectionOnNestedChange() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        p.start()
        defer { p.leave() }
        try await eventually { p.rows.count == 4 && w.sizes.totals.count == 3 }
        p.selection = IndexSet(integer: try XCTUnwrap(p.rows.firstIndex { $0.name == "Tiny" }))
        p.changeSort(.size)
        try await eventually { p.reordering == nil }
        XCTAssertEqual(p.rows.map(\.name), ["Big", "Images", "Tiny", "Resume.md"])
        XCTAssertEqual(p.selected.first?.name, "Tiny")
        p.changeSort(.size)
        try await eventually { p.reordering == nil }
        XCTAssertEqual(p.rows.map(\.name), ["Tiny", "Images", "Big", "Resume.md"])
        try Data(count: 9999).write(to: folders[2].appendingPathComponent("contents.bin"))
        // An unknown size also sorts last. Wait for the changed bytes and
        // the resulting order before testing a different grouping.
        try await eventually(4) {
            w.sizes.totals[self.folders[2].path]?.bytes == 9999 && w.sizes.totals.count == 3
                && p.rows[2].name == "Tiny" && p.sizeTimer == nil && p.reordering == nil
        }
        XCTAssertEqual(p.selected.first?.name, "Tiny")
        p.foldersFirst = false
        try await eventually { p.reordering == nil }
        XCTAssertEqual(p.rows.map(\.name), ["Resume.md", "Images", "Big", "Tiny"])
        p.foldersFirst = true
    }

    @MainActor func testExpiringSizesDoesNotResortTheListOnMissingValues() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        p.start()
        defer { p.leave() }
        try await eventually { w.sizes.totals.count == 3 && !p.loading }
        p.changeSort(.size)
        try await eventually { p.reordering == nil && p.sizeTimer == nil && w.sizes.totals.count == 3 }
        let before = p.rows.map(\.name)
        XCTAssertEqual(before, ["Big", "Images", "Tiny", "Resume.md"])
        p.selection = IndexSet(integer: 1)

        // Simulate a coalesced event for a whole directory. Expired values
        // must clear immediately without scheduling an alphabetical shuffle.
        for folder in folders { w.sizes.invalidate(folder.path) }
        XCTAssertTrue(w.sizes.totals.isEmpty)
        XCTAssertNil(p.sizeTimer)
        XCTAssertNil(p.reordering)
        XCTAssertEqual(p.rows.map(\.name), before)
        try await eventually(4) {
            w.sizes.totals.count == 3 && p.sizeTimer == nil && p.reordering == nil
        }
        XCTAssertEqual(p.rows.map(\.name), before)
        XCTAssertEqual(p.selected.map(\.name), ["Images"])
    }

    func testTimeAndLocationSortUseOptionalValuesAndStableTies() {
        let urls = ["/one/a", "/one/b", "/two/a", "/standalone"]
        let rows = urls.enumerated().map { n, path in
            Entry(
                url: URL(fileURLWithPath: path, isDirectory: false), isDirectory: n == 1, isLink: false,
                size: 0, modified: Date(timeIntervalSinceReferenceDate: 0.001 * Double(n) - 0.002),
                created: n < 2 ? nil : Date(timeIntervalSinceReferenceDate: 10 - Double(n)),
                added: n == 0 ? nil : Date(timeIntervalSinceReferenceDate: Double(n)))
        }
        let mixed = [rows[3], rows[0], rows[2], rows[1]]
        XCTAssertEqual(Order.modified.sorted(mixed, ascending: true, foldersFirst: false), rows)
        XCTAssertEqual(
            Order.created.sorted(mixed, ascending: false, foldersFirst: false),
            [rows[2], rows[3], rows[0], rows[1]])
        XCTAssertEqual(
            Order.added.sorted(mixed, ascending: false, foldersFirst: true), [rows[1], rows[3], rows[2], rows[0]])
        XCTAssertEqual(
            Order.parent.sorted(mixed, ascending: true, foldersFirst: false), [rows[3], rows[0], rows[1], rows[2]])
    }

    @MainActor func testMetadataSortAndMissingSizeLast() {
        let rows = folders.enumerated().map { i, url in
            Entry(
                url: url, isDirectory: true, isLink: false, size: 0,
                modified: Date(timeIntervalSince1970: Double(5 - i)),
                created: Date(timeIntervalSince1970: Double(i)))
        }
        let sizes = [
            rows[0].id: FolderSize(bytes: 104, files: 1, skipped: 0),
            rows[1].id: FolderSize(bytes: 40, files: 3, skipped: 0),
        ]
        XCTAssertEqual(
            Order.size.sorted(rows, ascending: true, foldersFirst: true, totals: sizes).map(\.name),
            ["Big", "Images", "Tiny"])
        XCTAssertEqual(
            Order.size.sorted(rows, ascending: false, foldersFirst: true, totals: sizes).map(\.name),
            ["Images", "Big", "Tiny"])
        XCTAssertEqual(
            Order.files.sorted(rows, ascending: false, foldersFirst: true, totals: sizes).map(\.name),
            ["Big", "Images", "Tiny"])
        XCTAssertEqual(
            Order.created.sorted(rows, ascending: false, foldersFirst: true).map(\.name),
            ["Tiny", "Big", "Images"])
    }

    @MainActor func testPaletteRestoresSavedQueryAndScope() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        w.pane.start()
        defer { w.pane.leave() }
        w.pane.query = "resume ext:md"
        w.pane.recursive = true
        w.saveSearch()
        w.pane.go(folders[0])
        w.palette.show(.command, query: "saved search resume")
        let row = try XCTUnwrap(
            w.palette.results.firstIndex {
                if case .savedSearch = $0.target { return true }
                return false
            })
        w.palette.choose(row)
        XCTAssertEqual(w.pane.root, root)
        XCTAssertEqual(w.pane.query, "resume ext:md")
        XCTAssertTrue(w.pane.recursive)
        try await eventually { w.pane.rows.first?.name == "Resume.md" }
    }

    @MainActor func testFolderViewsAreOptInAndSearchSortIsTransient() async throws {
        let p = Preferences.shared
        let saved = p.rememberFolderViews
        p.rememberFolderViews = true
        defer {
            p.rememberFolderViews = false
            p.rememberFolderViews = saved
        }
        let w = Workspace(root: root)
        let pane = w.pane
        pane.start()
        defer { pane.leave() }
        let initial = TabState.Side(pane)
        pane.mode = .grid
        pane.iconSize = 152
        pane.changeSort(.created)
        pane.columns = [.name, .created]
        pane.adaptiveColumns = false
        pane.query = "resume"
        pane.changeSort(.size)
        pane.go(folders[0])
        XCTAssertEqual(pane.mode, initial.mode)
        XCTAssertEqual(pane.columns, initial.columns)
        XCTAssertEqual(pane.order, initial.order)
        XCTAssertEqual(p.folderViews.count, 1)
        pane.mode = .gallery
        pane.back()
        XCTAssertEqual(pane.mode, .grid)
        XCTAssertEqual(pane.sort, .relevance)
        pane.clearSearch()
        XCTAssertEqual(pane.sort, .created)
        XCTAssertFalse(pane.ascending)
        XCTAssertEqual(pane.iconSize, 152)
        XCTAssertEqual(pane.columns, [.name, .created])
        XCTAssertEqual(Preferences().folderViews.count, 2)
        XCTAssertEqual(Pane(folders[0]).mode, .gallery)
        XCTAssertEqual(Pane(root).order, .created)
        p.rememberFolderViews = false
        XCTAssertTrue(p.folderViews.isEmpty)
        XCTAssertNil(defaults.object(forKey: "folderViews"))
        pane.go(folders[0])
        XCTAssertEqual(pane.mode, .grid)
    }

    @MainActor func testFolderAndPackageOpeningSettings() throws {
        let p = Preferences.shared
        let saved = (p.browsePackages, p.foldersInTabs)
        defer {
            p.browsePackages = saved.0
            p.foldersInTabs = saved.1
        }
        p.browsePackages = true
        p.foldersInTabs = true
        let w = Workspace(root: root)
        w.open(Entry(url: folders[0], isDirectory: false, isLink: false, size: 0, modified: .now, isPackage: true))
        XCTAssertEqual(w.tabs.count, 2)
        XCTAssertEqual(w.pane.root.path, folders[0].path)
        w.open(Entry(url: folders[1], isDirectory: true, isLink: false, size: 0, modified: .now))
        XCTAssertEqual(w.tabs.count, 3)
        XCTAssertEqual(w.pane.root.path, folders[1].path)
    }

    @MainActor func testPaletteRunsSynchronouslyAndSearchesHere() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        w.pane.start()
        defer { w.pane.leave() }
        try await eventually { w.pane.rows.count == 4 }
        w.palette.prepare()
        w.present(.command)
        XCTAssertTrue(w.palette.visible)
        XCTAssertNil(w.dialog)
        w.palette.filter("@resume")
        try await eventually { w.palette.results.first?.title == "Resume.md" }
        XCTAssertEqual(w.palette.results.count, 1)
        w.palette.filter(">new folder")
        XCTAssertEqual(w.palette.results.first?.title, Action.folder.rawValue)
        w.palette.choose(0)
        XCTAssertFalse(w.palette.visible)
        XCTAssertEqual(w.dialog, .newFolder)
    }

    @MainActor func testTabLayoutRoundTripAndReopen() throws {
        let w = Workspace(root: root)
        w.newTab(folders[0])
        w.split(folders[1], stacked: true)
        w.page.ratio = 0.63
        w.pane.changeSort(.created)
        w.pane.toggleColumn(.created)
        let saved = try JSONEncoder().encode(TabState(w.page))
        let copy = try XCTUnwrap(try JSONDecoder().decode(TabState.self, from: saved).restore(in: w))
        XCTAssertEqual(copy.left.root.path, folders[0].path)
        XCTAssertEqual(copy.right?.root.path, folders[1].path)
        XCTAssertEqual(copy.active.sort, .created)
        XCTAssertTrue(copy.active.columns.contains(.created))
        XCTAssertTrue(copy.stacked)
        XCTAssertEqual(copy.ratio, 0.63, accuracy: 0.01)
        w.close(w.page)
        XCTAssertEqual(w.tabs.count, 1)
        w.reopen()
        XCTAssertTrue(w.page.stacked)
        w.swapPanes()
        XCTAssertTrue(w.pane === w.page.left)
        w.pane.resetColumns()
    }

    @MainActor func testPaletteRestrictsCommandsAndOpensTypedDirectory() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        w.pane.start()
        defer { w.pane.leave() }
        try await eventually { w.pane.rows.count == 4 }
        w.newTab(folders[0])
        defer { w.tabs.first?.active.leave() }
        w.palette.show(.command, query: ">")
        XCTAssertFalse(w.palette.results.isEmpty)
        XCTAssertTrue(w.palette.results.allSatisfy { $0.target.isCommand })
        w.palette.show(.jump, query: root.path + "/")
        try await eventually { w.palette.results.count == 4 }
        XCTAssertEqual(w.palette.results.first?.title, root.compactPath)
        w.palette.choose(0)
        XCTAssertEqual(w.pane.root.path, root.path)
        w.palette.show(.jump, query: "./Tiny/")
        w.palette.choose(-1)
        try await eventually { !w.palette.visible }
        XCTAssertEqual(w.pane.root.path, folders[2].path)
    }

    func testCompareUniqueDifferentAndNewer() {
        func sample(_ name: String, _ date: Double, _ size: Int64 = 10) -> Entry {
            Entry(
                url: root.appendingPathComponent(name), isDirectory: false, isLink: false,
                size: size, modified: Date(timeIntervalSince1970: date))
        }
        let a = [sample("A", 2), sample("B", 3), sample("C", 4), sample("D", 10)]
        let b = [sample("B", 1), sample("C", 4), sample("D", 10, 5), sample("E", 4)]
        let diff = PaneComparison(a, b)
        XCTAssertEqual(diff.left.newer, [1])
        XCTAssertEqual(diff.left.unique, [0])
        XCTAssertEqual(diff.left.changed, [1, 3])
        XCTAssertEqual(diff.right.changed, [0, 2])
        XCTAssertEqual(diff.right.unique, [3])
        XCTAssertTrue(diff.right.newer.isEmpty)
    }

    @MainActor func testFolderRenameFollowsShelfPinsAndOtherWindowThroughUndoRedo() async throws {
        let w = Workspace(root: root)
        let original = folders[0]
        let new = root.appendingPathComponent("New location", isDirectory: true)
        let other = Workspace(root: original, sharing: w.library)
        let p = other.pane
        let collected = original.appendingPathComponent("contents.bin")
        let unrelated = root.appendingPathComponent("Images-2", isDirectory: true)
        try FileManager.default.createDirectory(at: unrelated, withIntermediateDirectories: false)
        w.collect([original, collected, unrelated])
        w.togglePin(original)
        other.newTab(original)
        other.close(other.page)
        p.start()
        defer { p.leave() }
        p.query = "contents"
        other.saveSearch()
        try await eventually { !p.loading && p.firstSelected?.id == collected.path }
        let ids = w.pins.map(\.id)
        func check(_ folder: URL) {
            let file = folder.appendingPathComponent("contents.bin")
            XCTAssertNil(w.error)
            XCTAssertNil(p.error)
            XCTAssertEqual(p.root.path, folder.path)
            XCTAssertEqual(p.query, "contents")
            XCTAssertEqual(p.firstSelected?.id, file.path)
            XCTAssertEqual(w.pins.map(\.path), [folder.path, folder.path])
            XCTAssertEqual(w.pins.map(\.id), ids)
            XCTAssertEqual(w.recent.first, folder.path)
            XCTAssertEqual(other.closed.first?.left.path, folder.path)
            XCTAssertEqual(other.shelf.map(\.path), [folder.path, file.path, unrelated.path])
            XCTAssertEqual(other.shelf.map(\.hasDirectoryPath), [true, false, true])
        }
        w.run(.rename([(original, new.lastPathComponent)]), "Renaming")
        try await eventually { w.activity == nil && !p.loading }
        check(new)
        w.run(nil, "Undo")
        try await eventually { w.activity == nil && !p.loading }
        check(original)
        w.run(nil, "Redo", redo: true)
        try await eventually { w.activity == nil && !p.loading }
        check(new)
        try Data().write(to: new.appendingPathComponent("more-contents.txt"))
        try await eventually(5) { p.rows.count == 2 }
        other.reopen()
        XCTAssertEqual(other.pane.root.path, new.path)
        XCTAssertEqual(other.tabs.count, 2)
    }

    @MainActor func testShelfFollowsSwapsAndGroupingWithoutTrackingCopiesOrFailedMoves() async throws {
        let w = Workspace(root: root)
        let a = folders[0]
        let b = folders[1]
        let file = a.appendingPathComponent("contents.bin")
        let other = b.appendingPathComponent("contents.bin")
        w.collect([file, other])
        w.run(.rename([(a, b.lastPathComponent), (b, a.lastPathComponent)]), "Renaming")
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        XCTAssertEqual(w.shelf.map(\.path), [other.path, file.path])
        w.run(.copy([a], folders[2]), "Copying")
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        XCTAssertEqual(w.shelf.map(\.path), [other.path, file.path])
        w.run(.move([a], folders[2]), "Moving")
        try await eventually { w.activity == nil }
        XCTAssertNotNil(w.error)
        w.error = nil
        XCTAssertEqual(w.shelf.map(\.path), [other.path, file.path])
        w.run(.group([a, b], root, "Group"), "Grouping")
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        let new = root.appendingPathComponent("Group", isDirectory: true)
        XCTAssertEqual(w.shelf.map(\.path), ["\(new.path)/Big/contents.bin", "\(new.path)/Images/contents.bin"])
        XCTAssertEqual(try Data(contentsOf: w.shelf[0]).count, 105)
        XCTAssertEqual(try Data(contentsOf: w.shelf[1]).count, 400)
    }

    @MainActor func testFolderMoveFollowsCustomViewAndHistoryOnInactiveTabs() async throws {
        let prefs = Preferences.shared
        let old = (prefs.rememberFolderViews, prefs.startPath)
        prefs.rememberFolderViews = true
        defer {
            prefs.startPath = old.1
            prefs.rememberFolderViews = false
            prefs.rememberFolderViews = old.0
        }
        let src = folders[0]
        let dst = folders[2].appendingPathComponent(src.lastPathComponent, isDirectory: true)
        prefs.startPath = src.path
        let w = Workspace(root: src)
        let p = w.pane
        p.mode = .list
        p.columns = [.name, .created]
        p.changeSort(.created)
        p.go(folders[1])
        p.back()
        try await eventually { !p.loading }
        w.newTab(root)
        let second = w.pane
        second.go(src)
        second.go(root)
        try await eventually { !second.loading }
        w.run(.move([src], folders[2]), "Moving")
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        XCTAssertEqual(prefs.startPath, dst.path)
        XCTAssertEqual(Preferences().folderViews.first?.path, dst.path)
        XCTAssertEqual(p.root.path, dst.path)
        XCTAssertEqual(p.future.first?.root.path, folders[1].path)
        XCTAssertEqual(second.past.last?.root.path, dst.path)
        XCTAssertFalse(p.loading)
        second.back()
        try await eventually { !second.loading }
        XCTAssertNil(second.error)
        XCTAssertEqual(second.root.path, dst.path)
        XCTAssertEqual(second.columns, [.name, .created])
        XCTAssertEqual(second.sort, .created)
        p.start()
        defer { p.leave() }
        try await eventually { !p.loading && p.rows.first?.url.deletingLastPathComponent().path == dst.path }
        w.run(nil, "Undo")
        try await eventually { w.activity == nil && !p.loading }
        XCTAssertEqual(p.root.path, src.path)
        XCTAssertEqual(p.rows.first?.url.deletingLastPathComponent().path, src.path)
        XCTAssertEqual(prefs.startPath, src.path)
        XCTAssertEqual(Preferences().folderViews.first?.path, src.path)
    }

    @MainActor func testFolderTransferMenuUsesExplicitDestinationAndLeavesCurrentFolderInPlace() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let w = Workspace(root: root)
        let p = w.pane
        p.start()
        defer { p.leave() }
        try await eventually { !p.loading && p.rows.count == 4 }
        let destination = folders[2]
        p.selection = IndexSet(integer: try XCTUnwrap(p.rows.firstIndex { $0.id == destination.path }))
        let actions = FolderTransfers(w: w, folder: destination)
        XCTAssertEqual(actions.commands, [.paste, .moveHere])
        let source = root.appendingPathComponent("Resume.md")
        let another = folders[1].appendingPathComponent("Other.md")
        try Data(count: 35).write(to: another)
        w.collect([source])
        let menu = w.contextMenu()
        let items = try XCTUnwrap(menu.item(withTitle: actions.title)?.submenu)
        XCTAssertEqual(items.items.filter { !$0.isSeparatorItem }.count, 5)
        let copy = try XCTUnwrap(items.item(withTitle: actions.label(.copyShelf)) as? BlockItem)
        copy.invoke()
        try await eventually { w.activity == nil && !p.loading }
        XCTAssertNil(w.error)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("Resume.md")).count, 12)
        XCTAssertEqual(w.shelf, [source])
        XCTAssertEqual(p.firstSelected?.id, destination.path)
        XCTAssertTrue(board.writeObjects([another as NSURL]))
        actions.perform(.paste, from: board)
        try await eventually { w.activity == nil && !p.loading }
        XCTAssertNil(w.error)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("Other.md")).count, 35)
        XCTAssertTrue(FileManager.default.fileExists(atPath: another.path))
        let side = FolderTransfers(w: w, folder: folders[0])
        side.perform(.moveHere, from: board)
        try await eventually { w.activity == nil && !p.loading }
        XCTAssertNil(w.error)
        XCTAssertFalse(FileManager.default.fileExists(atPath: another.path))
        XCTAssertEqual(try Data(contentsOf: folders[0].appendingPathComponent("Other.md")).count, 35)
        side.perform(.moveShelf, from: board)
        try await eventually { w.activity == nil && !p.loading }
        XCTAssertNil(w.error)
        XCTAssertTrue(w.shelf.isEmpty)
        XCTAssertEqual(p.root.path, root.path)
        XCTAssertEqual(p.firstSelected?.id, destination.path)
        XCTAssertEqual(try Data(contentsOf: folders[0].appendingPathComponent("Resume.md")).count, 12)
    }

    @MainActor func testCollectAcrossFoldersCopyAndMove() async throws {
        let w = Workspace(root: folders[2])
        let first = folders[0].appendingPathComponent("alpha.txt")
        let second = folders[1].appendingPathComponent("bravo.txt")
        try Data(count: 12).write(to: first)
        try Data(count: 34).write(to: second)
        w.collect([first])
        w.collect([first, second])
        XCTAssertEqual(w.shelf.count, 2)
        XCTAssertTrue(w.shelfVisible)
        w.transferShelf(move: false)
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        XCTAssertEqual(w.shelf.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertEqual(try Data(contentsOf: folders[2].appendingPathComponent("bravo.txt")).count, 34)
        w.transferShelf(move: true)
        try await eventually { w.activity == nil }
        XCTAssertNotNil(w.error, "A move must stop if it would replace an existing file")
        XCTAssertEqual(w.shelf.count, 2)
        w.error = nil
        w.newTab(root)
        w.transferShelf(move: true)
        try await eventually { w.activity == nil }
        XCTAssertNil(w.error)
        XCTAssertTrue(w.shelf.isEmpty)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("alpha.txt")).count, 12)
        XCTAssertFalse(FileManager.default.fileExists(atPath: second.path))
        w.perform(.undo)
        try await eventually { w.activity == nil }
        XCTAssertEqual(try Data(contentsOf: second).count, 34)
    }

    @MainActor func testSlideshowOnlyIncludesPhotosAndKeepsCurrentOnShuffle() async throws {
        let w = Workspace(root: root)
        let p = w.pane
        p.rows = ["A.jpg", "B.txt", "C.heic", "D.png", "F.mp3"].map {
            Entry(url: root.appendingPathComponent($0), isDirectory: false, isLink: false, size: 12, modified: Date())
        }
        let photos = Gallery.images(in: p.rows, selection: [])
        XCTAssertEqual(photos.map(\.name), ["A.jpg", "C.heic", "D.png"])
        XCTAssertEqual(Gallery.images(in: p.rows, selection: [0, 1, 3]).map(\.name), ["A.jpg", "D.png"])
        let g = Gallery(p, entries: photos, index: 1, preserveSelection: false)
        g.toggleShuffle()
        XCTAssertEqual(g.item.name, "C.heic")
        g.toggleShuffle()
        XCTAssertEqual(g.index, 1)
        g.interval = 1
        g.togglePlayback()
        try await eventually(2.5) { g.index == 2 }
        g.loop = false
        g.step(1)
        XCTAssertFalse(g.playing)
        XCTAssertEqual(g.item.name, "D.png")
        g.loop = true
        g.step(1)
        XCTAssertEqual(g.item.name, "A.jpg")
        g.close()
    }
}
