import Foundation

/// A short-lived inverted index of commands, aliases, open tabs and pinned paths.
/// Only candidates containing the first query character enter the scorer.
public struct PaletteIndex: Sendable {
    private struct Key: Sendable {
        var letters = [Unicode.Scalar]()
        var boundaries = Set<Int>()
        init(_ text: String) {
            var boundary = true
            for scalar in text.folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: nil
            ).unicodeScalars {
                if CharacterSet.whitespacesAndNewlines.contains(scalar) || "_-/.".unicodeScalars.contains(scalar) {
                    boundary = true
                    continue
                }
                if boundary { boundaries.insert(letters.count) }
                boundary = false
                letters.append(scalar)
            }
        }

        func score(_ query: [Unicode.Scalar]) -> Int? {
            guard query.count <= letters.count else { return nil }
            if letters == query { return 2000 }
            if letters.starts(with: query) { return 1600 - min(letters.count, 100) }
            var value = 0
            var index = 0
            var previous = -2
            for c in query {
                guard let found = letters[index...].firstIndex(of: c) else { return nil }
                value += boundaries.contains(found) ? 58 : 0
                value += previous + 1 == found ? 40 : max(-20, previous - found)
                previous = found
                index = found + 1
            }
            return min(1300, value) - min(letters.count, 120)
        }
    }

    private var keys: [(Key, Key?)] = []
    private var postings: [Unicode.Scalar: [Int]] = [:]

    public init(_ labels: [(String, String)]) {
        for (i, label) in labels.enumerated() {
            let name = Key(label.0)
            let alias = label.1.isEmpty ? nil : Key(label.1)
            keys.append((name, alias))
            for letter in Set(name.letters + (alias?.letters ?? [])) { postings[letter, default: []].append(i) }
        }
    }

    public func matches(_ text: String) -> [Int] {
        let query = Key(text).letters
        guard let start = query.first else { return Array(keys.indices) }
        var result = [(index: Int, score: Int)]()
        for i in postings[start] ?? [] {
            let (name, aliases) = keys[i]
            let a = name.score(query)
            let b = aliases?.score(query).map { $0 - 120 }
            if let value = [a, b].compactMap({ $0 }).max() { result.append((i, value)) }
        }
        result.sort { $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score }
        return result.map(\.index)
    }
}
