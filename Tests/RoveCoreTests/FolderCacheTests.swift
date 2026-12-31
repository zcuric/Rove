import Foundation
import XCTest

@testable import RoveCore

final class FolderCacheTests: XCTestCase {
    func testOneFileUpdatePreservesFoldersAndHandlesOverflowAndShrinkage() throws {
        func item(_ name: String, _ size: Int64, folder: Bool = false, link: Bool = false) -> Entry {
            Entry(
                url: URL(fileURLWithPath: "/" + name, isDirectory: folder),
                isDirectory: folder, isLink: link, size: size, modified: .distantPast)
        }
        let before = item("Log", 10)
        let box = item("Library", 0, folder: true)
        let old = FolderInventory(entries: [before, item("Other", 2), box])
        let grown = item("Log", 48)
        let change = try XCTUnwrap(old.replacingDirectFile(before, with: grown))
        XCTAssertEqual(old.directBytes, 12)
        XCTAssertEqual(change.directBytes, 50)
        XCTAssertEqual(change.membership, old.membership)
        XCTAssertEqual(change.paths, [box.id])
        XCTAssertEqual(change.replacingDirectFile(grown, with: item("Log", 0))?.directBytes, 2)
        XCTAssertNil(old.replacingDirectFile(before, with: item("Renamed", 10)))
        XCTAssertNil(old.replacingDirectFile(before, with: item("Log", 10, link: true)))
        XCTAssertNil(old.replacingDirectFile(before, with: item("Log", 0, folder: true)))
        XCTAssertNil(old.replacingDirectFile(item("Log", 20), with: before))
        let large = item("Log", Int64.max)
        let full = try XCTUnwrap(old.replacingDirectFile(before, with: large))
        XCTAssertEqual(full.directBytes, Int64.max)
        XCTAssertNil(full.replacingDirectFile(large, with: before))
    }

    @MainActor func testCommittedMoveExpiresNestedRowsAndIndependentMetersOnce() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("Album", isDirectory: true)
        let expanded = source.appendingPathComponent("Show", isDirectory: true)
        let independent = source.appendingPathComponent("Details", isDirectory: true)
        let sibling = root.appendingPathComponent("Albums", isDirectory: true)
        let target = root.appendingPathComponent("Shelf/deep", isDirectory: true)
        for folder in [expanded, independent, sibling, target] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(count: 12).write(to: folder.appendingPathComponent("file"))
        }

        // Obtain the real move batch before arming watches. The assertions
        // below run in one turn, independently of when FSEvents delivers it.
        let ops = FileOperations()
        let change = try await ops.execute(.apply(.move([source], target)))
        _ = try await ops.execute(.undo)
        let cache = FolderSizeCache()
        let detail = cache.meter(for: independent)
        let shelf = cache.meter(for: target.deletingLastPathComponent())
        await detail.update()
        await shelf.update()
        let paths = [source, expanded, sibling].map(\.path)
        let client = UUID()
        cache.track(client, root: root, inventory: FolderInventory(paths: paths), visible: paths) { _ in }
        defer { cache.untrack(client) }
        let tree = cache.meter(for: root)
        await tree.update()
        XCTAssertEqual(tree.result?.bytes, 48)
        XCTAssertEqual(cache.totals[expanded.path]?.bytes, 12)
        XCTAssertEqual(cache.totals[sibling.path]?.bytes, 12)
        let version = tree.version
        var notifications = [String: Int]()
        cache.observe(client) { notifications[$0, default: 0] += 1 }
        defer { cache.observe(client, nil) }
        cache.didCommit(change)
        XCTAssertNil(detail.result)
        XCTAssertNil(shelf.result)
        XCTAssertNil(tree.result)
        XCTAssertEqual(tree.version, version + 1)
        XCTAssertEqual(Set(cache.totals.keys), [sibling.path])
        XCTAssertEqual(tree.completedChildBytes, 12)
        XCTAssertEqual(
            Set(notifications.keys), [source.path, expanded.path, independent.path, shelf.root.path, root.path])
        XCTAssertTrue(notifications.values.allSatisfy { $0 == 1 })
    }

    @MainActor func testChangesDuringInitialDelay() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let meter = FolderSizeCache().meter(for: root)
        let task = Task { await meter.update() }
        try await Task.sleep(for: .milliseconds(20))
        try Data(count: 64).write(to: root.appendingPathComponent("late"))
        meter.invalidate()
        await task.value
        XCTAssertEqual(meter.result?.bytes, 64)
    }

    // Fixture creation can arrive long after a fixed delay on a busy Mac.
    // Wait for the last write before counting any subsequent notifications.
    @MainActor private func finishSetup(in folder: URL, name: String, bytes: Int) async throws {
        let written = expectation(description: "fixture creation delivered")
        written.assertForOverFulfill = false
        let watch = try XCTUnwrap(
            TreeWatch(folder) { paths in
                if paths?.contains(where: { $0.hasSuffix("/" + name) }) == true { written.fulfill() }
            })
        try Data(count: bytes).write(to: folder.appendingPathComponent(name))
        await fulfillment(of: [written], timeout: 5)
        XCTAssertTrue(watch.isValid)
    }

    @MainActor func testBurstOfWritesSettlesAtTheLatestSizeWithoutRecountingSiblings() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let changed = root.appendingPathComponent("\u{301}Éléments", isDirectory: true)
        let stable = root.appendingPathComponent("Unchanged", isDirectory: true)
        let branch = changed.appendingPathComponent("nested", isDirectory: true)
        try fm.createDirectory(at: branch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: stable, withIntermediateDirectories: false)
        // The first scalar can combine with the preceding slash in a Swift String.
        let file = branch.appendingPathComponent("\u{301}latest")
        try Data(count: 2).write(to: file)
        try await finishSetup(in: stable, name: "original", bytes: 5)
        let cache = FolderSizeCache(parallelism: 1)
        let id = UUID()
        defer { cache.untrack(id) }
        let rows = FolderInventory(paths: [changed.path, stable.path])
        var stableCount = 0
        cache.track(id, root: root, inventory: rows, visible: [changed.path]) { path in
            if path == stable.path, cache.totals[path] != nil { stableCount += 1 }
        }
        let parent = cache.meter(for: root)
        let inspector = cache.meter(for: changed)
        for _ in 0..<150 where parent.completedChildBytes != 7 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(inspector.result?.bytes, 2)
        XCTAssertEqual(stableCount, 1)
        for size in 101...109 {
            try Data(count: size).write(to: file)
            try await Task.sleep(for: .milliseconds(40))
        }
        for _ in 0..<200 where inspector.result?.bytes != 109 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(cache.totals[changed.path]?.bytes, 109)
        XCTAssertEqual(inspector.result?.bytes, 109)
        XCTAssertEqual(parent.completedChildBytes, 114)
        XCTAssertEqual(stableCount, 1)
    }

    @MainActor func testWarmHitAndNestedChange() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = root.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let item = folder.appendingPathComponent("item")
        try Data(count: 43).write(to: item)
        let store = FolderSizeCache()
        let meter = store.meter(for: root)
        await meter.update()
        XCTAssertEqual(meter.result?.bytes, 43)
        let cached = store.meter(for: root)
        XCTAssertTrue(meter === cached)
        XCTAssertEqual(cached.result?.bytes, 43)
        try Data(count: 7321).write(to: item)
        for _ in 0..<90 where meter.result != nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNil(meter.result, "nested edit should expire the total")
        await meter.update()
        XCTAssertEqual(meter.result?.bytes, 7321)
    }

    @MainActor func testVisibleRowsAreFirstAndShareAnInspectorResult() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let folders = (0..<8).map { root.appendingPathComponent("folder \($0)", isDirectory: true) }
        for (i, url) in folders.enumerated() {
            try fm.createDirectory(at: url.appendingPathComponent("deep"), withIntermediateDirectories: true)
            try Data(count: i + 1).write(to: url.appendingPathComponent("deep/file"))
        }
        try await finishSetup(in: root, name: ".ready", bytes: 0)
        let cache = FolderSizeCache(parallelism: 1)
        let client = UUID()
        let second = UUID()
        let visible = folders[6]
        let later = folders[4]
        let all = FolderInventory(paths: folders.map(\.path))
        var seen = [String]()
        cache.track(client, root: root, inventory: all, visible: [visible.path]) { key in
            if cache.totals[key] != nil {
                seen.append(key)
                if seen.count == 1 { cache.setVisible([later.path], for: client) }
            }
        }
        defer {
            cache.untrack(client)
            cache.untrack(second)
        }
        for _ in 0..<150 where cache.totals.count < folders.count { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(Array(seen.prefix(2)), [visible.path, later.path])
        XCTAssertEqual(Set(seen), Set(folders.map(\.path)))
        let inspector = cache.meter(for: visible)
        XCTAssertEqual(inspector.result?.bytes, 7)
        var repeatEvents = 0
        cache.track(second, root: root, inventory: all, visible: [visible.path]) { _ in repeatEvents += 1 }
        await inspector.update()
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(repeatEvents, 0)
        let otherHits = seen.filter { $0 == later.path }.count
        try Data(count: 4097).write(to: visible.appendingPathComponent("deep/file"))
        for _ in 0..<130 where inspector.result?.bytes != 4097 { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(cache.totals[visible.path]?.bytes, 4097)
        XCTAssertEqual(inspector.result?.bytes, 4097)
        XCTAssertEqual(seen.filter { $0 == later.path }.count, otherHits)
        XCTAssertGreaterThan(repeatEvents, 0)
    }

    @MainActor func testOffscreenRowsCanBeDeferredAndCancelled() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let dirs = (0..<14).map { root.appendingPathComponent("folder\($0)", isDirectory: true) }
        for dir in dirs { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        let cache = FolderSizeCache()
        let client = UUID()
        cache.track(
            client, root: root, inventory: FolderInventory(paths: dirs.map(\.path)),
            visible: [dirs[4].path], background: false
        ) { _ in }
        for _ in 0..<50 where cache.totals.isEmpty { try await Task.sleep(for: .milliseconds(15)) }
        XCTAssertEqual(Set(cache.totals.keys), [dirs[4].path])
        cache.setVisible([dirs[3].path], for: client)
        cache.untrack(client)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(Set(cache.totals.keys), [dirs[4].path])
    }

    @MainActor func testSubtotalExcludesInvalidatedSiblingsUntilTheyFinish() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let folders = (0..<3).map { root.appendingPathComponent("folder\($0)", isDirectory: true) }
        for (i, url) in folders.enumerated() {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(count: i + 2).write(to: url.appendingPathComponent("data"))
        }
        // Once the middle folder scrolls offscreen, a late creation event
        // would invalidate it too. Drain fixture writes before the two edits.
        try await finishSetup(in: root, name: ".ready", bytes: 0)
        let cache = FolderSizeCache(parallelism: 1)
        let client = UUID()
        defer { cache.untrack(client) }
        let parent = cache.meter(for: root)
        let paths = folders.map(\.path)
        let all = FolderInventory(paths: paths)
        cache.track(client, root: root, inventory: all, visible: paths, background: false) { _ in }
        for _ in 0..<100 where parent.completedChildBytes != 9 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(parent.completedChildBytes, 9)
        cache.setVisible([paths[2]], for: client)
        cache.invalidate(paths[0])
        cache.invalidate(paths[2])
        XCTAssertEqual(parent.completedChildBytes, 3)
        for _ in 0..<100 where cache.totals[paths[2]] == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(parent.completedChildBytes, 7)
        XCTAssertNil(cache.totals[paths[0]])
        cache.setVisible(paths, for: client)
        for _ in 0..<100 where parent.completedChildBytes != 9 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(parent.completedChildBytes, 9)
        XCTAssertEqual(cache.totals.count, 3)
    }

    @MainActor func testInspectorWaitsForPendingChildRetryBeforePublishing() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let child = root.appendingPathComponent("recently edited", isDirectory: true)
        try fm.createDirectory(at: child, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try Data(count: 55).write(to: child.appendingPathComponent("value"))
        // Drain file creation events before isolating the two invalidations.
        try await Task.sleep(for: .milliseconds(300))
        let store = FolderSizeCache(parallelism: 1)
        let id = UUID()
        defer { store.untrack(id) }
        let parent = store.meter(for: root)
        let item = store.meter(for: child)
        store.track(id, root: root, inventory: FolderInventory(paths: [child.path]), visible: []) { _ in }
        // Force a retry while the cursor is about to pass a background row.
        // The parent could otherwise walk the same subtree before its retry.
        item.invalidate()
        item.invalidate()
        let request = Task { await parent.update() }
        defer { request.cancel() }
        for _ in 0..<90 where parent.result == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(parent.result?.bytes, 55)
        XCTAssertEqual(item.result?.bytes, 55)
        XCTAssertEqual(parent.completedChildBytes, 55)
        XCTAssertEqual(store.totals.count, 2)
    }

    @MainActor func testChildInvalidationReachesCachedAncestorsAcrossWatches() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let parent = root.appendingPathComponent("Album", isDirectory: true)
        let child = parent.appendingPathComponent("Export", isDirectory: true)
        try fm.createDirectory(at: child, withIntermediateDirectories: true)
        try await finishSetup(in: child, name: "track", bytes: 55)

        // Inspect the deepest folder first, as when another pane is already
        // open there. Each ancestor then has its own event stream.
        let cache = FolderSizeCache()
        let leaf = cache.meter(for: child)
        let album = cache.meter(for: parent)
        let tree = cache.meter(for: root)
        for meter in [leaf, album, tree] {
            await meter.update()
            XCTAssertEqual(meter.result?.bytes, 55)
        }
        leaf.invalidate()
        XCTAssertNil(album.result)
        XCTAssertNil(tree.result)
        XCTAssertEqual(album.completedChildBytes, 0)
        XCTAssertEqual(tree.completedChildBytes, 0)
        XCTAssertTrue(cache.totals.isEmpty)
    }

    @MainActor func testInspectorOnListedParentDoesNotStarve() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let folders = (0..<40).map { root.appendingPathComponent("item-\($0)", isDirectory: true) }
        for d in folders {
            try fm.createDirectory(at: d, withIntermediateDirectories: true)
            try Data(count: 55).write(to: d.appendingPathComponent("value"))
        }
        let store = FolderSizeCache(parallelism: 1)
        let id = UUID()
        defer { store.untrack(id) }
        let parent = store.meter(for: root)
        store.track(
            id, root: root, inventory: FolderInventory(paths: folders.map(\.path)),
            visible: [folders[31].path]
        ) { _ in }
        let request = Task { await parent.update() }
        defer { request.cancel() }
        for _ in 0..<90 where parent.result == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(parent.result?.bytes, 2200)
        XCTAssertEqual(parent.completedChildBytes, 2200)
        XCTAssertEqual(store.totals.count, 41)
        // A late creation event for a sibling can also expire the parent.
        // Wait for this child's own invalidation before reading its new size.
        let target = store.meter(for: folders[2])
        let version = target.version
        try Data(count: 9).write(to: folders[2].appendingPathComponent("value"))
        for _ in 0..<100 where target.version == version { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertGreaterThan(target.version, version)
        XCTAssertNil(parent.result)
        await parent.update()
        XCTAssertEqual(target.result?.bytes, 9)
        XCTAssertEqual(parent.result?.bytes, 2154)
        for _ in 0..<90 where parent.completedChildBytes != 2154 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(parent.completedChildBytes, 2154)
    }
}
