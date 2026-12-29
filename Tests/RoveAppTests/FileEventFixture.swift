import Foundation
import RoveCore
import XCTest

/// End setup with an observable file creation. A quiet-directory history
/// test must start after macOS finishes reporting the fixture's own writes.
/// A fixed delay is unreliable after the large indexing benchmarks.
@MainActor
func writeLastFixtureFile(_ bytes: Data, to file: URL) async throws {
    let tail = "/" + file.lastPathComponent
    var delivered = false
    let events = try XCTUnwrap(
        TreeWatch(file.deletingLastPathComponent()) { paths in
            if paths?.contains(where: { $0.hasSuffix(tail) }) == true {
                delivered = true
            }
        })
    try bytes.write(to: file, options: .withoutOverwriting)
    try await eventually(10) { delivered }
    XCTAssertTrue(events.isValid)
}
