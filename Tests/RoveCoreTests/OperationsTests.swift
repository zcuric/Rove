import Foundation
import XCTest

@testable import RoveCore

final class OperationsTests: XCTestCase {
    private var root: URL!
    private var trash: URL!
    private var ops: FileOperations!
    private let fs = FileManager.default

    override func setUpWithError() throws {
        root = fs.temporaryDirectory.appendingPathComponent("RoveOps-\(UUID().uuidString)", isDirectory: true)
        trash = root.appendingPathComponent("TestTrash", isDirectory: true)
        try fs.createDirectory(at: trash, withIntermediateDirectories: true)
        ops = temporaryOperations(trash: trash)
    }

    override func tearDownWithError() throws {
        try fs.removeItem(at: root)
    }

    /// Keep every test, including rollback and Undo, entirely inside its temporary folder.
    private func temporaryOperations(trash: URL, blocked: String? = nil) -> FileOperations {
        FileOperations { url in
            if blocked == url.lastPathComponent { throw CocoaError(.fileWriteNoPermission) }
            let target = trash.appendingPathComponent(UUID().uuidString, isDirectory: false)
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }
    }

    private func path(_ name: String) -> URL {
        root.appendingPathComponent(name, isDirectory: false)
    }

    @discardableResult
    private func put(_ name: String, _ text: String = "value") throws -> URL {
        let url = path(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func testSizeChangesFollowTheWriteIncludingUndoAndRedo() async throws {
        let source = path("Source")
        let target = path("Target/Deep")
        try fs.createDirectory(at: source, withIntermediateDirectories: false)
        try fs.createDirectory(at: target, withIntermediateDirectories: true)
        let files = try (1...3).map { try put("Source/file\($0)") }
        let copy = try await ops.execute(.apply(.copy(files, target)))
        XCTAssertTrue(copy.sizeChanges.trees.isEmpty)
        XCTAssertTrue(copy.sizeChanges.ancestors.contains(target.path))
        XCTAssertTrue(copy.sizeChanges.ancestors.contains(path("Target").path))
        XCTAssertTrue(copy.sizeChanges.ancestors.contains(root.path))
        XCTAssertFalse(copy.sizeChanges.ancestors.contains(source.path), "Copy only reads the source")
        let undo = try await ops.execute(.undo)
        let redo = try await ops.execute(.redo)
        for result in [undo, redo] {
            XCTAssertEqual(result.sizeChanges.ancestors, copy.sizeChanges.ancestors.union([trash.path]))
            XCTAssertTrue(result.sizeChanges.trees.isEmpty)
        }
        let renamed = try await ops.execute(.apply(.rename([(source, "Photos")])))
        XCTAssertEqual(renamed.sizeChanges.trees, [source.path, path("Photos").path])
        let deleted = try await ops.execute(.apply(.trash([path("Photos")])))
        XCTAssertTrue(deleted.selection.isEmpty)
        XCTAssertTrue(deleted.sizeChanges.trees.contains(path("Photos").path))
        XCTAssertTrue(deleted.sizeChanges.ancestors.contains(trash.path))
        let restored = try await ops.execute(.undo)
        XCTAssertEqual(restored.sizeChanges.trees, deleted.sizeChanges.trees)
    }

    func testLargeBatchesKeepOnlyTheSharedAncestors() {
        var changes = FolderSizeChanges()
        for i in 0..<10_000 {
            changes.record(URL(fileURLWithPath: "/One/Two/item\(i)", isDirectory: false), directory: false)
        }
        XCTAssertEqual(changes.ancestors, ["/One/Two", "/One", "/"])
        XCTAssertTrue(changes.trees.isEmpty)
    }

    func testDragAliasDestinationAvoidsCollisionsAndSupportsUndo() async throws {
        let source = try put("first.txt")
        let dest = path("Shortcuts")
        try fs.createDirectory(at: dest, withIntermediateDirectories: false)
        try put("Shortcuts/first.txt alias", "keep")
        let aliases = try await ops.run(.aliases([source], into: dest))
        let alias = try XCTUnwrap(aliases.first)
        XCTAssertEqual(alias.path, path("Shortcuts/first.txt alias 2").path)
        let resolved = try URL(resolvingAliasFileAt: alias, options: [.withoutUI, .withoutMounting])
        XCTAssertEqual(resolved.resolvingSymlinksInPath().path, source.resolvingSymlinksInPath().path)
        _ = try await ops.undo()
        XCTAssertFalse(fs.fileExists(atPath: alias.path))
        XCTAssertEqual(try read("Shortcuts/first.txt alias"), "keep")
        XCTAssertEqual(try read("first.txt"), "value")
    }

    func testFinderTagsPreservePerFileTagsAndGuardExternalChanges() async throws {
        let a = try put("first")
        let b = try put("second")
        func tags(_ url: URL) throws -> Set<String> {
            Set(try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.tagNamesKey]).tagNames ?? [])
        }
        _ = try await ops.run(.tags([a], adding: ["RoveUnique"], removing: []))
        _ = try await ops.run(.tags([a, b], adding: ["RoveBatch"], removing: []))
        XCTAssertEqual(try tags(a), ["RoveUnique", "RoveBatch"])
        XCTAssertEqual(try tags(b), ["RoveBatch"])
        _ = try await ops.undo()
        XCTAssertEqual(try tags(a), ["RoveUnique"])
        XCTAssertTrue(try tags(b).isEmpty)
        try (a as NSURL).setResourceValue(["EditedOutsideRove"], forKey: .tagNamesKey)
        do {
            _ = try await ops.undo()
            XCTFail("Undo must leave unrelated tag edits in place")
        } catch { XCTAssertEqual(try tags(a), ["EditedOutsideRove"]) }
    }

    func testRedoRestoresActualCopyAndRemainsGuarded() async throws {
        let src = path("src")
        try fs.createDirectory(at: src, withIntermediateDirectories: false)
        try put("src/note", "first")
        let copied = try await ops.run(.duplicate([src]))
        _ = try await ops.undo()
        let title = await ops.redoTitle
        XCTAssertEqual(title, "Duplicate")
        try put("src/note", "edited original")
        let restored = try await ops.redo()
        XCTAssertEqual(restored, copied)
        XCTAssertEqual(try read("src copy/note"), "first")
        try put("src copy/note", "edited copy")
        await rejectUndo()
        XCTAssertEqual(try read("src copy/note"), "edited copy")
    }

    func testRedoNeverOverwritesAndNewEditsClearRedo() async throws {
        _ = try await ops.run(.newFile(root, "first"))
        _ = try await ops.undo()
        try put("first", "external file")
        do {
            _ = try await ops.redo()
            XCTFail("Redo must not replace a file")
        } catch { XCTAssertEqual(try read("first"), "external file") }
        let title = await ops.redoTitle
        XCTAssertEqual(title, "New File")
        _ = try await ops.run(.newFile(root, "next"))
        let cleared = await ops.redoTitle
        XCTAssertNil(cleared)
        XCTAssertTrue(exists("next"))
    }

    func testRedoRecreatesGroupAndProtectsExtraContents() async throws {
        let a = try put("a")
        let b = try put("b")
        _ = try await ops.run(.group([a, b], root, "group"))
        for _ in 0..<2 {
            _ = try await ops.undo()
            XCTAssertTrue(exists("a"))
            _ = try await ops.redo()
            XCTAssertEqual(try read("group/b"), "value")
        }
        try put("group/new", "unexpected")
        await rejectUndo()
        XCTAssertEqual(try read("group/new"), "unexpected")
        XCTAssertTrue(exists("group/a"))
        XCTAssertTrue(exists("group/b"))
    }

    func testRedoMovesAndSwapsAndReusesTrash() async throws {
        let a = try put("a", "1")
        let b = try put("b", "2")
        _ = try await ops.run(.rename([(a, "b"), (b, "a")]))
        _ = try await ops.run(.trash([a]))
        _ = try await ops.undo()
        _ = try await ops.undo()
        XCTAssertEqual(try read("a"), "1")
        _ = try await ops.redo()
        XCTAssertEqual(try read("a"), "2")
        _ = try await ops.redo()
        XCTAssertFalse(exists("a"))
        _ = try await ops.undo()
        XCTAssertEqual(try read("a"), "2")
        XCTAssertEqual(try read("b"), "1")
    }

    func testRecursiveTransferPreservesLinksAndTagsIncludingHiddenFiles() async throws {
        let src = path("src")
        try fs.createDirectory(at: src, withIntermediateDirectories: false)
        let note = try put("src/.note", "first")
        try (note as NSURL).setResourceValue(["TestLabel"], forKey: .tagNamesKey)
        try fs.createSymbolicLink(atPath: path("src/not here").path, withDestinationPath: "missing")
        try fs.createSymbolicLink(atPath: path("src/cycle").path, withDestinationPath: "..")
        try fs.createDirectory(at: path("dst"), withIntermediateDirectories: false)
        let done = expectation(description: "Initial progress report")
        done.assertForOverFulfill = false
        _ = try await ops.run(.copy([src], path("dst"))) { progress in
            XCTAssertEqual(progress.name, "src")
            XCTAssertEqual(progress.total, 1)
            done.fulfill()
        }
        await fulfillment(of: [done], timeout: 1)
        XCTAssertEqual(try read("dst/src/.note"), "first")
        let tags = try path("dst/src/.note").resourceValues(forKeys: [.tagNamesKey]).tagNames
        XCTAssertEqual(tags, ["TestLabel"])
        XCTAssertEqual(try fs.destinationOfSymbolicLink(atPath: path("dst/src/not here").path), "missing")
        XCTAssertEqual(try fs.destinationOfSymbolicLink(atPath: path("dst/src/cycle").path), "..")
        _ = try await ops.undo()
        XCTAssertFalse(exists("dst/src"))
        XCTAssertTrue(exists("src/.note"))
    }

    func testCancelGroupRollsBackDirectoryAndLeavesHistoryUntouched() async throws {
        let files = try [put("a"), put("b")]
        let ops = try XCTUnwrap(ops)
        let action = FileAction.group(files, root, "combined")
        let task = Task {
            try await ops.run(action) { progress in
                XCTAssertEqual(progress.position, 1)
                XCTAssertEqual(progress.total, 2)
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled transfer finished")
        } catch is CancellationError {}
        XCTAssertFalse(exists("combined"))
        XCTAssertTrue(exists("a"))
        XCTAssertTrue(exists("b"))
        let title = await ops.undoTitle
        XCTAssertNil(title)
    }

    func testNativeAliasResolveAndUndo() async throws {
        let source = try put("Work notes.md")
        try put("Work notes.md alias", "keep")
        let aliases = try await ops.run(.aliases([source]))
        let alias = try XCTUnwrap(aliases.first)
        XCTAssertEqual(alias.lastPathComponent, "Work notes.md alias 2")
        let resolved = try URL(resolvingAliasFileAt: alias, options: [.withoutUI, .withoutMounting])
        XCTAssertEqual(resolved.resolvingSymlinksInPath().path, source.resolvingSymlinksInPath().path)
        _ = try await ops.undo()
        XCTAssertFalse(fs.fileExists(atPath: alias.path))
        XCTAssertEqual(try read("Work notes.md alias"), "keep")
        XCTAssertEqual(try read("Work notes.md"), "value")
    }

    func testZipLiteralNamesNestedItemsAndUndo() async throws {
        let old = try put("Archive.zip", "original")
        let first = try put("-input\n#_a.txt", "contents")
        let folder = path("Summer '26")
        try fs.createDirectory(at: folder, withIntermediateDirectories: false)
        try put("Summer '26/IMG 42", "nested")
        let results = try await ops.run(.compress([first, folder], root))
        let zip = try XCTUnwrap(results.first)
        XCTAssertEqual(zip.lastPathComponent, "Archive 2.zip")
        XCTAssertEqual(try Data(contentsOf: zip).prefix(2), Data([80, 75]))
        let extraction = path("unpacked")
        try fs.createDirectory(at: extraction, withIntermediateDirectories: false)
        let test = Process()
        test.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        test.arguments = ["-x", "-f", zip.path, "-C", extraction.path]
        try test.run()
        test.waitUntilExit()
        XCTAssertEqual(test.terminationStatus, 0)
        XCTAssertEqual(try read("unpacked/-input\n#_a.txt"), "contents")
        XCTAssertEqual(try read("unpacked/Summer '26/IMG 42"), "nested")
        _ = try await ops.undo()
        XCTAssertFalse(fs.fileExists(atPath: zip.path))
        XCTAssertEqual(try read(old.lastPathComponent), "original")
        XCTAssertEqual(try read(first.lastPathComponent), "contents")
    }

    private func read(_ name: String) throws -> String {
        try String(contentsOf: path(name), encoding: .utf8)
    }

    private func exists(_ name: String) -> Bool { fs.fileExists(atPath: path(name).path) }

    private func reject(_ action: FileAction, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await ops.run(action)
            XCTFail("Operation should have failed", file: file, line: line)
        } catch {}
    }

    private func rejectUndo(file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await ops.undo()
            XCTFail("Undo should have failed", file: file, line: line)
        } catch {}
    }

    func testNamesAndExclusiveCreation() async throws {
        for name in [".", "..", "", "    ", "../bad", "file\0name", "a/b"] {
            await reject(.newFile(root, name))
            await reject(.newFolder(root, name))
        }
        let existing = try put("notes.txt")
        await reject(.newFile(root, "notes.txt"))
        await reject(.newFolder(root, "notes.txt"))
        XCTAssertEqual(try read("notes.txt"), "value")
        let folder = try await ops.run(.newFolder(root, "Izvješća"))
        let file = try await ops.run(.newFile(folder[0], ".notes"))
        XCTAssertTrue(exists("Izvješća/.notes"))
        XCTAssertEqual(try Data(contentsOf: file[0]).count, 0)
        _ = try await ops.undo()
        _ = try await ops.undo()
        XCTAssertFalse(exists("Izvješća"))
        XCTAssertTrue(fs.fileExists(atPath: existing.path))
        let title = await ops.undoTitle
        XCTAssertNil(title)
    }

    func testUpdatesMovedPathsOnceAndNeverReportsTemporaryOrTrashPaths() async throws {
        let a = try put("a", "1")
        let b = try put("b", "2")
        let c = try put("c", "3")
        let shift = try await ops.execute(.apply(.rename([(a, "b"), (b, "c"), (c, "a")])))
        XCTAssertEqual([a, b, c].map(shift.relocations.updated), [b, c, a])
        let back = try await ops.execute(.undo)
        XCTAssertEqual([a, b, c].map(back.relocations.updated), [c, a, b])
        let forward = try await ops.execute(.redo)
        XCTAssertEqual([a, b, c].map(forward.relocations.updated), [b, c, a])
        let unchanged = try await ops.execute(.apply(.rename([(a, "a")])))
        XCTAssertTrue(unchanged.relocations.isEmpty)
        let group = try await ops.execute(.apply(.group([a, b], root, "Group")))
        let first = try XCTUnwrap(group.selection.first).appendingPathComponent("a")
        XCTAssertEqual(group.relocations.updated(a).path, first.path)
        XCTAssertNil(group.relocations.replacement(for: a.path + "s"))
        let ungroup = try await ops.execute(.undo)
        XCTAssertEqual(ungroup.relocations.updated(first), a)
        let discarded = try await ops.execute(.apply(.trash([c])))
        XCTAssertTrue(discarded.relocations.isEmpty)
        let restored = try await ops.execute(.undo)
        XCTAssertTrue(restored.relocations.isEmpty)
    }

    func testRenameCycleAndCaseOnlyRename() async throws {
        let a = try put("a", "1")
        let b = try put("b", "2")
        let c = try put("c", "3")
        let renamed = try await ops.run(.rename([(a, "b"), (b, "c"), (c, "a")]))
        XCTAssertEqual(renamed.map(\.lastPathComponent), ["b", "c", "a"])
        XCTAssertEqual(try read("b"), "1")
        XCTAssertEqual(try read("c"), "2")
        XCTAssertEqual(try read("a"), "3")
        _ = try await ops.undo()
        XCTAssertEqual(try read("a"), "1")
        XCTAssertEqual(try read("b"), "2")
        XCTAssertEqual(try read("c"), "3")
        _ = try await ops.run(.rename([(a, "A")]))
        XCTAssertTrue(try fs.contentsOfDirectory(atPath: root.path).contains("A"))
        _ = try await ops.undo()
        XCTAssertTrue(try fs.contentsOfDirectory(atPath: root.path).contains("a"))
        XCTAssertFalse(try fs.contentsOfDirectory(atPath: root.path).contains { $0.hasPrefix(".rove-") })
    }

    func testRenameNoOpAndConflicts() async throws {
        let a = try put("a", "1")
        let b = try put("b", "2")
        await reject(.rename([(a, "z"), (b, "z")]))
        await reject(.rename([(a, "b")]))
        await reject(.rename([(a, "z"), (b, "../z")]))
        await reject(.rename([(a, "z"), (b, String(repeating: "x", count: 500))]))
        _ = try await ops.run(.rename([(a, "a")]))
        let title = await ops.undoTitle
        XCTAssertNil(title)
        XCTAssertEqual(try read("a"), "1")
        XCTAssertEqual(try read("b"), "2")
        XCTAssertFalse(exists("z"))
    }

    func testMoveAndRollbackWhenUndoConflicts() async throws {
        let a = try put("a", "1")
        let b = try put("b", "2")
        try fs.createDirectory(at: path("dst"), withIntermediateDirectories: false)
        _ = try await ops.run(.move([a, b], path("dst")))
        XCTAssertEqual(try read("dst/a"), "1")
        try put("a", "unrelated")
        await rejectUndo()
        XCTAssertFalse(exists("b"))
        XCTAssertEqual(try read("dst/b"), "2")
        XCTAssertEqual(try read("dst/a"), "1")
        XCTAssertEqual(try read("a"), "unrelated")
        try fs.moveItem(at: a, to: path("elsewhere"))
        let restored = try await ops.undo()
        XCTAssertEqual(restored.map(\.path), [a.path, b.path])
        XCTAssertEqual(try read("a"), "1")
        XCTAssertEqual(try read("b"), "2")
        try put("dst/b", "other")
        await reject(.move([a, b], path("dst")))
        XCTAssertFalse(exists("dst/a"))
        XCTAssertEqual(try read("dst/b"), "other")
    }

    func testGroupAndProtectExtraContents() async throws {
        let a = try put("a", "1")
        let b = try put("b", "2")
        let selected = try await ops.run(.group([a, b], root, "Work"))
        XCTAssertEqual(selected.map(\.lastPathComponent), ["Work"])
        try put("Work/new")
        await rejectUndo()
        XCTAssertTrue(exists("Work/new"))
        XCTAssertTrue(exists("Work/a"))
        XCTAssertTrue(exists("Work/b"))
        XCTAssertFalse(exists("a"))
        try fs.moveItem(at: path("Work/new"), to: path("kept"))
        _ = try await ops.undo()
        XCTAssertFalse(exists("Work"))
        XCTAssertEqual(try read("a"), "1")
        XCTAssertEqual(try read("b"), "2")
    }

    func testSameNameSearchResultsDoNotCreateAmbiguousGroup() async throws {
        try fs.createDirectory(at: path("inner"), withIntermediateDirectories: false)
        let a = try put("notes", "1")
        let b = try put("inner/notes", "2")
        await reject(.group([a, b], root, "Work"))
        XCTAssertFalse(exists("Work"))
        XCTAssertEqual(try read("notes"), "1")
        XCTAssertEqual(try read("inner/notes"), "2")
        XCTAssertTrue(try fs.contentsOfDirectory(atPath: trash.path).isEmpty)
    }

    func testUndoRejectsReplacementWithSameNameAndContents() async throws {
        let original = try put("notes")
        _ = try await ops.run(.rename([(original, "renamed")]))
        try fs.moveItem(at: path("renamed"), to: path("old"))
        try put("renamed")
        await rejectUndo()
        XCTAssertTrue(exists("renamed"))
        XCTAssertTrue(exists("old"))
        XCTAssertFalse(exists("notes"))
    }

    func testCopyNamesAndModifiedUndo() async throws {
        let original = try put("notes.txt")
        let first = try await ops.run(.duplicate([original]))
        let second = try await ops.run(.copy([original], root))
        XCTAssertEqual(first.map(\.lastPathComponent), ["notes copy.txt"])
        XCTAssertEqual(second.map(\.lastPathComponent), ["notes copy 2.txt"])
        _ = try await ops.undo()
        XCTAssertFalse(exists("notes copy 2.txt"))
        try put("notes copy.txt", "edited contents")
        await rejectUndo()
        XCTAssertEqual(try read("notes copy.txt"), "edited contents")
        XCTAssertEqual(try read("notes.txt"), "value")
    }

    func testCopyGuardsNestedChanges() async throws {
        try fs.createDirectory(at: path("Work.2026/inner"), withIntermediateDirectories: true)
        try put("Work.2026/inner/file")
        _ = try await ops.run(.duplicate([path("Work.2026")]))
        XCTAssertEqual(try read("Work.2026 copy/inner/file"), "value")
        _ = try await ops.undo()
        XCTAssertFalse(exists("Work.2026 copy"))
        _ = try await ops.run(.duplicate([path("Work.2026")]))
        try put("Work.2026 copy/inner/file", "edited contents")
        await rejectUndo()
        XCTAssertEqual(try read("Work.2026 copy/inner/file"), "edited contents")
    }

    func testRejectNestedSelectionsAndSymlinkDescendants() async throws {
        let folder = path("folder")
        try fs.createDirectory(at: path("folder/inner"), withIntermediateDirectories: true)
        let item = try put("folder/inner/item")
        let link = path("alias")
        try fs.createSymbolicLink(at: link, withDestinationURL: path("folder/inner"))
        await reject(.copy([folder], link))
        await reject(.move([folder], link))
        await reject(.group([folder], path("folder/inner"), "nest"))
        await reject(.trash([item, folder]))
        XCTAssertEqual(try read("folder/inner/item"), "value")
        _ = try await ops.run(.rename([(link, "link2")]))
        XCTAssertEqual(try read("link2/item"), "value")
        _ = try await ops.undo()
        XCTAssertEqual(try read("alias/item"), "value")
    }

    func testDanglingLinkCollision() async throws {
        let file = try put("x")
        try fs.createSymbolicLink(at: path("link"), withDestinationURL: path("missing"))
        await reject(.rename([(file, "link")]))
        await reject(.newFile(root, "link"))
        XCTAssertFalse(exists("missing"))
        let duplicate = try await ops.run(.duplicate([path("link")]))
        XCTAssertEqual(try fs.destinationOfSymbolicLink(atPath: duplicate[0].path), path("missing").path)
        _ = try await ops.undo()
        XCTAssertEqual(try fs.destinationOfSymbolicLink(atPath: path("link").path), path("missing").path)
    }

    func testTrashAndPartialFailureRollback() async throws {
        let a = try put("a", "1")
        let b = try put("b", "2")
        ops = temporaryOperations(trash: trash, blocked: "b")
        await reject(.trash([a, b]))
        XCTAssertEqual(try read("a"), "1")
        XCTAssertEqual(try read("b"), "2")
        XCTAssertTrue(try fs.contentsOfDirectory(atPath: trash.path).isEmpty)
        let selected = try await ops.run(.trash([a]))
        XCTAssertTrue(selected.isEmpty)
        XCTAssertFalse(exists("a"))
        _ = try await ops.undo()
        XCTAssertEqual(try read("a"), "1")
    }
}
