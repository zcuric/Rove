import Foundation
import XCTest

@testable import RoveCore

final class TreeWatchTests: XCTestCase {
    @MainActor func testDelayedStartReplaysAnEditMadeBeforeRegistration() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let nested = root.appendingPathComponent("Nested", isDirectory: true)
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let item = nested.appendingPathComponent("Audio.wav")
        try Data([1]).write(to: item)
        let queue = DispatchQueue(label: "watch.test.blocked", attributes: .initiallyInactive)
        var started = false
        defer { if !started { queue.activate() } }
        let changed = expectation(description: "edit during startup")
        changed.assertForOverFulfill = false
        let watch = try XCTUnwrap(
            TreeWatch(root, queue: queue) { paths in
                if paths?.contains(where: { $0.hasSuffix("/Nested/Audio.wav") }) == true {
                    changed.fulfill()
                }
            })
        try Data([1, 2, 3]).write(to: item)
        try await Task.sleep(for: .milliseconds(260))
        queue.activate()
        started = true
        await fulfillment(of: [changed], timeout: 5)
        XCTAssertTrue(watch.isValid)
    }

    @MainActor func testReleasedWatchDoesNotDeliverChangesAfterDelayedRegistration() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let queue = DispatchQueue(label: "watch.test.cancel", attributes: .initiallyInactive)
        let delivered = expectation(description: "released watcher")
        delivered.isInverted = true
        var watch = TreeWatch(root, queue: queue) { _ in delivered.fulfill() }
        let current = { [weak watch] in watch }
        XCTAssertNotNil(watch)
        watch = nil
        XCTAssertNil(current())
        queue.activate()
        try Data([1]).write(to: root.appendingPathComponent("after.txt"))
        await fulfillment(of: [delivered], timeout: 0.4)
    }

    @MainActor func testNestedEditDelivered() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = root.appendingPathComponent("deep", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = folder.appendingPathComponent("file.txt")
        try Data([1]).write(to: file)
        let changed = expectation(description: "nested edit")
        changed.assertForOverFulfill = false
        let watch = try XCTUnwrap(
            TreeWatch(root) { paths in
                if paths?.contains(where: { $0.hasSuffix("/deep/file.txt") }) != false { changed.fulfill() }
            })
        try Data([1, 2, 3]).write(to: file)
        await fulfillment(of: [changed], timeout: 4)
        withExtendedLifetime(watch) {}
    }
}
