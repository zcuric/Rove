import Foundation
import XCTest

@testable import RoveCore

final class FolderCacheTests: XCTestCase {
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
        // FSEvents may coalesce fixture creation with the first watched batch.
        // Drain it before making assertions about repeat notification counts.
        try await Task.sleep(for: .milliseconds(350))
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

    @MainActor func testInspectorWaitsForPendingChildRetryBeforePublishing() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let child = root.appendingPathComponent("recently edited", isDirectory: true)
        try fm.createDirectory(at: child, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try Data(count: 55).write(to: child.appendingPathComponent("value"))
        // Drain file creation events before isolating the single invalidation.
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
        let request = Task { await parent.update() }
        defer { request.cancel() }
        for _ in 0..<90 where parent.result == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(parent.result?.bytes, 55)
        XCTAssertEqual(item.result?.bytes, 55)
        XCTAssertEqual(parent.completedChildBytes, 55)
        XCTAssertEqual(store.totals.count, 2)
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
        try Data(count: 9).write(to: folders[2].appendingPathComponent("value"))
        for _ in 0..<100 where parent.result != nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNil(parent.result)
        await parent.update()
        XCTAssertEqual(parent.result?.bytes, 2154)
        for _ in 0..<90 where parent.completedChildBytes != 2154 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(parent.completedChildBytes, 2154)
    }
}
