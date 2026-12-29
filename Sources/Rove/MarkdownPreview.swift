import Foundation

/// A size- and appearance-independent rendering plan. Keep it with the bounded
/// source snapshot so switching modes and zooming never read or parse the file.
struct MarkdownPreview: Sendable {
    enum Block: Hashable, Sendable {
        case paragraph
        case heading(Int)
        case code, divider, tableHeader, tableRow
    }

    struct Style: Hashable, Sendable {
        var block = Block.paragraph
        var listDepth = 0
        var continuation = false
        var quoted = false
        var inline: InlinePresentationIntent = []
        var link = false
        var image = false
    }

    struct Span: Sendable {
        var range: NSRange
        let style: Style
    }

    private(set) var text = ""
    private(set) var spans = [Span]()
    var cost: Int { text.utf8.count * 2 + spans.capacity * MemoryLayout<Span>.stride }

    private static let runLimit = 2400

    // The source is already clipped by ReadableText. Also guard against a tiny
    // document expanding into a very wide table or thousands of inline runs
    // inside Foundation, where a superseded preview cannot yet be cancelled.
    private static func parse(_ source: String) -> AttributedString? {
        guard !source.isEmpty, !Task.isCancelled else { return nil }
        var delimiters = 0
        var containers = 0
        var previous: Unicode.Scalar = "\n"
        for scalar in source.unicodeScalars {
            defer { previous = scalar }
            switch scalar {
            case "\n", "\r":
                containers = 0
                continue
            case " ", "\t":
                // A single line of repeated list prefixes can nest hundreds of items.
                guard previous == "-" || previous == "+" || previous == "*" || previous == "." || previous == ")"
                else { continue }
                fallthrough
            case "|", ">":
                containers += 1
                guard containers <= 64 else { return nil }
            case "*", "_", "`", "~", "[", "<": break
            default: continue
            }
            delimiters += 1
            guard delimiters <= runLimit * 2 else { return nil }
        }
        return autoreleasepool {
            try? AttributedString(
                markdown: source,
                options: .init(allowsExtendedAttributes: false, interpretedSyntax: .full, failurePolicy: .throwError))
        }
    }

    init?(_ source: String) {
        guard let parsed = Self.parse(source), !Task.isCancelled, parsed.runs.count <= Self.runLimit else { return nil }
        spans.reserveCapacity(parsed.runs.count)

        // Foundation supplies block identities but concatenates adjacent blocks
        // without separators. Restore them before assigning UTF-16 text ranges.
        var previousBlock: Int?
        var previousColumn = 0
        var markedItems = Set<Int>()
        var continuation = false
        var length = 0
        for run in parsed.runs {
            guard !Task.isCancelled else { return nil }
            let components = run.presentationIntent?.components ?? []
            guard components.count <= 32 else { return nil }
            var block = components.first?.identity
            var column: Int?
            var item: Int?
            var ordinal = 0
            var ordered = false
            var style = Style()
            for component in components {
                switch component.kind {
                case .header(let level): style.block = .heading(level)
                case .codeBlock: style.block = .code
                case .thematicBreak: style.block = .divider
                case .blockQuote: style.quoted = true
                case .listItem(let number):
                    style.listDepth += 1
                    if item == nil {
                        item = component.identity
                        ordinal = number
                    }
                case .orderedList: if style.listDepth == 1 { ordered = true }
                case .tableCell(let index): column = index
                case .tableHeaderRow:
                    style.block = .tableHeader
                    block = component.identity
                case .tableRow:
                    style.block = .tableRow
                    block = component.identity
                default: break
                }
            }

            // Only project visual traits into the preview. Neither URLs nor
            // attachments nor any HTML are handed to an active renderer.
            style.inline = run.inlinePresentationIntent ?? []
            style.link = run.link != nil
            style.image = run.imageURL != nil
            var value = ""
            value.unicodeScalars.append(contentsOf: parsed[run.range].unicodeScalars)
            if style.inline.contains(.blockHTML) { style.block = .code }
            if style.image { value = value.replacingOccurrences(of: "\u{fffc}", with: "Image") }
            if style.block == .code && value.last == "\n" { value.removeLast() }

            let newBlock = previousBlock != block
            if newBlock {
                if !spans.isEmpty {
                    text.append("\n")
                    spans[spans.count - 1].range.length += 1
                    length += 1
                }
                previousColumn = 0
                previousBlock = block
                continuation = false
            }
            if newBlock, let item {
                if markedItems.insert(item).inserted {
                    var marker = ordered ? "\(ordinal)." : "•"
                    if !ordered, style.block == .paragraph, style.inline.isEmpty, !style.link, !style.image {
                        switch value.prefix(4) {
                        case "[ ]", "[ ] ": marker = "☐"
                        case "[x]", "[X]", "[x] ", "[X] ": marker = "☑"
                        default: break
                        }
                        if marker != "•" { value = String(value.dropFirst(4)) }
                    }
                    value = marker + "\t" + value
                } else {
                    continuation = true
                }
            }
            style.continuation = continuation
            if let column {
                guard column < 32 else { return nil }
                value = String(repeating: "\t", count: max(0, column - previousColumn)) + value
                previousColumn = column
            }
            guard !value.isEmpty else { continue }
            let count = value.utf16.count
            let range = NSRange(location: length, length: count)
            spans.append(Span(range: range, style: style))
            length += count
            text += value
        }
        guard !text.isEmpty else { return nil }
    }
}
