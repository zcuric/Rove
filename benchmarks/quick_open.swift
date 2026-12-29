// Compare in-memory requests using Rove's release objects and fzf --bench.
// The picker returns the best 200 entries plus an exact count. fzf controls
// its own ranking, thread count and output policy.
import Foundation
import RoveCore

enum Failure: Error { case arguments, badFixture, mismatchedResults, unsupportedFZF }

func run() throws {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard arguments.count == 1, arguments[0].hasPrefix("/"),
        URL(fileURLWithPath: arguments[0]).lastPathComponent == "fzf",
        FileManager.default.isExecutableFile(atPath: arguments[0])
    else { throw Failure.arguments }
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("BenchmarkScratch/RoveFixture50000/Records50000", isDirectory: true)
    let index = FileIndex()
    let listing = try index.list(root, hidden: false)
    let names = listing.map(\.name).sorted()
    guard names.count == 50_000, root.resolvingSymlinksInPath().path == root.path,
        names.enumerated().allSatisfy({ $1.hasPrefix(String(format: "Ledger-%05d-", $0)) && !$1.contains("\n") })
    else { throw Failure.badFixture }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("Rove-fzf-\(UUID())")
    try Data((names.joined(separator: "\n") + "\n").utf8).write(to: file, options: .withoutOverwriting)
    defer { try? FileManager.default.removeItem(at: file) }

    func fzf(_ query: String, timing: Bool) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: arguments[0])
        process.environment = ["FZF_DEFAULT_OPTS": "", "FZF_DEFAULT_OPTS_FILE": "/dev/null", "LC_ALL": "en_US.UTF-8"]
        process.arguments = ["-i", "--scheme=path", "--sync", "--filter=" + query] + (timing ? ["--bench=2s"] : [])
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        process.standardInput = input
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.unsupportedFZF }
        return String(decoding: bytes, as: UTF8.self)
    }

    func rove(_ query: String) throws -> SearchSnapshot {
        try index.quickOpen(root, query: QuickOpenQuery(query), hidden: false)
    }

    // Alternate two different terms that cannot refine one another. Sparse
    // results should never reduce the set examined by the next timed query.
    func measure(_ queries: [String]) throws {
        let counts = try queries.map { query in
            let all = Set(try fzf(query, timing: false).split(separator: "\n").map(String.init))
            let result = try rove(query)
            guard result.scanned == names.count, result.matched == all.count,
                result.entries.count == min(200, all.count),
                Set(result.entries.map(\.name)).isSubset(of: all)
            else { throw Failure.mismatchedResults }
            return all.count
        }
        var nanos = [UInt64](repeating: 0, count: 2)
        var iterations = 0
        repeat {
            for i in 0..<2 {
                let start = DispatchTime.now().uptimeNanoseconds
                let snapshot = try rove(queries[i])
                nanos[i] += DispatchTime.now().uptimeNanoseconds - start
                guard snapshot.matched == counts[i], snapshot.scanned == names.count else {
                    throw Failure.mismatchedResults
                }
            }
            iterations += 1
        } while min(nanos[0], nanos[1]) < 2_000_000_000
        for i in 0..<2 {
            let q = queries[i]
            let reply = try fzf(q, timing: true)
            let words = reply.split(whereSeparator: \.isWhitespace).map(String.init)
            func after(_ field: String) throws -> String {
                guard let idx = words.firstIndex(of: field), words.indices.contains(idx + 1) else {
                    throw Failure.unsupportedFZF
                }
                return words[idx + 1]
            }
            guard try Int(after("items:")) == names.count, try Int(after("matches:")) == counts[i],
                let runs = words.first.flatMap(Int.init), runs > 0
            else { throw Failure.mismatchedResults }
            let avg = try after("avg:")
            guard avg.hasSuffix("ms"), let fzfMS = Double(avg.dropLast(2)), fzfMS > 0 else {
                throw Failure.unsupportedFZF
            }
            let mean = Double(nanos[i]) / Double(iterations) / 1e6
            print(
                "\(q),\(counts[i]),\(iterations),\(String(format:"%.5f",mean)),\(runs),\(String(format:"%.2f",fzfMS))")
            fflush(stdout)
        }
    }

    print("query,matches,rove_iterations,rove_mean_ms,fzf_iterations,fzf_mean_ms")
    try measure(["ledger-40137", "ldgr40137"])
    try measure(["ldgr", "ldg nr"])
    try measure(["^ledger-4 !inbox", "nrt .txt$"])

}

do {
    try run()
} catch {
    fputs("Quick Open comparison failed (\(error)). Check the generated fixture and fzf --bench support.\n", stderr)
    exit(1)
}
