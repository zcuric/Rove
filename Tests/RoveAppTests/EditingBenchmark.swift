import AppKit
import RoveCore
import XCTest

@testable import Rove

/// Diagnostic split between matching and window work. This starts at the
/// editor's change handler. Only the screen-capture benchmark times a key
/// through to the first changed pixels visible to someone using the app.
final class EditingBenchmark: XCTestCase {
    @MainActor func testFolderEditToTableCommit() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["ROVE_BENCHMARK"] == "1", let path = env["ROVE_PRESSURE_FIXTURE"] else {
            throw XCTSkip("Set ROVE_PRESSURE_FIXTURE to the generated Records10000 folder.")
        }
        let url = URL.folder(path)
        let count = try XCTUnwrap(Int(url.lastPathComponent.dropFirst("Records".count)))
        try XCTSkipUnless(url.lastPathComponent == "Records\(count)" && [1000, 10000, 50000].contains(count))
        _ = NSApplication.shared
        let browser = Workspace(root: url)
        let pane = browser.pane
        let mode = pane.mode
        pane.mode = .list
        let size = NSSize(width: 1200, height: 720)
        let window = RoveWindow(
            contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.attach(browser)
        window.isReleasedWhenClosed = false
        window.contentView = browser.makeContent(size)
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
            pane.mode = mode
            pane.leave()
        }
        try await eventually(10) { pane.rows.count == count && !pane.loading && pane.listView != nil }
        let table = try XCTUnwrap(pane.listView as? FileTable)
        struct Time {
            var samples: [Double] = []
            mutating func add(_ t: Double) { samples.append(t * 1000) }
            var summary: String {
                let v = samples.sorted()
                guard !v.isEmpty else { return "n=0" }
                return String(
                    format: "n=%d median %.3f p95 %.3f ms", v.count, v[v.count / 2], v[(v.count * 95 - 1) / 100])
            }
        }
        var first = Time()
        var broad = Time()
        var last = Time()
        var redraw = Time()
        var delivered = 0
        for pass in 0...12 {
            let number = ((count * 4 / 5 + 130 + pass * 7910) % count) + 8
            let target = String(format: "ledger-%05d", number)
            var word = ""
            for letter in target {
                word.append(letter)
                let start = CFAbsoluteTimeGetCurrent()
                let result = try XCTUnwrap(pane.editedQuery(word))
                result.deliverIfReady()
                if !pane.loading { delivered += 1 }
                while pane.loading {
                    if CFAbsoluteTimeGetCurrent() - start > 10 { throw TestWaitError.timeout }
                    await Task.yield()
                    result.deliverIfReady()
                }
                let done = CFAbsoluteTimeGetCurrent()
                window.displayIfNeeded()
                let drawn = CFAbsoluteTimeGetCurrent()
                XCTAssertEqual(pane.query, word)
                XCTAssertEqual(table.numberOfRows, pane.rows.count)
                if pass != 0 {
                    if word == target {
                        last.add(done - start)
                        redraw.add(drawn - done)
                    } else if word.count == 1 {
                        first.add(done - start)
                    } else {
                        broad.add(done - start)
                    }
                }
                try await Task.sleep(for: .milliseconds(16))
            }
            XCTAssertEqual(table.selectedRow, 0)
            XCTAssertTrue(pane.firstSelected?.name.lowercased().hasPrefix(target + "-") == true)
            pane.clearSearch()
            try await eventually(3) { pane.rows.count == count && !pane.loading && table.numberOfRows == count }
            try await Task.sleep(for: .milliseconds(55))
        }
        print("Edit \(count) first \(first.summary) middle \(broad.summary) final \(last.summary)")
        print("Edit \(count) final displayIfNeeded \(redraw.summary), \(delivered) immediate handoffs")
    }
}
