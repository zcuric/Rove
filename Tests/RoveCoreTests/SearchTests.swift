import Foundation
import RoveCore
import XCTest

final class SearchTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!
    private var index: FileIndex!

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("Rove-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        index = FileIndex()
    }

    override func tearDownWithError() throws {
        index = nil
        try fm.removeItem(at: root)
    }

    @discardableResult
    private func folder(_ path: String) throws -> URL {
        let url = root.appendingPathComponent(path, isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    private func file(_ path: String, _ size: Int = 0) throws -> URL {
        let url = root.appendingPathComponent(path)
        try Data(count: size).write(to: url)
        return url
    }

    func testRecheckingNestedFileKeepsNamesDistinctAndRefreshesMetadata() throws {
        for dir in ["East", "West"] { try folder(dir) }
        let source = try file("East/Book.txt", 1)
        let other = try file("West/Book.txt", 4)
        _ = try search("book")
        try Data(count: 2).write(to: source)
        index.invalidate(recheckingFile: source.path)
        XCTAssertEqual(try search("book").entries.first { $0.id == source.path }?.size, 2)
        for size in [11, 0, 29] {
            try Data(count: size).write(to: source)
            index.invalidate(recheckingFile: source.path)
            let rows = try search("book").entries
            XCTAssertEqual(rows.count, 2)
            XCTAssertEqual(rows.first { $0.id == other.path }?.size, 4)
            XCTAssertEqual(rows.first { $0.id == source.path }?.size, Int64(size))
        }
        try Data("olderterm".utf8).write(to: other)
        index.invalidate(recheckingFile: other.path)
        XCTAssertEqual(try search("text:olderterm").entries.map(\.id), [other.path])
        try Data("newerterm".utf8).write(to: other)
        index.invalidate(recheckingFile: other.path)
        XCTAssertTrue(try search("text:olderterm").entries.isEmpty)
        XCTAssertEqual(try search("text:newerterm").entries.map(\.id), [other.path])
    }

    func testNestedCheckRelistsAfterOtherFolderChangesOrTwoUnverifiedWrites() throws {
        try folder("East")
        try folder("West")
        let log = try file("East/Log.txt", 5)
        let other = try file("West/Log.txt", 9)
        _ = try search("log")
        index.invalidate(recheckingFile: log.path)
        _ = try search("log")
        // A second directory can change before its own notification arrives.
        let extra = try file("West/Log copy.txt", 4)
        try Data(count: 8).write(to: log)
        index.invalidate(recheckingFile: log.path)
        XCTAssertEqual(Set(try search("log").entries.map(\.id)), Set([log.path, other.path, extra.path]))
        try Data(count: 55).write(to: other)
        index.invalidate(recheckingFile: other.path)
        try Data(count: 11).write(to: extra)
        index.invalidate(recheckingFile: extra.path)
        let rows = try search("log").entries
        XCTAssertEqual(rows.first { $0.id == other.path }?.size, 55)
        XCTAssertEqual(rows.first { $0.id == extra.path }?.size, 11)
        try fm.removeItem(at: log)
        index.invalidate(recheckingFile: log.path)
        XCTAssertFalse(try search("log").entries.contains { $0.id == log.path })
    }

    func testWeaklyReportedNestedChangeCannotReuseTheDirectFolderIndex() throws {
        try folder("Notes")
        let direct = try file("Note.txt", 3)
        _ = try index.list(root, hidden: false, nameOrder: (true, true))
        let child = try file("Notes/Note.txt")
        _ = try search("note")
        try Data(count: 9).write(to: direct)
        index.invalidate(recheckingFile: child.path)
        XCTAssertNil(index.cachedNameSearch(root, query: "note", hidden: false))
        XCTAssertEqual(try search("note", recursive: false).entries.first { $0.id == direct.path }?.size, 9)
    }

    func testRefreshingOneFileUpdatesSortedListingAndIndexTogether() throws {
        for name in ["Item 2.txt", "Item 15.txt", "Item 100.txt"] { try file(name, 3) }
        let target = try file("Item 12.txt")
        try Data("oldterm".utf8).write(to: target)
        for ascending in [true, false] {
            let order = (ascending, false)
            let current = try index.list(root, hidden: false, nameOrder: order)
            let row = try XCTUnwrap(current.firstIndex { $0.id == target.path })
            let prefix = ascending ? "oldterm" : "newterm"
            let replacement = ascending ? "newterm" : "oldterm"
            XCTAssertEqual(try names("text:" + prefix, recursive: false), [target.lastPathComponent])
            try Data((replacement + " extra words").utf8).write(to: target)
            try fm.setAttributes([.posixPermissions: ascending ? 0o640 : 0o600], ofItemAtPath: target.path)
            let result = try XCTUnwrap(index.refreshFile(target.path, in: root, hidden: false, rows: current))
            let fresh = try FileIndex().list(root, hidden: false, nameOrder: order)
            XCTAssertEqual(result.row, row)
            XCTAssertEqual(result.entries[row], fresh[row])
            XCTAssertEqual(result.entries.map(\.id), current.map(\.id))
            XCTAssertEqual(index.cachedNameSearch(root, query: "12", hidden: false)?.entries.first, fresh[row])
            XCTAssertEqual(try search("Item 12", recursive: false).entries.first, fresh[row])
            XCTAssertEqual(try names("size:>12", recursive: false), [target.lastPathComponent])
            XCTAssertTrue(try names("text:" + prefix, recursive: false).isEmpty)
            XCTAssertEqual(try names("text:" + replacement, recursive: false), [target.lastPathComponent])
            XCTAssertNil(index.refreshFile(target.path, in: root, hidden: false, rows: current))
        }
    }

    func testTargetedRefreshFallsBackWhenIdentityOrShapeIsUncertain() throws {
        let target = try file("Note.txt", 1)
        let child = try folder("Child")
        let nested = try file("Child/Note.txt")
        let alias = root.appendingPathComponent("Sym")
        try fm.createSymbolicLink(at: alias, withDestinationURL: target)
        let linked = root.appendingPathComponent("Hard")
        try fm.linkItem(at: target, to: linked)
        let rows = try index.list(root, hidden: false, nameOrder: (true, true))
        for path in [target.path, linked.path, child.path, nested.path, alias.path, target.path + "\0more"] {
            XCTAssertNil(index.refreshFile(path, in: root, hidden: false, rows: rows))
        }
        try fm.removeItem(at: target)
        XCTAssertNil(index.refreshFile(target.path, in: root, hidden: false, rows: rows))
        try fm.moveItem(at: alias, to: target)
        XCTAssertNil(index.refreshFile(target.path, in: root, hidden: false, rows: rows))
        XCTAssertNil(index.refreshFile(linked.path, in: root, hidden: true, rows: rows))
        index.invalidate()
        XCTAssertNil(index.refreshFile(linked.path, in: root, hidden: false, rows: rows))
    }

    func testOpeningAPreviewCanLiftTheRowLimitBeforeAnyRowWasDropped() throws {
        for i in 1...58 { try file("Ledger \(i).pdf", i) }
        try file(".hidden")
        let small = try index.preparePreview(root, hidden: false, limit: 8)
        XCTAssertNil(small.listing)
        XCTAssertEqual(small.preview.count, 58)
        let promoted = try index.preparePreview(
            root, hidden: false, limit: 8, nameOrder: (true, true), opening: { true })
        let rows = try XCTUnwrap(promoted.listing)
        XCTAssertEqual(rows.map(\.name), (1...58).map { "Ledger \($0).pdf" })
        XCTAssertEqual(promoted.preview.directBytes, 1711)
        XCTAssertEqual(try search("ledger", recursive: false).matched, 58)
    }

    func testOpeningAfterThePreviewDiscardedRowsNeedsAFreshRead() throws {
        final class Delay: @unchecked Sendable {
            private let lock = NSLock()
            private var attempts = 0
            func afterFirstBatch() -> Bool {
                lock.withLock {
                    attempts += 1
                    return attempts > 1
                }
            }
        }
        for i in 1...32 { try file("item\(i)") }
        let delay = Delay()
        XCTAssertThrowsError(
            try index.preparePreview(root, hidden: false, limit: 8, opening: { delay.afterFirstBatch() })
        ) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertEqual(try index.list(root, hidden: false).count, 32)
    }
    private func search(_ query: String, recursive: Bool = true, hidden: Bool = false) throws -> SearchSnapshot {
        try index.search(root, query: query, hidden: hidden, recursive: recursive) { _ in }
    }

    private func names(_ query: String, recursive: Bool = true, hidden: Bool = false) throws -> [String] {
        try search(query, recursive: recursive, hidden: hidden).entries.map(\.name)
    }

    func testCachedNameEditsRequireACompleteUncontendedListingAndMatchWorkerRanks() throws {
        for name in ["Café.txt", "folder-File.md", "Café photo.png", ".secret.txt", "Report.txt", "Space Notes"] {
            try file(name)
        }
        try folder("Projects")
        func cached(_ query: String) -> SearchSnapshot? {
            index.cachedNameSearch(root, query: query, hidden: false)
        }
        XCTAssertNil(cached("cafe"))
        _ = try index.list(root, hidden: false, nameOrder: (false, true))
        for query in ["c", "caf", "cafe", "café", "ff", "sn", "zzz", "zzzz", "r", "re", "report"] {
            let result = try XCTUnwrap(cached(query), query)
            let reference = try FileIndex().search(root, query: query, hidden: false, recursive: false) { _ in }
            XCTAssertEqual(result.entries, reference.entries)
            XCTAssertEqual(result.scanned, reference.scanned)
            XCTAssertEqual(result.matched, reference.matched)
        }
        for query in ["", "kind:file", "text:token", "tag:blue", "*.png", "foo bar", String(repeating: "a", count: 65)]
        {
            XCTAssertNil(cached(query), query)
        }
        XCTAssertNil(index.cachedNameSearch(root, query: "f", hidden: true))
        XCTAssertNil(index.cachedNameSearch(root.deletingLastPathComponent(), query: "f", hidden: false))
        index.invalidate()
        XCTAssertNil(cached("foo"))
    }

    func testLargeDirectoryEditsStayOnWorker() throws {
        for i in 0..<1025 { try file("Entry-\(i)") }
        _ = try index.list(root, hidden: false)
        XCTAssertNil(index.cachedNameSearch(root, query: "Entry", hidden: false))
        XCTAssertEqual(try names("Entry", recursive: false).count, 1025)
    }

    func testSparseCachedRefinementRequiresACompleteFoldedPrefixAndKeepsWorkerRanks() throws {
        for i in 0..<899 { try file("Document \(i).md") }
        for i in 0..<128 { try file("Zebra-tag-\(i)") }
        try file("Zebra-blue")
        for name in ["Café", "Cafe-東京", "CAFE-東京-β", "c-a-f-e-東-京"] { try file(name) }
        func cached(_ query: String) -> SearchSnapshot? {
            index.cachedNameSearch(root, query: query, hidden: false)
        }
        func compare(_ query: String) throws {
            let result = try XCTUnwrap(cached(query), query)
            let worker = try FileIndex().search(root, query: query, hidden: false, recursive: false) { _ in }
            XCTAssertEqual(result.entries, worker.entries, query)
            XCTAssertEqual(result.matched, worker.matched, query)
            XCTAssertEqual(result.scanned, worker.scanned, query)
            XCTAssertEqual(result.skipped, worker.skipped, query)
        }
        // A direct search alone does not materialize a listing.
        XCTAssertEqual(try search("café", recursive: false).matched, 4)
        XCTAssertNil(cached("café東"))
        _ = try index.list(root, hidden: false, nameOrder: (false, true))
        XCTAssertNil(cached("café"))
        let truncated = try index.search(root, query: "café", hidden: false, recursive: false, limit: 1) { _ in }
        XCTAssertEqual(truncated.matched, 4)
        XCTAssertNil(cached("café東"))
        XCTAssertEqual(try search("café", recursive: false).matched, 4)
        for query in ["caf", "café -東京", "café*", "café?", "café ext:md", "café tag:blue", "café text:a"] {
            XCTAssertNil(cached(query), query)
        }
        for query in ["ＣＡＦＥ", "café東", "Cafe東京", "café東京-β", "cafe東京-βx", "cafe東京-βxy"] {
            try compare(query)
        }
        XCTAssertNil(cached("café"))
        // At 1,032 rows both 129 and 128 hits fit the worker's refinement
        // cache, but only the smaller set can be rescored synchronously.
        XCTAssertEqual(try search("zebra-", recursive: false).matched, 129)
        XCTAssertNil(cached("zebra-t"))
        XCTAssertEqual(try search("zebra-t", recursive: false).matched, 128)
        try compare("zebra-ta")
        index.invalidate()
        XCTAssertNil(cached("zebra-tag"))
    }

    func testRefinementOnlyDoesNotScanASmallListingOnBackspace() throws {
        for i in 0..<16 { try file("Bird-\(i)") }
        _ = try index.list(root, hidden: false)
        XCTAssertEqual(try search("bird-10", recursive: false).matched, 1)
        XCTAssertNil(index.cachedNameSearch(root, query: "bird-1", hidden: false, allowFullScan: false))
        XCTAssertEqual(index.cachedNameSearch(root, query: "bird-10x", hidden: false, allowFullScan: false)?.matched, 0)
        XCTAssertEqual(index.cachedNameSearch(root, query: "bird-1", hidden: false)?.matched, 7)
    }

    func testFoldedSuffixIsFoundOnlyWhenItFits() throws {
        let short = String(repeating: "Z", count: 54) + "Café.swift"
        let long = String(repeating: "Q", count: 150) + "Café.swift"
        try file(short)
        try file(long)
        _ = try index.list(root, hidden: false)
        XCTAssertEqual(Set(try names("cafeswift", recursive: false)), Set([short, long]))
        XCTAssertEqual(try names("qcafe.swift", recursive: false), [long])
        XCTAssertTrue(try names("cafe.swiftt", recursive: false).isEmpty)
    }

    func testRefiningFoldedNamesMatchesIndependentSearchAndReranksTies() throws {
        for i in 0..<160 { try file("Document \(i).md") }
        for name in [
            "Café", "Café-Zulu", "Coffee Zoom", "c-a-f-E-z", "Cafezzy", "caFeZ",
            "😀-cafe-東京", "cafe-東京都", "Cafe-東京-A", "Cafe-東京-B",
        ] { try file(name) }
        _ = try index.list(root, hidden: false)
        for query in ["caf", "CAFÉ", "ＣａｆｅＺ", "cafezz", "caf", "cafe東", "café東京", "café東京b", "café"] {
            let actual = try search(query, recursive: false)
            let reference = try FileIndex().search(root, query: query, hidden: false, recursive: false) { _ in }
            XCTAssertEqual(actual.entries.map(\.name), reference.entries.map(\.name), query)
            XCTAssertEqual(actual.matched, reference.matched, query)
            XCTAssertEqual(actual.scanned, reference.scanned, query)
            XCTAssertEqual(actual.skipped, reference.skipped, query)
        }
    }

    func testRefinementNeverUsesATruncatedOrFilteredHitList() throws {
        for i in 0..<96 { try file("Document \(i).md") }
        try file("Quill")
        try file("Quill-ready.wav")
        try file("Quill-draft.txt")
        let few = try index.search(root, query: "quill", hidden: false, recursive: false, limit: 1) { _ in }
        XCTAssertEqual(few.entries.map(\.name), ["Quill"])
        XCTAssertEqual(few.matched, 3)
        XCTAssertEqual(try names("quill-ready", recursive: false), ["Quill-ready.wav"])
        for query in [
            "quill kind:folder", "quill modified:>30d", "quill created:>30d", "quill size:>2",
            "quill -ready", "quill tag:missing", "quill text:missing", "quill ext:txt",
        ] {
            _ = try search(query, recursive: false)
            // Both names match the subsequence. Only the first has it as a prefix.
            XCTAssertEqual(try names("quill-r", recursive: false), ["Quill-ready.wav", "Quill-draft.txt"], query)
        }
        XCTAssertTrue(try names("kind:audi", recursive: false).isEmpty)
        XCTAssertEqual(try names("kind:audio", recursive: false), ["Quill-ready.wav"])
        XCTAssertEqual(try names("quill", recursive: false).count, 3)
        XCTAssertEqual(try names("quill-*.txt", recursive: false), ["Quill-draft.txt"])
    }

    func testEmptyRefinementsStayWithTheirOriginalIndexAndScope() throws {
        try folder("Projects")
        try file("Projects/Waterfall.png")
        try file(".Waterfront")
        XCTAssertTrue(try names("water", recursive: false).isEmpty)
        XCTAssertEqual(try names("waterfall"), ["Waterfall.png"])
        XCTAssertTrue(try names("waterf", recursive: false).isEmpty)
        XCTAssertEqual(try names("waterfront", recursive: false, hidden: true), [".Waterfront"])
        XCTAssertTrue(try names("water", recursive: false).isEmpty)
        try file("Watermark.svg")
        index.invalidate()
        XCTAssertEqual(try names("watermark", recursive: false), ["Watermark.svg"])
    }

    func testAudioFormatSearchAgreesWithFileArtwork() throws {
        let audio = ["one.wav", "two.AIFC", "three.ogg", "Mix.MIDI", "five.Flac", "sample.caf", "test.m4r"]
        for name in audio + ["notes.wav.txt", "Camera.raw", "Movie.mp4"] { try file(name) }
        try folder("Albums.mp3")
        XCTAssertEqual(Set(try names("kind:audio", recursive: false)), Set(audio))
        XCTAssertEqual(AudioFormat.identify("midi"), .music)
        XCTAssertEqual(AudioFormat.identify("caf"), .recording)
        XCTAssertNil(AudioFormat.identify("raw"))
    }

    func testExplicitTextSearchUsesCurrentScopeMatchesAndInvalidation() throws {
        let a = try file("first.md")
        let b = try file("second.txt")
        try Data("Hello from the Rove project.\nMore text".utf8).write(to: a)
        try Data("Hello from a different project".utf8).write(to: b)
        _ = try folder("subfolder")
        try Data("Rove Project in the nested folder".utf8).write(to: file("subfolder/child.md"))
        _ = try index.list(root, hidden: false)
        XCTAssertEqual(try names("text:hello", recursive: false).sorted(), ["first.md", "second.txt"])
        let result = try search(#"text:"hello from the rove" ext:md"#, recursive: false)
        XCTAssertEqual(result.entries.map(\.name), ["first.md"])
        XCTAssertTrue(result.excerpts[a.path]?.contains("Rove project") == true)
        XCTAssertEqual(try names("text:project text:hello", recursive: false).sorted(), ["first.md", "second.txt"])
        XCTAssertEqual(try names(#"text:"Rove Project""#).sorted(), ["child.md", "first.md"])
        XCTAssertEqual(try names("text:rove ext:md", recursive: false), ["first.md"])
        XCTAssertTrue(try search("first", recursive: false).excerpts.isEmpty)
        try Data("Updated".utf8).write(to: a)
        index.invalidate()
        XCTAssertTrue(try names("text:rove", recursive: false).isEmpty)
        XCTAssertEqual(try names("text:updated", recursive: false), ["first.md"])
    }

    func testTextSearchSkipsBinaryLargeAndLinkedItemsAndCombinesTags() throws {
        let a = try file("good.md")
        let b = try file("other.txt")
        try Data("Četiri čaše".utf8).write(to: a)
        try Data("Četiri čaše".utf8).write(to: b)
        try (a as NSURL).setResourceValue(["Project"], forKey: .tagNamesKey)
        try Data("Četiri čaše\u{0}ignored".utf8).write(to: file("binary"))
        try fm.createSymbolicLink(at: root.appendingPathComponent("link.txt"), withDestinationURL: a)
        _ = try file("large.txt", 8 * 1024 * 1024 + 1)
        let result = try search("text:ČAŠE", recursive: false)
        XCTAssertEqual(result.entries.map(\.name).sorted(), ["good.md", "other.txt"])
        XCTAssertGreaterThanOrEqual(result.skipped, 2)
        XCTAssertEqual(try names("tag:project text:Četiri", recursive: false), ["good.md"])
        XCTAssertEqual(try names("text:Četiri -ext:md", recursive: false), ["other.txt"])
        XCTAssertEqual(try names("first text:nothing", recursive: false), [])
    }

    func testGlobsExclusionsAndMultipleDateFields() throws {
        try file("Report A.txt")
        try file("Report B Final.txt")
        try file("Report 13.csv")
        try file("Résumé 🦊.txt")
        try file("-Dashes??")
        try folder("Reports")
        XCTAssertEqual(try names("*.txt -final -résumé"), ["Report A.txt"])
        XCTAssertEqual(try names("r*p*t*?.TXT -final -resume"), ["Report A.txt"])
        XCTAssertEqual(try names(#""Report" -ext:csv -final kind:file"#), ["Report A.txt"])
        XCTAssertEqual(try names(#""Report" -"B Final" kind:file -*.csv"#), ["Report A.txt"])
        XCTAssertEqual(try names("résumé*?.txt"), ["Résumé 🦊.txt"])
        XCTAssertEqual(try names(#""-Dashes??""#), ["-Dashes??"])
        XCTAssertEqual(try names("created:<1d -ext:txt,md ext:csv"), ["Report 13.csv"])
        XCTAssertTrue(try names("created:>30d").isEmpty)
        XCTAssertTrue(try names("accessed:>30d").isEmpty)
    }

    func testTagFilterCombinesWithNameAndInvalidates() throws {
        let first = try file("One.txt")
        let second = try file("Two.txt")
        try file("Other.md")
        try folder("Inside")
        let nested = try file("Inside/Three.txt")
        for value in [first, nested] {
            try (value as NSURL).setResourceValue(["Review Needed", "RoveSample"], forKey: .tagNamesKey)
        }
        try (second as NSURL).setResourceValue(["RoveSample"], forKey: .tagNamesKey)
        _ = try index.list(root, hidden: false)
        XCTAssertEqual(try names(#"tag:"review needed" ext:txt"#, recursive: false), ["One.txt"])
        XCTAssertEqual(try names(#"tag:rovesample -tag:"Review Needed""#, recursive: false), ["Two.txt"])
        XCTAssertEqual(try names("-tag:* ext:md"), ["Other.md"])
        XCTAssertEqual(try search("tag:*").matched, 3)
        let result = try index.search(root, query: "tag:rovesample", hidden: false, recursive: true, limit: 1) { _ in }
        XCTAssertEqual(result.entries.count, 1)
        XCTAssertEqual(result.matched, 3)
        try (nested as NSURL).setResourceValue([], forKey: .tagNamesKey)
        index.invalidateSubfolders()
        XCTAssertEqual(try search("tag:*").matched, 2)
        try (second as NSURL).setResourceValue([], forKey: .tagNamesKey)
        index.invalidate()
        XCTAssertEqual(try names("tag:*", recursive: false), ["One.txt"])
        XCTAssertEqual(
            SearchSyntax.split(#"kind:file tag:"Rove Sample" "test file""#),
            ["kind:file", #"tag:"Rove Sample""#, #""test file""#])
    }

    func testInspectorPreviewKeepsBoundedRowsAndCountsDirectRegularFiles() throws {
        try folder("subdirectory")
        try file("subdirectory/file", 512)
        try file("report", 24)
        try file(".hidden", 7)
        try fm.createSymbolicLink(
            at: root.appendingPathComponent("alias"), withDestinationURL: root.appendingPathComponent("report"))
        var snapshot = try FileIndex.preview(root, hidden: false)
        XCTAssertEqual(snapshot.count, 3)
        XCTAssertEqual(snapshot.directBytes, 24)
        XCTAssertEqual(snapshot.sample.first?.name, "subdirectory")
        for i in 0..<1510 { try file("photo \(i)", 1) }
        snapshot = try FileIndex.preview(root, hidden: true)
        XCTAssertEqual(snapshot.count, 1514)
        XCTAssertEqual(snapshot.directBytes, 1541)
        XCTAssertEqual(snapshot.sample.count, 8)
        let listing = try index.list(root, hidden: true)
        XCTAssertEqual(FolderInventory(entries: listing).directBytes, snapshot.directBytes)
        XCTAssertEqual(listing.count, snapshot.count)
    }

    func testBulkMetadataMatchesDisk() throws {
        let item = try file("Ångström + 100% #test.swift", 9876)
        try fm.setAttributes([.posixPermissions: 0o641], ofItemAtPath: item.path)
        let stat = try fm.attributesOfItem(atPath: item.path)
        let resource = try item.resourceValues(forKeys: [.addedToDirectoryDateKey, .contentAccessDateKey])
        let entries = try index.list(root, hidden: true)
        let entry = try XCTUnwrap(entries.first)
        XCTAssertEqual(entry.size, 9876)
        XCTAssertEqual(entry.id, item.path)
        XCTAssertEqual(entry.id, entry.url.path)
        XCTAssertEqual(entry.permissions, 0o641)
        XCTAssertEqual(entry.owner, getuid())
        let created = try XCTUnwrap(stat[.creationDate] as? Date)
        XCTAssertEqual(try XCTUnwrap(entry.created).timeIntervalSince(created), 0, accuracy: 0.002)
        if let date = resource.contentAccessDate {
            XCTAssertEqual(try XCTUnwrap(entry.accessed).timeIntervalSince(date), 0, accuracy: 0.002)
        }
        if let date = resource.addedToDirectoryDate, date.timeIntervalSince1970 > 0 {
            XCTAssertEqual(try XCTUnwrap(entry.added).timeIntervalSince(date), 0, accuracy: 0.002)
        }
    }

    func testNaturalOrderAndColumnMetadata() throws {
        for name in [
            "File10.TXT", "File2.txt", "file002.txt", "File12345678901234567890123.txt",
            "File9.txt", "abc", "Résumé1.md", ".env", "file100.txt",
        ] {
            try file(name)
        }
        try folder("Last.zip.dir")
        try folder("Tool.app/Contents")
        let list = try index.list(root, hidden: true)
        let sorted = NameSort.sorted(list, ascending: true, foldersFirst: true)
        XCTAssertEqual(sorted.first?.name, "Last.zip.dir")
        XCTAssertEqual(
            sorted.filter { $0.fileExtension.lowercased() == "txt" }.map(\.name),
            ["File2.txt", "file002.txt", "File9.txt", "File10.TXT", "file100.txt", "File12345678901234567890123.txt"])
        XCTAssertTrue(try XCTUnwrap(sorted.first { $0.name == "Tool.app" }).needsTotal)
        XCTAssertEqual(sorted.first { $0.name == ".env" }?.fileExtension, "")
        let reversed = NameSort.sorted(list, ascending: false, foldersFirst: true)
        XCTAssertEqual(reversed.first?.name, "Last.zip.dir")
        XCTAssertEqual(Array(reversed.dropFirst()), Array(sorted.dropFirst().reversed()))
        let small = try index.search(root, query: "file", hidden: true, recursive: false, limit: 2) { _ in }
        XCTAssertEqual(small.matched, 6)
        XCTAssertEqual(small.entries.count, 2)
    }

    func testNameOrderedListingsKeepScanOrderForSearchAndQuickOpen() throws {
        for i in 0..<540 {
            let prefix = ["Image", "Image with a very long prefix ", "Été", "画像", "Ａｌｂｕｍ"][i % 5]
            let name = "\(prefix)\(i % 3 == 0 ? "00" : "")\(i).txt"
            if i % 11 == 0 { try folder(name) } else { try file(name, i) }
        }
        try folder("Photo.app")
        try file(".hidden.txt")
        let raw = try index.list(root, hidden: false)
        let ranked = try search("ext:txt", recursive: false).entries
        let quick = QuickOpenQuery("img")
        let matches = try index.quickOpen(root, query: quick, hidden: false).entries
        for ascending in [true, false] {
            for foldersFirst in [true, false] {
                let expected = NameSort.sorted(raw, ascending: ascending, foldersFirst: foldersFirst)
                let order = (ascending, foldersFirst)
                let listing = try index.list(root, hidden: false, nameOrder: order)
                XCTAssertEqual(listing.map(\.id), expected.map(\.id))
                XCTAssertEqual(try search("ext:txt", recursive: false).entries.map(\.id), ranked.map(\.id))
                let quickMatches = try index.quickOpen(root, query: quick, hidden: false)
                XCTAssertEqual(quickMatches.entries.map(\.id), matches.map(\.id))

                let preview = try index.preparePreview(root, hidden: false, limit: raw.count, nameOrder: order)
                XCTAssertEqual(preview.listing?.map(\.id), expected.map(\.id))
                XCTAssertEqual(preview.preview.sample.map(\.id), expected.prefix(8).map(\.id))
                XCTAssertEqual(try search("ext:txt", recursive: false).entries.map(\.id), ranked.map(\.id))
            }
        }
    }

    func testLargeNaturalSortPreservesDuplicateKeysInBothDirections() {
        let shared = String(repeating: "Library ", count: 6)
        let groups = [
            ["A2"], ["a2"], ["a002"], ["a10"], ["École", "ＥＣＯＬＥ"],
            [shared + "100"], [shared + "1001"], [shared + "100001"],
            ["x" + String(repeating: "9", count: 255)], ["x1" + String(repeating: "0", count: 255)],
        ]
        let names = groups.reversed().flatMap { $0 }
        let input = (0..<600).map { i in
            Entry(
                url: root.appendingPathComponent(names[i % names.count], isDirectory: false),
                isDirectory: false, isLink: false, size: Int64(i), modified: .distantPast)
        }
        for ascending in [true, false] {
            let ordered = ascending ? groups : Array(groups.reversed())
            let expected = ordered.flatMap { group in input.filter { group.contains($0.name) } }
            XCTAssertEqual(NameSort.sorted(input, ascending: ascending, foldersFirst: false), expected)
        }
    }

    func testCancelledNameListingLeavesIndexUsable() async throws {
        try file("Photo10.jpg")
        try file("Photo2.jpg")
        let task = Task.detached { [index = index!, root = root!] in
            withUnsafeCurrentTask { $0?.cancel() }
            return try index.list(root, hidden: false, nameOrder: (true, false))
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        let entries = try index.list(root, hidden: false, nameOrder: (true, false))
        XCTAssertEqual(entries.map(\.name), ["Photo2.jpg", "Photo10.jpg"])
        XCTAssertEqual(try names("photo2", recursive: false), ["Photo2.jpg"])
    }

    func testRankingLimitPreservesFullOrderForTiesAndLaterHits() throws {
        for i in 0..<384 {
            let code = String(format: "%04d", i)
            let prefix = ["a-p-h-o-t-o", "Photo", "A Photo", "zzzphoto"][i % 4]
            try file("\(prefix)-\(code).txt")
        }
        let listing = try index.list(root, hidden: true)
        for query in ["ext:txt", "photo", "pht", "photo-02", "absent"] {
            func matches(_ limit: Int) throws -> SearchSnapshot {
                try index.search(root, query: query, hidden: true, recursive: false, limit: limit) { _ in }
            }
            let complete = try matches(listing.count)
            if query == "ext:txt" { XCTAssertEqual(complete.entries, listing) }
            if query == "photo" {
                XCTAssertEqual(complete.matched, listing.count)
                XCTAssertTrue(complete.entries.prefix(96).allSatisfy { $0.name.hasPrefix("Photo-") })
            }
            for limit in [1, 2, 7, 64, 95, 96, 97, 255, 383, 384] {
                let limited = try matches(limit)
                XCTAssertEqual(limited.matched, complete.matched)
                XCTAssertEqual(limited.entries, Array(complete.entries.prefix(limit)))
            }
        }
    }

    func testNaturalKeysKeepNumberBoundariesAndFullNameTieBreakers() {
        let shared = String(repeating: "Library ", count: 6)
        func check(_ names: [String]) {
            let input = names.reversed().map {
                Entry(
                    url: root.appendingPathComponent($0, isDirectory: false), isDirectory: false,
                    isLink: false, size: 0, modified: .distantPast)
            }
            for ascending in [true, false] {
                let result = NameSort.sorted(input, ascending: ascending, foldersFirst: false)
                XCTAssertEqual(result.map(\.name), ascending ? names : Array(names.reversed()))
            }
        }
        // A shared prefix that ends mid-number cannot be dropped.
        check(["100", "100z", "1001", "100001"].map { shared + $0 })
        check(["v0", "v00", "v2a", "v0002a", "v2B", "v9", "v10", "v100.3", "v100.19"])
        check(["A1", "a01", "A2", "a2", "a10", "B", "b", "c"])
        // Distinctions beyond the fixed-size key, including a cut in a digit run.
        for n in 16...22 {
            let prefix = String(repeating: "a", count: n)
            check(["!", prefix + "7a", prefix + "007b", prefix + "33", prefix + "100", "z"])
        }
        check(["x" + String(repeating: "9", count: 255), "x1" + String(repeating: "0", count: 255)])
    }

    func testListAndRecursiveTraversal() throws {
        let sub = try folder("Photo edits/July")
        let photo = try file("Photo edits/July/Tokyo #5 %.HEIC", 1234)
        let hidden = try folder(".config")
        try file(".config/app.ini")
        let flagged = try file("flagged")
        var values = URLResourceValues()
        values.isHidden = true
        var mutableURL = flagged
        try mutableURL.setResourceValues(values)
        try folder("Editor.APP/Contents")
        try file("Editor.APP/Contents/Info.plist")
        try fm.createSymbolicLink(at: sub.appendingPathComponent("loop"), withDestinationURL: root)
        try fm.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: hidden)

        let visible = try index.list(root, hidden: false)
        XCTAssertEqual(Set(visible.map(\.name)), ["Editor.APP", "Photo edits", "link"])
        XCTAssertTrue(visible.first { $0.name == "link" }?.isLink == true)
        XCTAssertFalse(try XCTUnwrap(visible.first { $0.name == "Editor.APP" }).isDirectory)
        XCTAssertEqual(try names("", recursive: false).count, 3)
        XCTAssertEqual(Set(try names("kind:folder")), ["Photo edits", "July"])
        let flat = try search("")
        XCTAssertEqual(flat.scanned, 6)
        XCTAssertEqual(flat.matched, 6)
        XCTAssertEqual(flat.skipped, 0)
        let hit = try XCTUnwrap(flat.entries.first { $0.name == photo.lastPathComponent })
        XCTAssertEqual(hit.url.path, photo.path)
        XCTAssertEqual(hit.size, 1234)
        let modified = try XCTUnwrap(
            try photo.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        XCTAssertEqual(hit.modified.timeIntervalSince(modified), 0, accuracy: 0.001)
        XCTAssertEqual(try names("ext:ini", hidden: true), ["app.ini"])
        XCTAssertTrue(try names("", hidden: true).contains("flagged"))
        XCTAssertEqual(try search("", hidden: true).matched, 9)
    }

    func testModifiersAndCaseFolding() throws {
        try file("Résumé 2024.PDF", 1001)
        try file("Résumé 2023.md", 1000)
        try file("Žuti čamac.pdf", 1024)
        try file("Résumé 2024.png", 1100)
        try folder("Résumé 2024.png.dir")
        try file("2024.zip")
        try file("audio.flac")
        try file("video.mkv")
        try file("音楽📂.wav")
        XCTAssertEqual(try names("resume ext:.pdf,md size:>1KB"), ["Résumé 2024.PDF"])
        XCTAssertEqual(try names("resume ext:pdf,md size:<1.001kb"), ["Résumé 2023.md"])
        XCTAssertEqual(try names("ext:pdf size:<1kib"), ["Résumé 2024.PDF"])
        XCTAssertEqual(try names("zuti cmc kind:document"), ["Žuti čamac.pdf"])
        XCTAssertEqual(try names("\"resuME 2024\" kind:image"), ["Résumé 2024.png"])
        XCTAssertTrue(try names("\"rsm\"").isEmpty)
        XCTAssertEqual(try names("📂 kind:audio"), ["音楽📂.wav"])
        XCTAssertEqual(try names("kind:video"), ["video.mkv"])
        XCTAssertEqual(try names("kind:archive"), ["2024.zip"])
        XCTAssertEqual(try names("kind:file kind:folder"), [])
        XCTAssertEqual(try names("kind:audio ext:flac"), ["audio.flac"])
        XCTAssertEqual(try names("size:>99999999999999999999999gb"), [])
    }

    func testRankingAndLiteralMatching() throws {
        for name in ["debug-log.txt", "log", "learning-of-goats", "catalog.txt", "logger.txt"] {
            try file(name)
        }
        XCTAssertEqual(try names("log"), ["log", "logger.txt", "debug-log.txt", "catalog.txt", "learning-of-goats"])
        XCTAssertEqual(try names("\"log\"").count, 4)
    }

    func testEarlierPartialMatchDoesNotHideALaterExactWord() throws {
        let matches = ["log", "logger", "look-log.txt", "lookblog.txt", "long.txt"]
        for name in matches + ["look.txt", "🌍🌱🌍.txt", "🌍🌲.txt"] { try file(name) }
        for deep in [false, true] {
            XCTAssertEqual(try names("log", recursive: deep), matches)
            XCTAssertEqual(try names(#""log""#, recursive: deep), Array(matches.dropLast()))
            let filtered = ["look-log.txt", "lookblog.txt"]
            for query in ["log *txt -long", "-long log *txt", "*txt -long log"] {
                XCTAssertEqual(try names(query, recursive: deep), filtered, query)
            }
            XCTAssertEqual(try names(#""🌱🌍""#, recursive: deep), ["🌍🌱🌍.txt"])
            XCTAssertEqual(try names("🌱txt", recursive: deep), ["🌍🌱🌍.txt"])
        }
    }

    func testNamePrefilterPreservesFoldingOrderAndPredicateSemantics() throws {
        let accented = "Čaj-２７🌍🌱.txt"
        let other = "Caj-72🌍.txt"
        let repeatDigit = "Caj-227.txt"
        for name in [accented, other, repeatDigit, "Lime.pdf"] { try file(name) }
        _ = try index.list(root, hidden: false)
        for deep in [false, true] {
            // Same bytes in a different order or multiplicity still need full matching.
            XCTAssertEqual(try names("caj 72", recursive: deep), [other])
            XCTAssertEqual(try names("caj 227", recursive: deep), [repeatDigit])
            XCTAssertEqual(try names("cj27 🌱", recursive: deep), [accented])
            XCTAssertEqual(try names(#""caj-27" 🌍"#, recursive: deep), [accented])
            XCTAssertTrue(try names("🌱🌍", recursive: deep).isEmpty)
            XCTAssertEqual(try names("*.txt -🌍", recursive: deep), [repeatDigit])
            XCTAssertEqual(try names("ext:pdf,md -absent", recursive: deep), ["Lime.pdf"])
            XCTAssertEqual(try names("caj -ext:pdf -\"27\"", recursive: deep), [other])
        }
    }

    func testWordAndInitialRanking() throws {
        for name in [
            "pots.md", "Project Test Suite.md", "PaymentTrackingSystem.md", "pts.md",
            "prototype-testing.md", "sitemap.pdf", "ProjectMap.pdf",
        ] {
            try file(name)
        }
        _ = try index.list(root, hidden: false)
        let hits = try names("pts", recursive: false)
        XCTAssertEqual(hits.first, "pts.md")
        XCTAssertEqual(Set(hits.dropFirst().prefix(2)), ["Project Test Suite.md", "PaymentTrackingSystem.md"])
        XCTAssertEqual(try names("map", recursive: false), ["ProjectMap.pdf", "sitemap.pdf"])
    }

    func testListingPrimesDirectSearchAndKeepsRecursiveCacheSeparate() throws {
        let sub = try folder("sub")
        try file("Root.dat")
        try file("sub/Child.dat")
        _ = try index.list(root, hidden: false)
        // No watcher in this fixture. A fresh directory read would include
        // Extra.dat, proving whether the first query used the listing.
        try file("Extra.dat")
        XCTAssertEqual(try names("ext:dat", recursive: false), ["Root.dat"])
        XCTAssertEqual(Set(try names("ext:dat")), ["Root.dat", "Child.dat", "Extra.dat"])
        try file("sub/Second.dat")
        XCTAssertEqual(try names("ext:dat", recursive: false), ["Root.dat"])
        XCTAssertEqual(try names("ext:dat").count, 3)
        index.invalidateSubfolders()
        XCTAssertEqual(try names("ext:dat").count, 4)
        XCTAssertEqual(try names("ext:dat", recursive: false), ["Root.dat"])

        _ = try index.list(root, hidden: false)
        XCTAssertEqual(try names("ext:dat", recursive: false).count, 2)
        XCTAssertEqual(try names("ext:dat").count, 4)
        try file("Another.dat")
        try file("sub/Third.dat")
        index.invalidate()
        XCTAssertEqual(try names("ext:dat", recursive: false).count, 3)
        XCTAssertEqual(try names("ext:dat").count, 6)
        try file("Last.dat")
        _ = try index.search(sub, query: "ext:dat", hidden: false, recursive: false) { _ in }
        XCTAssertEqual(try names("ext:dat", recursive: false).count, 4)
        XCTAssertEqual(try names("ext:dat").count, 7)
    }

    func testModifiedAgeWithOtherFilters() throws {
        try file("New.pdf")
        let older = try file("Older.pdf")
        let oldest = try file("Archive.pdf")
        let oldFolder = try folder("Archive")
        try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3 * 86400)], ofItemAtPath: older.path)
        for item in [oldest, oldFolder] {
            try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -45 * 86400)], ofItemAtPath: item.path)
        }
        XCTAssertEqual(Set(try names("modified:<7d")), ["New.pdf", "Older.pdf"])
        XCTAssertEqual(try names("modified:>30d ext:pdf"), ["Archive.pdf"])
        XCTAssertEqual(try names("modified:<1w modified:>24h"), ["Older.pdf"])
        XCTAssertEqual(try names("modified:<60m"), ["New.pdf"])
        XCTAssertEqual(try names("modified:>30D kind:folder"), ["Archive"])
    }

    func testRefreshAndRootFailure() throws {
        try folder("sub")
        try file("sub/original")
        XCTAssertEqual(try names("orig"), ["original"])
        try file("sub/new")
        index.invalidate()
        XCTAssertEqual(try names("new"), ["new"])
        XCTAssertThrowsError(try index.list(root.appendingPathComponent("missing"), hidden: false))
        XCTAssertThrowsError(try index.list(root.appendingPathComponent("sub/new"), hidden: false))
    }

    func testCancellationAndReuse() async throws {
        try file("visible")
        let task = Task.detached { [index = index!, root = root!] in
            withUnsafeCurrentTask { $0?.cancel() }
            return try index.search(root, query: "", hidden: false, recursive: true) { _ in }
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(try names("vis"), ["visible"])
    }

    /// Run separately to keep the default test suite lightweight:
    /// ROVE_BENCHMARK=1 swift test -c release --filter SearchTests.testBenchmark
    func testBenchmarkCurrentFolder() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ROVE_BENCHMARK"] == "1")
        for number in 0..<50_000 {
            let name = String(format: "Photo-%05d.jpg", number)
            try Data().write(to: root.appendingPathComponent(name))
        }
        let start = ContinuousClock.now
        let listing = try index.list(root, hidden: false)
        let listingDuration = start.duration(to: .now)
        XCTAssertEqual(listing.count, 50_000)
        let previewStart = ContinuousClock.now
        let preview = try FileIndex.preview(root, hidden: false)
        let previewDuration = previewStart.duration(to: .now)
        XCTAssertEqual(preview.count, listing.count)
        XCTAssertEqual(preview.sample.count, 8)
        print("50k bounded inspector preview \(previewDuration)")
        var timings = [Duration]()
        for number in 12400..<12421 {
            let start = ContinuousClock.now
            let result = try search("pht \(number) kind:image", recursive: false)
            timings.append(start.duration(to: .now))
            XCTAssertEqual(result.entries.first?.name, "Photo-\(number).jpg")
            XCTAssertEqual(result.matched, 1)
            XCTAssertEqual(result.scanned, 50_000)
        }
        let broadStart = ContinuousClock.now
        let broad = try search("p", recursive: false)
        let broadDuration = broadStart.duration(to: .now)
        XCTAssertEqual(broad.matched, 50_000)
        XCTAssertEqual(broad.entries.count, FileIndex.resultLimit)
        var full = [Duration]()
        var refined = [Duration]()
        for i in 0..<21 {
            // Each new name differs from the previous name. Search for it
            // independently, backspace one letter, then type that letter again.
            let needle = "photo-\(10_000 + i * 1811)"
            let fullStart = ContinuousClock.now
            let reference = try search(needle, recursive: false)
            full.append(fullStart.duration(to: .now))
            let prefix = try search(String(needle.dropLast()), recursive: false)
            XCTAssertGreaterThan(prefix.matched, 1)
            let refinedStart = ContinuousClock.now
            let actual = try search(needle, recursive: false)
            refined.append(refinedStart.duration(to: .now))
            XCTAssertEqual(actual.entries, reference.entries)
            XCTAssertEqual(actual.matched, 1)
            XCTAssertEqual(actual.scanned, 50_000)
        }
        print("Full name median \(full.sorted()[10]). Refined name median \(refined.sorted()[10]).")
        print(
            "Rove: 50,000 empty JPEG fixtures, one directory. Unsorted listing \(listingDuration). "
                + "First search (one hit) \(timings[0]). Median of 21 distinct searches \(timings.sorted()[10]). "
                + "One-letter search returning \(FileIndex.resultLimit) of 50,000 hits \(broadDuration).")
    }

    func testBenchmarkRecursive() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ROVE_BENCHMARK"] == "1")
        for group in 0..<100 {
            let folderURL = try folder("Album-\(group)")
            for number in (group * 500)..<(group * 500 + 500) {
                let name = String(format: "Photo-%05d.jpg", number)
                try Data().write(to: folderURL.appendingPathComponent(name))
            }
        }
        let start = ContinuousClock.now
        let first = try search("pht 12345 kind:image")
        let elapsed = start.duration(to: .now)
        XCTAssertEqual(first.scanned, 50_100)
        XCTAssertEqual(first.matched, 1)
        XCTAssertEqual(first.entries.first?.name, "Photo-12345.jpg")
        var timings = [Duration]()
        for number in 12400..<12421 {
            let start = ContinuousClock.now
            let result = try search("pht \(number) kind:image")
            timings.append(start.duration(to: .now))
            XCTAssertEqual(result.entries.first?.name, "Photo-\(number).jpg")
            XCTAssertEqual(result.matched, 1)
        }
        let picker = FileIndex()
        let pickerStart = ContinuousClock.now
        let initial = try picker.quickOpen(
            root, query: QuickOpenQuery("album24/ pht12345"), hidden: false, recursive: true)
        let pickerDuration = pickerStart.duration(to: .now)
        XCTAssertEqual(initial.entries.map(\.name), ["Photo-12345.jpg"])
        var reopened = [Duration]()
        for n in 12400..<12421 {
            XCTAssertTrue(picker.finishQuickOpen())
            let start = ContinuousClock.now
            let result = try picker.quickOpen(
                root, query: QuickOpenQuery("album24/ pht\(n)"), hidden: false, recursive: true)
            reopened.append(start.duration(to: .now))
            XCTAssertEqual(result.entries.map(\.name), ["Photo-\(n).jpg"])
            XCTAssertEqual(result.scanned, 50_100)
        }
        print("Quick Open tree, initial \(pickerDuration). Reopen with validation \(reopened.sorted()[10]).")
        let broadStart = ContinuousClock.now
        let broad = try search("pht ext:jpg")
        let broadDuration = broadStart.duration(to: .now)
        XCTAssertEqual(broad.matched, 50_000)
        XCTAssertEqual(broad.entries.count, FileIndex.resultLimit)
        XCTAssertEqual(Set(broad.entries.map(\.id)).count, FileIndex.resultLimit)
        // Prefix hits must replace lower-ranking hits already in a full heap.
        let ranked = try search("Photo-4")
        XCTAssertGreaterThan(ranked.matched, FileIndex.resultLimit)
        XCTAssertEqual(ranked.entries.count, FileIndex.resultLimit)
        XCTAssertTrue(ranked.entries.allSatisfy { $0.name.hasPrefix("Photo-4") })
        print(
            "Rove: 50,000 empty JPEG fixtures, 100 directories. Initial scan + search \(elapsed). "
                + "Median of 21 distinct warm searches (one hit) \(timings.sorted()[10]). "
                + "Broad search returning \(FileIndex.resultLimit) of 50,000 hits \(broadDuration).")
    }
}
