import CoreServices
import RoveCore
import XCTest

@testable import Rove

final class SpotlightFilesTests: XCTestCase {
    @MainActor func testNoDefaultQuery() {
        let files = SpotlightFiles()
        for text in ["", " \t\n", "folder/name", "a\0b", String(repeating: "a", count: 1025)] {
            var completed = false
            files.search(text, hidden: false, limit: 200) { result, done in
                XCTAssertEqual(result?.entries, [])
                XCTAssertEqual(result?.scanned, 0)
                completed = done
            }
            XCTAssertTrue(completed)
        }
        XCTAssertNil(SpotlightFilename("report", hidden: true, limit: 0))
    }

    func testPredicateUsesLiteralFilenameTerms() throws {
        let filter = try XCTUnwrap(SpotlightFilename(#"cafe  a*?b "x" '\'"#, hidden: false, limit: 10))
        let name = #"'\' A*?B "x" Café.txt"#
        XCTAssertTrue(filter.predicate.evaluate(with: [NSMetadataItemFSNameKey: name]))
        XCTAssertFalse(
            filter.predicate.evaluate(with: [NSMetadataItemFSNameKey: name.replacingOccurrences(of: "*?", with: "ab")]))
        XCTAssertFalse(filter.predicate.evaluate(with: [NSMetadataItemFSNameKey: "notes", "kMDItemTextContent": name]))
        let result = filter.snapshot(count: 2) { index in
            [NSMetadataItemPathKey: index == 0 ? "/sample/" + name : "/" + name + "/notes"]
        }
        XCTAssertEqual(result?.entries.map(\.name), [name])
    }

    func testPrefixUsesTheIndexWithoutLosingLiteralPunctuation() throws {
        let filter = try XCTUnwrap(SpotlightFilename("Card.", hidden: false, limit: 3))
        XCTAssertTrue(filter.hasUsefulPrefix)
        XCTAssertTrue(filter.prefixPredicate.evaluate(with: [NSMetadataItemFSNameKey: "Card"]))
        XCTAssertFalse(filter.prefixPredicate.evaluate(with: [NSMetadataItemFSNameKey: "NewCard."]))
        XCTAssertFalse(try XCTUnwrap(SpotlightFilename("Ca", hidden: true, limit: 3)).hasUsefulPrefix)
        let names = ["Card.txt", "Card", "Card examples.md", "MyCard.xlsx"]
        let result = filter.snapshot(count: names.count) {
            [NSMetadataItemPathKey: "/sample/" + names[$0]]
        }
        XCTAssertEqual(result?.entries.map(\.name), ["Card.txt", "MyCard.xlsx"])
    }

    func testFirstMatchStaysVisibleInATruncatedRecencySample() throws {
        let filter = try XCTUnwrap(SpotlightFilename("report", hidden: false, limit: 3))
        let prefix = try XCTUnwrap(
            filter.snapshot(count: 2, partial: true) {
                [NSMetadataItemPathKey: "/sample/" + ["Report.pdf", "Report data"][$0]]
            })
        let refined = try XCTUnwrap(
            filter.snapshot(count: 300, leading: prefix.entries) { index in
                [NSMetadataItemPathKey: index == 0 ? "/sample/Report data" : "/sample/New report \(index)"]
            })
        XCTAssertEqual(refined.entries.map(\.name), ["Report.pdf", "Report data", "New report 1"])
        XCTAssertEqual(refined.matched, 300)
        XCTAssertEqual(refined.scanned, 64)
        // If the final batch is complete, it supersedes a removed result.
        let empty = filter.snapshot(count: 0, leading: prefix.entries) { _ in nil }
        XCTAssertTrue(empty?.entries.isEmpty == true)
    }

    func testNewlyHiddenPrefixHitDoesNotReappearInTruncatedSample() throws {
        let filter = try XCTUnwrap(SpotlightFilename("report", hidden: false, limit: 3))
        let name = "/sample/Report.pdf"
        let prefix = try XCTUnwrap(filter.snapshot(count: 1, partial: true) { _ in [NSMetadataItemPathKey: name] })
        XCTAssertEqual(prefix.entries.map(\.id), [name])
        let final = try XCTUnwrap(
            filter.snapshot(count: 65, leading: prefix.entries) { row in
                [
                    NSMetadataItemPathKey: row == 0 ? name : "/sample/New report \(row)",
                    kMDItemFSInvisible as String: row == 0,
                ]
            })
        XCTAssertEqual(final.entries.map(\.name), ["New report 1", "New report 2", "New report 3"])
    }

    func testFilteredOrTimedOutPrefixAllowsOneBroadProgressBatch() throws {
        let empty = SearchSnapshot(entries: [], scanned: 64, matched: 100, skipped: 0)
        for prefix in [empty, nil] {
            var samples = SpotlightSamples()
            XCTAssertFalse(samples.shouldRead(done: false, count: 0))
            XCTAssertTrue(samples.shouldRead(done: false, count: 64))
            XCTAssertFalse(samples.shouldRead(done: false, count: 100))
            samples.finishPrefix(prefix)
            XCTAssertTrue(samples.shouldRead(done: false, count: 3))
            XCTAssertFalse(samples.shouldRead(done: false, count: 9))
            XCTAssertTrue(samples.shouldRead(done: true, count: 12))
        }
        var samples = SpotlightSamples()
        let filter = try XCTUnwrap(SpotlightFilename("report", hidden: false, limit: 3))
        samples.finishPrefix(filter.snapshot(count: 1) { _ in [NSMetadataItemPathKey: "/sample/Report.pdf"] })
        XCTAssertFalse(samples.shouldRead(done: false, count: 2), "A useful prefix page stays visible until completion")
        XCTAssertTrue(samples.shouldRead(done: true, count: 2))
    }

    func testRankingAndStableRecencyTies() throws {
        let filter = try XCTUnwrap(SpotlightFilename("sea breeze", hidden: false, limit: 8))
        let names = [
            "Breeze and SEA", "Sea and Breeze", "A sea breeze", "Sea Breeze 2", "Sea Breeze 1", "Sea Breeze.md",
            "Sea Breeze", "Sea Breeze",
        ]
        let result = filter.snapshot(count: names.count) { [NSMetadataItemPathKey: "/sample/" + names[$0]] }
        XCTAssertEqual(
            result?.entries.map(\.name),
            [
                "Sea Breeze", "Sea Breeze.md", "Sea Breeze 2", "Sea Breeze 1", "A sea breeze", "Sea and Breeze",
                "Breeze and SEA",
            ])
    }

    func testHiddenNamesAndPackageInteriors() throws {
        let paths = [
            "/Applications/Example.app", "/Applications/Example.app/Contents/Example",
            "/sample/.store/Example", "/sample/.Example", "/sample/Example invisible",
            "/System/Library/Example", "/sample/Library/Caches/Example", "/sample/Example folder",
        ]
        for hidden in [false, true] {
            let filter = try XCTUnwrap(SpotlightFilename("example", hidden: hidden, limit: 20))
            let result = filter.snapshot(count: paths.count) { index in
                [
                    NSMetadataItemPathKey: paths[index], kMDItemFSInvisible as String: index == 4,
                    NSMetadataItemContentTypeTreeKey: ["public.directory"],
                ]
            }
            let entries = try XCTUnwrap(result?.entries)
            XCTAssertEqual(Set(entries.map(\.id)), Set((hidden ? [0, 2, 3, 4, 7] : [0, 7]).map { paths[$0] }))
            let app = try XCTUnwrap(entries.first(where: { $0.id == paths[0] }))
            XCTAssertTrue(app.isPackage)
            XCTAssertFalse(app.isDirectory)
            XCTAssertTrue(entries.contains { $0.id == paths[7] && $0.isDirectory })
            XCTAssertEqual(entries.filter(\.isHidden).count, hidden ? 3 : 0)
        }
    }

    func testDataVolumeSpellingsProduceOneUsableFilenamePerItem() throws {
        let home = "/Users/demo/Documents/Workshop/"
        let data = "/System/Volumes/Data"
        let originals = (1...21).map { number in
            let name = number.isMultiple(of: 2) ? "Marin_Horvatić" : "Horvatic – Marin"
            return home + "\(name) \(number).mp4".decomposedStringWithCanonicalMapping
        }
        let paths = originals.map { data + $0 } + [originals[0], "/Users/demo/Marin/Horvatić.mp4"]
        for query in ["Marin Horvatic", "HORVATIĆ marin", "Marin   Horvatić".decomposedStringWithCanonicalMapping] {
            let filter = try XCTUnwrap(SpotlightFilename(query, hidden: false, limit: 200))
            let result = try XCTUnwrap(
                filter.snapshot(count: paths.count) { i in [NSMetadataItemPathKey: paths[i]] })
            XCTAssertEqual(result.entries.count, originals.count)
            XCTAssertEqual(Set(result.entries.map(\.id)), Set(originals))
            XCTAssertEqual(result.matched, paths.count)
        }
    }

    func testOnlyUserFacingDataVolumePathsPassVisibilityChecks() throws {
        let paths = [
            "/System/Volumes/Data/Applications/Report.app",
            "/System/Volumes/Data/Volumes/Portable/Reports/Report.pdf",
            "/System/Volumes/Data/Users/demo/.local/Report.pdf",
            "/System/Volumes/Data/Users/demo/Report.pdf",
            "/System/Volumes/Data/Users/demo/Library/Mail/Report.pdf",
            "/System/Volumes/Data/Users/demo/Library/Messages/Report.pdf",
            "/System/Volumes/Data/Users/demo/Library/Caches/Report.pdf",
            "/System/Volumes/Data/Applications/Report.app/Contents/Report",
            "/System/Volumes/Data/System/Library/Report.pdf",
            "/System/Volumes/Preboot/Users/demo/Report.pdf",
            "/System/Volumes/DataShadow/Users/demo/Report.pdf",
            "/System/Volumes/Data/UsersOld/demo/Report.pdf",
            "/System/Volumes/Data/Users/../private/Report.pdf",
        ]
        for hidden in [false, true] {
            let filter = try XCTUnwrap(SpotlightFilename("report", hidden: hidden, limit: 50))
            let result = try XCTUnwrap(
                filter.snapshot(count: paths.count) { i in
                    [NSMetadataItemPathKey: paths[i], kMDItemFSInvisible as String: i == 3]
                })
            var expected = ["/Applications/Report.app", "/Volumes/Portable/Reports/Report.pdf"]
            if hidden { expected += ["/Users/demo/.local/Report.pdf", "/Users/demo/Report.pdf"] }
            XCTAssertEqual(Set(result.entries.map(\.id)), Set(expected))
            XCTAssertEqual(result.entries.filter(\.isHidden).count, hidden ? 2 : 0)
            XCTAssertTrue(result.entries.contains { $0.id == "/Applications/Report.app" && $0.isPackage })
        }
    }

    func testNewVisibilitySupersedesAnEarlierAliasInATruncatedPage() throws {
        let filter = try XCTUnwrap(SpotlightFilename("report", hidden: false, limit: 3))
        let userPath = "/Users/demo/Report.pdf"
        let rawPath = "/System/Volumes/Data" + userPath
        for (first, last) in [(userPath, rawPath), (rawPath, userPath)] {
            let prefix = try XCTUnwrap(
                filter.snapshot(count: 1, partial: true) { _ in [NSMetadataItemPathKey: first] })
            XCTAssertEqual(prefix.entries.map(\.id), [userPath])
            let final = try XCTUnwrap(
                filter.snapshot(count: 100, leading: prefix.entries) { i in
                    [
                        NSMetadataItemPathKey: i == 0 ? last : "/sample/New report \(i)",
                        kMDItemFSInvisible as String: i == 0,
                    ]
                })
            XCTAssertEqual(final.entries.map(\.name), ["New report 1", "New report 2", "New report 3"])
        }
    }

    func testBoundedReadsAndCancellation() throws {
        let filter = try XCTUnwrap(SpotlightFilename("report", hidden: false, limit: 3))
        var reads = 0
        let count = 1_000_000
        let snapshot = filter.snapshot(count: count) { index in
            reads += 1
            return [NSMetadataItemPathKey: "/sample/Report \(index)"]
        }
        XCTAssertEqual(snapshot?.entries.count, 3)
        XCTAssertEqual(snapshot?.matched, count)
        XCTAssertEqual(snapshot?.scanned, reads)
        XCTAssertLessThanOrEqual(reads, 64)
        reads = 0
        let cancelled = filter.snapshot(
            count: count, cancelled: { reads == 2 },
            read: { _ in
                reads += 1
                return nil
            })
        XCTAssertNil(cancelled)
        XCTAssertEqual(reads, 2)
    }
}
