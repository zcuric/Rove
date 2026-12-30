import RoveCore
import XCTest

final class RecursiveSearchEventTests: XCTestCase {
    private func affects(_ path: String, root: String = "/Users/me", hidden: Bool = false) -> Bool {
        FileIndex.canAffectRecursiveSearch(path, root: root, hidden: hidden)
    }

    func testHiddenNamesAndVisibleParentMetadata() {
        XCTAssertFalse(affects("/Users/me/.DS_Store"))
        XCTAssertFalse(affects("/Users/me/project/.git/objects/pack"))
        XCTAssertFalse(affects("/Users/me/.cache/index"))
        XCTAssertTrue(affects("/Users/me/.cache/index", hidden: true))
        XCTAssertTrue(affects("/Users/me/.cache/index", root: "/Users/me/.cache"))
        XCTAssertTrue(affects("/Users/me/project/.DS_Store"), "Adding a child changes the visible parent's mtime")
        XCTAssertTrue(affects("/Users/me/project/document.txt"))
        XCTAssertTrue(affects("/Users/me/project/flagged"), "UF_HIDDEN cannot be inferred from a name")
    }

    func testPackageBoundariesMatchScannerAndExplicitRoot() {
        for package in ["Demo.APP", "Démonstration.ＡＰＰ", "Demo.xcodeproj", "Photos.photoslibrary"] {
            let path = "/Users/me/\(package)"
            XCTAssertTrue(affects(path))
            XCTAssertTrue(affects(path + "/Contents"))
            XCTAssertFalse(affects(path + "/Contents/item", hidden: true))
            XCTAssertTrue(affects(path + "/Contents/item", root: path))
        }
        XCTAssertTrue(affects("/Users/me/Demo.app.backup/Contents/item"))
        XCTAssertTrue(affects("/Users/me/Projects.app/Contents/item", root: "/Users/me/Projects.app/Contents"))
    }

    func testSystemAndHomeExclusionsRespectActualSearchRoot() {
        for path in ["/System", "/Library", "/Volumes", "/dev", "/private", "/Network", "/cores", "/Users/me/Library"] {
            XCTAssertTrue(affects(path, root: "/"))
            XCTAssertTrue(affects(path + "/child", root: "/"))
            XCTAssertFalse(affects(path + "/child/file", root: "/"))
            XCTAssertTrue(affects(path + "/child/file", root: path))
        }
        XCTAssertFalse(affects("/Users/me/Library/Logs/activity.log"))
        XCTAssertFalse(affects("/Users/me/Library/Logs/activity.log", root: "/Users", hidden: true))
        XCTAssertTrue(affects("/Users/me/Library/Logs/activity.log", root: "/Users/me/Library"))
        XCTAssertTrue(affects("/Users/me/Library.backup/Logs/activity.log"))
        XCTAssertTrue(affects("/Users/me/project/Library/Logs/activity.log"))
        XCTAssertTrue(affects("/Volumes/Work/Users/me/Library/Logs/activity.log", root: "/Volumes/Work"))
        XCTAssertTrue(affects("/Volumes/Work/MyFolder/file", root: "/Volumes/Work/"))
    }

    func testUnknownEventsRemainEligible() {
        for path in [
            "", "/Users/me", "/Users/me/", "relative/.git/index", "/Users/mel/.git/index", "/USERS/me/.git/index",
            "/Users/me/.git/../visible", "/Users/me/.git/./file", "/Users/me/.git//file",
            "/Users/me/.git/index\0other", "/Users/me/.git/" + String(repeating: "a", count: 1_024),
        ] {
            XCTAssertTrue(affects(path), path)
        }
        XCTAssertTrue(affects("/Users/me/.git/index", root: ""))
        XCTAssertTrue(affects("/Users/me/.git/index", root: "/Users/me\0elsewhere"))
    }
}
