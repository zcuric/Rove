import AppKit
import SwiftUI
import XCTest

@testable import Rove

/// Ask the actual hosting view for the menu at a right click in an
/// offscreen window. No foreground activation, global events or clipboard.
final class TabMenuTests: XCTestCase {
    @MainActor private func withTabs(
        _ exercise: (Workspace, NSWindow, Page, Page) async throws -> Void
    ) async throws {
        _ = NSApplication.shared
        let root = URL(fileURLWithPath: "/tmp/Rove Menu/Studio", isDirectory: true)
        let w = Workspace(root: root)
        let sidebar = w.sidebar
        let vertical = w.verticalTabs
        let visibility = w.preferences.showTabBar
        let position = w.preferences.verticalPosition
        let collapsed = w.preferences.collapsed
        let recent = w.recent
        defer {
            w.verticalTabs = vertical
            w.sidebar = sidebar
            w.preferences.showTabBar = visibility
            w.preferences.verticalPosition = position
            w.preferences.collapsed = collapsed
            w.recent = recent
        }
        w.verticalTabs = false
        w.sidebar = false
        w.preferences.showTabBar = true
        w.preferences.verticalPosition = .top
        let first = w.page
        w.newTab(root.appendingPathComponent("Mixes", isDirectory: true))
        let second = w.page
        w.switchTab(first)
        let window = NSWindow(
            contentRect: NSRect(x: -6000, y: -6000, width: 1100, height: 42),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: TabStrip(w: w, placement: BrowserToolbar.Placement()))
        host.sizingOptions = []
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        try await exercise(w, window, first, second)
    }

    @MainActor private func menu(_ window: NSWindow, x: CGFloat, top: CGFloat = 21) async throws -> NSMenu {
        try await Task.sleep(for: .milliseconds(130))
        let host = try XCTUnwrap(window.contentView)
        host.layoutSubtreeIfNeeded()
        let point = NSPoint(x: x, y: window.frame.height - top)
        let event = try XCTUnwrap(
            NSEvent.mouseEvent(
                with: .rightMouseDown, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        let menu = try XCTUnwrap(host.menu(for: event))
        menu.update()
        return menu
    }

    @MainActor private func choose(_ title: String, from menu: NSMenu) throws {
        let index = menu.indexOfItem(withTitle: title)
        guard index >= 0 else {
            XCTFail("Missing \(title) in \(menu.items.map(\.title))")
            throw TestWaitError.timeout
        }
        XCTAssertTrue(menu.items[index].isEnabled)
        menu.performActionForItem(at: index)
    }

    @MainActor func testTabContextMenuForTheBackgroundFolder() async throws {
        try await withTabs { w, window, first, second in
            let context = try await menu(window, x: 260)
            XCTAssertTrue(w.page === first)
            XCTAssertEqual(
                Array(context.items.map(\.title).prefix(4)),
                [
                    "New Tab to the Right", "New Split View with Current Tab",
                    "Split View", "Add Tab to New Group…",
                ])
            let right = second.left
            try choose("New Split View with Current Tab", from: context)
            try await eventually { w.page.right === right }
            XCTAssertEqual(w.tabs.count, 1)
            XCTAssertTrue(w.pane === right)
            let joined = try await menu(window, x: 120)
            XCTAssertNil(joined.item(withTitle: "New Split View with Current Tab"))
            try choose("Separate Tabs", from: joined)
            try await eventually { w.tabs.count == 2 }
            XCTAssertTrue(w.page.left === right)
            XCTAssertTrue(w.tabs[0] === first)
            let current = try await menu(window, x: 260)
            let choices = try XCTUnwrap(current.item(withTitle: "New Split View")?.submenu)
            choices.update()
            try choose("Studio", from: choices)
            try await eventually { w.page.right === first.left }
            XCTAssertTrue(w.page.left === right)
        }
    }

    @MainActor func testSidebarMenuAddsEditsAndCollapsesAGenuineTabGroup() async throws {
        try await withTabs { w, window, first, second in
            try choose("Show Tabs Vertically", from: await menu(window, x: 260))
            try await eventually { w.verticalTabs }
            window.setContentSize(NSSize(width: 212, height: 650))
            let sidebar = NSHostingView(rootView: Sidebar(w: w))
            sidebar.sizingOptions = []
            window.contentView = sidebar
            let firstY = Shell.toolbarHeight + 44
            let secondY = firstY + 33
            let context = try await menu(window, x: 88, top: secondY)
            XCTAssertTrue(w.page === first)
            XCTAssertNotNil(context.item(withTitle: "New Tab Below"))
            XCTAssertNotNil(context.item(withTitle: "Close Tabs Below"))
            XCTAssertNotNil(context.item(withTitle: "Transfer to “Mixes”"))
            try choose("Add Tab to New Group…", from: context)
            try await eventually { w.groupEditor != nil }
            let editor = try XCTUnwrap(w.groupEditor)
            XCTAssertEqual(editor.name, "Mixes")
            w.finishTabGroup(editor, name: "Audio", tint: .blue)
            let group = try XCTUnwrap(second.group)
            let header = try await menu(window, x: 84, top: secondY)
            XCTAssertNotNil(header.item(withTitle: "New Tab in Group"))
            try choose("Edit Group…", from: header)
            try await eventually { w.groupEditor != nil }
            w.finishTabGroup(try XCTUnwrap(w.groupEditor), name: "Album", tint: .teal)
            let join = try await menu(window, x: 88, top: firstY)
            let choices = try XCTUnwrap(join.item(withTitle: "Add Tab to Group")?.submenu)
            choices.update()
            try choose("Album", from: choices)
            try await eventually { first.group?.id == group.id }
            let collapse = try await menu(window, x: 88, top: firstY)
            try choose("Collapse Group", from: collapse)
            try await eventually { first.group?.collapsed == true }
            XCTAssertEqual(w.tabBarItems.map(\.id), [group.id, first.id])
            try choose("Expand Group", from: await menu(window, x: 88, top: firstY))
            try await eventually { w.tabBarItems.count == 3 }
            let inactive = try await menu(window, x: 88, top: secondY)
            try choose("New Split View with Current Tab", from: inactive)
            try await eventually { w.tabs.count == 1 && w.page.right === second.left }
            try choose("Separate Tabs", from: await menu(window, x: 88, top: secondY))
            try await eventually { w.tabs.count == 2 }
            XCTAssertEqual(w.tabGroups.map(\.name), ["Album"])
            try choose("Show Tabs Horizontally", from: await menu(window, x: 88, top: secondY))
            try await eventually { !w.verticalTabs }
        }
    }
}
