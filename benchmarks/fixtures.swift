// Run from the checkout root. Everything stays under the ignored BenchmarkScratch directory.
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("BenchmarkScratch", isDirectory: true)
let fm = FileManager.default
let sizes = CommandLine.arguments.dropFirst().compactMap(Int.init)
let suffixes = ["txt", "md", "csv", "log", "json", "html"]
let phrases = ["north", "inbox", "mint", "agenda", "pines", "morning", "delta", "coast"]
let payload = Data(repeating: 65, count: 2048)
for count in sizes.isEmpty ? [1000, 10000, 50000] : sizes {
    precondition([1000, 10000, 50000].contains(count))
    let container = root.appendingPathComponent("RoveFixture\(count)", isDirectory: true)
    let folder = container.appendingPathComponent("Records\(count)", isDirectory: true)
    guard !fm.fileExists(atPath: container.path) else {
        print("Already exists, leaving untouched:", container.lastPathComponent)
        continue
    }
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    // Multiplication by a coprime value permutes insertion order for the published sizes.
    let step = 7919
    for i in 0..<count {
        let n = (i * step) % count
        let stem = String(format: "Ledger-%05d", n)
        let term = (n % 1000 == 998) ? "triangulum\(count)x\(n)" : phrases[(n / 3) % phrases.count]
        let file = folder.appendingPathComponent("\(stem)-\(term).\(suffixes[n % suffixes.count])", isDirectory: false)
        try payload.prefix(24 + (n * 17) % 2001).write(to: file, options: .withoutOverwriting)
    }
    print(folder.lastPathComponent, count, "documents")
    fflush(stdout)
}
