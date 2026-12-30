import Darwin
import Foundation
import XCTest

@testable import RoveCore

final class FinderTagTests: XCTestCase {
    private let fs = FileManager.default
    private var root: URL!
    private var ops: FileOperations!

    override func setUpWithError() throws {
        root = fs.temporaryDirectory.appendingPathComponent("RoveTags-\(UUID())", isDirectory: true)
        try fs.createDirectory(at: root, withIntermediateDirectories: false)
        ops = FileOperations { _ in throw CocoaError(.fileWriteNoPermission) }
    }

    override func tearDownWithError() throws {
        try fs.removeItem(at: root)
    }

    private func file(_ path: String, tags: [String] = []) throws -> URL {
        let url = root.appendingPathComponent(path, isDirectory: false)
        try Data("test".utf8).write(to: url)
        if !tags.isEmpty { try (url as NSURL).setResourceValue(tags, forKey: .tagNamesKey) }
        return url
    }

    private func tags(_ url: URL) throws -> Set<String> {
        Set(try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.tagNamesKey]).tagNames ?? [])
    }

    private func reject(_ action: FileAction, line: UInt = #line) async {
        do {
            _ = try await ops.run(action)
            XCTFail("Expected tag edit to be rejected", line: line)
        } catch {}
    }

    func testMixedToggleOnlyChangesMissingItemsThenRemovesAllSpellings() async throws {
        let a = try file("a", tags: ["Prøject", "Keep A"])
        let b = try file("b", tags: ["Keep B"])
        let mixed: FileOperations.Result = try await ops.execute(.apply(.toggleTag([b, a], "PRØJECT")))
        XCTAssertTrue(mixed.editedTags)
        XCTAssertEqual(mixed.selection, [b, a])
        XCTAssertEqual(try tags(a), ["Prøject", "Keep A"])
        XCTAssertEqual(try tags(b), ["PRØJECT", "Keep B"])
        // The existing tag on a was a no-op, so its later edits don't block undo.
        try (a as NSURL).setResourceValue(["Prøject", "Outside"], forKey: .tagNamesKey)
        let undone = try await ops.execute(.undo)
        XCTAssertTrue(undone.editedTags)
        XCTAssertEqual(undone.selection, [b, a])
        XCTAssertEqual(try tags(a), ["Prøject", "Outside"])
        XCTAssertEqual(try tags(b), ["Keep B"])
        let redone = try await ops.execute(.redo)
        XCTAssertTrue(redone.editedTags)
        XCTAssertEqual(redone.selection, [b, a])
        _ = try await ops.run(.toggleTag([a, b], "prøject"))
        XCTAssertEqual(try tags(a), ["Outside"])
        XCTAssertEqual(try tags(b), ["Keep B"])
        _ = try await ops.undo()
        XCTAssertEqual(try tags(a), ["Prøject", "Outside"])
        XCTAssertEqual(try tags(b), ["PRØJECT", "Keep B"])
    }

    func testClearFolderAndChildIsOneUndoStepAndNoOpDoesNotCreateHistory() async throws {
        let folder = root.appendingPathComponent("folder", isDirectory: true)
        try fs.createDirectory(at: folder, withIntermediateDirectories: false)
        try (folder as NSURL).setResourceValue(["Folder"], forKey: .tagNamesKey)
        let child = try file("folder/child", tags: ["Child"])
        let selection = [child, folder]
        let result = try await ops.execute(.apply(.clearTags(selection)))
        XCTAssertTrue(result.editedTags)
        XCTAssertEqual(result.selection.map(\.path), selection.map(\.path))
        XCTAssertTrue(try tags(child).isEmpty)
        XCTAssertTrue(try tags(folder).isEmpty)
        let unchanged = try await ops.execute(.apply(.clearTags(selection)))
        XCTAssertFalse(unchanged.didChange)
        XCTAssertFalse(unchanged.editedTags)
        _ = try await ops.undo()
        XCTAssertEqual(try tags(child), ["Child"])
        XCTAssertEqual(try tags(folder), ["Folder"])
        let title = await ops.undoTitle
        XCTAssertNil(title)
        _ = try await ops.redo()
        XCTAssertTrue(try tags(child).isEmpty)
        XCTAssertTrue(try tags(folder).isEmpty)
        let created = try await ops.execute(.apply(.newFile(root, "unrelated")))
        XCTAssertFalse(created.editedTags)
    }

    func testCaseInsensitiveUpdatesAndExactUndoGuard() async throws {
        let a = try file("a", tags: ["Review", "Later"])
        _ = try await ops.run(.tags([a], adding: ["REVIEW", "New", "new"], removing: ["later"]))
        XCTAssertEqual(try tags(a), ["Review", "New"])
        let unchanged = try await ops.execute(.apply(.tags([a], adding: ["review"], removing: ["missing"])))
        XCTAssertFalse(unchanged.editedTags)
        try (a as NSURL).setResourceValue(["REVIEW", "New"], forKey: .tagNamesKey)
        do {
            _ = try await ops.undo()
            XCTFail("External case-only changes must prevent undo")
        } catch {
            XCTAssertEqual(try tags(a), ["REVIEW", "New"])
        }
    }

    func testValidationAndLegacyStarRemoval() async throws {
        let a = try file("a", tags: ["*", "Keep"])
        let b = try file("b")
        for invalid in ["", "  ", "*", " * ", "a\nb", "\0", String(repeating: "ø", count: 128)] {
            XCTAssertFalse(FinderTag.isValid(invalid))
            await reject(.tags([a], adding: [invalid], removing: ["Keep"]))
        }
        await reject(.toggleTag([a, b], "*"))
        XCTAssertEqual(try tags(a), ["*", "Keep"])
        XCTAssertTrue(try tags(b).isEmpty)
        _ = try await ops.run(.tags([a], adding: [], removing: ["*"]))
        XCTAssertEqual(try tags(a), ["Keep"])
        _ = try await ops.undo()
        XCTAssertEqual(try tags(a), ["*", "Keep"])
        _ = try await ops.run(.toggleTag([a], "*"))
        XCTAssertEqual(try tags(a), ["Keep"])
    }

    func testPreflightRejectsMissingForeignDuplicateAndLinkedSelections() async throws {
        let first = try file("first", tags: ["Original"])
        let target = try file("target", tags: ["Target"])
        let link = root.appendingPathComponent("link")
        try fs.createSymbolicLink(at: link, withDestinationURL: target)
        let foreign = try XCTUnwrap(URL(string: "file://elsewhere" + target.path(percentEncoded: true)))
        for bad in [first, root.appendingPathComponent("missing"), link, foreign] {
            await reject(.clearTags([first, bad]))
            await reject(.toggleTag([first, bad], "New"))
            await reject(.tags([first, bad], adding: ["Other"], removing: ["Original"]))
            XCTAssertEqual(try tags(first), ["Original"])
            XCTAssertEqual(try tags(target), ["Target"])
        }
        await reject(.tags([URL(fileURLWithPath: link.path, isDirectory: true)], adding: [], removing: []))
        let title = await ops.undoTitle
        XCTAssertNil(title)
    }

    func testReplacingTaggedFileWithSymlinkBlocksUndo() async throws {
        let a = try file("a")
        let target = try file("target", tags: ["Added"])
        _ = try await ops.run(.toggleTag([a], "Added"))
        let original = root.appendingPathComponent("moved")
        try fs.moveItem(at: a, to: original)
        try fs.createSymbolicLink(at: a, withDestinationURL: target)
        do {
            _ = try await ops.undo()
            XCTFail("Undo must not follow a replacement link even when tags match")
        } catch {
            XCTAssertEqual(try tags(target), ["Added"])
            XCTAssertEqual(try tags(original), ["Added"])
        }
    }

    func testHardLinkedNamesStaySelectedAndShareOneMetadataChange() async throws {
        let a = try file("a", tags: ["Existing"])
        let link = root.appendingPathComponent("hardlink", isDirectory: false)
        try fs.linkItem(at: a, to: link)
        let selected = try await ops.run(.toggleTag([link, a], "Added"))
        XCTAssertEqual(selected, [link, a])
        XCTAssertEqual(try tags(a), ["Existing", "Added"])
        let restored = try await ops.undo()
        XCTAssertEqual(restored, [link, a])
        XCTAssertEqual(try tags(link), ["Existing"])
    }

    func testLiteralTagSearchRoundTripsAndUnquotedStarIsWildcard() throws {
        let values = ["Simple", "Project \"Q1\" \\ drafts", "\"", "\\", "two  spaces", "*"]
        for (i, value) in values.enumerated() { _ = try file("match\(i)", tags: [value]) }
        _ = try file("untagged")
        let index = FileIndex()
        func names(_ query: String) throws -> [String] {
            try index.search(root, query: query, hidden: false, recursive: false) { _ in }.entries.map(\.name).sorted()
        }
        XCTAssertEqual(FinderTag.query("Simple"), #"tag:"Simple""#)
        for (i, value) in values.enumerated() {
            let query = FinderTag.query(value)
            XCTAssertEqual(SearchSyntax.split(query + " kind:file"), [query, "kind:file"])
            XCTAssertEqual(try names(query), ["match\(i)"])
            XCTAssertFalse(try names("-" + query).contains("match\(i)"))
        }
        XCTAssertEqual(try names("tag:*").count, values.count)
        XCTAssertEqual(try names("-tag:*"), ["untagged"])
        XCTAssertEqual(try names("tag:* -" + FinderTag.query("*")).count, values.count - 1)
    }

    func testRawCustomColorSurvivesTagEditingAndUndoAndGuardsColorOnlyChanges() async throws {
        let a = try file("a")
        let attribute = "com.apple.metadata:_kMDItemUserTags"
        func write(_ entries: [String]) throws {
            let data = try PropertyListSerialization.data(fromPropertyList: entries, format: .binary, options: 0)
            let status = data.withUnsafeBytes { setxattr(a.path, attribute, $0.baseAddress, $0.count, 0, 0) }
            XCTAssertEqual(status, 0)
        }
        func read() throws -> [String] {
            let size = getxattr(a.path, attribute, nil, 0, 0, 0)
            guard size > 0 else { throw CocoaError(.fileReadUnknown) }
            var data = Data(count: size)
            let count = data.withUnsafeMutableBytes { getxattr(a.path, attribute, $0.baseAddress, $0.count, 0, 0) }
            XCTAssertEqual(count, size)
            return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String])
        }
        let custom = "Rove Sample\n6"
        try write([custom])
        XCTAssertEqual(try tags(a), ["Rove Sample"])
        _ = try await ops.run(.toggleTag([a], "Other"))
        XCTAssertTrue(try read().contains(custom))
        _ = try await ops.run(.clearTags([a]))
        _ = try await ops.undo()
        XCTAssertTrue(try read().contains(custom))
        _ = try await ops.undo()
        XCTAssertEqual(try read(), [custom])
        try write(["Rove Sample\n4"])
        do {
            _ = try await ops.redo()
            XCTFail("Changing only the color must invalidate redo")
        } catch {
            XCTAssertEqual(try read(), ["Rove Sample\n4"])
        }
    }
}
