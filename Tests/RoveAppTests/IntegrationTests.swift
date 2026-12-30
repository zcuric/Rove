import AppKit
import XCTest

@testable import Rove

final class IntegrationTests: XCTestCase {
    @MainActor func testReleaseVersionAndBuildAppearSeparatelyInAbout() {
        let version = ["CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "16"]
        var beta = version
        beta["RovePrerelease"] = "beta"
        XCTAssertEqual(RoveApp.aboutOptions(beta)[.applicationVersion] as? String, "0.1.0 beta")
        XCTAssertEqual(RoveApp.aboutOptions(beta)[.version] as? String, "16")
        XCTAssertEqual(RoveApp.aboutOptions(version)[.applicationVersion] as? String, "0.1.0")
        XCTAssertTrue(RoveApp.aboutOptions([:]).isEmpty)
    }

    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var nested: URL { root.appendingPathComponent("One & Two", isDirectory: true) }
    var file: URL { root.appendingPathComponent("Report.swift", isDirectory: false) }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data().write(to: file)
    }
    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    func testOpeningFiltersDuplicateFoldersAndRejectsOtherSchemesAndDocuments() {
        let nonlocal = URL(string: "file://elsewhere/tmp/example")!
        let requests = [root, root, URL(string: "https://example.org")!, file, nonlocal, nested, root]
        XCTAssertEqual(ServiceRequest.folders(requests).map(\.path), [root.path, nested.path])
    }

    @MainActor func testFolderRequestsRemainOrderedDuringSlowValidation() async throws {
        let entered = DispatchGroup()
        entered.enter()
        let proceed = DispatchSemaphore(value: 0)
        let first = root
        let second = nested
        let document = file
        var delivered = [FolderRequests.Destination]()
        let requests = FolderRequests(
            validate: { urls in
                if urls.first == first {
                    entered.leave()
                    _ = proceed.wait(timeout: .now() + 3)
                }
                return ServiceRequest.folders(urls)
            },
            deliver: { delivered.append($0) })
        defer { proceed.signal() }
        requests.append([first, first, document])
        XCTAssertFalse(requests.checking)
        XCTAssertTrue(delivered.isEmpty)
        requests.start()
        try await eventually { entered.wait(timeout: .now()) == .success }
        XCTAssertTrue(requests.checking)
        requests.append([document, second, second])
        requests.start()
        XCTAssertTrue(delivered.isEmpty)
        proceed.signal()
        try await eventually { !requests.checking }
        XCTAssertEqual(delivered, [.folders([first]), .folders([second])])
    }

    @MainActor func testInvalidLaunchBatchDoesNotStartBeforeAWaitingFolder() async throws {
        let entered = DispatchGroup()
        entered.enter()
        let proceed = DispatchSemaphore(value: 0)
        let document = file
        var delivered = [FolderRequests.Destination]()
        let requests = FolderRequests(
            validate: { urls in
                if urls.first == document {
                    entered.leave()
                    _ = proceed.wait(timeout: .now() + 3)
                }
                return ServiceRequest.folders(urls)
            },
            deliver: { delivered.append($0) })
        defer { proceed.signal() }
        requests.append([document])
        requests.start()
        try await eventually { entered.wait(timeout: .now()) == .success }
        requests.append([nested])
        proceed.signal()
        try await eventually { !requests.checking }
        XCTAssertEqual(delivered, [.folders([nested])])
        // A final invalid request must still finish the launch or deferred quit.
        requests.append([URL(string: "https://example.org")!])
        requests.start()
        try await eventually { !requests.checking }
        XCTAssertEqual(delivered, [.folders([nested]), .folders([])])
    }

    @MainActor func testRevealsKeepFilesAndSingleDirectoriesDistinctFromOpening() async throws {
        var delivered = [FolderRequests.Destination]()
        let requests = FolderRequests { delivered.append($0) }
        requests.append([file], reveal: true)
        requests.append([nested], reveal: true)
        requests.append([nested, file], reveal: true)
        requests.append([file, root])
        requests.append([root])
        requests.start()
        try await eventually { !requests.checking }
        XCTAssertEqual(
            delivered, [.files([file]), .folders([nested]), .files([nested, file]), .folders([root])])
    }

    @MainActor func testLaunchAndReopenPreferTheRequestedPane() throws {
        _ = NSApplication.shared
        let prefs = Preferences.shared
        let saved = (prefs.startup, defaults.object(forKey: "recent"))
        prefs.startup = .home
        defer {
            prefs.startup = saved.0
            defaults.set(saved.1, forKey: "recent")
        }
        let w = Workspace(opening: [root])
        XCTAssertEqual(w.tabs.count, 1)
        XCTAssertEqual(w.pane.root.path, root.path)
        let left = w.pane
        w.split(nested, stacked: true)
        let right = w.pane
        w.showFolder(root)
        XCTAssertTrue(w.pane === left)
        w.showFolder(nested)
        XCTAssertTrue(w.pane === right)
        XCTAssertEqual(w.tabs.count, 1)
        left.query = "report"
        defer { left.stop() }
        w.showFolder(root)
        XCTAssertEqual(w.tabs.count, 2)
        XCTAssertFalse(w.pane.searching)
        XCTAssertEqual(left.query, "report")
        w.showFolder(root)
        XCTAssertEqual(w.tabs.count, 2)
    }

    @MainActor func testReopeningDirectlyStartsOnlyTheRequestedPage() throws {
        _ = NSApplication.shared
        let w = Workspace(root: root)
        let previous = w.page
        w.split(nested, stacked: true)
        let other = root.appendingPathComponent("Another", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
        w.suspendForReopen()
        defer { w.suspendForReopen() }

        let first = w.startVisiblePanes(opening: [other])
        XCTAssertEqual(first.count, 1)
        XCTAssertTrue(w.pane.displayed)
        XCTAssertEqual(w.pane.root, other)
        XCTAssertTrue(previous.panes.allSatisfy { !$0.displayed })
        let interim = w.pane

        w.suspendForReopen()
        let next = w.startVisiblePanes(opening: [other, root, nested])
        XCTAssertEqual(next.count, 2)
        XCTAssertTrue(w.page === previous)
        XCTAssertTrue(w.pane === previous.right)
        XCTAssertTrue(previous.panes.allSatisfy { $0.displayed })
        XCTAssertFalse(interim.displayed)
        XCTAssertEqual(w.tabs.count, 2)
    }

    func testChangingBackDoesNotOverwritePreviousHandlerWithRove() {
        let previous = "example.file-browser"
        let rove = "local.rove.desktop"
        XCTAssertEqual(
            FolderApplication.previousID(
                current: previous, replacingWith: rove, rove: rove, saved: nil), previous)
        XCTAssertEqual(
            FolderApplication.previousID(
                current: rove, replacingWith: rove, rove: rove, saved: previous), previous)
        XCTAssertNil(
            FolderApplication.previousID(
                current: rove, replacingWith: previous, rove: rove, saved: previous))
        XCTAssertNil(
            FolderApplication.previousID(
                current: rove, replacingWith: rove, rove: rove, saved: rove))
        XCTAssertFalse(FolderApplication.canAssociate(URL(fileURLWithPath: "/tmp/AppTranslocation/Example.app")))
        XCTAssertFalse(FolderApplication.canAssociate(file))
    }
}
