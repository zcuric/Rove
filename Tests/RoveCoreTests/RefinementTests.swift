import Foundation
import RoveCore
import XCTest

/// A fixed seed keeps each edit sequence reproducible. Different limits
/// exercise complete, empty and truncated sets in the same index.
final class RefinementTests: XCTestCase {
    private struct Generator: RandomNumberGenerator {
        var state: UInt64 = 4_710_786
        mutating func next() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }
    }

    func testTypedQueriesMatchFullIndexScans() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ROVE_BENCHMARK"] == "1")
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent("RoveNameRefine-\(UUID())", isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: root) }

        var random = Generator()
        func pick<T>(_ items: [T]) -> T { items.randomElement(using: &random)! }
        let words = [
            "Café", "ζήτηση", "Happy Hour", "Старый", "èlan", "Car", "wood", "résumé", "alpha", "room", "file",
            "mango", "Töne", "z9", "caffè", "東京", "😀🧪", "ＡＢＣ", "ıİ", "Über", "Å", "Adriatic", "prójeto",
            "Čaplja", "ßeta", "rain", "flower", "한글", "σς", "初", "👩‍💻",
        ]
        let suffixes = ["tif", "aac", "m4a", "caf", "png", "csv", "jpeg", "mac", "md", "txt", "wav"]
        var names = [String]()
        for row in 0..<4096 {
            let name = pick(words) + String(format: "-%05d", row)
            names.append(name)
            let file = (row.isMultiple(of: 13) ? "." : "") + name + "-" + pick(words) + "." + pick(suffixes)
            try Data().write(to: root.appendingPathComponent(file))
        }

        let typing = FileIndex()
        let reference = FileIndex()
        let listing = try typing.list(root, hidden: true)
        let baseline = try reference.list(root, hidden: true)
        XCTAssertEqual(listing.map(\.id), baseline.map(\.id))
        let limits = [1, 2, 7, 9, 16, 70, 10_000, 10_000, 10_000]
        let variations = [
            "kind:audi", "kind:audio", "tag:", "ext:w", "ext:wav", "size:>0", "modified:>2d", "-a", "\"Wo\"",
            "*.md", "?oom", "x", "qxxxx", "word",
        ]
        struct Mismatch: Error {
            let step: Int
            let query: String
            let limit: Int
        }
        var checks = 0
        var ranked = 0
        func compare(_ query: String) throws {
            let limit = pick(limits)
            func search(_ index: FileIndex, _ text: String) throws -> SearchSnapshot {
                try index.search(root, query: text, hidden: true, recursive: false, limit: limit) { _ in }
            }
            let actual = try search(typing, query)
            // A metadata-only query clears the reference's candidate rows.
            // Its next search has to score names from the full directory.
            _ = try search(reference, "kind:folder")
            let expected = try search(reference, query)
            guard actual.scanned == expected.scanned, actual.matched == expected.matched,
                actual.skipped == expected.skipped,
                actual.entries.elementsEqual(expected.entries, by: { $0.id == $1.id })
            else {
                throw Mismatch(step: checks, query: query, limit: limit)
            }
            checks += 1
            ranked += actual.entries.count
        }

        for pass in 0..<1700 {
            let name = pick(names)
            let typed = name.replacingOccurrences(of: " ", with: "")
            let start = Int.random(in: 1...(typed.count - 3), using: &random)
            var prefix = String(typed.prefix(start))
            try compare(prefix)
            try compare(prefix.uppercased())
            for offset in 1...3 { try compare(String(typed.prefix(start + offset))) }
            try compare(typed)
            for _ in 0..<3 {
                switch pass % 7 {
                case 0: prefix += pick(words).prefix(1)
                case 1: prefix = String(typed.prefix(Int.random(in: 1...typed.count, using: &random)))
                case 2: prefix = typed + " " + pick(variations)
                case 3: prefix = pick(variations)
                case 4: prefix = String(typed.dropLast()) + pick(["*", "?", " -test", " ext:txt"])
                case 5: prefix = typed.lowercased() + "\u{301}"
                default: prefix = String(name.prefix(Int.random(in: 1...name.count, using: &random)))
                }
                try compare(prefix)
            }
        }
        XCTAssertEqual(checks, 15_300)
        XCTAssertGreaterThan(ranked, 0)
        print("Verified \(checks) queries and \(ranked) ranked results against full scans.")
    }
}
