import Foundation
import RoveCore
import XCTest

@testable import Rove

final class PerformanceTests: XCTestCase {
    @MainActor func testPhotoDecodeBenchmark() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["ROVE_BENCHMARK"] == "1", let base = env["ROVE_UI_FIXTURE"] else {
            throw XCTSkip("Set ROVE_BENCHMARK and ROVE_UI_FIXTURE to sample 4K decodes")
        }
        let source = URL.folder(base).appendingPathComponent("Photos", isDirectory: true)
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("RovePhoto-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let names = try FileIndex().list(source, hidden: false).filter { Icons.isImage($0) && !$0.dataless }
        XCTAssertEqual(names.count, 12)
        for file in names {
            try fm.copyItem(at: file.url, to: root.appendingPathComponent(file.name, isDirectory: false))
        }
        let entries = try FileIndex().list(root, hidden: false)
        var cold = [Double]()
        var warm = [Double]()
        for entry in entries {
            XCTAssertNil(Icons.cachedThumbnail(entry, size: 1280))
            let start = CFAbsoluteTimeGetCurrent()
            let image = await Icons.thumbnail(entry, size: 1280)
            let available = CFAbsoluteTimeGetCurrent()
            let again = await Icons.thumbnail(entry, size: 1280)
            let end = CFAbsoluteTimeGetCurrent()
            XCTAssertNotNil(image)
            XCTAssertTrue(image === again)
            XCTAssertEqual(Icons.originalSize(entry), CGSize(width: 3840, height: 2160))
            cold.append((available - start) * 1000)
            warm.append((end - available) * 1000)
        }
        XCTAssertEqual(cold.count, 12)
        func summary(_ values: [Double]) -> String {
            let sorted = values.sorted()
            guard let first = sorted.first, let last = sorted.last else { return "empty" }
            let median = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
            return String(format: "median %.4f, range %.4f–%.4f ms", median, first, last)
        }
        print("12 JPEGs 3840 x 2160, uncached \(summary(cold)), immediate hits \(summary(warm))")
    }

    func testSortBenchmarks() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ROVE_BENCHMARK"] == "1")
        let root = URL(fileURLWithPath: "/tmp/example", isDirectory: true)
        var entries = [Entry]()
        var totals = [String: FolderSize]()
        for i in 0..<50_000 {
            let n = (i * 6791) % 50_000
            let url = root.appendingPathComponent(String(format: "Photo-%05d.jpg", n), isDirectory: true)
            let entry = Entry(
                url: url, isDirectory: true, isLink: false, size: 0,
                modified: Date(timeIntervalSince1970: Double(n)))
            entries.append(entry)
            totals[entry.id] = FolderSize(bytes: Int64(n), files: i, skipped: 0)
        }
        for order in [Order.name, .modified, .size] {
            var samples = [Double]()
            for _ in 0..<3 {
                let start = CFAbsoluteTimeGetCurrent()
                let result = order.sorted(entries, ascending: true, foldersFirst: true, totals: totals)
                samples.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
                XCTAssertEqual(result.first?.name, "Photo-00000.jpg")
                XCTAssertEqual(result.last?.name, "Photo-49999.jpg")
            }
            print("50k mixed-order \(order.rawValue) sort median \(samples.sorted()[1]) ms")
        }
    }

    @MainActor func testCommittedMoveRefreshBenchmark() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ROVE_BENCHMARK"] == "1")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let folders = ["Left", "Right"].map { root.appendingPathComponent($0, isDirectory: true) }
        for folder in folders { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        let source = folders[0].appendingPathComponent("clip")
        try Data(count: 4096).write(to: source)

        // Both live caches see the exact same writes. One relies on macOS
        // events alone. The other also receives the committed operation.
        let caches = [FolderSizeCache(), FolderSizeCache()]
        let paths = folders.map(\.path)
        let inventory = FolderInventory(paths: paths)
        let id = UUID()
        var target = 0
        var observed = [ContinuousClock.Instant?](repeating: nil, count: caches.count)
        for (i, cache) in caches.enumerated() {
            cache.track(id, root: root, inventory: inventory, visible: paths) { [weak cache] _ in
                if observed[i] == nil, cache?.totals[paths[target]]?.bytes == 4096,
                    cache?.totals[paths[1 - target]]?.bytes == 0
                {
                    observed[i] = .now
                }
            }
        }
        defer { for cache in caches { cache.untrack(id) } }
        try await eventually(8) { observed.allSatisfy { $0 != nil } }
        let inspectors = folders.map { caches[1].meter(for: $0) }
        let operations = FileOperations()
        for iteration in 0..<10 {
            try await Task.sleep(for: .milliseconds(100))
            target = 1 - target
            observed = [nil, nil]
            let command: FileOperations.Command = target == 1 ? .apply(.move([source], folders[1])) : .undo
            let start = ContinuousClock.now
            let result = try await operations.execute(command)
            caches[1].didCommit(result)
            try await eventually(8) { observed.allSatisfy { $0 != nil } }
            let ms = try observed.map { start.duration(to: try XCTUnwrap($0)) / .milliseconds(1) }
            print("Move refresh ms,\(iteration),\(ms[0]),\(ms[1])")
            // A second notification can arrive after timing stops.
            try await eventually(8) {
                inspectors[target].result?.bytes == 4096 && inspectors[1 - target].result?.bytes == 0
            }
        }
    }

    @MainActor func testFolderSchedulingBenchmark() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ROVE_BENCHMARK"] == "1")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let folders = (0..<1_000).map { root.appendingPathComponent("folder-\($0)", isDirectory: true) }
        let watched = try XCTUnwrap(folders.last)
        for folder in folders {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("data")
            if folder == watched {
                try await writeLastFixtureFile(Data(count: 12), to: file)
            } else {
                try Data(count: 12).write(to: file)
            }
        }
        let cache = FolderSizeCache()
        let id = UUID()
        defer { cache.untrack(id) }
        let inventory = FolderInventory(paths: folders.map(\.path))
        let visible = folders.suffix(24).map(\.path)
        let start = CFAbsoluteTimeGetCurrent()
        var first24 = 0.0
        var complete = 0.0
        var waiting = Set(visible)
        let keyToWatch = watched.path
        var expected: Int64 = 0
        var observed: ContinuousClock.Instant?
        cache.track(id, root: root, inventory: inventory, visible: visible) { key in
            // Concurrent walks may finish in a different order than they start.
            if cache.totals[key] != nil, waiting.remove(key) != nil, waiting.isEmpty {
                first24 = (CFAbsoluteTimeGetCurrent() - start) * 1000
            }
            if cache.totals.count == 1000, complete == 0 { complete = (CFAbsoluteTimeGetCurrent() - start) * 1000 }
            if key == keyToWatch, observed == nil, cache.totals[key]?.bytes == expected {
                observed = .now
            }
        }
        try await eventually(10) { complete > 0 }
        XCTAssertTrue(waiting.isEmpty)
        XCTAssertGreaterThan(first24, 0)
        XCTAssertLessThanOrEqual(first24, complete)
        let warm = CFAbsoluteTimeGetCurrent()
        for path in visible { XCTAssertEqual(cache.meter(for: URL.folder(path)).result?.bytes, 12) }
        let warmDuration = (CFAbsoluteTimeGetCurrent() - warm) * 1000
        print(
            "1000 folders with one file. First 24 visible \(first24) ms, all \(complete) ms, 24 inspector cache hits \(warmDuration) ms"
        )
        // Include the write and the real file event. Record completion in
        // the cache callback so the test polling interval adds no latency.
        let inspector = cache.meter(for: watched)
        let parent = cache.meter(for: root)
        var samples = [Double]()
        for count in 13...17 {
            try await Task.sleep(for: .milliseconds(500))
            try await eventually(5) { cache.totals.count == 1000 }
            let bytes = Data(count: count)
            expected = Int64(count)
            observed = nil
            let save = ContinuousClock.now
            try bytes.write(to: watched.appendingPathComponent("data"))
            try await eventually(5) { observed != nil }
            let elapsed = save.duration(to: try XCTUnwrap(observed)).components
            samples.append(Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15)
            XCTAssertEqual(inspector.result?.bytes, expected)
            // The visible folder can finish first when FSEvents coalesces
            // changes. Check the live subtotal immediately, then require
            // every sibling and the final subtotal. Timing stops above.
            XCTAssertEqual(parent.completedChildBytes, cache.totals.values.reduce(0) { $0 + $1.bytes })
            try await eventually(5) { cache.totals.count == folders.count }
            XCTAssertEqual(parent.completedChildBytes, 999 * 12 + expected)
        }
        print("Five isolated saves to visible folder. Cache refresh median \(samples.sorted()[2]) ms")
    }
}
