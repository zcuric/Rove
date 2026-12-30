import AppKit
import XCTest

@testable import Rove

private final class TabGuardWindow: NSWindow {
    private(set) var closeRequests = 0

    override func performClose(_ sender: Any?) {
        closeRequests += 1
    }
}

final class TabGuardTests: XCTestCase {
    private let folder = URL(fileURLWithPath: "/tmp/Tab Guard", isDirectory: true)

    override func setUp() {
        super.setUp()
        let recent = defaults.stringArray(forKey: "recent")
        addTeardownBlock { defaults.set(recent, forKey: "recent") }
    }

    @MainActor func testDockingAtCompactWidthsKeepsBothTitlesInView() {
        for room: CGFloat in [564, 620, 628, 650, 672, 703, 784, 1_000] {
            let search = TabStrip.searchWidth(room: room, horizontalTabs: 2)
            XCTAssertTrue((188...260).contains(search))
            let available = room - search - 52
            for split in 0...2 {
                let (normal, wide) = TabStrip.widths(available, count: 2, split: split)
                let total = normal * CGFloat(2 - split) + wide * CGFloat(split) + 4
                if available >= 260 + CGFloat(split) * 64 {
                    XCTAssertLessThanOrEqual(total, available)
                }
                XCTAssertTrue((128...168).contains(normal))
                XCTAssertTrue((192...252).contains(wide))
            }
        }
        let compact = TabStrip.widths(370, count: 2, split: 1)
        XCTAssertLessThanOrEqual(compact.normal + compact.wide + 4, 370)
        let spacious = TabStrip.widths(820, count: 2, split: 1)
        XCTAssertEqual(spacious.normal, 168)
        XCTAssertEqual(spacious.wide, 252)
    }

    @MainActor func testLargeTabSetsKeepUsableWidthsAndScrollWhenNecessary() {
        let crowded = TabStrip.widths(570, count: 48, split: 12)
        XCTAssertEqual(crowded.normal, 128)
        XCTAssertEqual(crowded.wide, 192)
        XCTAssertEqual(TabStrip.widths(106, count: 3, split: 1).wide, 106)
        XCTAssertEqual(TabStrip.widths(0, count: 0, split: 0).normal, 0)
        XCTAssertEqual(TabStrip.searchWidth(room: 500, horizontalTabs: 1), 260)
    }

    @MainActor func testRepeatedCloseCannotCloseTheRemainingWindow() {
        _ = NSApplication.shared
        let w = Workspace(root: folder)
        let window = TabGuardWindow(
            contentRect: .init(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled, .closable],
            backing: .buffered, defer: true)
        w.window = window
        let first = w.page
        w.newTab()
        let second = w.page
        w.close(first)
        w.close(first)
        XCTAssertEqual(window.closeRequests, 0)
        XCTAssertEqual(w.tabs.map(\.id), [second.id])
        XCTAssertEqual(w.closed.count, 1)
        w.close(second)
        XCTAssertEqual(window.closeRequests, 1)
    }

    @MainActor func testRemovedTabCannotSwitchOrDuplicate() {
        let w = Workspace(root: FileManager.default.temporaryDirectory)
        let removed = w.page
        w.newTab()
        let current = w.page
        w.close(removed)
        w.switchTab(removed)
        XCTAssertEqual(w.currentID, current.id)
        w.duplicate(removed)
        XCTAssertEqual(w.tabs.map(\.id), [current.id])
    }

    @MainActor func testCloseOthersMustKeepALiveTab() {
        let w = Workspace(root: folder)
        let removed = w.page
        w.newTab()
        let first = w.page
        w.newTab()
        let second = w.page
        w.close(removed)
        w.closeOthers(removed)
        XCTAssertEqual(w.tabs.map(\.id), [first.id, second.id])
        XCTAssertTrue(w.page === second)
        XCTAssertEqual(w.closed.count, 1)
        w.closeOthers(first)
        XCTAssertEqual(w.tabs.map(\.id), [first.id])
        XCTAssertTrue(w.page === first)
        XCTAssertEqual(w.closed.count, 2)
    }

    @MainActor func testDropResolvesBothTabsAtDelivery() {
        let w = Workspace(root: folder)
        let first = w.page
        w.newTab()
        let removed = w.page
        w.newTab()
        let last = w.page
        w.close(removed)
        XCTAssertFalse(w.moveTab(last.id, onto: removed))
        XCTAssertFalse(w.moveTab(removed.id, onto: first))
        XCTAssertEqual(w.tabs.map(\.id), [first.id, last.id])
        XCTAssertTrue(w.moveTab(last.id, onto: first))
        XCTAssertEqual(w.tabs.map(\.id), [last.id, first.id])
        XCTAssertTrue(w.page === last)
    }

    @MainActor func testBrowserCloseHintYieldsToTerminalFocusWithoutLaunchingAShell() {
        _ = NSApplication.shared
        let w = Workspace(root: folder)
        let window = RoveWindow(
            contentRect: .init(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled],
            backing: .buffered, defer: true)
        w.window = window
        window.workspace = w
        let other = TabChip(w: w, tab: w.page)
        w.newTab()
        let active = TabChip(w: w, tab: w.page)
        let session = TerminalSession(.shell(in: folder, path: "/usr/bin:/bin"))
        w.page.sessions = [session]
        w.page.consoleVisible = true
        window.contentView?.addSubview(session.view)
        defer { session.terminate() }
        XCTAssertEqual(active.closeShortcut, Action.close.hint)
        XCTAssertEqual(other.closeShortcut, "")
        XCTAssertTrue(window.makeFirstResponder(session.view))
        XCTAssertEqual(w.label(.close), "Close Terminal Tab")
        XCTAssertEqual(active.closeShortcut, "")
        XCTAssertTrue(window.firstResponder === session.view)
        XCTAssertTrue(window.makeFirstResponder(nil))
        XCTAssertEqual(active.closeShortcut, Action.close.hint)
        XCTAssertEqual(other.closeShortcut, "")
        XCTAssertFalse(session.started)
    }

    @MainActor func testCloseLabelsDistinguishDuplicateTabsAndFollowReordering() {
        let w = Workspace(root: folder)
        let first = w.page
        w.newTab()
        let second = w.page
        let a = TabChip(w: w, tab: first)
        let b = TabChip(w: w, tab: second)
        XCTAssertEqual(first.tabTitle, second.tabTitle)
        XCTAssertEqual(a.closeLabel, "Close Tab 1, \(first.tabTitle)")
        XCTAssertEqual(b.closeLabel, "Close Tab 2, \(second.tabTitle)")
        w.moveTab(second, to: 0)
        XCTAssertEqual(a.closeLabel, "Close Tab 2, \(first.tabTitle)")
        XCTAssertEqual(b.closeLabel, "Close Tab 1, \(second.tabTitle)")
    }
}
