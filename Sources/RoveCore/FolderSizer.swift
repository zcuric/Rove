import CRove
import Foundation

/// Logical bytes of regular file paths. Hard links count per path. Symlinks
/// and special files contribute nothing. A skipped item can be a whole tree.
public struct FolderSize: Sendable {
    public let bytes: Int64
    public let files: Int
    public let skipped: Int

    public init(bytes: Int64, files: Int, skipped: Int) {
        self.bytes = bytes
        self.files = files
        self.skipped = skipped
    }

    fileprivate init(_ value: RoveSizeStats) {
        self.init(bytes: value.bytes, files: Int(value.files), skipped: Int(value.skipped))
    }
}

public enum FolderSizer {
    /// Call from a cancellable background task. The first progress report
    /// covers direct files, then the running subtotal is throttled to ~8 Hz.
    public static func measure(_ root: URL, progress: @escaping @Sendable (FolderSize) -> Void) throws -> FolderSize {
        try measure(root, reusing: [:], progress: progress)
    }

    static func measure(
        _ root: URL, reusing cache: [String: FolderSize],
        progress: @escaping @Sendable (FolderSize) -> Void
    ) throws -> FolderSize {
        try Task.checkCancellation()
        let receiver = Receiver(progress, root: root.path, cache: cache)
        var totals = RoveSizeStats()
        // The C walk and callbacks are synchronous and never retain the receiver.
        let result = withExtendedLifetime(receiver) {
            rove_measure(
                root.path, &totals,
                { context, totals, directComplete in
                    guard !Task.isCancelled, let context else { return false }
                    let receiver = Unmanaged<Receiver>.fromOpaque(context).takeUnretainedValue()
                    receiver.report(totals, directComplete: directComplete)
                    return !Task.isCancelled
                }, cache.isEmpty ? nil : Self.reuse, Unmanaged.passUnretained(receiver).toOpaque())
        }
        try Task.checkCancellation()
        guard result == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(result), userInfo: [NSFilePathErrorKey: root.path])
        }
        return FolderSize(totals)
    }

    private static let reuse: RoveSizeReuse = { context, name, output in
        guard let context, let name, let output else { return false }
        let source = Unmanaged<Receiver>.fromOpaque(context).takeUnretainedValue()
        guard let hit = source.cache[source.prefix + String(cString: name)] else { return false }
        output.pointee = RoveSizeStats(bytes: hit.bytes, files: Int64(hit.files), skipped: Int64(hit.skipped))
        return true
    }

    private final class Receiver {
        let deliver: @Sendable (FolderSize) -> Void
        let cache: [String: FolderSize]
        let prefix: String
        var next: ContinuousClock.Instant?

        init(_ deliver: @escaping @Sendable (FolderSize) -> Void, root: String, cache: [String: FolderSize]) {
            self.deliver = deliver
            self.cache = cache
            self.prefix = root == "/" ? "/" : root + "/"
        }

        func report(_ value: RoveSizeStats, directComplete: Bool) {
            if !directComplete {
                guard let next, ContinuousClock.now >= next else { return }
            }
            deliver(FolderSize(value))
            next = .now.advanced(by: .milliseconds(120))
        }
    }
}
