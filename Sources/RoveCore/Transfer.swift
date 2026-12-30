import CRove
import Foundation

/// Counts refer to user-selected items. A recursive copy can also report
/// completed files without walking a tree just to estimate the remaining time.
public struct TransferProgress: Sendable, Equatable {
    public let name: String
    public let position: Int
    public let total: Int
    public let nestedFiles: UInt64
    public let bytes: Int64
    public let checkingCopy: Bool
}

extension FileAction {
    public var isTransfer: Bool {
        switch self {
        case .copy, .move, .group, .duplicate: true
        default: false
        }
    }
}

/// Accessed only by the file operation actor and its synchronous copyfile callback.
final class TransferMeter {
    private let send: (@Sendable (TransferProgress) -> Void)?
    private var name = ""
    private var current = 0
    private var total = 0
    private var nextUpdate: UInt64 = 0
    private var recursive = false

    init(_ send: (@Sendable (TransferProgress) -> Void)?) { self.send = send }

    func begin(_ source: URL, index: Int, count: Int) throws {
        try Task.checkCancellation()
        guard send != nil else { return }
        name = source.lastPathComponent
        current = index + 1
        total = count
        report(0, 0)
        try Task.checkCancellation()
    }

    func checkingCopy() {
        // A large folder may take a while to validate after the last byte.
        // Keep the 60 ms throttle for batches of small folders.
        if total == 1 { nextUpdate = 0 }
        report(0, 0, checking: true)
    }

    private func report(_ files: UInt64, _ bytes: Int64, checking: Bool = false) {
        guard let send else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        guard now >= nextUpdate else { return }
        nextUpdate = now + 60_000_000
        send(
            TransferProgress(
                name: name, position: current, total: total, nestedFiles: files, bytes: recursive ? 0 : bytes,
                checkingCopy: checking))
    }

    func copy(_ source: URL, to staging: URL, directory: Bool) throws {
        try Task.checkCancellation()
        recursive = directory
        let code = withExtendedLifetime(self) {
            rove_copy(
                source.path, staging.path, directory,
                { raw, files, copied in
                    guard let raw, !Task.isCancelled else { return false }
                    Unmanaged<TransferMeter>.fromOpaque(raw).takeUnretainedValue().report(files, copied)
                    return !Task.isCancelled
                }, Unmanaged.passUnretained(self).toOpaque())
        }
        try Task.checkCancellation()
        if code != 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: source.path])
        }
    }
}
