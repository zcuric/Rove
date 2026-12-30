import AppKit
import XCTest

@testable import Rove

final class WelcomeTests: XCTestCase {
    func testWelcomeRunsOnceOnCleanDirectLaunchOnly() throws {
        let suite = "local.rove.welcome.test." + UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        XCTAssertFalse(WelcomePolicy.offer(in: store, incoming: true))
        XCTAssertTrue(WelcomePolicy.offer(in: store, incoming: false))
        for key in ["tabs", "layouts", "startup", "startPath", "browserMode", "bookmarks", "finderKeys"] {
            store.set(false, forKey: key)
            XCTAssertFalse(WelcomePolicy.offer(in: store, incoming: false), key)
            store.removeObject(forKey: key)
        }
        store.set(true, forKey: WelcomePolicy.completed)
        XCTAssertFalse(WelcomePolicy.offer(in: store, incoming: false))
        XCTAssertFalse(WelcomePolicy.offer(in: store, incoming: true))
    }

    func testRejectedOpenRequestPreservesAnActiveTourOrUsesNormalStartup() throws {
        let suite = "local.rove.welcome.test." + UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let document = root.appendingPathComponent("Note.txt")
        try Data().write(to: document)
        let rejected = ServiceRequest.folders([document])
        XCTAssertTrue(rejected.isEmpty)
        XCTAssertTrue(WelcomePolicy.offer(in: store, incoming: !rejected.isEmpty))
        store.set(true, forKey: "finderKeys")
        XCTAssertTrue(WelcomePolicy.offer(in: store, incoming: !rejected.isEmpty, tourOpen: true))
        XCTAssertFalse(WelcomePolicy.offer(in: store, incoming: !rejected.isEmpty, tourOpen: false))
        let valid = ServiceRequest.folders([document, root])
        XCTAssertEqual(valid.map(\.path), [root.path])
        XCTAssertFalse(WelcomePolicy.offer(in: store, incoming: !valid.isEmpty, tourOpen: true))
    }

    @MainActor func testOnlyOpenFolderCommitsThePickerSelection() {
        _ = NSApplication.shared
        let chosen = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        for firstRun in [true, false] {
            var results = [URL?]()
            for page in [WelcomePage.folders, .keys] {
                let tour = WelcomeController(page: .folders, firstRun: firstRun) { results.append($0) }
                tour.state.chosen = chosen
                tour.state.page = page
                tour.window.close()
            }
            XCTAssertEqual(results, [nil, nil])
            let tour = WelcomeController(page: .folders, firstRun: firstRun) { results.append($0) }
            tour.state.chosen = chosen
            tour.state.busy = true
            tour.state.finish()
            XCTAssertNil(tour.state.confirmedFolder)
            XCTAssertEqual(results, [nil, nil])
            tour.state.busy = false
            tour.state.finish()
            XCTAssertEqual(results, [nil, nil, chosen])
        }
    }

    func testTourBackNavigationHasNoDeadEnds() {
        let steps = WelcomePage.allCases
        XCTAssertNil(steps.first?.previous)
        XCTAssertNil(steps.last?.next)
        for (page, next) in zip(steps, steps.dropFirst()) {
            XCTAssertEqual(page.next, next)
            XCTAssertEqual(next.previous, page)
        }
    }

    @MainActor func testDockMenuOffersCoreLocationsWithoutStartingBrowser() throws {
        let before = defaults.data(forKey: "layouts")
        let app = NSApplication.shared
        let delegate = RoveApp()
        let menu = try XCTUnwrap(delegate.applicationDockMenu(app))
        let items = menu.items.filter { !$0.isSeparatorItem }
        XCTAssertEqual(
            items.map(\.title),
            [
                "New Window", "Home", "Desktop", "Documents", "Downloads", "Set Up Folder Opening…",
            ])
        for item in items {
            XCTAssertNotNil(item.action, item.title)
            XCTAssertNotNil(item.image, item.title)
        }
        XCTAssertEqual(before, defaults.data(forKey: "layouts"))
    }

    @MainActor func testRequestTakesPrecedenceOverWelcomeCompletion() {
        _ = NSApplication.shared
        var opened = false
        let welcome = WelcomeController(page: .start, firstRun: true) { _ in opened = true }
        XCTAssertFalse(welcome.window.isRestorable)
        XCTAssertEqual(welcome.window.title, "Welcome to Rove")
        XCTAssertFalse(welcome.isBusy)
        welcome.dismissForRequest()
        XCTAssertFalse(opened, "Closing a tour for an incoming URL must not also open the default folder")
    }

    @MainActor func testWelcomePagesAtTwoWindowSizes() async throws {
        guard let path = ProcessInfo.processInfo.environment["ROVE_UI_FIXTURE"] else {
            throw XCTSkip("Set ROVE_UI_FIXTURE to enable the offscreen welcome layouts")
        }
        let images = URL.folder(path).deletingLastPathComponent().appendingPathComponent("Screens", isDirectory: true)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        _ = NSApplication.shared
        for dark in [false, true] {
            for page in WelcomePage.allCases {
                var dismissed = 0
                let controller = WelcomeController(page: page, firstRun: true) { _ in dismissed += 1 }
                let window = controller.window
                window.setFrameOrigin(NSPoint(x: -6000, y: -6000))
                window.setContentSize(NSSize(width: dark ? 760 : 816, height: dark ? 560 : 608))
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.orderBack(nil)
                let view = try XCTUnwrap(window.contentView)
                try await Task.sleep(for: .milliseconds(150))
                let surface = try XCTUnwrap(view.superview)
                surface.layoutSubtreeIfNeeded()
                surface.displayIfNeeded()
                XCTAssertGreaterThan(view.bounds.width, 720)
                XCTAssertGreaterThan(view.bounds.height, 520)
                let rep = try XCTUnwrap(surface.bitmapImageRepForCachingDisplay(in: surface.bounds))
                surface.cacheDisplay(in: surface.bounds, to: rep)
                let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                let label = "welcome-\(page.rawValue)-\(dark ? "dark" : "light").png"
                try data.write(to: images.appendingPathComponent(label))
                window.close()
                XCTAssertEqual(dismissed, 1)
            }
        }
    }
}
