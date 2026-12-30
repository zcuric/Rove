// Compare visible file rows in a single test window, using the same clock for
// event submission and ScreenCaptureKit presentation. See benchmarks/README.md.
import AppKit
import CoreGraphics
import CoreMedia
import CoreVideo
import ScreenCaptureKit
import Vision

enum Failure: Error {
    case usage, permissions, badFixture, launch, wrongWindow, invalidTransition, noFrames, unsettled, interrupted
}

let arguments = Array(CommandLine.arguments.dropFirst())
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let fm = FileManager.default
var clockInfo = mach_timebase_info_data_t()
mach_timebase_info(&clockInfo)
let tickMS = Double(clockInfo.numer) / Double(clockInfo.denom) * 1.0e-6

struct Frame {
    let ms: Double
    let luma: [UInt8]
    let label: [UInt8]
}

struct Region {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}

/// Keep only the green channel of the file-name area. Values never go to disk.
final class Sampler: NSObject, SCStreamOutput {
    let queue = DispatchQueue(label: "rove.benchmark.frames", qos: .userInitiated)
    let region: Region
    private var frames = [Frame]()
    private let label: CGRect?

    init(_ region: Region, label: CGRect? = nil) {
        self.region = region
        self.label = label
    }

    /// Waiting longer must not credit a blank or unchanged window as fast.
    /// After the normal settling interval, extend the recording only if
    /// filename pixels have not arrived in all three bands yet.
    func completed(start: Double, minimum: Int, returningTo: [UInt8]?) async throws -> Timing {
        try await pause(minimum)
        while Double(mach_absolute_time()) * tickMS - start < 45_000 {
            let pair: (Frame, Frame)? = queue.sync {
                guard let first = frames.last(where: { $0.ms < start }),
                    let last = frames.last, last.ms > start, first.luma.count == last.luma.count
                else { return nil }
                return (first, last)
            }
            if let (first, last) = pair {
                let third = first.luma.count / 3
                var changed = [0, 0, 0]
                for i in 0..<(third * 3) where abs(Int(first.luma[i]) - Int(last.luma[i])) >= 45 {
                    changed[i / third] += 1
                }
                if changed.reduce(0, +) >= 200, changed.allSatisfy({ $0 >= 36 }),
                    returningTo == nil || ParentInk(reference: returningTo, from: first.label, to: last.label) != nil
                {
                    let preview = queue.sync { frames }
                    let metric = try Timing.measure(preview, start: start, returningTo: returningTo)
                    if Double(mach_absolute_time()) * tickMS - start >= metric.elapsed + 180 {
                        return try Timing.measure(take(), start: start, returningTo: returningTo)
                    }
                }
            }
            try await pause(300)
        }
        let captured = queue.sync { frames }
        let count = captured.lazy.filter { $0.ms < start }.count
        print("Timeout. Complete frames before / after key", count, "/", captured.count - count)
        // Distinguish a missing capture from a window that never changed.
        // Retain the same timing and pixel requirements on every run.
        _ = try Timing.measure(captured, start: start, returningTo: returningTo)
        throw Failure.unsettled
    }

    func take() throws -> [Frame] {
        try queue.sync {
            guard let last = frames.last else { throw Failure.noFrames }
            defer { frames = [last] }
            return frames
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
            let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let meta = list.first, let tick = meta[.displayTime] as? UInt64, tick > 0,
            let status = meta[.status] as? Int, status == SCFrameStatus.complete.rawValue,
            let image = sample.imageBuffer
        else { return }
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(image)?.assumingMemoryBound(to: UInt8.self) else { return }
        let width = CVPixelBufferGetWidth(image)
        let height = CVPixelBufferGetHeight(image)
        let rowBytes = CVPixelBufferGetBytesPerRow(image)
        let left = Int(Double(width) * region.x)
        let right = min(width, Int(Double(width) * (region.x + region.width)))
        let top = Int(Double(height) * region.y)
        let bottom = min(height, Int(Double(height) * (region.y + region.height)))
        var bytes = [UInt8]()
        bytes.reserveCapacity((right - left) * (bottom - top))
        for y in top..<bottom {
            let row = base + y * rowBytes
            for x in left..<right { bytes.append(row[x * 4 + 1]) }
        }
        var name = [UInt8]()
        if let label, label.minX >= 0, label.minY >= 0, label.maxX <= CGFloat(width), label.maxY <= CGFloat(height) {
            name.reserveCapacity(Int(label.width * label.height))
            for y in Int(label.minY)..<Int(label.maxY) {
                let row = base + y * rowBytes
                for x in Int(label.minX)..<Int(label.maxX) { name.append(row[x * 4 + 1]) }
            }
        }
        frames.append(Frame(ms: Double(tick) * tickMS, luma: bytes, label: name))
    }
}

/// Sample the distinct strokes of the sole parent filename. Looking at
/// the highlight alone would also match an empty selected row.
struct ParentInk {
    let offsets: [Int]
    let reference: [UInt8]

    init?(reference original: [UInt8]?, from: [UInt8], to: [UInt8]) {
        guard let original, original.count == to.count, from.count == to.count, !from.isEmpty else { return nil }
        let base = Int(original.sorted()[original.count / 2])
        let background = Int(to.sorted()[to.count / 2])
        let mask = original.indices.filter { abs(Int(original[$0]) - base) >= 45 }
        let strokes = mask.filter { abs(Int(to[$0]) - background) >= 45 }
        // A different first row, or an empty row with the same highlight,
        // must never qualify just because the child rows disappeared.
        guard strokes.count * 100 >= mask.count * 70 else { return nil }
        let glyphs = strokes.filter { abs(Int(to[$0]) - Int(from[$0])) >= 45 }
        guard glyphs.count >= 20 else { return nil }
        offsets = glyphs
        reference = to
    }

    func visible(_ values: [UInt8]) -> Bool {
        guard values.count == reference.count else { return false }
        let matches = offsets.reduce(0) { count, i in
            count + (abs(Int(values[i]) - Int(reference[i])) <= 26 ? 1 : 0)
        }
        return matches * 100 >= offsets.count * 90
    }
}

struct Timing {
    let listMS: Double
    let labelMS: Double
    let labelPixels: Int
    var elapsed: Double { max(listMS, labelMS) }
    let count: Int
    let contrast: Int
    let captured: Int

    /// A valid match has new high-contrast content spread over three bands.
    /// On return also require the parent filename, above these bands.
    static func measure(_ values: [Frame], start: Double, returningTo: [UInt8]?) throws -> Timing {
        guard let from = values.last(where: { $0.ms < start }), let to = values.last,
            to.ms > start, !from.luma.isEmpty, from.luma.count == to.luma.count
        else { throw Failure.noFrames }
        let length = from.luma.count
        let changed = from.luma.indices.filter { abs(Int(from.luma[$0]) - Int(to.luma[$0])) >= 45 }
        let third = length / 3
        let bands = (0..<3).map { slot in changed.filter { $0 >= slot * third && $0 < (slot + 1) * third } }
        guard changed.count >= 200, bands.allSatisfy({ $0.count >= 36 }) else {
            print("Weak transition", changed.count, bands.map(\.count))
            throw Failure.invalidTransition
        }
        let frames = values.filter { $0.ms >= start && $0.luma.count == length }
        if arguments.contains("--trace") {
            let measures = frames.prefix(18).map { frame -> String in
                var correct = 0
                for index in changed where abs(Int(frame.luma[index]) - Int(to.luma[index])) <= 26 { correct += 1 }
                return String(format: "%.1f", frame.ms - start) + "=" + String(correct * 100 / changed.count)
            }
            print("Ready %", measures.joined(separator: " "))
        }
        let label = ParentInk(reference: returningTo, from: from.label, to: to.label)
        guard returningTo == nil || label != nil else { throw Failure.invalidTransition }
        var stable: Double?
        var shown: Double?
        for frame in frames {
            if let label {
                if label.visible(frame.label) {
                    if shown == nil { shown = frame.ms }
                } else {
                    shown = nil
                }
            }
            let matched = bands.allSatisfy { band in
                var correct = 0
                for index in band where abs(Int(frame.luma[index]) - Int(to.luma[index])) <= 26 { correct += 1 }
                return correct * 100 >= band.count * 90
            }
            if matched {
                if stable == nil { stable = frame.ms }
            } else {
                stable = nil
            }
        }
        guard let stable, stable >= start, returningTo == nil || shown != nil else { throw Failure.unsettled }
        return Timing(
            listMS: stable - start, labelMS: (shown ?? start) - start, labelPixels: label?.offsets.count ?? 0,
            count: changed.count, contrast: bands.map(\.count).min()!, captured: frames.count)
    }
}

func read(_ obj: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(obj, key as CFString, &result) == .success else { return nil }
    return result
}

// Hardware counters exclude the keys posted directly to the test process.
// Keep the original values across a whole comparison, including the gaps
// between processes. Never collect the contents of the user's input.
func inputCounts() -> String {
    [
        CGEventType.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown,
        .scrollWheel, .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
    ].map { String(CGEventSource.counterForEventType(.hidSystemState, eventType: $0)) }
        .joined(separator: ",")
}

private enum BenchmarkInput {
    static let snapshot = ProcessInfo.processInfo.environment["ROVE_BENCHMARK_INPUT"] ?? inputCounts()
}

func requireIdle() throws {
    guard BenchmarkInput.snapshot == inputCounts() else { throw Failure.interrupted }
}

func post(_ pid: pid_t, key: CGKeyCode, flags: CGEventFlags = [], text: String? = nil) throws -> Double {
    try requireIdle()
    var start = 0.0
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)!
        event.flags = flags
        if let text {
            let chars = Array(text.utf16)
            event.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: chars)
        }
        if down { start = Double(mach_absolute_time()) * tickMS }
        event.postToPid(pid)
    }
    return start
}

func pause(_ ms: Int) async throws { try await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000) }

enum Product: String {
    case finder, rove, fork, marta
    var bundle: String {
        switch self {
        case .finder: "com.apple.finder"
        case .rove: "local.rove.test.navigation"
        case .fork: "com.binarynights.ForkLift"
        case .marta: "org.yanex.marta"
        }
    }
    var region: Region {
        switch self {
        case .marta: Region(x: 0.045, y: 0.36, width: 0.15, height: 0.38)
        case .fork: Region(x: 0.205, y: 0.36, width: 0.125, height: 0.38)
        case .finder: Region(x: 0.32, y: 0.36, width: 0.135, height: 0.38)
        case .rove: Region(x: 0.235, y: 0.36, width: 0.115, height: 0.38)
        }
    }
    func enter(_ pid: pid_t) throws -> Double {
        switch self {
        case .marta: try post(pid, key: 36)
        default: try post(pid, key: 125, flags: .maskCommand)
        }
    }
    func leave(_ pid: pid_t) throws -> Double {
        switch self {
        case .marta: try post(pid, key: 51)
        default: try post(pid, key: 126, flags: .maskCommand)
        }
    }
}

func command(_ launch: String, _ args: [String]) throws {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: launch)
    proc.arguments = args
    try proc.run()
    proc.waitUntilExit()
    if proc.terminationStatus != 0 { throw Failure.launch }
}

let benchmarkID = "local.rove.test.navigation." + UUID().uuidString
func prepareRove(_ scratch: URL, folder: URL, release: URL? = nil) throws -> Process {
    let bundle = scratch.appendingPathComponent("RoveBench.app")
    let source = release ?? root.appendingPathComponent("dist/Rove.app")
    if let release {
        guard release.pathExtension == "app" else { throw Failure.launch }
        try command("/usr/bin/codesign", ["--verify", "--deep", "--strict", release.path])
    }
    try fm.copyItem(at: source, to: bundle)
    let plist = bundle.appendingPathComponent("Contents/Info.plist")
    guard
        plist.resolvingSymlinksInPath()
            == bundle.resolvingSymlinksInPath().appendingPathComponent("Contents/Info.plist"),
        var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
            as? [String: Any],
        info["CFBundleIdentifier"] as? String == "local.rove.desktop",
        info["CFBundleExecutable"] as? String == "Rove"
    else { throw Failure.launch }
    info["CFBundleIdentifier"] = benchmarkID
    for field in ["CFBundleDocumentTypes", "NSServices", "UTExportedTypeDeclarations"] {
        info.removeValue(forKey: field)
    }
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
    try command("/usr/bin/codesign", ["--force", "--sign", "-", "--timestamp=none", bundle.path])
    UserDefaults.standard.setPersistentDomain(
        [
            "preloadFolders": !arguments.contains("--no-preload"), "rememberRecent": false,
            "rememberFolderViews": false, "showRecent": false, "rememberShelf": false,
        ],
        forName: benchmarkID)
    UserDefaults.standard.synchronize()
    let test = Process()
    test.executableURL = bundle.appendingPathComponent("Contents/MacOS/Rove")
    test.arguments = [
        "-startup", "Choose folder…", "-startPath", folder.path, "-browserMode", "list", "-inspector", "YES",
        "-verticalTabs", "NO", "-hidden", "NO", "-bookmarks", "<>",
    ]
    try test.run()
    return test
}

func fileTable(_ node: AXUIElement, depth: Int = 0) -> AXUIElement? {
    guard depth < 16 else { return nil }
    let role = read(node, kAXRoleAttribute) as? String ?? ""
    if role == "AXTable" || role == "AXOutline" {
        if arguments.contains("--trace") { print("AX candidate", role, read(node, "AXRowCount") as? Int ?? -1) }
        if (read(node, "AXRowCount") as? Int ?? 0) >= 500 { return node }
        var count: CFIndex = 0
        if AXUIElementGetAttributeValueCount(node, kAXRowsAttribute as CFString, &count) == .success && count >= 500 {
            return node
        }
        return nil
    }
    guard !["AXRow", "AXCell", "AXMenu", "AXButton", "AXToolbar"].contains(role) else { return nil }
    for child in (read(node, kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(40) {
        if let element = fileTable(child, depth: depth + 1) { return element }
    }
    return nil
}

func ledgerName(_ row: AXUIElement, depth: Int = 0) -> String? {
    guard depth < 6 else { return nil }
    for key in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
        if let value = read(row, key) as? String, value.hasPrefix("Ledger-") { return value }
    }
    for child in (read(row, kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(8) {
        if let name = ledgerName(child, depth: depth + 1) { return name }
    }
    return nil
}

func rowFrame(_ element: AXUIElement) throws -> CGRect {
    var position = CGPoint.zero
    var size = CGSize.zero
    guard let pos = read(element, kAXPositionAttribute), let sz = read(element, kAXSizeAttribute),
        AXValueGetValue(pos as! AXValue, .cgPoint, &position),
        AXValueGetValue(sz as! AXValue, .cgSize, &size), size.width > 50, size.height >= 12
    else { throw Failure.wrongWindow }
    return CGRect(origin: position, size: size)
}

/// Restrict the comparison to changed pixels in the final, verified row.
/// The two apps place that row at different offsets and use different heights.
func selectionTime(_ frames: [Frame], start: Double, rect: CGRect, width: Int, height: Int) throws -> (Double, Int) {
    guard let before = frames.last(where: { $0.ms < start }), let after = frames.last, after.ms > start,
        before.luma.count == width * height, after.luma.count == width * height
    else { throw Failure.noFrames }
    let y0 = max(0, Int(rect.minY) + 1)
    let y1 = min(height, Int(rect.maxY) - 1)
    guard y1 > y0 else { throw Failure.wrongWindow }
    let delta = (y0 * width..<y1 * width).filter { abs(Int(before.luma[$0]) - Int(after.luma[$0])) >= 45 }
    guard delta.count >= 20 else {
        print("Weak row change", delta.count)
        throw Failure.invalidTransition
    }
    var stable: Double?
    for frame in frames where frame.ms >= start && frame.luma.count == before.luma.count {
        var correct = 0
        for index in delta where abs(Int(frame.luma[index]) - Int(after.luma[index])) <= 26 { correct += 1 }
        if correct * 100 >= delta.count * 98 {
            if stable == nil { stable = frame.ms }
        } else {
            stable = nil
        }
    }
    guard let stable else { throw Failure.unsettled }
    return (stable - start, delta.count)
}

@MainActor func lookup(
    _ product: Product, pid: pid_t, focus: AXUIElement, size: Int, runs: Int,
    window: SCWindow, observer: Sampler, config: SCStreamConfiguration, check: (Bool) throws -> Void
) async throws {
    guard product == .finder || product == .rove else { throw Failure.usage }
    let code: [Character: CGKeyCode] = [
        "l": 37, "e": 14, "d": 2, "g": 5, "r": 15, "-": 27,
        "0": 29, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25,
    ]
    print("app,items,iteration,target,selected_ms,changed_pixels")
    for iteration in 0...runs {
        try check(false)
        _ = try product.enter(pid)
        try await pause(size > 10000 ? 2400 : 1250)
        try check(true)
        guard let table = fileTable(focus) else { throw Failure.wrongWindow }
        // A final 7 can be selected before the last key. The 8 has a
        // shorter sibling in this fixture. Check all prefixes before timing.
        let number = ((size * 4 / 5 + 130 + iteration * 7910) % size) + 8
        let stem = String(format: "ledger-%05d", number)
        try check(true)
        _ = try observer.take()
        var submitted = 0.0
        for char in stem {
            guard let key = code[char] else { throw Failure.usage }
            if submitted > 0 { try await pause(55) }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
                throw Failure.wrongWindow
            }
            submitted = try post(pid, key: key, text: String(char))
        }
        try await pause(size > 10000 ? 1650 : 800)
        let frames = try observer.take()
        let verificationStart = Double(mach_absolute_time()) * tickMS
        guard let rows = read(table, kAXSelectedRowsAttribute) as? [AXUIElement], rows.count == 1,
            let name = ledgerName(rows[0]), name.lowercased().hasPrefix(stem + "-")
        else { throw Failure.invalidTransition }
        let rect = try rowFrame(rows[0]).offsetBy(dx: -window.frame.minX, dy: -window.frame.minY)
        if arguments.contains("--trace") {
            print("Selected row", rect, "AX check ms", Double(mach_absolute_time()) * tickMS - verificationStart)
        }
        let region = observer.region
        let width = Int(Double(config.width) * (region.x + region.width)) - Int(Double(config.width) * region.x)
        let (elapsed, changed) = try selectionTime(
            frames, start: submitted, rect: rect, width: width, height: config.height)
        print("\(product.rawValue),\(size),\(iteration),\(stem),\(String(format:"%.3f",elapsed)),\(changed)")
        fflush(stdout)
        try await pause(240)
        try check(true)
        if product == .rove {
            _ = try post(pid, key: 53)
            try await pause(350)
        }
        _ = try product.leave(pid)
        try await pause(650)
        try check(false)
    }
}

func matches(_ title: String, _ expected: String) -> Bool {
    title.components(separatedBy: CharacterSet.alphanumerics.inverted).contains(expected)
}

/// Find the generated folder name before timing. Each app draws its first
/// row at a different offset. No images or recognized text leave this helper.
@MainActor func parentLabel(_ window: SCWindow, marker: String) async throws -> CGRect {
    let c = SCStreamConfiguration()
    c.width = Int(window.frame.width) * 2
    c.height = Int(window.frame.height) * 2
    c.showsCursor = false
    c.ignoreShadowsSingleWindow = true
    c.scalesToFit = true
    let img = try await SCScreenshotManager.captureImage(
        contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: c)
    guard let region = img.cropping(to: CGRect(x: 0, y: 0, width: img.width * 11 / 20, height: img.height / 3)) else {
        throw Failure.wrongWindow
    }
    let text = VNRecognizeTextRequest()
    text.recognitionLevel = .accurate
    text.usesLanguageCorrection = false
    text.customWords = [marker]
    try VNImageRequestHandler(cgImage: region).perform([text])
    let matches = try (text.results ?? []).compactMap { observation -> CGRect? in
        for line in observation.topCandidates(2) {
            guard let found = line.string.range(of: marker, options: .caseInsensitive),
                let bounds = try line.boundingBox(for: found)?.boundingBox
            else { continue }
            let scale = CGSize(width: Double(region.width) / 2, height: Double(region.height) / 2)
            let rect = CGRect(
                x: bounds.minX * scale.width, y: (1 - bounds.maxY) * scale.height,
                width: bounds.width * scale.width, height: bounds.height * scale.height)
            if (42...200).contains(rect.width), (7...25).contains(rect.height) {
                return rect.insetBy(dx: -1, dy: -2).integral
            }
        }
        return nil
    }
    guard matches.count == 1, let result = matches.first, result.minX >= 0, result.minY > 20,
        result.maxX < window.frame.width, result.maxY < window.frame.height / 3
    else {
        print("Parent marker check", marker, matches.count, matches)
        throw Failure.wrongWindow
    }
    print("Parent name area", marker, result)
    return result
}

/// Marta has a custom pane that does not expose a path through AX.
/// Inspect only the active pane's breadcrumb and the first few rows, locally.
@MainActor func verifyMarta(_ window: SCWindow, marker: String) async throws {
    let c = SCStreamConfiguration()
    c.width = Int(window.frame.width) * 2
    c.height = Int(window.frame.height) * 2
    c.showsCursor = false
    let img = try await SCScreenshotManager.captureImage(
        contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: c)
    guard let region = img.cropping(to: CGRect(x: 0, y: 0, width: img.width / 2, height: min(300, img.height))) else {
        throw Failure.wrongWindow
    }
    let text = VNRecognizeTextRequest()
    text.recognitionLevel = .accurate
    text.usesLanguageCorrection = false
    text.customWords = [marker]
    try VNImageRequestHandler(cgImage: region).perform([text])
    let matches = (text.results ?? []).contains { row in
        row.topCandidates(2).contains {
            $0.string.components(separatedBy: CharacterSet.alphanumerics.inverted).contains(marker)
        }
    }
    guard matches else {
        print("Could not verify", marker)
        throw Failure.wrongWindow
    }
}

@MainActor func run() async throws {
    guard arguments.count >= 3, let product = Product(rawValue: arguments[0]), let size = Int(arguments[1]),
        let runs = Int(arguments[2]), [1000, 10000, 50000].contains(size)
    else { throw Failure.usage }
    let external = product == .fork || product == .marta
    // Measure the first entry only, before a long selection dwell can
    // mask a second directory read. This is separate from compare.py.
    var delay: Int?
    var release: URL?
    if runs == 0 {
        guard product == .rove, (5...6).contains(arguments.count), arguments[3] == "--open-after",
            let ms = Int(arguments[4]), (0...2000).contains(ms)
        else { throw Failure.usage }
        delay = ms
        if arguments.count == 6 { release = URL(fileURLWithPath: arguments[5]) }
    } else {
        var supported = ["--trace"]
        if external { supported.append("--down") } else { supported.append("--search") }
        if product == .finder { supported.append("--list") }
        if product == .rove { supported.append("--no-preload") }
        guard (1...51).contains(runs), arguments.dropFirst(external ? 4 : 3).allSatisfy({ supported.contains($0) })
        else { throw Failure.usage }
    }
    guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess(), CGPreflightPostEventAccess() else {
        throw Failure.permissions
    }
    let container = root.appendingPathComponent("BenchmarkScratch/RoveFixture\(size)", isDirectory: true)
    let folder = container.appendingPathComponent("Records\(size)", isDirectory: true)
    guard
        folder.resolvingSymlinksInPath().path
            == root.resolvingSymlinksInPath().appendingPathComponent(
                "BenchmarkScratch/RoveFixture\(size)/Records\(size)", isDirectory: true
            ).path,
        try fm.contentsOfDirectory(atPath: container.path).filter({ !$0.hasPrefix(".") }) == [folder.lastPathComponent],
        try fm.contentsOfDirectory(atPath: folder.path).filter({ $0.hasPrefix("Ledger-") }).count == size
    else { throw Failure.badFixture }
    let scratch = fm.temporaryDirectory.appendingPathComponent("RoveBench-" + UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
    var test: Process?
    defer {
        if let test, test.isRunning {
            test.terminate()
            test.waitUntilExit()
        }
        if product == .rove {
            UserDefaults.standard.removePersistentDomain(forName: benchmarkID)
            UserDefaults.standard.synchronize()
        }
        try? fm.removeItem(at: scratch)
    }
    try requireIdle()
    var pid: pid_t
    switch product {
    case .rove:
        let launched = try prepareRove(scratch, folder: container, release: release)
        test = launched
        pid = launched.processIdentifier
    case .finder:
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: product.bundle).first else {
            throw Failure.launch
        }
        pid = finder.processIdentifier
        try command("/usr/bin/open", ["-R", folder.path])
    default:
        guard arguments.count >= 4, let known = Int32(arguments[3]),
            let client = NSRunningApplication(processIdentifier: known),
            client.bundleIdentifier == product.bundle
        else { throw Failure.usage }
        pid = known
        _ = client.activate(options: [])
    }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.5)
    func focused() -> AXUIElement? {
        guard let element = read(app, kAXFocusedWindowAttribute) else { return nil }
        return (element as! AXUIElement)
    }
    var tracked: AXUIElement?
    func check(_ inside: Bool) throws {
        try requireIdle()
        // AX can return the last focused window of a background application.
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
            let win = focused()
        else { throw Failure.wrongWindow }
        if let tracked, !CFEqual(tracked, win) { throw Failure.wrongWindow }
        guard product != .marta else { return }
        let title = read(win, kAXTitleAttribute) as? String ?? ""
        let expected = inside ? folder.lastPathComponent : container.lastPathComponent
        guard matches(title, expected) else {
            print("Unexpected title for", expected)
            throw Failure.wrongWindow
        }
    }
    try await pause(1250)
    // The test launches a fresh, uniquely signed Rove process for every
    // session. AppKit can take longer to publish its first focused window.
    // Wait only before setup, for this process. Never retry a timed action.
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    func initialFocus() -> AXUIElement? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid ? focused() : nil
    }
    var initial = initialFocus()
    while initial == nil, test?.isRunning == true, ContinuousClock.now < deadline {
        try await pause(75)
        initial = initialFocus()
    }
    guard let focus = initial else { throw Failure.wrongWindow }
    tracked = focus
    try check(false)
    var targetOrigin = CGPoint(x: 80, y: 58)
    if let requested = AXValueCreate(.cgPoint, &targetOrigin) {
        _ = AXUIElementSetAttributeValue(focus, kAXPositionAttribute as CFString, requested)
    }
    var targetSize = CGSize(width: 1200, height: 720)
    if let requested = AXValueCreate(.cgSize, &targetSize) {
        _ = AXUIElementSetAttributeValue(focus, kAXSizeAttribute as CFString, requested)
    }
    try await pause(320)
    let available = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    let windows = available.windows.filter {
        $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.width > 480 && $0.frame.height > 260
    }
    guard
        let window = windows.first(where: { win in
            if product == .finder || product == .fork { return matches(win.title ?? "", container.lastPathComponent) }
            return windows.count == 1
        })
    else { throw Failure.wrongWindow }
    guard abs(window.frame.width - 1200) < 1 && abs(window.frame.height - 720) < 1 else {
        print("Need a 1200 by 720 point test window")
        throw Failure.wrongWindow
    }
    try check(false)
    print("Geometry", product.rawValue, window.frame.width, window.frame.height)
    if product == .marta { try await verifyMarta(window, marker: container.lastPathComponent) }
    if product == .finder {
        _ = try post(pid, key: 19, flags: .maskCommand)
        if arguments.contains("--list") {
            try await pause(420)
            try check(false)
            _ = try product.enter(pid)
            try await pause(2400)
            try check(true)
            _ = try post(pid, key: 19, flags: .maskCommand)
            try await pause(800)
            _ = try product.leave(pid)
            try await pause(550)
            try check(false)
        }
    }
    try check(false)
    if product == .rove && delay == nil { _ = try post(pid, key: 125) }
    if arguments.contains("--down") { _ = try post(pid, key: 125) }
    try await pause(420)
    func closeFixture() throws {
        if product == .finder, let front = focused(), CFEqual(front, focus),
            let close = read(front, kAXCloseButtonAttribute)
        {
            try check(false)
            _ = AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString)
        }
    }
    let search = arguments.contains("--search")
    let config = SCStreamConfiguration()
    config.showsCursor = false
    config.capturesAudio = false
    config.width = Int(window.frame.width)
    config.height = Int(window.frame.height)
    config.minimumFrameInterval = CMTime(value: 1, timescale: 120)
    config.queueDepth = 6
    config.pixelFormat = kCVPixelFormatType_32BGRA
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let stream = SCStream(filter: filter, configuration: config, delegate: nil)
    var area = product.region
    if search {
        area.y = 0
        area.height = 1
        area.x = product == .rove ? 0.192 : 0.14
        area.width = product == .rove ? 0.245 : 0.335
    }
    let label = search ? nil : try await parentLabel(window, marker: folder.lastPathComponent)
    let observer = Sampler(area, label: label)
    func transition(start: Double, minimum: Int, parent: [UInt8]? = nil) async throws -> Timing {
        do {
            return try await observer.completed(start: start, minimum: minimum, returningTo: parent)
        } catch {
            let inside = parent == nil
            let reached = (try? check(inside)) != nil
            print(inside ? "Open" : "Return", "failed. Target window verified", reached)
            throw error
        }
    }
    try stream.addStreamOutput(observer, type: .screen, sampleHandlerQueue: observer.queue)
    try await stream.startCapture()
    var times = [Double]()
    do {
        try await pause(550)
        if search {
            try await lookup(
                product, pid: pid, focus: focus, size: size, runs: runs, window: window, observer: observer,
                config: config, check: check)
            try await stream.stopCapture()
            try closeFixture()
            return
        }
        print("target", product.rawValue, "size", size, "window", config.width, config.height)
        print("app,items,iteration,open_ms,up_ms,changed_pixels,min_band_pixels,frames")
        for i in 0...runs {
            var selection: Double?
            if let delay {
                try check(false)
                selection = try post(pid, key: 125)
                try await pause(delay)
            }
            try check(false)
            guard let parent = try observer.take().last?.label, !parent.isEmpty else { throw Failure.noFrames }
            let open = try product.enter(pid)
            let first = try await transition(
                start: open, minimum: size <= 1000 ? 740 : size <= 10000 ? 1350 : 2800)
            try check(true)
            if i == 0, product == .marta {
                try await verifyMarta(window, marker: folder.lastPathComponent)
                try await pause(500)
            }
            let up = try product.leave(pid)
            let second = try await transition(start: up, minimum: 650, parent: parent)
            try check(false)
            let cleared = String(format: "%.3f", second.listMS)
            let shown = String(format: "%.3f", second.labelMS)
            print("return_timing,\(product.rawValue),\(size),\(i),\(cleared),\(shown),\(second.labelPixels)")
            if let selection { print("selection to open ms", String(format: "%.3f", open - selection)) }
            print(
                "\(product.rawValue),\(size),\(i),\(String(format:"%.3f",first.elapsed)),\(String(format:"%.3f",second.elapsed)),\(first.count),\(first.contrast),\(first.captured)"
            )
            fflush(stdout)
            if i > 0 { times.append(first.elapsed) }
            try await pause(100 + (i * 37) % 120)
        }
        try await stream.stopCapture()
        if product == .marta { try await verifyMarta(window, marker: container.lastPathComponent) }
    } catch {
        try? await stream.stopCapture()
        throw error
    }
    try closeFixture()
    guard !times.isEmpty else { return }
    let sorted = times.sorted()
    print("repeat open median", (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) * 0.5)
}

#if CHECK_FRAMES
    try verifyFrameTimings()
#else
    if arguments == ["--input-counts"] {
        print(inputCounts())
        exit(0)
    }
    _ = BenchmarkInput.snapshot
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    Task { @MainActor in
        do {
            #if QUICK_OPEN
                try await quickOpenRun()
            #else
                try await run()
            #endif
            exit(0)
        } catch {
            print("Navigation benchmark failed:", error)
            exit(1)
        }
    }
    RunLoop.main.run()
#endif
