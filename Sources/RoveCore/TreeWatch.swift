import CoreServices
import Foundation

/// Watches a single subtree, including writes that don't change its directory mtime.
/// Events are batched by macOS and delivered on the main queue.
@MainActor public final class TreeWatch {
    private static let setup = DispatchQueue(label: "local.rove.desktop.events", qos: .userInitiated)
    private var stream: Stream?
    public private(set) var isValid = true

    public convenience init?(_ root: URL, callback: @escaping @MainActor ([String]?) -> Void) {
        self.init(root, queue: Self.setup, callback: callback)
    }

    init?(_ root: URL, queue: DispatchQueue, callback: @escaping @MainActor ([String]?) -> Void) {
        // Capture the cursor before the caller can start scanning. Starting
        // a stream can wait on fseventsd, especially during a large import.
        // Asking for events since this cursor covers edits during that wait.
        let since = FSEventsGetCurrentEventId()
        guard since != 0, since != kFSEventStreamEventIdSinceNow else { return nil }
        let target = Target { [weak self] paths in
            guard self?.isValid == true else { return }
            callback(paths)
        }
        queue.async { [weak self] in
            guard self != nil else { return }
            let started = Stream(root, since: since, target: target)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.stream = started
                if started == nil {
                    self.isValid = false
                    callback(nil)
                }
            }
        }
    }

    private final class Target: Sendable {
        let callback: @MainActor @Sendable ([String]?) -> Void
        init(_ callback: @escaping @MainActor @Sendable ([String]?) -> Void) { self.callback = callback }
    }

    // Only the immutable handle crosses queues. The C callback owns its
    // target independently and delivers changes on the main queue.
    private final class Stream: @unchecked Sendable {
        private let stream: FSEventStreamRef

        init?(_ root: URL, since: FSEventStreamEventId, target: Target) {
            var context = FSEventStreamContext(
                version: 0,
                info: Unmanaged.passUnretained(target).toOpaque(),
                retain: { raw in
                    guard let raw else { return nil }
                    _ = Unmanaged<Target>.fromOpaque(raw).retain()
                    return raw
                },
                release: { raw in
                    if let raw { Unmanaged<Target>.fromOpaque(raw).release() }
                }, copyDescription: nil)
            let flags =
                kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagWatchRoot
                | kFSEventStreamCreateFlagNoDefer
            let handler: FSEventStreamCallback = { _, info, count, raw, flags, _ in
                guard let info else { return }
                let target = Unmanaged<Target>.fromOpaque(info).takeUnretainedValue()
                let uncertain = UInt32(
                    kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged
                        | kFSEventStreamEventFlagMount | kFSEventStreamEventFlagUnmount
                        | kFSEventStreamEventFlagEventIdsWrapped)
                // End-of-history is a marker, not a change to the directory.
                let marker = UInt32(kFSEventStreamEventFlagHistoryDone)
                guard (0..<count).contains(where: { flags[$0] & marker == 0 }) else { return }
                let reset = (0..<count).contains { flags[$0] & uncertain != 0 }
                let paths = reset ? nil : unsafeBitCast(raw, to: NSArray.self) as? [String]
                MainActor.assumeIsolated { target.callback(paths) }
            }
            let created = withExtendedLifetime(target) {
                FSEventStreamCreate(
                    nil, handler, &context, [root.path] as CFArray,
                    since, 0.22, UInt32(flags))
            }
            guard let created else { return nil }
            FSEventStreamSetDispatchQueue(created, .main)
            guard FSEventStreamStart(created) else {
                FSEventStreamInvalidate(created)
                FSEventStreamRelease(created)
                return nil
            }
            stream = created
        }
        deinit {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
