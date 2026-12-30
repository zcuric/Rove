import Darwin
import Foundation
import QuartzCore
import RoveCore
import XCTest

@testable import Rove

/// Directory monitoring through to the published pane model, without a window.
/// All paths are freshly created for the run, including the hidden work file.
final class LiveFolderBenchmark: XCTestCase {
    private static func millisecondsOfCPU() -> Double {
        var usage = rusage()
        precondition(getrusage(RUSAGE_SELF, &usage) == 0)
        let user = usage.ru_utime
        let system = usage.ru_stime
        return Double(user.tv_sec + system.tv_sec) * 1000 + Double(user.tv_usec + system.tv_usec) / 1000
    }

    /// Keep a subfolder query open while a sibling file changes. Introduce
    /// one new match in the middle to measure how long it takes to appear.
    @MainActor func testChangingSubfolders() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["ROVE_BENCHMARK"] == "1")
        let n = try XCTUnwrap(Int(env["ROVE_TREE_FILES"] ?? "1000"))
        let repetitions = try XCTUnwrap(Int(env["ROVE_TREE_WRITES"] ?? "12"))
        try XCTSkipUnless([1000, 10000, 50000, 100000].contains(n) && (10...150).contains(repetitions))
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let branch = root.appendingPathComponent("Batch 0", isDirectory: true)
        let log = branch.appendingPathComponent("Activity.log")
        let target = branch.appendingPathComponent("Signal.txt")
        let arriving = branch.appendingPathComponent("Signal 2.txt")
        for group in 0..<(n / 1000) {
            let folder = root.appendingPathComponent("Batch \(group)", isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
            for i in (group == 0 ? 2 : 0)..<1000 {
                try Data().write(to: folder.appendingPathComponent("Record \(i).md"))
            }
        }
        try Data().write(to: log)
        try Data().write(to: target)
        let pane = Pane(root)
        pane.start()
        defer { pane.leave() }
        try await eventually(10) { !pane.loading && pane.rows.count == n / 1000 }
        pane.query = "signal"
        pane.recursive = true
        try await eventually(20) { !pane.loading && pane.rows.count == 1 }
        pane.selection = [0]
        // A known write establishes the end of fixture event delivery.
        try Data([1]).write(to: target)
        try await eventually(15) {
            pane.firstSelected?.size == 1 && !pane.treeChanged
        }
        var checks = 0
        pane.indexChanged = { deep in if !deep { checks += 1 } }
        let version = pane.revision
        let preview = pane.itemPreviewVersion
        let cpu = Self.millisecondsOfCPU()
        let start = CACurrentMediaTime()
        var inserted: Double?
        var latency: Int?
        for i in 1...repetitions {
            try Data(count: i).write(to: log)
            if i == repetitions / 2 {
                try Data([1]).write(to: arriving)
                inserted = CACurrentMediaTime()
            }
            try await Task.sleep(for: .milliseconds(200))
            if let inserted, latency == nil, pane.rows.count == 2 {
                latency = Int((CACurrentMediaTime() - inserted) * 1000)
            }
        }
        let elapsed = Int((CACurrentMediaTime() - start) * 1000)
        let used = Int((Self.millisecondsOfCPU() - cpu).rounded())
        print(
            "rove_tree,\(n),\(repetitions),\(elapsed),\(used),\(checks),\(pane.revision - version),"
                + "\(pane.itemPreviewVersion - preview),\(latency ?? -1)")
        try await eventually(15) { pane.rows.count == 2 }
        XCTAssertEqual(pane.firstSelected?.id, target.path)
        XCTAssertEqual(Set(pane.rows.map(\.id)), Set([target.path, arriving.path]))
    }

    @MainActor func testSustainedChanges() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["ROVE_BENCHMARK"] == "1")
        let n = try XCTUnwrap(Int(env["ROVE_LIVE_FILES"] ?? "1000"))
        let repetitions = try XCTUnwrap(Int(env["ROVE_LIVE_WRITES"] ?? "25"))
        try XCTSkipUnless([1000, 10000, 50000].contains(n) && (20...200).contains(repetitions))
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = root.appendingPathComponent("Selected", isDirectory: true)
        let hidden = root.appendingPathComponent(".partial")
        let log = root.appendingPathComponent("Activity.log")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try Data().write(to: log)
        try Data().write(to: hidden)
        for i in 2..<n {
            try Data().write(to: root.appendingPathComponent("Record \(i).md"))
        }

        let pane = Pane(root)
        if pane.hidden { pane.hidden = false }
        pane.start()
        defer { pane.leave() }
        try await eventually(10) { !pane.loading && pane.rows.count == n }
        pane.selection = IndexSet(integer: try XCTUnwrap(pane.rows.firstIndex { $0.id == folder.path }))
        let file = try XCTUnwrap(pane.rows.firstIndex { $0.id == log.path })
        // A fixed delay alone can leave fixture creation notifications in
        // the first phase. Observe a real post-open write and its reversal.
        for marker in [8, 0] {
            try Data(count: marker).write(to: log)
            try await eventually(10) { !pane.loading && pane.rows[file].size == marker }
        }
        try await Task.sleep(for: .milliseconds(1200))

        for mode in ["hidden", "rewrite", "create"] {
            var checks = 0
            pane.indexChanged = { deep in if !deep { checks += 1 } }
            let initial = pane.revision
            let inventory = pane.inventoryVersion
            let preview = pane.itemPreviewVersion
            let cpu = Self.millisecondsOfCPU()
            let start = CACurrentMediaTime()
            var first = -1
            var visibleDuringWrites = 0
            for i in 1...repetitions {
                let target =
                    mode == "create" ? root.appendingPathComponent("Part \(i).md") : (mode == "hidden" ? hidden : log)
                try Data(count: i).write(to: target)
                try await Task.sleep(for: .milliseconds(50))
                let progress = mode == "create" ? pane.rows.count - n : Int(pane.rows[file].size)
                if progress > 0 && first < 0 { first = Int((CACurrentMediaTime() - start) * 1000) }
                visibleDuringWrites = progress
            }
            // Let the last FSEvents batch and any coalesced follow-up finish.
            try await Task.sleep(for: .milliseconds(1200))
            try await eventually(5) {
                guard !pane.loading else { return false }
                switch mode {
                case "create": return pane.rows.count == n + repetitions
                case "rewrite": return pane.rows[file].size == repetitions
                default: return true
                }
            }
            let elapsed = Int((CACurrentMediaTime() - start) * 1000)
            let used = Int((Self.millisecondsOfCPU() - cpu).rounded())
            print(
                "rove_watch,\(n),\(mode),\(repetitions),\(elapsed),\(used),\(checks),"
                    + "\(pane.revision - initial),\(pane.inventoryVersion - inventory),\(pane.itemPreviewVersion - preview),"
                    + "\(first),\(visibleDuringWrites)")
            XCTAssertEqual(pane.firstSelected?.id, folder.path)
            XCTAssertFalse(pane.rows.contains { $0.id == hidden.path })
        }
        let names = try fm.contentsOfDirectory(atPath: root.path)
        XCTAssertEqual(Set(pane.rows.map(\.name)), Set(names).subtracting([".partial"]))
    }
}
