import AppKit
import RoveCore
import XCTest

@testable import Rove

final class FolderRoutingTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString, isDirectory: true)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    @MainActor func testProtectedHomeRootsRequireAnExplicitCalculation() throws {
        // Use synthetic rows only. A regression must never enumerate the
        // test runner's actual Desktop, Documents, Downloads or Trash.
        let paths = ["Desktop", "Documents", "Downloads", ".Trash"].map { home.path + "/" + $0 }
        for path in paths {
            for prefix in ["", "/System/Volumes/Data"] {
                let root = prefix + path
                XCTAssertFalse(SizePolicy.automatic(root), root)
                XCTAssertTrue(SizePolicy.automatic(root + "/Project"))
                XCTAssertTrue(SizePolicy.automatic(root + " Archive"))
            }
        }
        XCTAssertTrue(SizePolicy.automatic(home.path + "/Projects/Documents"))
        let rows = (paths + [home.path + "/Projects"]).map { path in
            Entry(
                url: URL(fileURLWithPath: path, isDirectory: true), isDirectory: true, isLink: false,
                size: 0, modified: .distantPast)
        }
        let inventory = FolderInventory(entries: rows, include: SizePolicy.automatic)
        XCTAssertEqual(inventory.count, 1)
        let all = IndexSet(rows.indices)
        let automatic = try SelectionInventory(rows: rows, selection: all, nested: false, includeBroad: false)
        XCTAssertEqual(automatic.manual, paths.count)
        XCTAssertEqual(automatic.paths, [home.path + "/Projects"])
        let explicit = try SelectionInventory(rows: rows, selection: all, nested: false, includeBroad: true)
        XCTAssertEqual(explicit.paths, rows.map(\.id))

        // An explicitly measured root still participates in size sorts.
        let totals = [paths[1]: FolderSize(bytes: 80, files: 2, skipped: 0)]
        let sorted = Order.size.sorted(rows, ascending: true, foldersFirst: false, totals: totals)
        XCTAssertEqual(sorted.first?.id, paths[1])
    }

    @MainActor func testServicesAcceptOnlyLocalAbsolutePaths() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let remote = try XCTUnwrap(URL(string: "file://elsewhere/tmp/Remote.txt"))
        let local = try XCTUnwrap(URL(string: "file://LOCALHOST/tmp/Here.txt"))
        let duplicate = URL(fileURLWithPath: local.path, isDirectory: false)
        let invalid = try XCTUnwrap(URL(string: "file:///tmp/Name%00suffix"))
        XCTAssertEqual(ServiceRequest.localURLs([remote, local, duplicate, invalid]), [local])

        XCTAssertTrue(board.writeObjects([remote as NSURL, duplicate as NSURL]))
        XCTAssertEqual(ServiceRequest.urls(from: board).map(\.path), [local.path])

        board.clearContents()
        let legacy = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        let literal = root.appendingPathComponent("Literal %00.txt")
        XCTAssertTrue(ServiceRequest.legacyURLs(["/tmp/a\0b", "relative"]).isEmpty)
        board.setPropertyList(
            ["relative", "file://elsewhere/tmp/Remote.txt", literal.path, literal.path], forType: legacy)
        XCTAssertEqual(ServiceRequest.urls(from: board).map(\.path), [literal.path])
    }

    @MainActor func testMultipleRevealItemsCannotBypassHostValidation() async throws {
        let remote = try XCTUnwrap(URL(string: "file://elsewhere/tmp/Remote.txt"))
        let local = root.appendingPathComponent("Report.txt", isDirectory: false)
        var result: FolderRequests.Destination?
        let requests = FolderRequests { result = $0 }
        requests.append([remote, local], reveal: true)
        requests.start()
        try await eventually { !requests.checking }
        XCTAssertEqual(result, .files([local]))
    }

    @MainActor func testMissingFolderRequestKeepsItsPathForRetry() async throws {
        let missing = root.appendingPathComponent("Disconnected", isDirectory: true)
        let document = root.appendingPathComponent("Report.txt", isDirectory: false)
        try Data().write(to: document)
        let missingFile = root.appendingPathComponent("Missing.txt", isDirectory: false)
        var result: FolderRequests.Destination?
        let requests = FolderRequests { result = $0 }
        requests.append([document, missing, missingFile, root, missing])
        requests.start()
        try await eventually { !requests.checking }
        XCTAssertEqual(result, .folders([missing, root]))

        let workspace = Workspace(root: missing)
        let pane = workspace.pane
        pane.start()
        defer { pane.leave() }
        try await eventually { !pane.loading }
        XCTAssertEqual(pane.root.path, missing.path)
        XCTAssertNotNil(pane.error)
        try FileManager.default.createDirectory(at: missing, withIntermediateDirectories: false)
        pane.reload(invalidate: true)
        try await eventually { !pane.loading }
        XCTAssertNil(pane.error)
    }

    private func handler(_ name: String, id: String) throws -> FolderApplication {
        let bundle = root.appendingPathComponent(name + ".app", isDirectory: true)
        let contents = bundle.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": id, "CFBundlePackageType": "APPL", "CFBundleName": name]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return try XCTUnwrap(FolderApplication(bundle))
    }

    func testFolderHandlerConfirmationRequiresTheOriginalDefault() throws {
        let id = "example.rove.test." + UUID().uuidString
        let installed = try handler("Installed", id: id)
        let otherCopy = try handler("Other", id: id)
        let original = try handler("Original", id: "example.original." + UUID().uuidString)
        for (current, requested) in [(original, installed), (installed, original)] {
            let change = FolderHandlerChange(expected: current, requested: requested)
            XCTAssertEqual(change.originalName, current.name)
            XCTAssertTrue(change.matches(current))
            XCTAssertFalse(change.matches(requested))
            XCTAssertFalse(change.matches(otherCopy))
            XCTAssertFalse(change.matches(nil))
        }
        let unknown = FolderHandlerChange(expected: nil, requested: installed)
        XCTAssertTrue(unknown.matches(nil))
        XCTAssertFalse(unknown.matches(original))
    }

    func testAnotherCopyKeepsTheOriginalFolderHandlerForRollback() throws {
        let id = "example.rove.test." + UUID().uuidString
        let installed = try handler("Installed", id: id)
        let otherCopy = try handler("Other", id: id)
        XCTAssertNotEqual(installed.url, otherCopy.url)
        XCTAssertEqual(installed.id, otherCopy.id)
        let previous = "example.previous-browser"
        XCTAssertEqual(
            FolderApplication.rollbackID(
                current: previous, requested: installed, observed: otherCopy, rove: id, saved: nil),
            previous)
        XCTAssertEqual(
            FolderApplication.rollbackID(
                current: id, requested: installed, observed: otherCopy, rove: id, saved: previous),
            previous)
        XCTAssertEqual(
            FolderApplication.rollbackID(
                current: "another.browser", requested: installed, observed: nil, rove: id, saved: previous),
            previous)
    }
}
