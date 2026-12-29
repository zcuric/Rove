import RoveCore
import XCTest

final class PaletteIndexTests: XCTestCase {
    func testRankingAndAliases() {
        let index = PaletteIndex([
            ("New Folder", "create mkdir directory"), ("Folder", ""),
            ("Show Hidden Files", "dotfiles"), ("Go to Öland", ""), ("Open in Other Pane", ""),
        ])
        XCTAssertEqual(index.matches("folder").first, 1)
        XCTAssertEqual(index.matches("new fol").first, 0)
        XCTAssertEqual(index.matches("mkd").first, 0)
        XCTAssertEqual(index.matches("shf").first, 2)
        XCTAssertEqual(index.matches("dotfi").first, 2)
        XCTAssertEqual(index.matches("oland"), [3])
        XCTAssertTrue(index.matches("xyz").isEmpty)
        XCTAssertEqual(index.matches(""), [0, 1, 2, 3, 4])
    }
}
