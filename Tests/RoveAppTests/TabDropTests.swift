import AppKit
import SwiftUI
import XCTest

@testable import Rove

final class TabDropTests: XCTestCase {
    let folders = ["Sources", "Design", "Music"].map {
        URL(fileURLWithPath: "/tmp/Rove Tab Test/" + $0, isDirectory: true)
    }

    func testFourRegionsOnNarrowRegularAndSidebarTabs() {
        for width in [58, 88, 124, 178, 260, 340] {
            let frame = CGRect(x: 13, y: 7, width: width, height: 32)
            func edge(_ x: CGFloat, _ y: CGFloat) -> PaneEdge? {
                PaneEdge.tabTarget(
                    CGPoint(x: frame.minX + x * frame.width, y: frame.minY + y * frame.height), in: frame)
            }
            XCTAssertEqual(edge(0.10, 0.5), .left)
            XCTAssertEqual(edge(0.86, 0.5), .right)
            XCTAssertEqual(edge(0.50, 0.5), .right)
            XCTAssertEqual(edge(0.35, 0.21), .top)
            XCTAssertEqual(edge(0.68, 0.89), .bottom)
            XCTAssertEqual(edge(0.02, 0.2), .left)
            XCTAssertEqual(edge(0.94, 0.82), .right)
            XCTAssertNil(edge(1.05, 0.5))
            XCTAssertNil(edge(0.5, -0.02))
        }
        XCTAssertNil(PaneEdge.tabTarget(.zero, in: .zero))
    }

    @MainActor func testTransferableProvidesTheSamePrivateIdentifierToAppKit() async throws {
        _ = NSApplication.shared
        let tab = DraggedTab(id: UUID())
        let provider = NSItemProvider()
        provider.register(tab)
        XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(DraggedTab.type.identifier))
        let data: Data? = try await withCheckedThrowingContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: DraggedTab.type.identifier) { bytes, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: bytes) }
            }
        }
        let payload = try XCTUnwrap(data)
        XCTAssertLessThanOrEqual(payload.count, 256)
        XCTAssertEqual(try JSONDecoder().decode(DraggedTab.self, from: payload).id, tab.id)
    }

    @MainActor private func withDestination(
        _ test: (Workspace, Page, Page, FolderDropView, ProposedDrop) throws -> Void
    ) throws {
        _ = NSApplication.shared
        let recent = defaults.object(forKey: "recent")
        let w = Workspace(root: folders[0])
        let target = w.page
        w.newTab(folders[1])
        let source = w.page
        w.newTab(folders[2])
        let rect = CGRect(x: -6000, y: -6000, width: 168, height: 32)
        let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = FolderDropView(frame: CGRect(origin: .zero, size: rect.size))
        view.configure(w, FileDropDestination(tab: target))
        window.contentView = view
        window.orderBack(nil)
        let drag = ProposedDrop()
        defer {
            window.orderOut(nil)
            window.contentView = nil
            drag.draggingPasteboard.releaseGlobally()
            defaults.set(recent, forKey: "recent")
        }
        drag.draggingSource = window
        drag.draggingSourceOperationMask = [.copy, .move]
        drag.draggingLocation = view.convert(CGPoint(x: 124, y: 16), to: nil)
        XCTAssertTrue(
            drag.draggingPasteboard.setData(
                try JSONEncoder().encode(DraggedTab(id: source.id)), forType: DraggedTab.pasteboardType))
        try test(w, target, source, view, drag)
    }

    @MainActor func testEveryEdgeJoinsLiveBackgroundTabsAndSeparatesBackIntoOriginalSlots() throws {
        for edge in PaneEdge.allCases {
            for pinSource in [false, true] {
                try withDestination { w, target, source, view, drag in
                    let background = w.page
                    let original = target.left
                    let incoming = source.left
                    original.selection = [2, 4]
                    incoming.selection = [1]
                    let design = TabGroup(id: UUID(), name: "Design", tint: .teal)
                    target.placement = .group(design)
                    if pinSource { w.toggleTabPin(source) }
                    let order = w.tabs.map(\.left.id)
                    let placements = w.tabs.map(\.placement)
                    XCTAssertEqual(view.draggingEntered(drag), .move)
                    let point: CGPoint
                    switch edge {
                    case .left: point = CGPoint(x: 12, y: 16)
                    case .right: point = CGPoint(x: 132, y: 16)
                    case .top: point = CGPoint(x: 78, y: 3)
                    case .bottom: point = CGPoint(x: 83, y: 30)
                    }
                    drag.draggingLocation = view.convert(point, to: nil)
                    XCTAssertEqual(view.draggingUpdated(drag), .move)
                    XCTAssertEqual(w.tabDropHint?.action, .split(edge))
                    XCTAssertEqual(w.tabDropHint?.source, "Design")
                    XCTAssertEqual(w.tabDropHint?.target, "Sources")
                    XCTAssertNil(w.fileDropHint)
                    XCTAssertTrue(w.page === background)
                    XCTAssertTrue(w.tabs.allSatisfy { $0.right == nil && !$0.left.displayed })
                    XCTAssertTrue(view.prepareForDragOperation(drag))
                    XCTAssertTrue(view.performDragOperation(drag))
                    XCTAssertNil(w.tabDropHint)
                    XCTAssertNil(w.activity)
                    XCTAssertEqual(w.tabs.count, 2)
                    XCTAssertEqual(w.page.stacked, edge.stacked)
                    XCTAssertTrue(w.pane === incoming && w.page.other === original)
                    XCTAssertTrue((w.page.left === incoming) == edge.leading)
                    XCTAssertEqual(w.page.isPinned, pinSource)
                    XCTAssertFalse(view.performDragOperation(drag))
                    w.separateTabs(w.page)
                    XCTAssertEqual(w.tabs.map(\.left.id), order)
                    XCTAssertEqual(w.tabs.map(\.placement), placements)
                    XCTAssertTrue(w.pane === incoming)
                    XCTAssertEqual(incoming.selection, [1])
                    XCTAssertEqual(original.selection, [2, 4])
                }
            }
        }
    }

    @MainActor func testMatchingFolderNamesShowBothPathsWithoutSwitchingTabs() throws {
        try withDestination { w, target, source, view, drag in
            let active = w.page
            let path = source.left.root.appendingPathComponent(target.tabTitle, isDirectory: true)
            source.left.go(path)
            XCTAssertEqual(target.tabTitle, source.tabTitle)
            XCTAssertEqual(view.draggingEntered(drag), .move)
            XCTAssertEqual(w.tabDropHint?.source, path.compactPath)
            XCTAssertEqual(w.tabDropHint?.target, target.left.root.compactPath)
            XCTAssertTrue(w.page === active)
            view.draggingExited(drag)
        }
    }

    @MainActor func testCancellingLeavingAndChangingTargetClearOnlyTheOwningPreview() throws {
        try withDestination { w, target, source, view, drag in
            let current = w.page
            XCTAssertEqual(view.draggingEntered(drag), .move)
            let other = FolderDropView(frame: view.bounds)
            view.addSubview(other)
            other.configure(w, FileDropDestination(tab: current))
            XCTAssertEqual(other.draggingEntered(drag), .move)
            XCTAssertFalse(view.prepareForDragOperation(drag))
            view.draggingExited(drag)
            XCTAssertEqual(w.tabDropHint?.owner, ObjectIdentifier(other))
            other.draggingEnded(drag)
            XCTAssertNil(w.tabDropHint)
            XCTAssertFalse(other.performDragOperation(drag))
            XCTAssertEqual(view.draggingEntered(drag), .move)
            view.configure(w, FileDropDestination(tab: source))
            XCTAssertNil(w.tabDropHint)
            XCTAssertFalse(view.performDragOperation(drag))
            XCTAssertTrue(view.draggingEntered(drag).isEmpty)
            XCTAssertNil(w.tabDropHint)
            XCTAssertTrue(w.page === current)
            XCTAssertEqual(w.tabs.map(\.id), [target.id, source.id, current.id])
        }
    }

    @MainActor func testHoverInTheSameZoneDoesNotInvalidateThePreview() throws {
        try withDestination { w, _, _, view, drag in
            XCTAssertEqual(view.draggingEntered(drag), .move)
            let changed = DispatchSemaphore(value: 0)
            withObservationTracking {
                _ = w.tabDropHint
            } onChange: {
                changed.signal()
            }
            let iterations = ProcessInfo.processInfo.environment["ROVE_BENCHMARK"] == "1" ? 2048 : 32
            let start = ContinuousClock.now
            for i in 0..<iterations {
                drag.draggingLocation.x = CGFloat(103 + (i % 40))
                guard view.draggingUpdated(drag) == .move else { return XCTFail("Lost the destination") }
            }
            let elapsed = start.duration(to: .now)
            if iterations > 32 { print("Tab hover, \(iterations) AppKit destination callbacks: \(elapsed)") }
            XCTAssertEqual(changed.wait(timeout: .now()), .timedOut)
            drag.draggingLocation.x = 24
            XCTAssertEqual(view.draggingUpdated(drag), .move)
            XCTAssertEqual(changed.wait(timeout: .now()), .success)
            XCTAssertEqual(w.tabDropHint?.action, .split(.left))
            view.draggingExited(drag)
        }
    }

    @MainActor func testMixedChangedAndPinnedDragsDoNotCommitAnUnintendedAction() throws {
        try withDestination { w, target, source, view, drag in
            let board = drag.draggingPasteboard
            let data = try XCTUnwrap(board.data(forType: DraggedTab.pasteboardType))
            XCTAssertEqual(view.draggingEntered(drag), .move)
            board.clearContents()
            XCTAssertTrue(board.setData(data, forType: DraggedTab.pasteboardType))
            XCTAssertFalse(view.performDragOperation(drag))
            XCTAssertNil(w.tabDropHint)
            board.addTypes([.fileURL], owner: nil)
            XCTAssertTrue(board.setString(source.left.root.absoluteString, forType: .fileURL))
            XCTAssertTrue(view.draggingEntered(drag).isEmpty)
            XCTAssertNil(w.fileDropHint)
            XCTAssertNil(w.tabDropHint)
            board.clearContents()
            XCTAssertTrue(board.setData(data, forType: DraggedTab.pasteboardType))
            w.toggleTabPin(target)
            let session = try XCTUnwrap(TabDropSession(drag, in: w, owner: view, targetID: target.id))
            XCTAssertTrue(session.update(drag, in: w, view: view, reorder: true).isEmpty)
            XCTAssertEqual(w.tabDropHint?.action, .pinnedBoundary)
            XCTAssertFalse(session.perform(drag, in: w, view: view, reorder: true))
            XCTAssertEqual(session.update(drag, in: w, view: view, reorder: false), .move)
            source.left.go(folders[2])
            XCTAssertTrue(session.update(drag, in: w, view: view, reorder: false).isEmpty)
            XCTAssertNil(w.tabDropHint)
            XCTAssertFalse(session.perform(drag, in: w, view: view, reorder: false))
            XCTAssertNil(target.right)
            XCTAssertEqual(w.tabs.count, 3)
        }
    }

    @MainActor func testDoesNotCommitAnUnseenEdgeOrStaleOrForeignDrop() throws {
        try withDestination { w, target, source, view, drag in
            drag.draggingSource = nil
            XCTAssertTrue(view.draggingEntered(drag).isEmpty)
            drag.draggingSource = view
            drag.draggingSourceOperationMask = .link
            XCTAssertTrue(view.draggingEntered(drag).isEmpty)
            XCTAssertNil(w.tabDropHint)
            drag.draggingSourceOperationMask = .copy
            XCTAssertEqual(view.draggingUpdated(drag), .copy)
            drag.draggingSourceOperationMask = .generic
            XCTAssertEqual(view.draggingUpdated(drag), .generic)
            drag.draggingSourceOperationMask = [.copy, .move]
            XCTAssertEqual(view.draggingEntered(drag), .move)
            drag.draggingLocation = view.convert(CGPoint(x: 38, y: 16), to: nil)
            XCTAssertFalse(view.performDragOperation(drag))
            XCTAssertEqual(view.draggingEntered(drag), .move)
            drag.draggingSequenceNumber += 1
            XCTAssertFalse(view.prepareForDragOperation(drag))
            XCTAssertFalse(view.performDragOperation(drag))
            XCTAssertEqual(view.draggingEntered(drag), .move)
            drag.draggingLocation = view.convert(CGPoint(x: 172, y: 16), to: nil)
            XCTAssertTrue(view.draggingUpdated(drag).isEmpty)
            XCTAssertNil(w.tabDropHint)
            drag.draggingLocation = view.convert(CGPoint(x: 44, y: 16), to: nil)
            XCTAssertEqual(view.draggingUpdated(drag), .move)
            w.dialog = .newFolder
            XCTAssertFalse(view.performDragOperation(drag))
            w.dialog = nil
            XCTAssertEqual(view.draggingEntered(drag), .move)
            w.close(source)
            XCTAssertFalse(view.performDragOperation(drag))
            XCTAssertTrue(view.draggingEntered(drag).isEmpty)
            XCTAssertNil(target.right)
            XCTAssertNil(w.tabDropHint)
            XCTAssertNil(w.fileDropHint)
            XCTAssertNil(w.activity)
        }
    }

    @MainActor func testShiftReordersAndASplitCannotConsumeAnotherPane() throws {
        try withDestination { w, target, source, view, drag in
            let before = w.page
            let session = try XCTUnwrap(TabDropSession(drag, in: w, owner: view, targetID: target.id))
            XCTAssertEqual(session.update(drag, in: w, view: view, reorder: false), .move)
            XCTAssertEqual(w.tabDropHint?.action, .split(.right))
            XCTAssertEqual(session.update(drag, in: w, view: view, reorder: true), .move)
            XCTAssertEqual(w.tabDropHint?.action, .reorder)
            XCTAssertFalse(session.prepared(drag, in: w, view: view, reorder: false))
            XCTAssertTrue(session.perform(drag, in: w, view: view, reorder: true))
            XCTAssertEqual(w.tabs.map(\.id), [source.id, target.id, before.id])
            XCTAssertTrue(w.page === before)
            w.setSplit(source, stacked: true)
            let pair = source.panes.map(\.id)
            XCTAssertTrue(view.draggingEntered(drag).isEmpty)
            XCTAssertEqual(w.tabDropHint?.action, .separateFirst)
            XCTAssertFalse(view.performDragOperation(drag))
            XCTAssertEqual(source.panes.map(\.id), pair)
            XCTAssertNil(target.right)
            XCTAssertEqual(w.tabs.count, 3)
        }
    }

    @MainActor func testLiveToolbarAndSidebarPreviewOnlyMountTheSecondPaneOnDrop() async throws {
        _ = NSApplication.shared
        let env = ProcessInfo.processInfo.environment
        let fm = FileManager.default
        let recent = defaults.object(forKey: "recent")
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let album = folder.appendingPathComponent("Studio/Travel/Alps/Collection", isDirectory: true)
        let photos = album.appendingPathComponent("Photos", isDirectory: true)
        let picks = album.appendingPathComponent("Shortlist", isDirectory: true)
        try fm.createDirectory(at: photos, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: folder)
            defaults.set(recent, forKey: "recent")
        }
        try fm.createDirectory(at: picks, withIntermediateDirectories: true)
        if let fixture = env["ROVE_UI_FIXTURE"] {
            let from = URL(fileURLWithPath: fixture).appendingPathComponent("Photos")
            for (i, file) in try fm.contentsOfDirectory(at: from, includingPropertiesForKeys: nil)
                .filter({ $0.pathExtension == "jpg" }).sorted(by: { $0.path < $1.path }).prefix(12).enumerated()
            {
                try fm.copyItem(at: file, to: photos.appendingPathComponent(file.lastPathComponent))
                if i < 5 { try fm.copyItem(at: file, to: picks.appendingPathComponent(file.lastPathComponent)) }
            }
        } else {
            for directory in [picks, photos] { try Data().write(to: directory.appendingPathComponent("Example.txt")) }
        }

        let w = Workspace(root: picks)
        let prefs = w.preferences
        let (bar, position, icons, sections) = (
            prefs.showTabBar, prefs.verticalPosition, prefs.tabIcons, prefs.collapsed
        )
        let (sidebar, inspector, vertical, storage) = (w.sidebar, w.inspector, w.verticalTabs, prefs.showStorage)
        let (remember, mode, iconSize) = (prefs.rememberFolderViews, w.pane.mode, w.pane.iconSize)
        defer {
            w.pane.mode = mode
            w.pane.iconSize = iconSize
            prefs.rememberFolderViews = remember
            w.verticalTabs = vertical
            w.sidebar = sidebar
            w.inspector = inspector
            prefs.showStorage = storage
            prefs.showTabBar = bar
            prefs.verticalPosition = position
            prefs.tabIcons = icons
            prefs.collapsed = sections
        }
        w.verticalTabs = false
        w.sidebar = false
        w.inspector = false
        prefs.showStorage = false
        prefs.showTabBar = true
        prefs.rememberFolderViews = false
        prefs.verticalPosition = .top
        prefs.tabIcons = .folders
        let target = w.pane
        target.mode = .list
        w.newTab(photos)
        let source = w.pane
        source.mode = .grid
        source.iconSize = 112
        w.recent = []

        let size = NSSize(width: 1160, height: 736)
        let window = RoveWindow(
            contentRect: .init(origin: .init(x: -6000, y: -6000), size: size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.attach(w)
        let view = w.makeContent(size)
        window.contentView = view
        window.orderBack(nil)
        let drag = ProposedDrop()
        drag.draggingSource = window
        defer {
            window.orderOut(nil)
            window.contentView = nil
            drag.draggingPasteboard.releaseGlobally()
            source.leave()
            target.leave()
        }
        let surface = try XCTUnwrap(view.superview)
        func destinations(_ root: NSView) -> [FolderDropView] {
            if let item = root as? FolderDropView, !item.isHiddenOrHasHiddenAncestor,
                item.registeredDraggedTypes.contains(DraggedTab.pasteboardType),
                item.visibleRect.width >= 45, item.visibleRect.height >= 15
            {
                return [item]
            }
            return root.subviews.flatMap { destinations($0) }
        }
        func shot(_ name: String) async throws {
            guard let output = env["ROVE_TAB_PROOF"] else { return }
            try await Task.sleep(for: .milliseconds(260))
            surface.layoutSubtreeIfNeeded()
            surface.displayIfNeeded()
            let bitmap = try XCTUnwrap(surface.bitmapImageRepForCachingDisplay(in: surface.bounds))
            surface.cacheDisplay(in: surface.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: output).appendingPathComponent(name + ".png"))
        }
        for sidebarTab in [false, true] {
            w.verticalTabs = sidebarTab
            if sidebarTab { window.appearance = NSAppearance(named: .aqua) }
            try await eventually(5) {
                surface.layoutSubtreeIfNeeded()
                return destinations(surface).count == 2 && source.listView?.window === window
                    && !source.loading && !source.rows.isEmpty && !target.displayed
            }
            if env["ROVE_TAB_PROOF"] != nil { try await Task.sleep(for: .milliseconds(500)) }
            let host = try XCTUnwrap(
                destinations(surface).min { first, second in
                    let a = first.convert(first.visibleRect, to: nil)
                    let b = second.convert(second.visibleRect, to: nil)
                    return sidebarTab ? a.midY > b.midY : a.midX < b.midX
                })
            let tab = w.page
            XCTAssertTrue(w.pane === source)
            drag.draggingPasteboard.clearContents()
            drag.draggingSequenceNumber += 1
            XCTAssertTrue(
                drag.draggingPasteboard.setData(
                    try JSONEncoder().encode(DraggedTab(id: tab.id)), forType: DraggedTab.pasteboardType))
            let grid = try XCTUnwrap(source.listView)
            let version = source.revision
            func move(_ x: CGFloat, _ y: CGFloat) {
                drag.draggingLocation = host.convert(
                    .init(x: host.bounds.width * x, y: host.bounds.height * y), to: nil)
            }
            if !sidebarTab { try await shot("toolbar-before") }
            move(0.1, 0.5)
            XCTAssertEqual(host.draggingEntered(drag), .copy)
            XCTAssertEqual(w.tabDropHint?.action, .split(.left))
            if !sidebarTab { try await shot("toolbar-left") }
            move(0.5, 0.15)
            XCTAssertEqual(host.draggingUpdated(drag), .copy)
            XCTAssertEqual(w.tabDropHint?.action, .split(.top))
            if !sidebarTab { try await shot("toolbar-top") }
            move(0.5, 0.85)
            XCTAssertEqual(host.draggingUpdated(drag), .copy)
            XCTAssertEqual(w.tabDropHint?.action, .split(.bottom))
            if !sidebarTab {
                try await shot("toolbar-bottom")
                move(0.85, 0.5)
                XCTAssertEqual(host.draggingUpdated(drag), .copy)
                XCTAssertEqual(w.tabDropHint?.action, .split(.right))
            }
            try await shot(sidebarTab ? "sidebar-bottom" : "toolbar-right")
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertTrue(source.listView === grid)
            XCTAssertTrue(w.page === tab && w.tabs.count == 2 && !target.displayed)
            XCTAssertEqual(version, source.revision)
            XCTAssertTrue(host.prepareForDragOperation(drag))
            XCTAssertTrue(host.performDragOperation(drag))
            try await eventually(5) {
                target.listView?.window === window && source.listView?.window === window
                    && !target.loading && !target.rows.isEmpty && !source.loading
            }
            XCTAssertNil(w.tabDropHint)
            XCTAssertTrue(w.page.right === source && w.page.left === target && w.pane === source)
            XCTAssertEqual(w.page.stacked, sidebarTab)
            try await shot(sidebarTab ? "sidebar-result" : "toolbar-result")
            w.separateTabs(w.page)
            XCTAssertEqual(w.tabs.map(\.left.id), [target.id, source.id])
        }
    }
}
