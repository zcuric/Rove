import AppKit
import RoveCore
import XCTest

@testable import Rove

final class TagBadgeTests: XCTestCase {
    func testEligibilityExcludesLinksCloudAndDatalessButAllowsExternalSSDs() {
        func item(_ path: String, link: Bool = false, dataless: Bool = false) -> Entry {
            Entry(
                url: URL(fileURLWithPath: path), isDirectory: false, isLink: link, size: 0,
                modified: .distantPast, dataless: dataless)
        }
        XCTAssertFalse(TagBadges.eligible(item("/tmp/shortcut", link: true)))
        XCTAssertFalse(TagBadges.eligible(item("/tmp/placeholder", dataless: true)))
        XCTAssertFalse(TagBadges.eligible(item("/Users/u/Library/Mobile Documents/account/file")))
        XCTAssertFalse(TagBadges.eligible(item("/Users/u/Library/CloudStorage/provider/file")))
        XCTAssertFalse(TagBadges.eligible(item("/Network/Share/file")))
        XCTAssertTrue(TagBadges.eligible(item("/Volumes/SSD/file")))
    }

    func testChangesAreScopedToTheFileAndItsDescendants() {
        let changed: Set<String> = ["/tmp/one", "/tmp/two/file"]
        XCTAssertTrue(TagBadges.affected("/private/tmp/one", by: changed))
        XCTAssertTrue(TagBadges.affected("/private/tmp/one/child", by: changed))
        XCTAssertTrue(TagBadges.affected("/tmp/two/file", by: changed))
        XCTAssertFalse(TagBadges.affected("/tmp/oneMore", by: changed))
        XCTAssertFalse(TagBadges.affected("/tmp/two", by: changed))
        XCTAssertFalse(TagBadges.affected("/tmp/two/sibling", by: changed))
    }

    @MainActor func testMarksRetainNamesBeyondTheVisibleDots() {
        let names = ["RoveTest-A", "RoveTest-B", "RoveTest-C", "RoveTest-D"]
        let mark = TagMark(names)
        XCTAssertEqual(mark.names, names)
        XCTAssertEqual(mark.colors.count, 3)
        XCTAssertEqual(mark.colors[0], SystemTags.shared.colors[FinderTag.key(names[0])] ?? .secondaryLabelColor)
        XCTAssertTrue(TagMark([]).colors.isEmpty)
    }

    func testMetadataReaderSkipsLinksAndLeavesOriginalTagNamesIntact() throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fs.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fs.removeItem(at: root) }
        let file = root.appendingPathComponent("file")
        try Data().write(to: file)
        XCTAssertTrue(TagBadges.read(file.path).isEmpty)
        let name = "Rove sample, one"
        try (file as NSURL).setResourceValue([name], forKey: .tagNamesKey)
        XCTAssertEqual(TagBadges.read(file.path), [name])
        let link = root.appendingPathComponent("link")
        try fs.createSymbolicLink(at: link, withDestinationURL: file)
        XCTAssertTrue(TagBadges.read(link.path).isEmpty)
    }
}
