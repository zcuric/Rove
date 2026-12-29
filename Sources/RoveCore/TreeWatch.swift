import CoreServices
import Foundation

/// Watches a single subtree, including writes that don't change its directory mtime.
/// Events are batched by macOS and delivered on the main queue.
public final class TreeWatch {
    private final class Target {
        let callback: @MainActor ([String]?) -> Void
        init(_ callback: @escaping @MainActor ([String]?) -> Void) { self.callback = callback }
    }
    private let stream: FSEventStreamRef

    @MainActor public init?(_ root: URL, callback: @escaping @MainActor ([String]?) -> Void) {
        let target = Target(callback)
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
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot
            | kFSEventStreamCreateFlagNoDefer
        let handler: FSEventStreamCallback = { _, info, count, raw, flags, _ in
            guard let info else { return }
            let target = Unmanaged<Target>.fromOpaque(info).takeUnretainedValue()
            let uncertain = UInt32(
                kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged
                    | kFSEventStreamEventFlagMount | kFSEventStreamEventFlagUnmount
                    | kFSEventStreamEventFlagEventIdsWrapped)
            let reset = (0..<count).contains { flags[$0] & uncertain != 0 }
            let paths = reset ? nil : unsafeBitCast(raw, to: NSArray.self) as? [String]
            MainActor.assumeIsolated { target.callback(paths) }
        }
        let created = withExtendedLifetime(target) {
            FSEventStreamCreate(
                nil, handler, &context, [root.path] as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.22, UInt32(flags))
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
