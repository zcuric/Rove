import Darwin
import Foundation
import XCTest

@testable import RoveCore

/// Opt in with ROVE_COPY_VOLUME=/Volumes/RoveTransferLab-<UUID> pointing at
/// an already mounted disposable image. This test never attaches disks or
/// touches the system Trash. The image's actual label may be shorter on exFAT.
final class VolumeTransferTests: XCTestCase {
    private let fs = FileManager.default
    private let marker = "com.rove.transfer-test"
    private let modified = Date(timeIntervalSince1970: 1_700_000_000)

    private func testVolume() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["ROVE_COPY_VOLUME"], !path.isEmpty else {
            throw XCTSkip("Set ROVE_COPY_VOLUME to an isolated RoveTransferLab image mount point.")
        }
        let prefix = "/Volumes/RoveTransferLab-"
        let volume = URL(fileURLWithPath: path, isDirectory: true)
        guard path.hasPrefix(prefix), UUID(uuidString: String(path.dropFirst(prefix.count))) != nil,
            volume.resolvingSymlinksInPath().path == path
        else { throw XCTSkip("Refusing to use a path outside the RoveTransferLab UUID mount convention.") }

        // Match the exact mount to an image, not just a similarly named folder
        // or a physical disk. Read the plist in memory and never log other mounts.
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = ["info", "-plist"]
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        let images = try XCTUnwrap(plist?["images"] as? [[String: Any]])
        let mounted = images.contains { image in
            guard image["image-path"] is String,
                let entities = image["system-entities"] as? [[String: Any]]
            else { return false }
            return entities.contains { $0["mount-point"] as? String == path }
        }
        guard process.terminationStatus == 0, mounted,
            try volume.resourceValues(forKeys: [.isVolumeKey]).isVolume == true
        else { throw XCTSkip("ROVE_COPY_VOLUME must be the root of a mounted disk image.") }
        return volume
    }

    /// Build a small PCM WAV containing generated sample data. The seed makes
    /// overlapping names distinguishable even when the file lengths match.
    private func wave(_ seed: UInt8, count: UInt32 = 256 * 1024) -> Data {
        var result = Data()
        func text(_ value: String) { result.append(contentsOf: value.utf8) }
        func number<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { result.append(contentsOf: $0) }
        }
        text("RIFF")
        number(count + 36)
        text("WAVEfmt ")
        number(UInt32(16))
        number(UInt16(1))
        number(UInt16(1))
        number(UInt32(44100))
        number(UInt32(88200))
        number(UInt16(2))
        number(UInt16(16))
        text("data")
        number(count)
        var samples = Data(repeating: 0, count: Int(count))
        for i in stride(from: 0, to: samples.count, by: 256) {
            samples[i] = UInt8(truncatingIfNeeded: i / 256) &+ seed
        }
        result.append(samples)
        return result
    }

    private func write(_ bytes: Data, to file: URL, metadata: String? = nil) throws {
        try bytes.write(to: file, options: .withoutOverwriting)
        if let metadata {
            let code = Data(metadata.utf8).withUnsafeBytes {
                setxattr(file.path, marker, $0.baseAddress, $0.count, 0, 0)
            }
            guard code == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            try (file as NSURL).setResourceValue([metadata], forKey: .tagNamesKey)
        }
        try fs.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
    }

    private func verify(_ file: URL, _ bytes: Data, metadata: String? = nil) throws {
        XCTAssertEqual(try Data(contentsOf: file), bytes, file.lastPathComponent)
        let values = try URL(fileURLWithPath: file.path).resourceValues(forKeys: [
            .contentModificationDateKey, .tagNamesKey,
        ])
        let actual = try XCTUnwrap(values.contentModificationDate)
        XCTAssertEqual(
            actual.timeIntervalSince1970, modified.timeIntervalSince1970, accuracy: 2, file.lastPathComponent)
        if let metadata {
            XCTAssertEqual(values.tagNames, [metadata], file.lastPathComponent)
            var copied = Data(count: 128)
            let size = copied.withUnsafeMutableBytes {
                getxattr(file.path, marker, $0.baseAddress, $0.count, 0, 0)
            }
            XCTAssertEqual(size, metadata.utf8.count, "Missing extended attribute on \(file.lastPathComponent)")
            if size > 0 { XCTAssertEqual(copied.prefix(size), Data(metadata.utf8)) }
        }
    }

    private func exercise(_ body: (URL, URL, FileOperations) async throws -> Void) async throws {
        let volume = try testVolume()
        let name = "Fixture-\(UUID().uuidString)"
        let local = fs.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        let remote = volume.appendingPathComponent(name, isDirectory: true)
        try fs.createDirectory(at: local, withIntermediateDirectories: false)
        defer { try? fs.removeItem(at: local) }
        try fs.createDirectory(at: remote, withIntermediateDirectories: false)
        defer { try? fs.removeItem(at: remote) }
        let ops = FileOperations { url in
            // Keep simulated Trash on the same filesystem for realistic undo.
            guard let root = [local, remote].first(where: { url.path.hasPrefix($0.path + "/") }) else {
                throw CocoaError(.fileWriteNoPermission)
            }
            let target = root.appendingPathComponent("Undo-\(UUID().uuidString)")
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }
        try await body(local, remote, ops)
    }

    func testLargeRecordingWithANameCollisionCopiesInBothDirections() async throws {
        try await exercise { local, remote, ops in
            let bytes = wave(62, count: 32 * 1024 * 1024)
            let original = local.appendingPathComponent("Beach recording.wav")
            let existing = remote.appendingPathComponent("Beach recording.wav")
            let expected = remote.appendingPathComponent("Beach recording copy.wav")
            let sentinel = wave(61)
            try write(bytes, to: original, metadata: "StereoMix")
            try write(sentinel, to: existing)
            let result = try await ops.run(.copy([original], remote))
            XCTAssertEqual(result.map(\.path), [expected.path])
            try verify(expected, bytes, metadata: "StereoMix")
            try verify(existing, sentinel)
            try verify(original, bytes, metadata: "StereoMix")
            let localCopy = try await ops.run(.copy([expected], local))
            try verify(XCTUnwrap(localCopy.first), bytes, metadata: "StereoMix")
            _ = try await ops.undo()
            _ = try await ops.undo()
            XCTAssertFalse(fs.fileExists(atPath: expected.path))
            try verify(existing, sentinel)
            try verify(original, bytes, metadata: "StereoMix")
        }
    }

    func testCancelAtVerificationLeavesTheAlbumInPlace() async throws {
        try await exercise { local, remote, ops in
            let album = local.appendingPathComponent("Concert", isDirectory: true)
            let finished = remote.appendingPathComponent("Concert", isDirectory: true)
            try fs.createDirectory(at: album, withIntermediateDirectories: false)
            let track = album.appendingPathComponent("First take.wav")
            let bytes = wave(99)
            try write(bytes, to: track)
            let task = Task {
                try await ops.run(.move([album], remote)) { status in
                    if status.checkingCopy { withUnsafeCurrentTask { $0?.cancel() } }
                }
            }
            do {
                _ = try await task.value
                XCTFail("Cancelled album move completed")
            } catch is CancellationError {}
            try verify(track, bytes)
            XCTAssertFalse(fs.fileExists(atPath: finished.path))
            let names = try fs.contentsOfDirectory(atPath: remote.path)
            XCTAssertFalse(names.contains { $0.hasPrefix(".rove-") })
            let undo = await ops.undoTitle
            XCTAssertNil(undo)
        }
    }

    func testPlainTrackAndUndoRedo() async throws {
        try await exercise { local, remote, ops in
            let bytes = wave(1)
            let track = local.appendingPathComponent("Track 01.wav")
            try write(bytes, to: track)
            defer { XCTAssertNoThrow(try verify(track, bytes)) }
            let progress = expectation(description: "Initial transfer report")
            progress.assertForOverFulfill = false
            let result = try await ops.run(.copy([track], remote)) { event in
                XCTAssertEqual(event.name, track.lastPathComponent)
                XCTAssertEqual(event.position, 1)
                XCTAssertEqual(event.total, 1)
                progress.fulfill()
            }
            await fulfillment(of: [progress], timeout: 1)
            let copied = remote.appendingPathComponent(track.lastPathComponent)
            XCTAssertEqual(result.map(\.path), [copied.path])
            XCTAssertEqual(try copied.resourceValues(forKeys: [.isHiddenKey]).isHidden, false)
            XCTAssertEqual(try FileIndex.preview(remote, hidden: false).sample.map(\.name), [copied.lastPathComponent])
            try verify(copied, bytes)
            _ = try await ops.undo()
            XCTAssertFalse(fs.fileExists(atPath: copied.path))
            _ = try await ops.redo()
            try verify(copied, bytes)
        }
    }

    func testAudioBatchDuplicateNamesAndMetadata() async throws {
        try await exercise { local, remote, ops in
            let a = local.appendingPathComponent("Žuti zvuk 01.wav")
            let b = local.appendingPathComponent("Žuti zvuk 02.wav")
            let collision = remote.appendingPathComponent(a.lastPathComponent)
            let first = wave(2)
            let second = wave(3)
            let original = wave(4)
            try write(first, to: a, metadata: "RoveFirst")
            try write(second, to: b, metadata: "RoveSecond")
            try write(original, to: collision)
            defer {
                XCTAssertNoThrow(try verify(a, first, metadata: "RoveFirst"))
                XCTAssertNoThrow(try verify(b, second, metadata: "RoveSecond"))
                XCTAssertNoThrow(try verify(collision, original))
            }
            let result = try await ops.run(.copy([a, b], remote))
            XCTAssertEqual(result.map(\.lastPathComponent), ["Žuti zvuk 01 copy.wav", b.lastPathComponent])
            let one = remote.appendingPathComponent("Žuti zvuk 01 copy.wav")
            let two = remote.appendingPathComponent(b.lastPathComponent)
            try verify(one, first, metadata: "RoveFirst")
            try verify(two, second, metadata: "RoveSecond")
            _ = try await ops.undo()
            XCTAssertFalse(fs.fileExists(atPath: one.path))
            XCTAssertFalse(fs.fileExists(atPath: two.path))
            _ = try await ops.redo()
            try verify(one, first, metadata: "RoveFirst")
            try verify(two, second, metadata: "RoveSecond")
            let repeated = try await ops.run(.copy([a], remote))
            XCTAssertEqual(repeated.map(\.lastPathComponent), ["Žuti zvuk 01 copy 2.wav"])
            try verify(one, first, metadata: "RoveFirst")
            try verify(remote.appendingPathComponent("Žuti zvuk 01 copy 2.wav"), first, metadata: "RoveFirst")
            let names = try fs.contentsOfDirectory(atPath: remote.path)
            XCTAssertFalse(names.contains { $0.contains(".rove-") }, "Orphaned staging file or AppleDouble metadata")
        }
    }

    func testMoveAnAlbumToAnotherVolumeUndoAndRedo() async throws {
        try await exercise { local, remote, ops in
            let album = local.appendingPathComponent("Singles", isDirectory: true)
            let external = remote.appendingPathComponent("Singles", isDirectory: true)
            try fs.createDirectory(at: album, withIntermediateDirectories: false)
            let bytes = wave(14)
            let name = "Disc A.wav"
            try write(bytes, to: album.appendingPathComponent(name), metadata: "RoveSample")
            _ = try await ops.run(.move([album], remote))
            try verify(external.appendingPathComponent(name), bytes, metadata: "RoveSample")
            XCTAssertFalse(fs.fileExists(atPath: album.path))
            _ = try await ops.undo()
            try verify(album.appendingPathComponent(name), bytes, metadata: "RoveSample")
            XCTAssertFalse(fs.fileExists(atPath: external.path))
            _ = try await ops.redo()
            try verify(external.appendingPathComponent(name), bytes, metadata: "RoveSample")
            XCTAssertFalse(fs.fileExists(atPath: album.path))
        }
    }

    func testNestedEditAtTheTrashBoundaryRestoresTheUpdatedAlbum() async throws {
        try await exercise { local, remote, _ in
            let album = local.appendingPathComponent("Mix", isDirectory: true)
            let disc = album.appendingPathComponent("Disc", isDirectory: true)
            try fs.createDirectory(at: disc, withIntermediateDirectories: true)
            let track = disc.appendingPathComponent("Song.wav")
            let edited = wave(62) + Data([1, 2, 3])
            try write(wave(61), to: track)
            let ops = FileOperations { url in
                guard let root = [local, remote].first(where: { url.path.hasPrefix($0.path + "/") }) else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                // A recorder finishes writing inside a subfolder after the last
                // source check. This leaves the album root's metadata unchanged.
                if url.path == album.path { try edited.write(to: track) }
                let saved = root.appendingPathComponent("Undo-\(UUID().uuidString)")
                try FileManager.default.moveItem(at: url, to: saved)
                return saved
            }
            do {
                _ = try await ops.run(.move([album], remote))
                XCTFail("An older copy cannot replace the updated album")
            } catch {
                XCTAssertFalse(error.localizedDescription.contains("could not be reversed"))
            }
            XCTAssertEqual(try Data(contentsOf: track), edited)
            XCTAssertFalse(fs.fileExists(atPath: remote.appendingPathComponent("Mix").path))
            let undo = await ops.undoTitle
            XCTAssertNil(undo)
        }
    }

    func testRestoreConflictKeepsBothRecordingsAndTheNewSourceFile() async throws {
        try await exercise { local, remote, _ in
            let source = local.appendingPathComponent("Live.wav")
            let destination = remote.appendingPathComponent("Live.wav")
            let saved = local.appendingPathComponent("InTrash.wav")
            let recorded = wave(14)
            let final = wave(15) + Data([5, 6])
            let next = wave(16)
            try write(recorded, to: source)
            let ops = FileOperations { url in
                guard url.path == source.path else {
                    XCTFail("Do not remove the copy after restoring the source failed")
                    throw CocoaError(.fileWriteNoPermission)
                }
                try final.write(to: url)
                try FileManager.default.moveItem(at: url, to: saved)
                try next.write(to: source, options: .withoutOverwriting)
                return saved
            }
            do {
                _ = try await ops.run(.move([source], remote))
                XCTFail("A different recording must abort the move")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains("could not be reversed"))
            }
            XCTAssertEqual(try Data(contentsOf: source), next)
            XCTAssertEqual(try Data(contentsOf: destination), recorded)
            XCTAssertEqual(try Data(contentsOf: saved), final)
            let undo = await ops.undoTitle
            XCTAssertNil(undo)
        }
    }

    func testChangedDestinationDuringMoveKeepsBothOriginalAndNewContents() async throws {
        try await exercise { local, remote, ops in
            let album = local.appendingPathComponent("Mixes", isDirectory: true)
            let external = remote.appendingPathComponent("Mixes", isDirectory: true)
            try fs.createDirectory(at: album, withIntermediateDirectories: false)
            let track = album.appendingPathComponent("Original.wav")
            let copy = external.appendingPathComponent("Original.wav")
            let bytes = wave(44)
            let replacement = wave(45) + Data([11, 12])
            try write(bytes, to: track)
            do {
                _ = try await ops.run(.move([album], remote)) { status in
                    guard status.checkingCopy else { return }
                    // Change an existing track, keeping the parent folder and name.
                    do { try replacement.write(to: copy) } catch { XCTFail("Could not simulate an edit: \(error)") }
                }
                XCTFail("A changed destination must abort the move")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains("could not be reversed"))
            }
            XCTAssertEqual(try Data(contentsOf: track), bytes)
            XCTAssertEqual(try Data(contentsOf: copy), replacement)
            let undo = await ops.undoTitle
            XCTAssertNil(undo)
        }
    }

    func testDetachedDestinationDuringMoveLeavesTheOriginal() async throws {
        try await exercise { local, remote, ops in
            let folder = local.appendingPathComponent("Lossless", isDirectory: true)
            let destination = remote.appendingPathComponent("Lossless", isDirectory: true)
            let unavailable = remote.appendingPathComponent("Offline", isDirectory: true)
            try fs.createDirectory(at: folder, withIntermediateDirectories: false)
            let song = folder.appendingPathComponent("Track.wav")
            let bytes = wave(22)
            try write(bytes, to: song)
            do {
                _ = try await ops.run(.move([folder], remote)) { status in
                    guard status.checkingCopy else { return }
                    // Simulate losing the destination path without disconnecting a real device.
                    do { try FileManager.default.moveItem(at: destination, to: unavailable) } catch {
                        XCTFail("Could not simulate an unavailable path: \(error)")
                    }
                }
                XCTFail("An unavailable destination must abort the move")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains("could not be reversed"))
            }
            XCTAssertEqual(try Data(contentsOf: song), bytes)
            XCTAssertEqual(try Data(contentsOf: unavailable.appendingPathComponent("Track.wav")), bytes)
            let undo = await ops.undoTitle
            XCTAssertNil(undo)
        }
    }

    func testCompetingWritersNeverReplaceAnotherCopyOrLoseATrack() async throws {
        try await exercise { local, remote, _ in
            var inputs: [URL] = []
            for n in 0..<8 {
                let folder = local.appendingPathComponent("Source\(n)")
                try fs.createDirectory(at: folder, withIntermediateDirectories: false)
                let file = folder.appendingPathComponent("Collision.wav")
                try write(wave(UInt8(n)), to: file)
                inputs.append(file)
            }
            // Separate FileOperations actors simulate independent browser windows.
            // An automatically named copy must succeed even if another window
            // wins its first name. Each result must own a unique destination.
            var successes = Set<String>()
            try await withThrowingTaskGroup(of: (Int, URL?).self) { group in
                for (n, input) in inputs.enumerated() {
                    group.addTask {
                        let ops = FileOperations { _ in throw CocoaError(.fileWriteNoPermission) }
                        return (n, try await ops.run(.copy([input], remote)).first)
                    }
                }
                for try await (n, target) in group {
                    if let target {
                        XCTAssertTrue(successes.insert(target.path).inserted)
                        try verify(target, wave(UInt8(n)))
                    }
                }
            }
            XCTAssertEqual(successes.count, inputs.count)
            let visible = try fs.contentsOfDirectory(
                at: remote, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            XCTAssertEqual(Set(visible.map(\.path)), successes)
            for (n, input) in inputs.enumerated() { try verify(input, wave(UInt8(n))) }
            XCTAssertFalse(try fs.contentsOfDirectory(atPath: remote.path).contains { $0.contains(".rove-") })
        }
    }

    func testAlbumRoundTrip() async throws {
        try await exercise { local, remote, ops in
            let album = local.appendingPathComponent("Album", isDirectory: true)
            let track = album.appendingPathComponent("Disc 1/Mix.wav")
            let bytes = wave(5)
            try fs.createDirectory(at: track.deletingLastPathComponent(), withIntermediateDirectories: true)
            try write(bytes, to: track, metadata: "RoveAlbum")
            defer { XCTAssertNoThrow(try verify(track, bytes, metadata: "RoveAlbum")) }
            _ = try await ops.run(.copy([album], remote))
            let external = remote.appendingPathComponent("Album", isDirectory: true)
            try verify(external.appendingPathComponent("Disc 1/Mix.wav"), bytes, metadata: "RoveAlbum")
            _ = try await ops.run(.copy([external], local))
            try verify(local.appendingPathComponent("Album copy/Disc 1/Mix.wav"), bytes, metadata: "RoveAlbum")
        }
    }
}
