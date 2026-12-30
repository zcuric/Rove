import Darwin
import Foundation
import XCTest

@testable import Rove

// Model-only measurement. For comparable numbers run this test in isolation.
// Exercise Rove's pressure handler directly without stressing other processes.
extension BrowserTests {
    @MainActor func testInactiveTabFootprint() async throws {
        guard let source = ProcessInfo.processInfo.environment["ROVE_PRESSURE_FIXTURE"] else {
            throw XCTSkip("Set ROVE_PRESSURE_FIXTURE to the generated Records10000 folder.")
        }
        let folder = URL(fileURLWithPath: source, isDirectory: true).standardizedFileURL
        XCTAssertEqual(folder.lastPathComponent, "Records10000")
        guard folder.lastPathComponent == "Records10000" else { return }
        let saved = defaults.object(forKey: "recent")
        let browser = Workspace(root: folder)
        defer {
            for tab in browser.tabs { tab.left.leave() }
            defaults.set(saved, forKey: "recent")
        }
        func footprint() throws -> UInt64 {
            var info = task_vm_info_data_t()
            let capacity = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
            var count = mach_msg_type_number_t(capacity)
            let result = withUnsafeMutablePointer(to: &info) { p in
                p.withMemoryRebound(to: integer_t.self, capacity: capacity) { buffer in
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), buffer, &count)
                }
            }
            guard result == KERN_SUCCESS else { throw NSError(domain: NSMachErrorDomain, code: Int(result)) }
            return info.phys_footprint
        }
        func stats(_ label: String) throws {
            let count = browser.tabs.reduce(0) { $0 + $1.left.rows.count }
            print("Pressure,\(label),\(browser.tabs.count),\(count),\(try footprint())")
        }
        var names = [String]()
        let n = 18
        for i in 0..<n {
            if i > 0 {
                browser.pane.leave()
                browser.newTab(folder)
            }
            let p = browser.pane
            p.start()
            try await eventually(8) { !p.loading && p.rows.count >= 10_000 }
            XCTAssertEqual(p.rows.count, 10000)
            p.selection = [(i * 1019) % 10000]
            names.append(try XCTUnwrap(p.firstSelected?.id))
            if i == 0 {
                try await Task.sleep(for: .milliseconds(500))
                try stats("first")
            }
        }
        try await Task.sleep(for: .milliseconds(650))
        try stats("loaded")
        let start = DispatchTime.now().uptimeNanoseconds
        browser.trimInactiveTabs()
        let duration = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        print("Pressure,request_ms,\(duration)")
        XCTAssertEqual(browser.pane.rows.count, 10000)
        XCTAssertEqual(browser.pane.firstSelected?.id, names.last)
        XCTAssertTrue(browser.tabs.dropLast().allSatisfy { $0.left.rows.isEmpty })
        try await Task.sleep(for: .milliseconds(950))
        try stats("released")
        for i in 0..<(n - 1) {
            browser.pane.leave()
            let start = DispatchTime.now().uptimeNanoseconds
            browser.switchTab(browser.tabs[i])
            let p = browser.pane
            p.start()
            while p.loading && DispatchTime.now().uptimeNanoseconds - start < 5_000_000_000 {
                try await Task.sleep(for: .milliseconds(1))
            }
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            XCTAssertFalse(p.loading)
            XCTAssertEqual(p.rows.count, 10000)
            XCTAssertEqual(p.firstSelected?.id, names[i])
            print("Pressure,restored_ms,\(i),\(elapsed)")
        }
        try stats("restored")
    }
}
