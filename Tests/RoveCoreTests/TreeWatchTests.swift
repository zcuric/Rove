import Foundation
import XCTest

@testable import RoveCore

final class TreeWatchTests: XCTestCase {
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
