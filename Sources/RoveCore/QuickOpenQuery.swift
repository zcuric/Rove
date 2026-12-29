import CRove
import Foundation

/// Quick Open searches names and relative paths only. Typing a content or tag
/// filter here never starts a read of individual files.
public struct QuickOpenQuery: Sendable, Equatable {
    public let text: String
    public var includesPath: Bool { terms.contains { $0.value.contains("/") } }
    public var isEmpty: Bool { terms.isEmpty }

    struct Term: Sendable, Equatable {
        let value: String
        let kind: RoveTerm
        let inverted: Bool
    }
    let terms: [Term]

    public init(_ text: String) {
        self.text = text
        var words = [Term]()
        var word = ""
        var escaped = false
        var quoted = false
        var literal = false
        var inverted = false
        func flush() {
            defer {
                word.removeAll(keepingCapacity: true)
                literal = false
                inverted = false
            }
            guard !word.isEmpty else { return }
            var part = word[...]
            let kind: RoveTerm
            if literal {
                kind = RoveLiteral
            } else if part.first == "'" {
                part.removeFirst()
                kind = inverted ? RoveFuzzy : RoveLiteral
            } else {
                let prefix = part.first == "^"
                if prefix { part.removeFirst() }
                let suffix = part.last == "$"
                if suffix { part.removeLast() }
                if prefix {
                    kind = suffix ? RoveExact : RovePrefix
                } else if suffix {
                    kind = RoveSuffix
                } else {
                    kind = inverted ? RoveLiteral : RoveFuzzy
                }
            }
            if !part.isEmpty { words.append(Term(value: String(part), kind: kind, inverted: inverted)) }
        }
        for c in text {
            if escaped {
                word.append(c)
                literal = true
                escaped = false
            } else if c == "\\" {
                escaped = true
            } else if c == "\"" {
                quoted.toggle()
                literal = true
            } else if c == "!" && word.isEmpty && !inverted && !literal {
                inverted = true
            } else if c.isWhitespace && !quoted {
                flush()
            } else if c != "\0" {
                word.append(c)
            }
        }
        if escaped { word.append("\\") }
        flush()
        terms = words
    }

    /// Only visible cells request highlights. Resolve ranges in the original
    /// strings so Unicode folding can't put an attribute inside a grapheme.
    public func highlights(name: String, folder: String) -> (name: [NSRange], folder: [NSRange]) {
        let path = folder.isEmpty ? name : folder + "/" + name
        let start = folder.isEmpty ? 0 : folder.utf16.count + 1
        var title = [NSRange]()
        var directory = [NSRange]()
        for term in terms where !term.inverted {
            if term.kind == RoveFuzzy || term.kind == RoveLiteral, let found = term.positions(in: name) {
                title.append(contentsOf: found)
                continue
            }
            guard let found = term.positions(in: path) else { continue }
            for range in found {
                let left = NSIntersectionRange(range, NSRange(location: 0, length: max(0, start - 1)))
                let right = NSIntersectionRange(range, NSRange(location: start, length: name.utf16.count))
                if left.length > 0 { directory.append(left) }
                if right.length > 0 { title.append(NSRange(location: right.location - start, length: right.length)) }
            }
        }
        return (title, directory)
    }
}

extension QuickOpenQuery.Term {
    fileprivate func positions(in text: String) -> [NSRange]? {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        let search = kind == RoveSuffix ? options.union(.backwards) : options
        func highlight(_ range: Range<String.Index>) -> NSRange {
            let span = NSRange(range, in: text)
            guard text.utf8.count != text.utf16.count else { return span }
            return (text as NSString).rangeOfComposedCharacterSequences(for: span)
        }
        if let match = text.range(of: value, options: search) {
            return [highlight(match)]
        }
        // Swift's localized search may reject a component inside an emoji
        // sequence. The index matches UTF-8 scalars, so try its literal form.
        if !value.utf8.allSatisfy({ $0 < 128 }),
            let match = text.range(of: value, options: kind == RoveSuffix ? [.literal, .backwards] : .literal)
        {
            return [highlight(match)]
        }
        guard kind == RoveFuzzy else { return nil }

        func find(initials: Bool) -> [NSRange]? {
            var ranges = [NSRange]()
            var next = text.startIndex
            for letter in value {
                var found = false
                while next < text.endIndex,
                    let range = text.range(of: String(letter), options: options, range: next..<text.endIndex),
                    range.upperBound > next
                {
                    next = range.upperBound
                    if initials, range.lowerBound != text.startIndex {
                        let previous = text[text.index(before: range.lowerBound)]
                        let camel = previous.isLowercase && text[range.lowerBound].isUppercase
                        if !camel && !" -_.([+/".contains(previous) { continue }
                    }
                    ranges.append(highlight(range))
                    found = true
                    break
                }
                if !found { return nil }
            }
            return ranges
        }

        if value.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }),
            let starts = find(initials: true)
        {
            return starts
        }
        return find(initials: false)
    }
}
