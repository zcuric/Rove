import Foundation

/// A full 4K bitmap can take a third of the gallery budget. Keep the current
/// frame and its neighbors by evicting the least recently used frame first.
@MainActor final class PreviewCache<Value: AnyObject> {
    private final class Frame {
        let key: NSString
        let image: Value
        let bytes: Int
        weak var previous: Frame?
        var next: Frame?

        init(_ key: NSString, _ image: Value, _ bytes: Int) {
            self.key = key
            self.image = image
            self.bytes = bytes
        }
    }

    private var frames = [NSString: Frame]()
    private var newest: Frame?
    private var oldest: Frame?
    private(set) var bytesUsed = 0
    private let byteLimit: Int
    private let countLimit: Int

    init(byteLimit: Int, countLimit: Int = 1024) {
        self.byteLimit = byteLimit
        self.countLimit = countLimit
    }

    func object(forKey key: NSString) -> Value? {
        guard let frame = frames[key] else { return nil }
        if frame !== newest {
            detach(frame)
            promote(frame)
        }
        return frame.image
    }

    func setObject(_ value: Value, forKey key: NSString, cost: Int) {
        guard cost >= 0, cost <= byteLimit, countLimit > 0 else { return }
        if let prior = frames[key] { discard(prior) }
        while let tail = oldest, bytesUsed > byteLimit - cost || frames.count >= countLimit {
            discard(tail)
        }
        let frame = Frame(key, value, cost)
        frames[key] = frame
        bytesUsed += cost
        promote(frame)
    }

    func removeAllObjects() {
        newest = nil
        oldest = nil
        frames.removeAll()
        bytesUsed = 0
    }

    private func promote(_ frame: Frame) {
        frame.next = newest
        newest?.previous = frame
        newest = frame
        if oldest == nil { oldest = frame }
    }

    private func detach(_ frame: Frame) {
        if frame === newest { newest = frame.next }
        if frame === oldest { oldest = frame.previous }
        frame.previous?.next = frame.next
        frame.next?.previous = frame.previous
        frame.previous = nil
        frame.next = nil
    }

    private func discard(_ frame: Frame) {
        detach(frame)
        frames[frame.key] = nil
        bytesUsed -= frame.bytes
    }
}
