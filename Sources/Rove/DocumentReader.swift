import CoreGraphics
import Darwin
import Foundation
import RoveCore

enum DocumentFormat: String, Sendable {
    case text, code, markdown, json, pdf

    init?(_ file: Entry) {
        guard !file.needsTotal, !file.dataless, !file.isLink else { return nil }
        switch file.fileExtension.lowercased() {
        case "pdf" where file.size <= DocumentReader.pdfLimit: self = .pdf
        case "json", "geojson": self = .json
        case "md", "markdown", "mdx": self = .markdown
        case "txt", "log", "csv", "tsv", "rst", "text", "org", "srt", "vtt", "diff", "patch", "lock",
            "gitignore", "editorconfig", "properties":
            self = .text
        case "c", "cc", "cpp", "cxx", "m", "mm", "h", "hh", "hpp", "swift", "rs", "blood", "zig", "go", "java",
            "kt", "scala", "cs", "fs", "dart", "html", "htm", "css", "scss", "less", "xml", "vue", "svelte",
            "js", "ts", "tsx", "jsx", "mjs", "cjs", "py", "rb", "php", "lua", "sql", "sh", "fish", "bash", "zsh",
            "yaml", "yml", "toml", "ini", "cfg", "conf", "jsonl", "jsonc", "r", "vim":
            self = .code
        default:
            switch file.name.lowercased() {
            case "readme", "license", "licence", "changelog", "authors", "notice", ".gitignore", ".gitattributes",
                ".dockerignore", ".editorconfig":
                self = .text
            case "makefile", "dockerfile", "gemfile", ".bashrc", ".vimrc", ".zshrc", ".profile":
                self = .code
            default: return nil
            }
        }
    }
}

struct ReadableText: Sendable {
    struct Token: Sendable {
        enum Kind: Int, Sendable {
            case comment = 1
            case string, number, keyword, heading
        }
        let kind: Kind
        let range: NSRange
    }

    let text: String
    let truncated: Bool
    let tokens: [Token]
    let markdown: MarkdownPreview?

    // Limit both bytes and layout work. Very large generated files never turn
    // into an unbounded line of text in the browser or a picker preview.
    static let byteLimit = 64 * 1024
    static let lineLimit = 1200
    static let columnLimit = 2048

    init?(_ bytes: Data, size: Int64, format: DocumentFormat) {
        let partial = size > bytes.count
        guard let decoded = Self.decode(bytes, partial: partial) else { return nil }
        var end = decoded.endIndex
        var line = 1
        var column = 0
        let scalars = decoded.unicodeScalars
        var previousWasCR = false
        for offset in scalars.indices {
            let code = scalars[offset].value
            if code < 32 && code != 9 && code != 13 && code != 10 && code != 12 { return nil }
            if code == 10 || code == 13 {
                if code != 10 || !previousWasCR { line += 1 }
                column = 0
            } else {
                column += 1
            }
            previousWasCR = code == 13
            if line > Self.lineLimit || column > Self.columnLimit {
                end = offset
                break
            }
        }
        let clipped = partial || end != decoded.endIndex
        truncated = clipped
        text = clipped ? String(scalars[..<end]) : decoded
        tokens = Self.highlight(text, format: format)
        markdown = format == .markdown ? MarkdownPreview(text) : nil
    }

    // Only trim an incomplete character at the edge of a bounded read.
    // Malformed or binary data must not be presented as source code.
    private static func decode(_ data: Data, partial: Bool) -> String? {
        let utf16 = data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff])
        if !utf16 && data.contains(0) { return nil }
        let encoding: String.Encoding = utf16 ? .utf16 : .utf8
        if let string = String(data: data, encoding: encoding) { return string }
        guard partial else { return nil }
        if utf16 {
            // Keep complete code units, except a high surrogate split from
            // its low surrogate at the read boundary.
            var tail = data.count % 2
            let last = data.endIndex - tail - 2
            let highByte = data[last + (data.first == 0xff ? 1 : 0)]
            if (0xd8...0xdb).contains(highByte) { tail += 2 }
            guard tail > 0 else { return nil }
            return String(data: data.dropLast(tail), encoding: encoding)
        }
        // At most three bytes of one UTF-8 scalar may be incomplete.
        // Reject illegal leading bytes, overlongs, surrogates and values
        // above U+10FFFF even if the invalid byte ends the excerpt.
        guard let start = data.suffix(3).lastIndex(where: { $0 & 0xc0 != 0x80 }) else { return nil }
        let count = data.endIndex - start
        switch data[start] {
        case 0xc2...0xdf where count == 1: break
        case 0xe0...0xef where count < 3:
            if count > 1 {
                if data[start] == 0xe0 && data[start + 1] < 0xa0 { return nil }
                if data[start] == 0xed && data[start + 1] >= 0xa0 { return nil }
            }
        case 0xf0...0xf4:
            if count > 1 {
                if data[start] == 0xf0 && data[start + 1] < 0x90 { return nil }
                if data[start] == 0xf4 && data[start + 1] >= 0x90 { return nil }
            }
        default: return nil
        }
        return String(data: data[..<start], encoding: encoding)
    }

    private static let syntax = try? NSRegularExpression(
        pattern:
            #"(?m)(//[^\n]*|^[ \t]*#[^\n]*)|("(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*')|(\b\d+(?:\.\d+)?\b)|(\b(?:actor|async|await|break|case|catch|class|const|continue|def|default|defer|do|else|enum|export|extension|false|final|fn|for|from|func|function|guard|if|impl|import|in|init|interface|let|match|mut|new|nil|null|private|protocol|pub|public|return|self|static|struct|switch|throw|throws|true|try|type|var|while|yield)\b)"#
    )
    private static let headings = try? NSRegularExpression(pattern: #"(?m)^#{1,6}\s[^\n]*"#)

    private static func highlight(_ text: String, format: DocumentFormat) -> [Token] {
        guard format != .text, let expression = format == .markdown ? headings : syntax else { return [] }
        var result = [Token]()
        expression.enumerateMatches(in: text, range: NSRange(location: 0, length: text.utf16.count)) { hit, _, stop in
            guard let hit, !Task.isCancelled, result.count < 1800 else {
                stop.pointee = true
                return
            }
            if format == .markdown {
                result.append(Token(kind: .heading, range: hit.range))
                return
            }
            for i in 1..<hit.numberOfRanges where hit.range(at: i).location != NSNotFound {
                if let kind = Token.Kind(rawValue: i) { result.append(Token(kind: kind, range: hit.range)) }
                break
            }
        }
        return result
    }
}

final class DocumentSnapshot: Sendable {
    enum Content: Sendable {
        case text(ReadableText)
        case page(CGImage, number: Int, count: Int)
    }
    let content: Content
    init(_ content: Content) { self.content = content }
    var cost: Int {
        switch content {
        case .text(let copy):
            copy.text.utf16.count * 2 + copy.tokens.count * MemoryLayout<ReadableText.Token>.stride + 256
                + (copy.markdown?.cost ?? 0)
        case .page(let image, _, _):
            image.bytesPerRow * image.height
        }
    }
}

/// Isolate the PDF rasterizer from text requests. Each lane does one read
/// at a time, skips superseded requests, and owns a bounded in-memory cache.
actor DocumentReader {
    private static let pages = DocumentReader(byteLimit: 28 * 1024 * 1024, count: 8)
    private static let scripts = DocumentReader(byteLimit: 4 * 1024 * 1024, count: 96)
    static let pdfLimit: Int64 = 24 * 1024 * 1024
    private let cache: PreviewCache<DocumentSnapshot>

    private init(byteLimit: Int, count: Int) {
        cache = PreviewCache(byteLimit: byteLimit, countLimit: count)
    }

    static func load(_ file: Entry, page: Int = 1, pixels: Int = 1536) async -> DocumentSnapshot? {
        guard let format = DocumentFormat(file), !Task.isCancelled else { return nil }
        let reader = format == .pdf ? pages : scripts
        return await reader.read(file, as: format, page: page, pixels: min(2048, max(256, pixels)))
    }

    private static let excerptLimit = 2048

    static func excerpt(_ file: Entry) async -> ReadableText? {
        guard let format = DocumentFormat(file), format != .pdf, !Task.isCancelled,
            case .text(let copy) = await scripts.read(
                file, as: format == .markdown ? .markdown : .text, excerpt: true)?.content,
            !copy.text.isEmpty
        else { return nil }
        return copy
    }

    private func read(
        _ file: Entry, as format: DocumentFormat, page: Int = 1, pixels: Int = 0, excerpt: Bool = false
    ) -> DocumentSnapshot? {
        guard !Task.isCancelled else { return nil }
        let url = file.url
        guard let flags = try? url.resourceValues(forKeys: [.volumeIsLocalKey, .isUbiquitousItemKey]),
            flags.volumeIsLocal == true
        else { return nil }
        // Desktop and Documents can be in iCloud even when a file is
        // already local. Avoid starting a download just to draw a preview.
        if flags.isUbiquitousItem == true {
            guard
                let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
                    .ubiquitousItemDownloadingStatus,
                status == .current || status == .downloaded
            else { return nil }
        }

        // Check before opening and again on the descriptor. A filename can
        // change into a pipe, device, placeholder or symlink during a scan.
        var metadata = stat()
        guard lstat(file.id, &metadata) == 0, readable(metadata), !Task.isCancelled else { return nil }
        let fd = open(file.id, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard fstat(fd, &metadata) == 0, readable(metadata) else { return nil }
        let pdf = format == .pdf
        guard !pdf || metadata.st_size > 0 && metadata.st_size <= Self.pdfLimit else { return nil }
        let stamp = version(metadata)
        // An entire short Markdown document can serve both the inspector
        // and the Space reader. A clipped excerpt must keep its own cache key.
        let partial = excerpt && metadata.st_size > Self.excerptLimit
        let request = pdf ? "\(page)-\(pixels)" : partial ? "excerpt-\(format.rawValue)" : format.rawValue
        let key = "\(stamp)|\(request)|\(file.id)" as NSString
        if let result = cache.object(forKey: key) { return result }
        guard !Task.isCancelled else { return nil }
        let limit = excerpt ? Self.excerptLimit : ReadableText.byteLimit
        let length = pdf ? Int(metadata.st_size) : min(limit, Int(metadata.st_size))
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        var data = Data()
        while data.count < length {
            guard !Task.isCancelled, let part = try? handle.read(upToCount: min(262144, length - data.count)),
                !part.isEmpty
            else { return nil }
            data.append(part)
        }
        guard !Task.isCancelled, fstat(fd, &metadata) == 0, stamp == version(metadata) else { return nil }
        let result: DocumentSnapshot
        if pdf {
            guard let image = render(data, page: page, pixels: pixels) else { return nil }
            result = image
        } else {
            guard let text = ReadableText(data, size: metadata.st_size, format: format) else { return nil }
            result = DocumentSnapshot(.text(text))
        }
        guard !Task.isCancelled else { return nil }
        cache.setObject(result, forKey: key, cost: result.cost)
        return result
    }

    private func readable(_ info: stat) -> Bool {
        (info.st_mode & S_IFMT) == S_IFREG && (info.st_flags & UInt32(SF_DATALESS)) == 0 && info.st_size >= 0
    }

    private func version(_ info: stat) -> String {
        let changed = info.st_ctimespec
        let modified = info.st_mtimespec
        return "\(info.st_dev):\(info.st_ino):\(info.st_size):\(modified.tv_sec).\(modified.tv_nsec)"
            + ":\(changed.tv_sec).\(changed.tv_nsec)"
    }

    private func render(_ data: Data, page: Int, pixels: Int) -> DocumentSnapshot? {
        guard let provider = CGDataProvider(data: data as CFData), let doc = CGPDFDocument(provider),
            doc.isUnlocked, doc.numberOfPages > 0, !Task.isCancelled
        else { return nil }
        let number = min(doc.numberOfPages, max(1, page))
        guard let sheet = doc.page(at: number) else { return nil }
        let rect = sheet.getBoxRect(.cropBox).intersection(sheet.getBoxRect(.mediaBox))
        guard rect.width.isFinite, rect.height.isFinite, rect.width >= 1, rect.height >= 1 else { return nil }
        let scale = CGFloat(pixels) / max(rect.width, rect.height)
        let sideways = sheet.rotationAngle % 180 != 0
        let points = CGRect(
            x: 0, y: 0, width: sideways ? rect.height : rect.width, height: sideways ? rect.width : rect.height)
        let width = max(1, Int((points.width * scale).rounded()))
        let height = max(1, Int((points.height * scale).rounded()))
        guard
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let box = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(box)
        // The PDF transform can shrink a page but won't enlarge it. Apply
        // the point-to-pixel scale separately to fill a high-resolution canvas.
        ctx.scaleBy(x: CGFloat(width) / points.width, y: CGFloat(height) / points.height)
        ctx.concatenate(sheet.getDrawingTransform(.cropBox, rect: points, rotate: 0, preserveAspectRatio: true))
        ctx.drawPDFPage(sheet)
        guard !Task.isCancelled, let image = ctx.makeImage() else { return nil }
        return DocumentSnapshot(.page(image, number: number, count: doc.numberOfPages))
    }
}
