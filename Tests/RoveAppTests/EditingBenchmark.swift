import AppKit
import QuartzCore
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
        let requestedStyle: NSScroller.Style?
        switch env["ROVE_EDIT_SCROLLER"] {
        case "legacy": requestedStyle = .legacy
        case "overlay": requestedStyle = .overlay
        case nil: requestedStyle = nil
        default:
            XCTFail("ROVE_EDIT_SCROLLER must be legacy or overlay.")
            return
        }
        // AppKit can asynchronously discover its preferred scroller style on
        // startup. Override only this test process and verify the actual style
        // after warm-up so a late system change cannot contaminate the sample.
        let defaults = UserDefaults.standard
        let arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        if let requestedStyle {
            var options = arguments
            options["AppleShowScrollBars"] = requestedStyle == .legacy ? "Always" : "WhenScrolling"
            defaults.setVolatileDomain(options, forName: UserDefaults.argumentDomain)
        }
        defer {
            if requestedStyle != nil {
                defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            }
        }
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
        let scroll = try XCTUnwrap(table.enclosingScrollView)
        if let requestedStyle { scroll.scrollerStyle = requestedStyle }
        window.layoutIfNeeded()
        let record = env["ROVE_EDIT_SAMPLES"] == "1"
        var samples = [String]()
        struct Time {
            var samples: [Double] = []
            mutating func add(_ t: Double) { samples.append(t * 1000) }
            var summary: String {
                let v = samples.sorted()
                guard !v.isEmpty else { return "n=0" }
                let median = (v[(v.count - 1) / 2] + v[v.count / 2]) * 0.5
                return String(
                    format: "n=%d median %.3f p95 %.3f ms", v.count, median, v[(v.count * 95 - 1) / 100])
            }
        }
        var first = Time()
        var broad = Time()
        var last = Time()
        var redraw = Time()
        var delivered = 0
        for pass in 0...(record ? 20 : 12) {
            let number = ((count * 4 / 5 + 130 + pass * 7910) % count) + 8
            let target = String(format: "ledger-%05d", number)
            var word = ""
            for letter in target {
                word.append(letter)
                let before = record ? scroll.contentView.bounds.width : 0
                let start = CACurrentMediaTime()
                let result = try XCTUnwrap(pane.editedQuery(word))
                result.deliverIfReady()
                let immediate = !pane.loading
                if immediate { delivered += 1 }
                while pane.loading {
                    if CACurrentMediaTime() - start > 10 { throw TestWaitError.timeout }
                    await Task.yield()
                    result.deliverIfReady()
                }
                let done = CACurrentMediaTime()
                window.displayIfNeeded()
                let drawn = CACurrentMediaTime()
                XCTAssertEqual(pane.query, word)
                XCTAssertEqual(table.numberOfRows, pane.rows.count)
                if pass != 0 {
                    if let requestedStyle { XCTAssertEqual(scroll.scrollerStyle, requestedStyle) }
                    if record {
                        let after = scroll.contentView.bounds.width
                        let style = scroll.scrollerStyle == .legacy ? "legacy" : "overlay"
                        let micros = ((done - start) * 1_000_000).rounded()
                        samples.append(
                            "rove_edit,\(style),\(count),\(pass),\(word.utf8.count),\(table.numberOfRows),"
                                + "\(Int(micros)),\(immediate ? 1 : 0),\(before),\(after)")
                    }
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
        for row in samples { print(row) }
        print("Edit \(count) first \(first.summary) middle \(broad.summary) final \(last.summary)")
        print("Edit \(count) final displayIfNeeded \(redraw.summary), \(delivered) immediate handoffs")
    }
}
