import AppKit
import XCTest

@testable import Rove

final class TabGroupTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/tmp/Rove Tab Groups", isDirectory: true)

    override func setUp() {
        super.setUp()
        let recent = defaults.stringArray(forKey: "recent")
        addTeardownBlock { defaults.set(recent, forKey: "recent") }
    }

    @MainActor private func makeTabs(_ count: Int) -> Workspace {
        let w = Workspace(root: root)
        for i in 1..<count { w.newTab(root.appendingPathComponent(String(i), isDirectory: true)) }
        return w
    }

    @MainActor private func group(_ name: String, _ tab: Page, in w: Workspace) throws -> TabGroup {
        w.beginTabGroup(.tab(tab.id))
        let edit = try XCTUnwrap(w.groupEditor)
        w.finishTabGroup(edit, name: name, tint: .teal)
        return try XCTUnwrap(tab.group)
    }

    @MainActor private func checkOrder(_ w: Workspace, line: UInt = #line) {
        XCTAssertFalse(w.tabs.isEmpty, line: line)
        XCTAssertTrue(w.tabs.contains { $0.id == w.currentID }, line: line)
        XCTAssertEqual(Set(w.tabs.map(\.id)).count, w.tabs.count, line: line)
        XCTAssertEqual(w.tabs.prefix(while: \.isPinned).count, w.tabs.filter(\.isPinned).count, line: line)
        let visible = w.tabBarItems.map(\.id)
        XCTAssertEqual(visible.count, Set(visible).count, line: line)
        XCTAssertTrue(visible.contains(w.page.id), line: line)
        let groups = w.tabGroups
        XCTAssertEqual(Set(groups.map(\.id)).count, groups.count, line: line)
        let panes = w.tabs.flatMap(\.panes)
        XCTAssertEqual(Set(panes.map(\.id)).count, panes.count, line: line)
        XCTAssertTrue(panes.allSatisfy { $0.owner === w }, line: line)
        for g in groups {
            let indices = w.tabs.indices.filter { w.tabs[$0].group?.id == g.id }
            guard let start = indices.first, let end = indices.last else {
                XCTFail("Orphan group", line: line)
                return
            }
            XCTAssertEqual(indices, Array(start...end), line: line)
            for i in indices {
                XCTAssertEqual(w.tabs[i].group, g, line: line)
                XCTAssertEqual(visible.contains(w.tabs[i].id), !g.collapsed || w.tabs[i] === w.page, line: line)
            }
        }
    }

    @MainActor func testGroupMembershipFoldingRenamingAndReopening() throws {
        let w = makeTabs(4)
        let a = w.tabs[0]
        let b = w.tabs[1]
        let c = w.tabs[2]
        let d = w.tabs[3]
        let group = try group("  Project  \n   Files ", b, in: w)
        XCTAssertEqual(group.name, "Project Files")
        XCTAssertTrue(w.addTab(a.id, toGroup: group.id))
        XCTAssertEqual(w.tabs.map(\.id), [b.id, a.id, c.id, d.id])
        w.toggleGroup(group.id)
        XCTAssertEqual(w.tabBarItems.map(\.id), [group.id, c.id, d.id])
        w.switchTab(a)
        XCTAssertEqual(w.tabBarItems.map(\.id), [group.id, b.id, a.id, c.id, d.id])
        w.toggleGroup(group.id)
        XCTAssertEqual(w.tabBarItems.map(\.id), [group.id, a.id, c.id, d.id])
        w.newTab(inGroup: group.id)
        let added = w.page
        XCTAssertEqual(w.tabs.map(\.id), [b.id, a.id, added.id, c.id, d.id])
        XCTAssertEqual(added.group?.collapsed, false)
        w.close(b)
        w.beginTabGroup(.group(group.id))
        let edit = try XCTUnwrap(w.groupEditor)
        w.finishTabGroup(edit, name: " \t ", tint: .purple)
        XCTAssertNotNil(w.groupEditor)
        w.finishTabGroup(edit, name: "Music", tint: .purple)
        w.reopen()
        XCTAssertEqual(w.page.group?.name, "Music")
        XCTAssertEqual(w.page.group?.tint, .purple)
        let count = w.tabs.count
        w.removeFromGroup(a)
        XCTAssertNil(a.group)
        checkOrder(w)
        w.ungroup(group.id)
        XCTAssertEqual(w.tabs.count, count)
        XCTAssertTrue(w.tabGroups.isEmpty)
    }

    @MainActor func testNewAdjacentTabUsesClickedFolderEvenWhenTheActiveTabIsDifferent() throws {
        let w = makeTabs(4)
        let anchor = w.tabs[1]
        let current = w.page
        let group = try group("Audio", anchor, in: w)
        XCTAssertTrue(w.page === current)
        w.newTab(after: anchor)
        XCTAssertTrue(w.tabs[2] === w.page)
        XCTAssertEqual(w.pane.root, anchor.active.root)
        XCTAssertEqual(w.page.group, group)
        let fresh = w.page
        w.duplicate(fresh)
        XCTAssertEqual(w.tabs[3].group, group)
        w.closeTabs(.group(group.id))
        XCTAssertEqual(w.tabs.count, 3)
        XCTAssertEqual(w.closed.count, 3)
        XCTAssertTrue(w.tabGroups.isEmpty)
        w.reopen()
        XCTAssertEqual(w.page.group, group)
        checkOrder(w)
    }

    @MainActor func testPinSurvivesBulkCloseAndMoveWithoutPinningFolder() {
        let w = makeTabs(5)
        let a = w.tabs[0]
        let b = w.tabs[1]
        let c = w.tabs[2]
        let d = w.tabs[3]
        let e = w.tabs[4]
        let bookmarks = w.pins.map(\.id)
        w.toggleTabPin(d)
        w.toggleTabPin(e)
        XCTAssertEqual(w.tabs.map(\.id), [d.id, e.id, a.id, b.id, c.id])
        w.moveTab(c, to: 0)
        XCTAssertEqual(w.tabs.map(\.id), [d.id, e.id, c.id, a.id, b.id])
        w.closeTabs(.after(c))
        XCTAssertEqual(w.tabs.map(\.id), [d.id, e.id, c.id])
        w.closeOthers(d)
        XCTAssertEqual(w.tabs.map(\.id), [d.id, e.id])
        XCTAssertFalse(w.enabled(.closeOtherTabs))
        w.toggleTabPin(d)
        XCTAssertEqual(w.tabs.map(\.id), [e.id, d.id])
        XCTAssertEqual(bookmarks, w.pins.map(\.id))
        checkOrder(w)
    }

    @MainActor func testRemovedTabsAndCancelledEditorsAreInert() throws {
        let w = makeTabs(3)
        let removed = w.tabs[0]
        let other = w.tabs[1]
        w.beginTabGroup(.tab(removed.id))
        let edit = try XCTUnwrap(w.groupEditor)
        w.groupEditor = nil
        w.close(removed)
        w.finishTabGroup(edit, name: "Already closed", tint: .blue)
        let group = try group("Work", other, in: w)
        XCTAssertFalse(w.addTab(removed.id, toGroup: group.id))
        XCTAssertFalse(w.addTab(other.id, toGroup: UUID()))
        w.newTab(after: removed)
        w.toggleTabPin(removed)
        w.closeTabs(.after(removed))
        w.closeTabs(.group(UUID()))
        XCTAssertFalse(w.joinTabs(other, removed))
        XCTAssertFalse(w.joinTabs(removed, other))
        XCTAssertFalse(w.joinTabs(other, other))
        w.dialog = .newFolder
        XCTAssertFalse(w.joinTabs(w.page, other))
        w.dialog = nil
        w.split()
        XCTAssertFalse(w.joinTabs(w.page, other))
        XCTAssertFalse(w.joinTabs(other, w.page))
        XCTAssertEqual(w.tabs.count, 2)
        XCTAssertEqual(w.tabGroups, [group])
        checkOrder(w)
    }

    @MainActor func testJoinSwapSeparateAndRestoreKeepBothGroupsAndOriginalOrder() throws {
        let w = makeTabs(4)
        let a = w.tabs[0]
        let b = w.tabs[1]
        let c = w.tabs[2]
        let d = w.tabs[3]
        let ga = try group("Personal", a, in: w)
        let gb = try group("Shared", b, in: w)
        let left = a.left
        let right = b.left
        left.selection = [2, 4]
        right.selection = [1]
        w.switchTab(a)
        XCTAssertTrue(w.joinTabs(a, b))
        XCTAssertEqual(w.tabs.map(\.id), [a.id, c.id, d.id])
        XCTAssertTrue(w.page.left === left && w.page.right === right && w.pane === right)
        XCTAssertTrue(w.closed.isEmpty)
        w.setSplit(a, stacked: true)
        w.swapPanes()
        XCTAssertTrue(a.stacked && a.left === right && a.right === left)
        let snapshot = try JSONEncoder().encode(TabState(a))
        let newWindow = Workspace(root: root)
        let restored = try XCTUnwrap(try JSONDecoder().decode(TabState.self, from: snapshot).restore(in: newWindow))
        newWindow.replaceTabs([restored])
        newWindow.switchTab(restored)
        XCTAssertTrue(restored.stacked)
        XCTAssertTrue(restored.active === restored.left)
        newWindow.separateTabs(restored)
        XCTAssertEqual(newWindow.tabs.map(\.group), [ga, gb])
        XCTAssertEqual(newWindow.tabs.map(\.left.root), [left.root, right.root])
        XCTAssertEqual(newWindow.pane.root, right.root)
        checkOrder(newWindow)

        w.togglePaneZoom()
        w.separateTabs(a)
        XCTAssertTrue(w.pane === right)
        XCTAssertTrue(w.tabs[0].left === left && w.tabs[1].left === right)
        XCTAssertEqual(w.tabs.map(\.group), [ga, gb, nil, nil])
        XCTAssertEqual(left.selection, [2, 4])
        XCTAssertEqual(right.selection, [1])
        XCTAssertTrue(w.tabs.allSatisfy { !$0.zoomed && $0.right == nil && $0.splitOrigin == nil })
        checkOrder(w)
    }

    @MainActor func testJoiningAPinnedBackgroundTabRetainsPinAndToggleReturnsTwoTabs() {
        let w = makeTabs(2)
        let first = w.tabs[0]
        let second = w.tabs[1]
        let left = first.left
        let right = second.left
        w.toggleTabPin(second)
        w.switchTab(first)
        XCTAssertTrue(w.joinTabs(first, second, stacked: true))
        XCTAssertTrue(w.page.isPinned)
        XCTAssertTrue(w.page.left === left && w.page.right === right)
        XCTAssertEqual(w.label(.stack), "Separate Tabs")
        w.perform(.stack)
        XCTAssertTrue(w.tabs[0].left === right && w.tabs[1].left === left)
        XCTAssertTrue(w.tabs[0].isPinned && !w.tabs[1].isPinned)
        XCTAssertTrue(w.page === second)
        checkOrder(w)
    }

    @MainActor func testTerminalRoutingAfterJoinSeparateAndMoveToAnotherWindow() throws {
        _ = NSApplication.shared
        let w = makeTabs(2)
        let a = w.tabs[0]
        let b = w.tabs[1]
        w.switchTab(a)
        w.launch(.shell(in: a.left.root, path: "/usr/bin:/bin"))
        let first = try XCTUnwrap(a.session)
        w.switchTab(b)
        w.launch(.shell(in: b.left.root, path: "/usr/bin:/bin"))
        let second = try XCTUnwrap(b.session)
        defer {
            first.terminate()
            second.terminate()
        }
        XCTAssertTrue(w.joinTabs(a, b))
        XCTAssertEqual(a.sessions.map(\.id), [first.id, second.id])
        XCTAssertTrue(a.session === second)
        w.launch(.shell(in: w.pane.root, path: "/usr/bin:/bin"))
        let third = try XCTUnwrap(w.page.session)
        defer { third.terminate() }
        second.onClose?()
        XCTAssertEqual(a.sessions.map(\.id), [first.id, third.id])
        w.swapPanes()
        w.separateTabs(a)
        XCTAssertEqual(a.sessions.map(\.id), [first.id])
        XCTAssertEqual(w.page.sessions.map(\.id), [third.id])
        XCTAssertTrue(a.consoleVisible && w.page.consoleVisible)
        let destination = Workspace(root: root, sharing: w.library)
        let moved = w.page
        XCTAssertTrue(w.moveTab(moved, toWindow: destination, replacingPlaceholder: true))
        XCTAssertTrue(destination.page === moved && moved.left.owner === destination)
        third.onClose?()
        XCTAssertTrue(destination.page.sessions.isEmpty)
        XCTAssertFalse(destination.page.consoleVisible)
        XCTAssertTrue(w.page.session === first)
        XCTAssertFalse(first.started || second.started || third.started)
        checkOrder(w)
        checkOrder(destination)
    }

    @MainActor func testWindowMoveRejectsStaleBusyUnrelatedAndLastTabWithNewWindow() {
        let w = makeTabs(2)
        let source = w.page
        w.split(stacked: true)
        let panes = source.panes
        let destination = Workspace(root: root, sharing: w.library)
        let unrelated = Workspace(root: root)
        XCTAssertFalse(w.moveTab(source, toWindow: w, replacingPlaceholder: true))
        XCTAssertFalse(w.moveTab(source, toWindow: unrelated, replacingPlaceholder: true))
        w.activity = "Copying"
        XCTAssertFalse(w.moveTab(source, toWindow: destination, replacingPlaceholder: true))
        w.activity = nil
        XCTAssertFalse(w.moveTab(source, toWindow: destination))
        XCTAssertTrue(w.moveTab(source, toWindow: destination, replacingPlaceholder: true))
        XCTAssertTrue(destination.page === source)
        XCTAssertEqual(destination.page.panes.map(\.id), panes.map(\.id))
        XCTAssertTrue(destination.page.stacked)
        XCTAssertFalse(w.moveTab(source, toWindow: destination, replacingPlaceholder: true))
        XCTAssertFalse(w.moveTab(w.page, toWindow: destination, replacingPlaceholder: true))
        checkOrder(w)
        checkOrder(destination)
    }

    @MainActor func testUngroupDoesNotLeaveASecondHeaderWhenAJoinedTabReturns() throws {
        let w = makeTabs(4)
        let a = w.tabs[0]
        let b = w.tabs[1]
        let c = w.tabs[2]
        let group = try group("Design", b, in: w)
        XCTAssertTrue(w.addTab(c.id, toGroup: group.id))
        XCTAssertTrue(w.joinTabs(b, c))
        w.ungroup(group.id)
        w.separateTabs(w.page)
        XCTAssertTrue(w.tabGroups.isEmpty)
        w.setSplit(a, stacked: false)
        let left = a.left
        let right = try XCTUnwrap(a.right)
        w.perform(.separateTabs)
        XCTAssertTrue(w.tabs[0].left === left && w.tabs[1].left === right)
        XCTAssertTrue(w.pane === right)
        checkOrder(w)
    }

    @MainActor func testRestoringSeparatedOrMalformedGroupsUsesEachTabOnce() {
        let w = makeTabs(7)
        let before = w.tabs
        let valid = TabGroup(id: UUID(), name: " Edited ", tint: .teal)
        let invalid = TabGroup(id: UUID(), name: "  \n", tint: .pink)
        before[0].placement = .group(invalid)
        before[1].placement = .group(valid)
        before[3].placement = .pinned
        before[4].placement = .group(invalid)
        before[6].placement = .group(TabGroup(id: valid.id, name: "Old name", tint: .blue))
        w.normalizeTabOrder()
        checkOrder(w)
        XCTAssertEqual(w.tabs.map(\.id), [3, 0, 4, 1, 6, 2, 5].map { before[$0].id })
        XCTAssertTrue(w.page === before[6])
        XCTAssertNil(before[0].group)
        XCTAssertNil(before[4].group)
        XCTAssertEqual(before[6].group?.name, "Edited")
        XCTAssertEqual(before[6].group?.tint, .teal)
    }

    @MainActor func testGroupedStripAtRestoreLimitKeepsOriginalIndicesForCloseLabels() throws {
        let w = makeTabs(48)
        let first = w.tabs[0]
        let group = try group("Long project name with many more than forty-eight characters", first, in: w)
        XCTAssertEqual(group.name.count, 48)
        for tab in w.tabs[1...42] { w.addTab(tab.id, toGroup: group.id) }
        w.toggleGroup(group.id)
        XCTAssertEqual(w.tabBarItems.count, 6)
        for item in w.tabBarItems {
            guard case .tab(let tab, let index) = item else { continue }
            let chip = TabChip(w: w, tab: tab, index: index)
            XCTAssertTrue(w.tabs[index] === tab)
            XCTAssertEqual(chip.closeLabel, "Close Tab \(index+1), \(tab.tabTitle)")
        }
        w.cycle(1)
        XCTAssertTrue(w.page === first)
        XCTAssertEqual(w.tabBarItems.count, 49)
        checkOrder(w)
    }

    @MainActor func testMixedReordersNeverSplitGroupsOrLoseTheActiveFolder() throws {
        let w = makeTabs(16)
        var seed: UInt64 = 123
        func next(_ count: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return Int(seed >> 32) % count
        }
        let folders = Set(w.tabs.map(\.left.id))
        for i in 0..<650 {
            let selected = w.tabs[next(w.tabs.count)]
            let other = w.tabs[next(w.tabs.count)]
            switch next(11) {
            case 0:
                _ = try group("Group \(i)", selected, in: w)
            case 1:
                if let group = other.group { w.addTab(selected.id, toGroup: group.id) }
            case 2: w.removeFromGroup(selected)
            case 3: w.moveTab(selected, to: next(w.tabs.count + 3) - 1)
            case 4: w.toggleTabPin(selected)
            case 5: w.joinTabs(selected, other)
            case 6: w.separateTabs(selected)
            case 7: w.swapPanes()
            case 8: w.switchTab(selected)
            case 9:
                if let group = selected.group { w.toggleGroup(group.id) }
            default:
                if let group = selected.group { w.ungroup(group.id) }
            }
            checkOrder(w)
            XCTAssertEqual(Set(w.tabs.flatMap(\.panes).map(\.id)), folders)
        }
    }

    @MainActor func testPreviousUnlabelledLayoutAndGroupMetadataRoundTripWithoutListingFolders() throws {
        let w = makeTabs(3)
        let a = w.tabs[0]
        let b = w.tabs[1]
        let c = w.tabs[2]
        let previous = try JSONEncoder().encode(TabState(a))
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: previous) as? [String: Any])
        XCTAssertNil(json["placement"])
        XCTAssertNil(json["splitOrigin"])
        let old = try XCTUnwrap(try JSONDecoder().decode(TabState.self, from: previous).restore(in: w))
        XCTAssertNil(old.placement)
        let group = try group("Audio", b, in: w)
        w.addTab(c.id, toGroup: group.id)
        w.toggleGroup(group.id)
        w.toggleTabPin(a)
        let data = try JSONEncoder().encode(w.tabs.map(TabState.init))
        let restored = try JSONDecoder().decode([TabState].self, from: data).compactMap { $0.restore(in: w) }
        XCTAssertEqual(restored.count, 3)
        XCTAssertTrue(restored[0].isPinned)
        XCTAssertEqual(restored[1].group?.name, "Audio")
        XCTAssertEqual(restored[1].group?.collapsed, true)
        XCTAssertEqual(restored[1].group, restored[2].group)
        XCTAssertTrue(restored.allSatisfy { !$0.left.displayed })
    }

    @MainActor func testGroupedTabStripAndSidebarFocusTheClickedPane() async throws {
        guard let path = ProcessInfo.processInfo.environment["ROVE_UI_FIXTURE"] else {
            throw XCTSkip("Set ROVE_UI_FIXTURE to the local UI test folders")
        }
        _ = NSApplication.shared
        let fixture = URL.folder(path)
        let images = fixture.deletingLastPathComponent().appendingPathComponent("Screens", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: images, withIntermediateDirectories: true)
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: directory) }
        func folder(_ name: String) throws -> URL {
            let url = directory.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: url, withIntermediateDirectories: false)
            return url
        }
        let photos = fixture.appendingPathComponent("Photos", isDirectory: true)
        let picks = try folder("Shortlist")
        for file in try fm.contentsOfDirectory(at: photos, includingPropertiesForKeys: nil)
            .filter({ $0.pathExtension == "jpg" }).sorted(by: { $0.path < $1.path }).prefix(5)
        {
            try fm.copyItem(at: file, to: picks.appendingPathComponent(file.lastPathComponent))
        }

        let w = Workspace(root: try folder("Archive"))
        let prefs = w.preferences
        let show = prefs.showTabBar
        let position = prefs.verticalPosition
        let sidebar = w.sidebar
        let vertical = w.verticalTabs
        let inspector = w.inspector
        let remember = prefs.rememberFolderViews
        let collapsed = prefs.collapsed
        let mode = w.pane.mode
        let icons = prefs.tabIcons
        let storage = prefs.showStorage
        let originalSize = w.pane.iconSize
        defer {
            prefs.rememberFolderViews = false
            w.pane.mode = mode
            w.pane.iconSize = originalSize
            prefs.rememberFolderViews = remember
            w.verticalTabs = vertical
            w.sidebar = sidebar
            w.inspector = inspector
            prefs.showTabBar = show
            prefs.verticalPosition = position
            prefs.tabIcons = icons
            prefs.showStorage = storage
            prefs.collapsed = collapsed
        }
        w.verticalTabs = false
        w.sidebar = false
        w.inspector = false
        prefs.showTabBar = true
        prefs.showStorage = false
        prefs.tabIcons = .folders
        prefs.rememberFolderViews = false
        w.toggleTabPin(w.page)
        w.newTab(photos)
        let album = w.page
        let left = w.pane
        left.mode = .grid
        left.iconSize = 114
        w.newTab(picks)
        let shortlist = w.page
        let right = w.pane
        right.mode = .list
        let studio = try group("Studio", album, in: w)
        XCTAssertTrue(w.addTab(shortlist.id, toGroup: studio.id))
        w.newTab(try folder("Print"))
        let printTab = w.page
        w.newTab(try folder("Notes"))
        let notes = w.page
        w.newTab(try folder("Audio"))
        let audio = w.page
        w.beginTabGroup(.tab(notes.id))
        w.finishTabGroup(try XCTUnwrap(w.groupEditor), name: "Production", tint: .purple)
        let production = try XCTUnwrap(notes.group)
        w.addTab(audio.id, toGroup: production.id)
        w.toggleGroup(production.id)
        w.switchTab(album)
        XCTAssertTrue(w.joinTabs(album, shortlist))
        checkOrder(w)

        let size = NSSize(width: 1280, height: 812)
        let window = RoveWindow(
            contentRect: .init(origin: .init(x: -6000, y: -6000), size: size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.attach(w)
        let view = w.makeContent(size)
        window.contentView = view
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
            left.leave()
            right.leave()
        }
        func shot(_ name: String) async throws {
            try await Task.sleep(for: .milliseconds(260))
            let surface = try XCTUnwrap(view.superview)
            surface.layoutSubtreeIfNeeded()
            surface.displayIfNeeded()
            let bitmap = try XCTUnwrap(surface.bitmapImageRepForCachingDisplay(in: surface.bounds))
            surface.cacheDisplay(in: surface.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: images.appendingPathComponent(name + ".png"))
        }
        try await eventually(5) {
            left.listView?.window === window && right.listView?.window === window
                && !left.loading && !right.loading && left.rows.count >= 5 && right.rows.count == 5
        }
        w.focusTabPane(left, in: album)
        try await eventually(5) { window.firstResponder === left.listView }
        XCTAssertTrue(w.pane === left)
        w.focusTabPane(right, in: printTab)
        XCTAssertTrue(w.pane === left)
        w.focusTabPane(right, in: album)
        try await eventually(5) { window.firstResponder === right.listView }
        XCTAssertTrue(w.pane === right)
        right.selection = [2]
        try await shot("40-grouped-tabs")
        w.verticalTabs = true
        for position in VerticalPosition.allCases {
            prefs.verticalPosition = position
            w.toggleGroup(studio.id)
            w.focusTabPane(left, in: album)
            try await eventually(5) { window.firstResponder === left.listView }
            XCTAssertEqual(album.group?.collapsed, false)
            checkOrder(w)
            w.focusTabPane(right, in: album)
            try await eventually(5) { window.firstResponder === right.listView }
            if position == .top { try await shot("40-sidebar-tabs") }
        }
        w.togglePaneZoom()
        w.focusTabPane(left, in: album)
        XCTAssertTrue(w.pane === left && !w.page.zoomed)
        w.verticalTabs = false
        w.sidebar = false
        window.appearance = NSAppearance(named: .aqua)
        window.setContentSize(NSSize(width: 900, height: 560))
        w.setSplit(album, stacked: true)
        try await shot("40-narrow-tabs")
        w.separateTabs(album)
        XCTAssertEqual(right.selection, [2])
        checkOrder(w)
    }

    @MainActor func testPaletteFindsCollapsedGroupByNameAndRevealsIt() throws {
        _ = NSApplication.shared
        let w = makeTabs(3)
        let first = w.tabs[0]
        let group = try group("Zinnia", first, in: w)
        w.toggleGroup(group.id)
        w.palette.show(.command, query: "Zinnia")
        let row = try XCTUnwrap(
            w.palette.results.firstIndex {
                if case .switchTab(let id) = $0.target { return id == first.id }
                return false
            })
        w.palette.choose(row)
        XCTAssertTrue(w.page === first)
        XCTAssertEqual(first.group?.collapsed, false)
    }
}

extension BrowserTests {
    @MainActor func testLiveTabSearchSelectionAndHistorySurviveJoiningAndSeparating() async throws {
        let w = Workspace(root: folders[2])
        let first = w.page
        let left = first.left
        left.start()
        w.newTab(root)
        let second = w.page
        let right = second.left
        right.start()
        defer {
            left.leave()
            right.leave()
        }
        try await eventually { left.rows.count == 1 && right.rows.count == 4 && !left.loading && !right.loading }
        left.go(root, query: "Resume")
        right.go(folders[0], query: "contents")
        try await eventually { !left.loading && !right.loading && left.rows.count == 1 && right.rows.count == 1 }
        left.selection = [0]
        right.selection = [0]
        let note = root.appendingPathComponent("Resume.md").path
        let track = folders[0].appendingPathComponent("contents.bin").path
        XCTAssertEqual(left.firstSelected?.id, note)
        XCTAssertEqual(right.firstSelected?.id, track)
        w.switchTab(first)
        XCTAssertTrue(w.joinTabs(first, second))
        w.swapPanes()
        w.separateTabs(first)
        XCTAssertEqual(w.tabs.map(\.left.query), ["Resume", "contents"])
        XCTAssertEqual(w.tabs.map(\.left.firstSelected?.id), [note, track])
        XCTAssertTrue(w.pane === right)
        left.back()
        right.back()
        try await eventually { !left.loading && !right.loading && left.rows.count == 1 && right.rows.count == 4 }
        XCTAssertEqual(left.root, folders[2])
        XCTAssertEqual(right.root, root)
    }

    @MainActor func testOpeningSelectedFoldersInAGroupDoesNotMoveFilesOrReadEveryFolder() async throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let pane = w.pane
        pane.start()
        defer { pane.leave() }
        try await eventually { pane.rows.count == 4 && !pane.loading }
        pane.selection = IndexSet(pane.rows.indices.filter { pane.rows[$0].isDirectory })
        let urls = pane.selected.map(\.url)
        XCTAssertEqual(urls.count, 3)
        let action = try XCTUnwrap(w.contextMenu().item(withTitle: "Open in New Tab Group…") as? BlockItem)
        action.invoke()
        let edit = try XCTUnwrap(w.groupEditor)
        w.finishTabGroup(edit, name: "Library", tint: .blue)
        XCTAssertEqual(w.tabs.dropFirst().map(\.left.root), urls)
        XCTAssertTrue(w.tabs.dropFirst().allSatisfy { !$0.left.displayed && $0.group?.name == "Library" })
        XCTAssertTrue(w.page === w.tabs[1])
        XCTAssertTrue(urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        pane.selection = IndexSet(pane.rows.indices)
        w.switchTab(w.tabs[0])
        XCTAssertNil(w.contextMenu().item(withTitle: "Open in New Tab Group…"))
    }
}
