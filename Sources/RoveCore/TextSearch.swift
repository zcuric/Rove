import Darwin
import Foundation

/// A sparse, in-memory result cache tied to a single directory cursor.
/// Extending a phrase only needs to revisit hits and untested files. Keep
/// a short excerpt for the first results, never a copy of the full document.
final class TextSearch {
    static let byteLimit: Int64 = 8 * 1024 * 1024
    private enum State: UInt8 { case unknown, miss, hit, skipped }
    private var states = [State]()
    private var terms = [String]()
    private(set) var excerpts = [UInt32: String]()

    func prepare(_ next: [String]) {
        guard terms != next else { return }
        let narrower = !terms.isEmpty && terms.allSatisfy { old in next.contains { $0.contains(old) } }
        if narrower {
            for i in states.indices where states[i] == .hit { states[i] = .unknown }
        } else {
            states.removeAll(keepingCapacity: true)
        }
        terms = next
        excerpts.removeAll(keepingCapacity: true)
    }

    func matches(_ row: UInt32, query: SearchQuery, entry: () -> Entry) -> Bool {
        let i = Int(row)
        if i >= states.count { states.append(contentsOf: repeatElement(.unknown, count: i + 1 - states.count)) }
        if states[i] == .unknown {
            let item = entry()
            guard !item.isLink, !item.needsTotal else {
                states[i] = .miss
                return false
            }
            guard !Task.isCancelled else { return false }
            if item.size == 0 {
                states[i] = .miss
            } else if !item.dataless, item.size <= Self.byteLimit, let body = Self.text(item) {
                guard !Task.isCancelled else { return false }
                if let snippet = excerpt(in: body, save: excerpts.count < 768) {
                    states[i] = .hit
                    if !snippet.isEmpty { excerpts[row] = snippet }
                } else {
                    states[i] = .miss
                }
            } else {
                if Task.isCancelled { return false }
                states[i] = .skipped
            }
        }
        if states[i] == .skipped { query.skipped += 1 }
        return states[i] == .hit
    }

    private func excerpt(in body: String, save: Bool) -> String? {
        var start: String.Index?
        for term in terms {
            guard let match = body.range(of: term, options: [.caseInsensitive]) else { return nil }
            if start == nil { start = match.lowerBound }
        }
        guard save, let start else { return "" }
        let prefix = body.index(start, offsetBy: -34, limitedBy: body.startIndex) ?? body.startIndex
        let end = body.index(start, offsetBy: 102, limitedBy: body.endIndex) ?? body.endIndex
        return body[prefix..<end].split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Check the kind before opening and again on the descriptor. A symlink,
    /// pipe, device or cloud placeholder must never be treated as a text file.
    private static func text(_ item: Entry) -> String? {
        var info = stat()
        func eligible(_ value: stat) -> Bool {
            value.st_mode & S_IFMT == S_IFREG && value.st_size > 0 && value.st_size <= byteLimit
                && value.st_flags & UInt32(SF_DATALESS) == 0
        }
        guard lstat(item.id, &info) == 0, eligible(info) else { return nil }
        let fd = open(item.id, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard fstat(fd, &info) == 0, eligible(info) else { return nil }
        let count = Int(info.st_size)
        var data = Data(count: count)
        let complete = data.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            var offset = 0
            while offset < count {
                if Task.isCancelled { return false }
                let destination = base.advanced(by: offset)
                let n = read(fd, destination, min(65536, count - offset))
                if n == -1, errno == EINTR { continue }
                guard n > 0, memchr(destination, 0, n) == nil else { return false }
                offset += n
            }
            return true
        }
        return complete ? String(data: data, encoding: .utf8) : nil
    }
}
