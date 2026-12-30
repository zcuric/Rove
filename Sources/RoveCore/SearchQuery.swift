import CRove
import Foundation

/// Retain quotes while the filter popover edits a query, including values
/// such as tag:"Design Review" or an explicitly quoted wildcard filename.
public enum SearchSyntax {
    /// Double quotation marks inside a quoted value. The splitter keeps
    /// adjacent quotes together so a tag can itself contain a quoted name.
    public static func quoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    public static func unquoted(_ value: String) -> String {
        guard value.hasPrefix("\"") else { return value }
        var body = value.dropFirst()
        if body.last == "\"" { body = body.dropLast() }
        return body.replacingOccurrences(of: "\"\"", with: "\"")
    }

    public static func split(_ text: String) -> [String] {
        var result = [String]()
        var token = ""
        var quoted = false
        for char in text {
            if char == "\"" { quoted.toggle() }
            if char.isWhitespace && !quoted {
                if !token.isEmpty {
                    result.append(token)
                    token.removeAll(keepingCapacity: true)
                }
            } else {
                token.append(char)
            }
        }
        if !token.isEmpty { result.append(token) }
        return result
    }
}

/// The Audio filter, Kind column and file artwork use the same extensions.
public enum AudioFormat: Sendable {
    case music, recording

    private static let extensions: [String: Self] = {
        let tracks = "aac alac ape flac m4a m4p mid midi mp2 mp3 mpc oga ogg opus tta wma"
        let recordings = "aif aifc aiff amr au bwf caf dss gsm m4b m4r mka mogg pcm ra snd vox wav wave"
        return Dictionary(
            uniqueKeysWithValues:
                tracks.split(separator: " ").map { (String($0), Self.music) }
                + recordings.split(separator: " ").map { (String($0), Self.recording) })
    }()
    static let filter = extensions.keys.sorted().joined(separator: ",")

    public static func identify(_ lowercaseExtension: String) -> Self? { extensions[lowercaseExtension] }
}

/// Parse once per keystroke. Invalid filters are ordinary filename terms, so a
/// user can still search for a colon in a name without escaping it.
final class SearchQuery {
    let handle: OpaquePointer
    private(set) var tags = [(name: String, excluding: Bool, any: Bool)]()
    private(set) var contents = [String]()
    var skipped = 0

    private static let types = [
        "image": "png,jpg,jpeg,jpe,gif,apng,heic,heif,tif,tiff,webp,svg,svgz,avif,bmp,ico,icns,raw,dng,cr2,nef,arw,psd",
        "audio": AudioFormat.filter,
        "video": "mp4,mov,mkv,m4v,avi,webm,mpeg,mpg,3gp,wmv,flv,ogv",
        "document":
            "pdf,md,markdown,txt,rtf,rtfd,doc,docx,ppt,pptx,xls,xlsx,csv,tsv,odt,odp,ods,pages,key,numbers,epub",
        "archive": "zip,tar,rar,7z,gz,tgz,bz2,xz,zst,dmg,iso,lz,lzma,tbz2",
    ]

    init(_ picker: QuickOpenQuery, limit: Int, recursive: Bool) throws {
        guard let query = rove_query_create(UInt32(limit), true, true, 0, .max, -.infinity, .infinity) else {
            throw POSIXError(.ENOMEM)
        }
        for term in picker.terms {
            // A plain term in the active directory can take the same short
            // path as the search bar, with no parent path construction.
            let added: Bool
            if !recursive, picker.terms.count == 1, term.kind == RoveFuzzy, !term.inverted {
                added = rove_query_add(query, RoveFuzzy, term.value)
            } else {
                added = rove_picker_add(query, term.kind, term.value, term.inverted)
            }
            if !added {
                rove_query_destroy(query)
                throw POSIXError(.ENOMEM)
            }
        }
        handle = query
    }

    init(_ raw: String, limit: Int) throws {
        var files = true
        var directories = true
        var minimum: Int64 = 0
        var maximum = Int64.max
        let now = Date().timeIntervalSince1970
        var after = -Double.infinity
        var before = Double.infinity
        var terms = [(RoveTerm, String)]()
        var dates = [(RoveDateField, Double, Double)]()
        for word in SearchSyntax.split(raw) {
            let quoted = word.hasPrefix("\"")
            let negative = word.hasPrefix("-") && word.count > 1
            let text = (negative ? String(word.dropFirst()) : word).replacingOccurrences(of: "\"", with: "")
            guard !text.isEmpty else { continue }
            let lower = text.lowercased()
            if !quoted && !negative && lower.hasPrefix("text:") && lower.count > 5 {
                directories = false
                contents.append(SearchSyntax.unquoted(String(word.dropFirst(5))).lowercased())
                continue
            }
            if !quoted && !word.hasPrefix("-\"") && lower.hasPrefix("tag:") {
                let expression = String(word.dropFirst(negative ? 5 : 4))
                let value = SearchSyntax.unquoted(expression)
                if !value.isEmpty {
                    tags.append((FinderTag.key(value), negative, expression == "*"))
                    continue
                }
            }
            if !quoted && lower.hasPrefix("ext:") {
                let extensions = lower.dropFirst(4).split(separator: ",").map {
                    $0.hasPrefix(".") ? String($0.dropFirst()) : String($0)
                }.filter { !$0.isEmpty }
                if !extensions.isEmpty {
                    if !negative { directories = false }
                    terms.append((negative ? RoveExcludeExtension : RoveExtension, extensions.joined(separator: ",")))
                    continue
                }
            }
            if !quoted && !word.hasPrefix("-\"") && (text.contains("*") || text.contains("?")) {
                terms.append((negative ? RoveExcludeGlob : RoveGlob, text))
                continue
            }
            if negative {
                terms.append((RoveExclude, text))
                continue
            }
            if !quoted && lower.hasPrefix("kind:") {
                let kind = String(lower.dropFirst(5))
                if kind == "folder" {
                    files = false
                    continue
                }
                if kind == "file" {
                    directories = false
                    continue
                }
                if let extensions = Self.types[kind] {
                    directories = false
                    terms.append((RoveExtension, extensions))
                    continue
                }
            }
            if !quoted && (lower.hasPrefix("size:>") || lower.hasPrefix("size:<")),
                let bytes = Self.bytes(lower.dropFirst(6))
            {
                directories = false
                if lower.hasPrefix("size:>") {
                    minimum = max(minimum, Int64(bytes.rounded(.down)) + 1)
                } else {
                    maximum = min(maximum, Int64(bytes.rounded(.up)) - 1)
                }
                continue
            }
            if !quoted && (lower.hasPrefix("modified:>") || lower.hasPrefix("modified:<")),
                let age = Self.seconds(lower.dropFirst(10))
            {
                if lower.hasPrefix("modified:<") {
                    after = max(after, now - age)
                } else {
                    before = min(before, now - age)
                }
                continue
            }
            if !quoted, let colon = lower.firstIndex(of: ":") {
                let key = lower[..<colon]
                let tail = lower[lower.index(after: colon)...]
                if let op = tail.first, op == "<" || op == ">", let age = Self.seconds(tail.dropFirst()) {
                    let field: RoveDateField?
                    switch key {
                    case "created": field = RoveCreated
                    case "accessed": field = RoveAccessed
                    case "added": field = RoveAdded
                    default: field = nil
                    }
                    if let field {
                        dates.append((field, op == "<" ? now - age : -.infinity, op == ">" ? now - age : .infinity))
                        continue
                    }
                }
            }
            terms.append((quoted ? RoveLiteral : RoveFuzzy, text))
        }
        guard let query = rove_query_create(UInt32(limit), files, directories, minimum, maximum, after, before) else {
            throw POSIXError(.ENOMEM)
        }
        for (field, after, before) in dates { rove_query_date(query, field, after, before) }
        // All terms are ANDed and scores add. Reject on a literal or a longer
        // name fragment before scoring many hits for a short abbreviation.
        terms.sort { lhs, rhs in
            if lhs.0 != rhs.0 {
                func cost(_ term: RoveTerm) -> Int {
                    switch term {
                    case RoveLiteral, RoveExclude: 0
                    case RoveExtension, RoveExcludeExtension: 1
                    case RoveGlob, RoveExcludeGlob: 2
                    default: 3
                    }
                }
                if cost(lhs.0) != cost(rhs.0) { return cost(lhs.0) < cost(rhs.0) }
            }
            return lhs.1.utf8.count > rhs.1.utf8.count
        }
        for (type, text) in terms where !rove_query_add(query, type, text) {
            rove_query_destroy(query)
            throw POSIXError(.ENOMEM)
        }
        handle = query
    }

    private static func seconds(_ text: Substring) -> Double? {
        guard let value = Double(text.dropLast()), value >= 0, value.isFinite else { return nil }
        switch text.last {
        case "m": return value * 60
        case "h": return value * 3600
        case "d": return value * 86400
        case "w": return value * 604800
        default: return nil
        }
    }

    deinit { rove_query_destroy(handle) }

    private static func bytes(_ text: Substring) -> Double? {
        let number = text.prefix { $0.isNumber || $0 == "." }
        guard let value = Double(number) else { return nil }
        let multiplier: Double
        switch text.dropFirst(number.count) {
        case "", "b": multiplier = 1
        case "k", "kb": multiplier = 1_000
        case "m", "mb": multiplier = 1_000_000
        case "g", "gb": multiplier = 1_000_000_000
        case "t", "tb": multiplier = 1_000_000_000_000
        case "kib": multiplier = 1024
        case "mib": multiplier = 1024 * 1024
        case "gib": multiplier = 1024 * 1024 * 1024
        default: return nil
        }
        let bytes = value * multiplier
        return bytes < Double(Int64.max) ? bytes : nil
    }
}
