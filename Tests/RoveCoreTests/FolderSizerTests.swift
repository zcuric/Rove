import Foundation
import XCTest

@testable import RoveCore

final class FolderSizerTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!

    private final class Reports: @unchecked Sendable {
        private let lock = NSLock()
        private var values = [FolderSize]()
        func record(_ size: FolderSize) { lock.withLock { values.append(size) } }
        var first: FolderSize? { lock.withLock { values.first } }
    }

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("RoveSize-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try fm.removeItem(at: root)
    }

    private func folder(_ path: String) throws -> URL {
        let url = root.appendingPathComponent(path, isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testProgressAndLogicalSize() throws {
        let hidden = try folder(".hidden")
        let package = try folder("Editor.app/Contents/MacOS")
        let direct = root.appendingPathComponent("readme")
        try Data(count: 35).write(to: direct)
        try Data(count: 200).write(to: root.appendingPathComponent(".secret"))
        try Data(count: 345).write(to: hidden.appendingPathComponent("data"))
        try Data(count: 5001).write(to: package.appendingPathComponent("Editor"))
        try fm.linkItem(at: direct, to: hidden.appendingPathComponent("hardlink"))
        try fm.createSymbolicLink(at: hidden.appendingPathComponent("loop"), withDestinationURL: root)
        try fm.createSymbolicLink(at: root.appendingPathComponent("alias"), withDestinationURL: direct)
        let reports = Reports()
        let size = try FolderSizer.measure(root) { reports.record($0) }
        XCTAssertEqual(reports.first?.bytes, 235)
        XCTAssertEqual(reports.first?.files, 2)
        XCTAssertEqual(size.bytes, 5616)
        XCTAssertEqual(size.files, 5)
        XCTAssertEqual(size.skipped, 0)
    }

    func testParentReuseKeepsHiddenAndUncachedChildren() throws {
        let cached = try folder("warm")
        let cold = try folder(".other")
        try Data(count: 12).write(to: cold.appendingPathComponent("file"))
        try Data(count: 10).write(to: root.appendingPathComponent("direct"))
        // A sentinel total proves the walk consumed the provided subtree.
        let result = try FolderSizer.measure(root, reusing: [cached.path: FolderSize(bytes: 89, files: 3, skipped: 1)])
        { _ in }
        XCTAssertEqual(result.bytes, 111)
        XCTAssertEqual(result.files, 5)
        XCTAssertEqual(result.skipped, 1)
    }

    func testSparseFileUsesLogicalLength() throws {
        let path = root.appendingPathComponent("sparse")
        try Data().write(to: path)
        let stream = try FileHandle(forWritingTo: path)
        defer { try? stream.close() }
        try stream.truncate(atOffset: 8_000_001)
        XCTAssertEqual(try FolderSizer.measure(root) { _ in }.bytes, 8_000_001)
    }

    func testEmptyAndInvalidRoot() throws {
        let empty = try folder("empty")
        let reports = Reports()
        let size = try FolderSizer.measure(empty) { reports.record($0) }
        XCTAssertEqual(size.bytes, 0)
        XCTAssertEqual(size.files, 0)
        XCTAssertEqual(size.skipped, 0)
        XCTAssertEqual(reports.first?.files, 0)
        let link = root.appendingPathComponent("alias")
        try fm.createSymbolicLink(at: link, withDestinationURL: empty)
        XCTAssertThrowsError(try FolderSizer.measure(link) { _ in })
        XCTAssertThrowsError(try FolderSizer.measure(root.appendingPathComponent("missing")) { _ in })
    }

    func testUnreadableSubtree() throws {
        let privateFolder = try folder("blocked")
        try Data(count: 10).write(to: privateFolder.appendingPathComponent("file"))
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: privateFolder.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: privateFolder.path) }
        try XCTSkipIf(fm.isReadableFile(atPath: privateFolder.path), "Process can bypass file permissions")
        let result = try FolderSizer.measure(root) { _ in }
        XCTAssertEqual(result.files, 0)
        XCTAssertEqual(result.skipped, 1)
    }

    func testCancellationOnFirstProgress() async throws {
        let inner = try folder("nested")
        try Data(count: 100).write(to: inner.appendingPathComponent("file"))
        let task = Task.detached { [root = root!] in
            try FolderSizer.measure(root) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(try FolderSizer.measure(root) { _ in }.files, 1)
    }

    func testBenchmark() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ROVE_BENCHMARK"] == "1")
        for group in 0..<100 {
            let dir = try folder("dir\(group)")
            for i in 0..<200 {
                try Data(count: i == 0 ? 123 : 0).write(to: dir.appendingPathComponent("item\(i)"))
            }
        }
        var timings = [Duration]()
        for _ in 0..<5 {
            let start = ContinuousClock.now
            let size = try FolderSizer.measure(root) { _ in }
            timings.append(start.duration(to: .now))
            XCTAssertEqual(size.files, 20_000)
            XCTAssertEqual(size.bytes, 12_300)
            XCTAssertEqual(size.skipped, 0)
        }
        print(
            "Rove: folder size on 20,000 files, 100 subfolders. Initial \(timings[0]), median of 5 \(timings.sorted()[2])."
        )
    }
}
