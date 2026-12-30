import AppKit
import RoveCore
import XCTest

@testable import Rove

final class DirectoryHistoryTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var child: URL { root.appendingPathComponent("Album", isDirectory: true) }
    var file: URL { child.appendingPathComponent("material.txt", isDirectory: false) }
    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        try Data(count: 31).write(to: file)
    }
    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }
    @MainActor private func ready() async throws -> Workspace {
        try await writeLastFixtureFile(Data(count: 11), to: child.appendingPathComponent(".secret"))
        let w = Workspace(root: root)
        let p = w.pane
        if p.hidden { p.hidden = false }
        p.start()
        // The creation events from the fixture can still be in the first
        // FSEvents batch. A pending refresh must not be cached.
        try await eventually { p.canKeepListing && p.rows.count == 1 }
        p.selection = IndexSet(integer: 0)
        return w
    }
    @MainActor func testReturnReusesIndexAndRestoresParentSelection() async throws {
        let w = try await ready()
        let p = w.pane
        defer { p.leave() }
        let parentIndex = p.index
        p.go(child)
        try await eventually { !p.loading && p.rows.count == 1 }
        let childIndex = p.index
        XCTAssertFalse(parentIndex === childIndex)
        XCTAssertEqual(p.rows.first?.name, "material.txt")
        p.up()
        XCTAssertTrue(p.index === parentIndex)
        XCTAssertEqual(p.firstSelected?.id, child.path)
        XCTAssertFalse(p.loading)
        p.go(child)
        XCTAssertTrue(p.index === childIndex)
        XCTAssertEqual(p.rows.first?.size, 31)
        XCTAssertTrue(p.selection.isEmpty)
        p.query = "mtrl"
        try await eventually { !p.loading && p.firstSelected?.id == self.file.path }
        XCTAssertEqual(p.firstSelected?.size, 31)
    }
    @MainActor func testWatchRebindsWhenFolderIsReplacedAtSamePath() async throws {
        let first = await DirectoryWatch.connect(child.path, stamp: true) {}
        let original = try XCTUnwrap(first.watch)
        XCTAssertNotNil(first.stamp)
        let unchanged = await DirectoryWatch.connect(child.path, using: original, stamp: true) {}
        XCTAssertTrue(unchanged.watch === original)
        try FileManager.default.moveItem(at: child, to: root.appendingPathComponent("Previous"))
        let missing = await DirectoryWatch.connect(child.path, using: original, stamp: true) {}
        XCTAssertNil(missing.watch)
        XCTAssertNil(missing.stamp)
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: false)
        var received = false
        let live = await DirectoryWatch.connect(child.path, using: original, stamp: true) { received = true }
        let replacement = try XCTUnwrap(live.watch)
        defer { withExtendedLifetime(replacement) {} }
        XCTAssertFalse(replacement === original)
        XCTAssertNotNil(live.stamp)
        XCTAssertNotEqual(first.stamp?.inode, live.stamp?.inode)
        try Data().write(to: file)
        try await eventually { received }
    }

    @MainActor func testDirectoryReplacementAndHiddenStateNeverReuseOldRows() async throws {
        let w = try await ready()
        let p = w.pane
        defer { p.leave() }
        p.go(child)
        try await eventually { !p.loading }
        let oldIndex = p.index
        p.up()
        try FileManager.default.moveItem(at: child, to: root.appendingPathComponent("Previous"))
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: false)
        try Data(count: 74).write(to: file)
        try Data(count: 51).write(to: child.appendingPathComponent(".more"))
        p.go(child)
        try await eventually { !p.loading }
        XCTAssertFalse(p.index === oldIndex)
        XCTAssertEqual(p.rows.count, 1)
        XCTAssertEqual(p.rows.first?.size, 74)
        p.up()
        p.hidden = true
        try await eventually { !p.loading }
        p.go(child)
        try await eventually { !p.loading }
        XCTAssertEqual(Set(p.rows.map(\.name)), ["material.txt", ".more"])
    }
    @MainActor func testEditsWhileAwayInvalidateCachedMetadataAndSearch() async throws {
        let w = try await ready()
        let p = w.pane
        defer { p.leave() }
        p.go(child)
        try await eventually { !p.loading }
        let prior = p.index
        p.up()
        try await eventually { !p.loading }
        let writer = try FileHandle(forWritingTo: file)
        try writer.write(contentsOf: Data(count: 103))
        try writer.close()
        try await eventually(5) { w.library.history.count == 0 }
        p.go(child)
        try await eventually { !p.loading }
        XCTAssertFalse(p.index === prior)
        XCTAssertEqual(p.rows.first?.size, 103)
        p.query = "size:>80b"
        try await eventually { !p.loading }
        XCTAssertEqual(p.rows.first?.id, file.path)
    }
    @MainActor func testInspectorScanOpensWithUsableSearchIndex() async throws {
        let w = try await ready()
        let p = w.pane
        let prefs = Preferences.shared
        let saved = prefs.preloadFolders
        prefs.preloadFolders = true
        defer {
            p.leave()
            prefs.preloadFolders = saved
        }
        let entry = try XCTUnwrap(p.firstSelected)
        let preview = await w.library.history.preview(entry, pane: p)
        XCTAssertEqual(preview?.count, 1)
        XCTAssertEqual(preview?.directBytes, 31)
        XCTAssertEqual(preview?.sample.first?.name, "material.txt")
        XCTAssertEqual(w.library.history.count, 1)
        p.go(child)
        XCTAssertFalse(p.loading)
        XCTAssertEqual(p.rows.first?.id, file.path)
        p.query = "mtrl"
        try await eventually { !p.loading && p.firstSelected?.id == self.file.path }
    }
    @MainActor func testRefiningSameResultKeepsItsPreviewUntilRefresh() async throws {
        let w = try await ready()
        let p = w.pane
        defer { p.leave() }
        let version = p.itemPreviewVersion
        let initialRows = p.revision
        for query in ["Al", "Alb", "Album"] {
            p.query = query
            try await eventually { !p.loading && p.firstSelected?.id == self.child.path }
            XCTAssertEqual(p.itemPreviewVersion, version)
            XCTAssertEqual(p.revision, initialRows + 1)
        }
        p.refresh()
        try await eventually { !p.loading }
        XCTAssertNotEqual(p.itemPreviewVersion, version)
        XCTAssertEqual(p.firstSelected?.id, child.path)
    }

    @MainActor func testInvalidationDuringPreloadRechecksTheStillSelectedFolder() async throws {
        let w = try await ready()
        let p = w.pane
        defer { p.leave() }
        let history = w.library.history
        let entry = try XCTUnwrap(p.firstSelected)
        let file = self.file
        let result = await history.preview(entry, pane: p) { index, url, hidden, limit, order in
            let snapshot = try index.preparePreview(url, hidden: hidden, limit: limit, nameOrder: order)
            if snapshot.preview.directBytes == 31 {
                // Invalidate after the read but before its original result
                // can be installed, without depending on FSEvents timing.
                try Data(count: 245).write(to: file)
                await history.invalidate(url.path)
            }
            return snapshot
        }
        XCTAssertEqual(p.firstSelected?.id, entry.id)
        XCTAssertEqual(result?.directBytes, 245)
        XCTAssertEqual(result?.sample.first?.size, 245)
        let fresh = await history.preview(entry, pane: p)
        XCTAssertEqual(fresh?.directBytes, 245)
    }

    @MainActor func testRepeatedEditsUseAnUncachedSample() async throws {
        let w = try await ready()
        let p = w.pane
        defer { p.leave() }
        let history = w.library.history
        let entry = try XCTUnwrap(p.firstSelected)
        let file = self.file
        let sample = await history.preview(entry, pane: p) { index, url, hidden, limit, order in
            let snapshot = try index.preparePreview(url, hidden: hidden, limit: limit, nameOrder: order)
            let count = Int(snapshot.preview.directBytes)
            // Change the contents during both attempts. A third preload
            // would install an unverified snapshot in directory history.
            if count < 33 {
                try Data(count: count + 1).write(to: file)
                await history.invalidate(url.path)
            }
            return snapshot
        }
        XCTAssertEqual(sample?.directBytes, 33)
        XCTAssertEqual(history.count, 0)
    }

    @MainActor func testInvalidatedPreviewStopsWhenSelectionMoves() async throws {
        let w = try await ready()
        let p = w.pane
        defer { p.leave() }
        let history = w.library.history
        let entry = try XCTUnwrap(p.firstSelected)
        let cancelled = await history.preview(entry, pane: p) { index, url, hidden, limit, order in
            let snapshot = try index.preparePreview(url, hidden: hidden, limit: limit, nameOrder: order)
            await MainActor.run {
                p.selection = []
                history.invalidate(url.path)
            }
            return snapshot
        }
        XCTAssertNil(p.firstSelected)
        XCTAssertNil(cancelled)
        XCTAssertEqual(history.count, 0)
    }

    @MainActor func testParentRefreshDropsChildPreviewBeforeWatchDelivery() async throws {
        let w = try await ready()
        let p = w.pane
        defer { p.leave() }
        let entry = try XCTUnwrap(p.firstSelected)
        let history = w.library.history
        let before = await history.preview(entry, pane: p)
        XCTAssertEqual(before?.directBytes, 31)
        XCTAssertEqual(history.count, 1)
        // No suspension between the write and refresh. The directory's
        // timestamps alone cannot tell us the file's contents changed.
        try Data(count: 85).write(to: file)
        p.refresh()
        XCTAssertEqual(history.count, 0)
        let current = await history.preview(entry, pane: p)
        XCTAssertEqual(current?.directBytes, 85)
        XCTAssertEqual(current?.sample.first?.size, 85)
        try await eventually { !p.loading }
        XCTAssertEqual(p.firstSelected?.id, entry.id)
    }

    @MainActor func testEditingASelectedChildRefreshesItsInspector() async throws {
        let w = try await ready()
        let p = w.pane
        defer { p.leave() }
        let entry = try XCTUnwrap(p.firstSelected)
        let before = await w.library.history.preview(entry, pane: p)
        XCTAssertEqual(before?.directBytes, 31)
        let previous = p.itemPreviewVersion
        let revision = p.revision
        try Data(count: 85).write(to: file)
        try await eventually(5) { p.itemPreviewVersion != previous || p.revision != revision }
        let current = await w.library.history.preview(entry, pane: p)
        XCTAssertEqual(current?.directBytes, 85)
        XCTAssertEqual(current?.sample.first?.size, 85)
    }

    @MainActor func testInspectorOptOutAndLimitsStillShowChildren() async throws {
        let w = try await ready()
        let p = w.pane
        let prefs = Preferences.shared
        let saved = prefs.preloadFolders
        defer {
            p.leave()
            prefs.preloadFolders = saved
        }
        let entry = try XCTUnwrap(p.firstSelected)
        prefs.preloadFolders = false
        let preview = await w.library.history.preview(entry, pane: p)
        XCTAssertEqual(preview?.sample.first?.id, file.path)
        XCTAssertEqual(w.library.history.count, 0)
        prefs.preloadFolders = true
        p.hidden = true
        try await eventually { p.canKeepListing && p.firstSelected != nil }
        let cache = DirectoryHistory(itemLimit: 2, rowLimit: 1)
        let truncated = await cache.preview(entry, pane: p)
        XCTAssertEqual(truncated?.count, 2)
        XCTAssertEqual(truncated?.directBytes, 42)
        XCTAssertEqual(cache.count, 0)
        XCTAssertFalse(DirectoryMonitor.canCache("/Volumes/Slow/Share"))
        XCTAssertFalse(DirectoryMonitor.canCache("/Users/example/Library/CloudStorage/Work"))
    }
    @MainActor func testPendingFolderAccessLeavesAnotherPaneResponsive() async throws {
        let queue = DispatchQueue(label: "rove.test.blocked-directory")
        queue.suspend()
        var suspended = true
        defer { if suspended { queue.resume() } }
        let pending = DirectoryMonitor(root, queue: queue)
        let open = Task { await pending.beginScan() }
        let w = Workspace(root: child)
        let other = w.pane
        other.start()
        defer { other.leave() }
        try await eventually { !other.loading && other.rows.contains { $0.name == "material.txt" } }
        XCTAssertTrue(pending.needsWatch)
        XCTAssertFalse(pending.reusable)
        queue.resume()
        suspended = false
        await open.value
        XCTAssertTrue(pending.reusable)
    }

    @MainActor func testRestoredSplitKeepsAnUnavailableFolderAndCanRetry() async throws {
        let folder = root.appendingPathComponent("Disconnected", isDirectory: true)
        let w = Workspace(root: child)
        w.split(folder, stacked: true)
        let saved = TabState(w.page)
        let restored = try XCTUnwrap(saved.restore(in: w))
        let missing = try XCTUnwrap(restored.right)
        XCTAssertTrue(restored.stacked)
        XCTAssertTrue(restored.active === missing)
        XCTAssertEqual(missing.root, folder)
        restored.left.start()
        missing.start()
        defer {
            restored.left.leave()
            missing.leave()
        }
        try await eventually {
            missing.error != nil && !missing.loading && restored.left.rows.contains { $0.name == "material.txt" }
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data().write(to: folder.appendingPathComponent("Back.txt"))
        missing.refresh()
        try await eventually { missing.error == nil && missing.rows.first?.name == "Back.txt" }
        XCTAssertNil(TabState.savedFolder("relative"))
        XCTAssertNil(TabState.savedFolder("/tmp/missing\0file"))
    }

    @MainActor func testCancelledWatchCannotPublishAnUnverifiedSnapshot() async throws {
        let queue = DispatchQueue(label: "rove.test.cancelled-directory")
        let monitor = DirectoryMonitor(root, queue: queue)
        queue.suspend()
        let opening = Task { await monitor.beginScan() }
        await Task.yield()
        opening.cancel()
        queue.resume()
        await opening.value
        XCTAssertFalse(monitor.reusable)
        await monitor.beginScan()
        XCTAssertTrue(monitor.reusable)
        try Data().write(to: root.appendingPathComponent("New.txt"))
        XCTAssertFalse(monitor.reusable)
    }

    @MainActor func testOverlappingReadsKeepTheLatestMonitor() async throws {
        let queue = DispatchQueue(label: "rove.test.refresh-directory")
        let monitor = DirectoryMonitor(root, queue: queue)
        queue.suspend()
        let first = Task { await monitor.beginScan() }
        await Task.yield()
        first.cancel()
        let retry = Task { await monitor.beginScan() }
        await Task.yield()
        queue.resume()
        await first.value
        await retry.value
        XCTAssertTrue(monitor.reusable)
    }

    @MainActor func testFolderErrorsExplainTheRecovery() {
        for code in [EPERM, EACCES] {
            let denied = NSError(domain: NSPOSIXErrorDomain, code: Int(code))
            XCTAssertTrue(Pane.folderError(denied, at: child).contains("Files & Folders"))
        }
        let missing = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT))
        XCTAssertTrue(Pane.folderError(missing, at: child).contains("Album"))
        let other = NSError(domain: NSCocoaErrorDomain, code: Int(EPERM))
        XCTAssertEqual(Pane.folderError(other, at: child), other.localizedDescription)
    }

    @MainActor func testHistoryLimitsAndUnusedListingsAreEvicted() async throws {
        // A new child under the monitored root would refresh the live
        // pane during this test and turn a one-row snapshot into two.
        let fm = FileManager.default
        let third = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: third, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: third) }
        try await writeLastFixtureFile(Data(count: 12), to: third.appendingPathComponent("Example.txt"))
        let w = try await ready()
        let p = w.pane
        defer { p.leave() }
        let cache = DirectoryHistory(itemLimit: 2, rowLimit: 2)
        for folder in [root, child, third] {
            let monitor = DirectoryMonitor(folder)
            await monitor.beginScan()
            let index = FileIndex()
            let rows = try index.list(folder, hidden: p.hidden)
            XCTAssertEqual(rows.count, 1)
            let listing = DirectoryHistory.Snapshot(
                key: .init(p, destination: folder), rows: rows, index: index,
                inventory: FolderInventory(entries: rows, include: SizePolicy.automatic),
                monitor: monitor, selection: [])
            XCTAssertTrue(cache.store(listing))
        }
        XCTAssertEqual(cache.count, 2)
        XCTAssertNil(cache.take(.init(p)))
        XCTAssertNotNil(cache.take(.init(p, destination: child)))
        XCTAssertNil(cache.take(.init(p, destination: child)))
        cache.purge()
        XCTAssertEqual(cache.count, 0)
    }

    private enum OpenDuringRead: CaseIterable {
        case matching, edited, truncated, switched, hidden
    }

    @MainActor func testOpeningDuringAPreviewKeepsOneValidReaderEvenIfTheInspectorDisappears() async throws {
        try await openDuringRead(.matching)
    }

    @MainActor func testOpeningDuringAPreviewChecksForEditsBeforePublishing() async throws {
        try await openDuringRead(.edited)
    }

    @MainActor func testOpeningDuringATruncatedPreviewDoesNotPublishASample() async throws {
        try await openDuringRead(.truncated)
    }

    @MainActor func testNavigationCancelsClaimedPreviews() async throws {
        try await openDuringRead(.switched)
    }

    @MainActor func testChangingHiddenStateCancelsClaimedPreviews() async throws {
        try await openDuringRead(.hidden)
    }

    @MainActor private func openDuringRead(_ action: OpenDuringRead) async throws {
        let w = try await ready()
        let p = w.pane
        let history = w.library.history
        let prefs = Preferences.shared
        let saved = (prefs.preloadFolders, prefs.rememberFolderViews)
        prefs.preloadFolders = true
        prefs.rememberFolderViews = false
        let gate = SuspendedFolderRead()
        defer {
            gate.resume()
            p.leave()
            (prefs.preloadFolders, prefs.rememberFolderViews) = saved
        }
        let entry = try XCTUnwrap(p.firstSelected)
        let inspector = Task {
            await history.preview(entry, pane: p) { index, url, hidden, limit, order in
                let result = try index.preparePreview(
                    url, hidden: hidden, limit: action == .truncated ? 0 : limit, nameOrder: order)
                await gate.wait(index)
                return result
            }
        }
        try await eventually { gate.index != nil }
        p.go(child, select: [file])
        XCTAssertTrue(p.loading)
        inspector.cancel()
        switch action {
        case .edited: try Data().write(to: child.appendingPathComponent("new.txt"))
        case .switched: p.up()
        case .hidden: p.hidden = true
        case .matching, .truncated: break
        }
        gate.resume()
        let result = await inspector.value
        XCTAssertNil(result)
        try await eventually { !p.loading && !p.rows.isEmpty }
        switch action {
        case .matching:
            XCTAssertFalse(gate.cancelled)
            XCTAssertTrue(p.index === gate.index)
            XCTAssertEqual(p.firstSelected?.id, file.path)
            p.query = "mtrl"
            try await eventually { !p.loading && p.firstSelected?.id == self.file.path }
        case .edited:
            XCTAssertFalse(p.index === gate.index)
            XCTAssertEqual(Set(p.rows.map(\.name)), ["material.txt", "new.txt"])
            XCTAssertEqual(p.firstSelected?.id, file.path)
        case .truncated:
            XCTAssertFalse(p.index === gate.index)
            XCTAssertEqual(p.rows.map(\.name), ["material.txt"])
            XCTAssertEqual(p.firstSelected?.id, file.path)
        case .switched:
            XCTAssertEqual(p.root.path, root.path)
            XCTAssertEqual(p.rows.map(\.name), ["Album"])
        case .hidden:
            XCTAssertFalse(p.index === gate.index)
            XCTAssertEqual(Set(p.rows.map(\.name)), [".secret", "material.txt"])
        }
    }
}

@MainActor final class SuspendedFolderRead {
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var index: FileIndex?
    private(set) var cancelled = false

    func wait(_ index: FileIndex) async {
        self.index = index
        await withCheckedContinuation { continuation = $0 }
        cancelled = Task.isCancelled
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
}
