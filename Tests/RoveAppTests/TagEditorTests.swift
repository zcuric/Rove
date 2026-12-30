import AppKit
import RoveCore
import XCTest

@testable import Rove

final class TagEditorTests: XCTestCase {
    @MainActor func testSystemLabelsFollowFinderOrderAndRetainNativeNamesAndColors() {
        let names = ["None", "Gray", "Green", "Purple", "Blue", "Yellow", "Urgent", "Orange"]
        let colors: [NSColor] = [.clear, .gray, .green, .purple, .blue, .yellow, .red, .orange]
        let palette = SystemTags(names: names, colors: colors)
        XCTAssertEqual(palette.names, ["Urgent", "Orange", "Yellow", "Green", "Blue", "Purple", "Gray"])
        XCTAssertEqual(palette.colors[FinderTag.key("URGENT")], .red)

        let partial = SystemTags(names: ["None", "Gray", "green", "", "GREEN"], colors: [.clear, .gray])
        XCTAssertEqual(partial.names, ["green", "Gray"])
        XCTAssertEqual(partial.colors[FinderTag.key("Gray")], .gray)
        XCTAssertNil(partial.colors[FinderTag.key("Green")])
    }

    func testMixedSelectionCountsEachFileOnceAndCanRestoreOriginalState() {
        let tags = [["Review", "REVIEW", "Blue"], ["blue"], []]
        var edits = TagEdits(itemCount: tags.count) { tags[$0] }
        XCTAssertEqual(edits.count("review"), 1)
        XCTAssertEqual(edits.count("BLUE"), 2)
        XCTAssertEqual(edits.names.count, 2)
        edits.toggle("review")
        XCTAssertEqual(edits.selectedCount("REVIEW"), 3)
        XCTAssertEqual(edits.additions.count, 1)
        edits.toggle("Review")
        XCTAssertEqual(edits.selectedCount("review"), 0)
        XCTAssertTrue(edits.additions.isEmpty)
        XCTAssertEqual(edits.removals.count, 1)
        edits.restore("REVIEW")
        XCTAssertEqual(edits.selectedCount("Review"), 1)
        XCTAssertFalse(edits.changed)
    }

    func testFavoriteWithCommaIsOneTagAndDraftDoesNotDuplicateChanges() throws {
        var edits = TagEdits(itemCount: 2) { _ in ["Blue"] }
        edits.toggle("Project, A")
        edits.toggle("BLUE")
        let pending = try XCTUnwrap(edits.includingDraft(" Red, red, blue, Red "))
        XCTAssertEqual(Set(pending.additions.values), ["Project, A", "Red"])
        XCTAssertTrue(pending.removals.isEmpty)
        XCTAssertEqual(pending.selectedCount("project, a"), 2)
        XCTAssertEqual(edits.selectedCount("Blue"), 0)
        edits.toggle("PROJECT, A")
        edits.toggle("blue")
        XCTAssertFalse(edits.changed)
    }

    func testInvalidDraftCannotPartiallyApply() {
        let edits = TagEdits(itemCount: 1) { _ in [] }
        for invalid in ["*", "a\nb", "a\0b", String(repeating: "é", count: 128)] {
            XCTAssertNil(edits.includingDraft("Valid, " + invalid))
        }
        XCTAssertFalse(edits.changed)
    }

    @MainActor func testDropRejectsNonlocalFileReferencesBeforeStartingWork() throws {
        let workspace = Workspace(root: FileManager.default.temporaryDirectory)
        let remote = try XCTUnwrap(URL(string: "file://example.org/tmp/example"))
        XCTAssertFalse(workspace.applyTag("Blue", to: [remote]))
        XCTAssertNil(workspace.activity)
    }
}
