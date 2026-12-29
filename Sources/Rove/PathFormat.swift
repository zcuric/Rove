import Foundation

enum PathFormat {
    case absolute
    case relative(URL)
    case shell

    static func shellWord(_ word: String) -> String {
        "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    func text(_ urls: [URL]) -> String {
        switch self {
        case .absolute: return urls.map(\.path).joined(separator: "\n")
        case .shell: return urls.map { Self.shellWord($0.path) }.joined(separator: " ")
        case .relative(let base):
            let prefix = base.path == "/" ? "/" : base.path + "/"
            return urls.map { url in
                let path = url.path
                guard path.hasPrefix(prefix) else { return path == base.path ? "." : path }
                return String(path.dropFirst(prefix.count))
            }.joined(separator: "\n")
        }
    }
}
