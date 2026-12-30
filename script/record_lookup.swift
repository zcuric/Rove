// From the checkout root, with the benchmark fixture already generated:
//   swift script/record_lookup.swift dist/Rove.app .build/LookupTake
//   swift script/record_lookup.swift --open dist/Rove.app .build/OpenTake
// Leave the keyboard and mouse idle. Requires existing Accessibility, event posting
// and screen recording access. No display capture, audio, pointer or global hotkeys.
//
// The new output directory gets finder/ and rove/, each with manifest.json and
// lossless 2x PNGs. In each manifest, keys[].ms and frames[].ms are relative to
// the completion of the first key-down post. Negative values are preroll. Hold
// each frame until the next display time (last until endMS). Do not use the frame
// number as a clock. selectedRow is in crop pixels, origin at the top left.
//
// --open writes first/{finder,rove} and repeat/{finder,rove}. "First" means
// first ⌘↓ in this window. Disk caches are warm. After one ⌘↑, both apps get
// another ⌘↓ with the same folder selected. selectedRow refers to the parent
// folder before the key. These two examples are not a benchmark distribution.
import AppKit
import CoreMedia
import ImageIO
import ScreenCaptureKit

enum Stop: Error {
    case usage, permissions, invalidFixture, invalidBundle, launch, userInput, existingWindow
    case wrongWindow(Int)
    case wrongList
    case unsafeCrop(Int)
    case invalidFrames(Int)
    case wrongSelection, output
}

let fm = FileManager.default
let root = URL(fileURLWithPath: fm.currentDirectoryPath).resolvingSymlinksInPath()
let folder = root.appendingPathComponent("BenchmarkScratch/RoveFixture50000/Records50000", isDirectory: true)
let container = folder.deletingLastPathComponent()
let query = "ledger-40138"  // First 50k prefix from benchmarks/navigation.swift.
let target = "Ledger-40138-agenda.json"
let size = CGSize(width: 1200, height: 720)
let scale = 2
var timebase = mach_timebase_info_data_t()
mach_timebase_info(&timebase)
let msPerTick = Double(timebase.numer) / Double(timebase.denom) * 1e-6

// Reject extra files, including hidden files other than Finder's view metadata.
// The recording never opens a document or uses its contents in a caption.
func verifyFixture() throws {
    guard folder.resolvingSymlinksInPath().path == folder.path,
        try fm.contentsOfDirectory(atPath: container.path).filter({ $0 != ".DS_Store" }) == [folder.lastPathComponent]
    else { throw Stop.invalidFixture }
    let extensions = ["txt", "md", "csv", "log", "json", "html"]
    let words = ["north", "inbox", "mint", "agenda", "pines", "morning", "delta", "coast"]
    var names = Set(try fm.contentsOfDirectory(atPath: folder.path))
    names.remove(".DS_Store")
    guard names.count == 50_000, names.contains(target) else { throw Stop.invalidFixture }
    for n in 0..<50_000 {
        let word = n % 1000 == 998 ? "triangulum50000x\(n)" : words[(n / 3) % words.count]
        let name = String(format: "Ledger-%05d", n) + "-\(word).\(extensions[n % extensions.count])"
        guard names.contains(name) else { throw Stop.invalidFixture }
    }
}

func command(_ executable: String, _ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw Stop.launch }
}

// Run a private copy without registering a new folder handler or Services.
func prepare(_ source: URL, in scratch: URL, id: String, start: URL) throws -> Process {
    try command("/usr/bin/codesign", ["--verify", "--deep", "--strict", source.path])
    let copy = scratch.appendingPathComponent("Lookup.app")
    try fm.copyItem(at: source, to: copy)
    let plist = copy.appendingPathComponent("Contents/Info.plist")
    guard plist.resolvingSymlinksInPath().path == plist.path,
        var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
            as? [String: Any],
        info["CFBundleIdentifier"] as? String == "local.rove.desktop",
        info["CFBundleExecutable"] as? String == "Rove"
    else { throw Stop.invalidBundle }
    info["CFBundleIdentifier"] = id
    for key in ["NSServices", "CFBundleDocumentTypes", "UTExportedTypeDeclarations"] {
        info.removeValue(forKey: key)
    }
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
    try command("/usr/bin/codesign", ["--force", "--sign", "-", "--timestamp=none", copy.path])
    let test = Process()
    test.executableURL = copy.appendingPathComponent("Contents/MacOS/Rove")
    test.arguments = [
        "-startup", "Choose folder…", "-startPath", start.path, "-browserMode", "list",
        "-inspector", "YES", "-preloadFolders", "YES", "-hidden", "NO", "-rememberRecent", "NO",
        "-rememberFolderViews", "NO", "-showRecent", "NO", "-rememberShelf", "NO", "-bookmarks", "<>",
    ]
    return test
}

func attribute(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else { return nil }
    return value
}

func elements(_ node: AXUIElement, _ key: String = kAXChildrenAttribute) -> [AXUIElement] {
    attribute(node, key) as? [AXUIElement] ?? []
}

func frame(_ node: AXUIElement) throws -> CGRect {
    var rect = CGRect.zero
    guard let p = attribute(node, kAXPositionAttribute), let s = attribute(node, kAXSizeAttribute),
        CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
        AXValueGetValue(p as! AXValue, .cgPoint, &rect.origin), AXValueGetValue(s as! AXValue, .cgSize, &rect.size),
        !rect.isEmpty
    else { throw Stop.unsafeCrop(#line) }
    return rect
}

func title(_ node: AXUIElement) -> String? { attribute(node, kAXTitleAttribute) as? String }

func fileTable(_ node: AXUIElement, in directory: URL = folder, depth: Int = 0) -> AXUIElement? {
    guard depth < 20 else { return nil }
    let role = attribute(node, kAXRoleAttribute) as? String
    if role == kAXTableRole || role == kAXOutlineRole {
        var count = 0
        guard AXUIElementGetAttributeValueCount(node, kAXRowsAttribute as CFString, &count) == .success else {
            return nil
        }
        if directory == folder { return count == 50_000 ? node : nil }
        guard count == 1, let row = elements(node, kAXRowsAttribute).first, filename(row) == folder.lastPathComponent
        else { return nil }
        return node
    }
    guard role != kAXToolbarRole, role != kAXRowRole else { return nil }
    for child in elements(node) {
        if let result = fileTable(child, in: directory, depth: depth + 1) { return result }
    }
    return nil
}

func filename(_ node: AXUIElement, depth: Int = 0) -> String? {
    guard depth < 6 else { return nil }
    for key in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
        if let value = attribute(node, key) as? String, value.hasPrefix("Ledger-") || value == folder.lastPathComponent
        {
            return value
        }
    }
    for child in elements(node).prefix(8) {
        if let value = filename(child, depth: depth + 1) { return value }
    }
    return nil
}

func nameCell(_ row: AXUIElement) throws -> CGRect {
    guard let cell = elements(row).first(where: { filename($0) != nil }) else { throw Stop.unsafeCrop(#line) }
    return try frame(cell).intersection(frame(row))
}

// Work in top-left screen points until the final conversion. Never infer the
// sidebar width from user preferences or include another column in the crop.
func visibleRows(_ table: AXUIElement, window: CGRect) throws -> [AXUIElement] {
    var rows = elements(table, kAXVisibleRowsAttribute)
    if rows.isEmpty {
        var firstRows: CFArray?
        guard AXUIElementCopyAttributeValues(table, kAXRowsAttribute as CFString, 0, 60, &firstRows) == .success,
            let candidates = firstRows as? [AXUIElement]
        else { throw Stop.wrongList }
        rows = try candidates.filter { try frame($0).intersects(window) }
    }
    // Finder can report scrolled rows above the title bar in AXVisibleRows.
    // Require names below the toolbar. Clip the last row to the visible
    // table area in cropRect so a partial row can be included safely.
    guard (8...80).contains(rows.count) else { throw Stop.wrongList }
    let complete = try rows.filter {
        let bounds = try nameCell($0)
        return bounds.minY > window.minY + 45 && bounds.minY < window.maxY - 2 && bounds.height > 8
    }
    guard let first = complete.first, complete.count >= 8 else { throw Stop.wrongList }
    print("Visible rows", complete.count, "starts at first entry", filename(first)?.hasPrefix("Ledger-00000-") == true)
    return complete
}

func selectedFolder(_ table: AXUIElement) throws -> CGRect {
    let rows = elements(table, kAXSelectedRowsAttribute)
    guard rows.count == 1, let row = rows.first, filename(row) == folder.lastPathComponent else {
        throw Stop.wrongSelection
    }
    return try nameCell(row)
}

func cropRect(_ table: AXUIElement, window: CGRect, opening: Bool = false) throws -> CGRect {
    if opening {
        // The parent has just one row. Restrict its empty space to the same
        // column and intersect again with the child list before export.
        let cell = try selectedFolder(table)
        let left = ceil(cell.minX) + 1
        let top = ceil(cell.minY)
        let rect = CGRect(x: left, y: top, width: floor(min(359, cell.maxX - left - 1)), height: 440)
        guard window.contains(rect), top > window.minY + 45, rect.width >= 185, rect.maxY <= window.maxY - 30
        else { throw Stop.unsafeCrop(#line) }
        return rect
    }
    let rows = try visibleRows(table, window: window)
    guard let first = rows.first, let last = rows.last else { throw Stop.wrongList }
    let start = try nameCell(first)
    let end = try nameCell(last)
    let left = ceil(max(start.minX, end.minX)) + 1
    let right = floor(min(start.maxX, end.maxX, left + 360)) - 1
    let top = ceil(start.minY)
    var bottom = floor(min(end.maxY, window.maxY - 2))
    if let parent = attribute(table, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() {
        let container = parent as! AXUIElement
        if attribute(container, kAXRoleAttribute) as? String == kAXScrollAreaRole {
            bottom = min(bottom, floor(try frame(container).maxY))
        }
    }
    let rect = CGRect(x: left, y: top, width: right - left, height: bottom - top)
    print("Name column", rect.size, "top offset", top - window.minY, "contained", window.contains(rect))
    guard window.contains(rect), top > window.minY + 45, right - left >= 185, bottom - top >= 340 else {
        throw Stop.unsafeCrop(#line)
    }
    return rect
}

// Check counts only. No user keystrokes or mouse positions are collected.
func inputCounts() -> [UInt32] {
    [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .mouseMoved].map {
        CGEventSource.counterForEventType(.hidSystemState, eventType: $0)
    }
}

@MainActor struct Window {
    let app: NSRunningApplication
    let browser: AXUIElement
    let element: AXUIElement
    let inputs: [UInt32]
    let finder: Bool
    var directory: URL
    var expected: String { directory.lastPathComponent + (finder ? "" : " — Rove") }

    func showing(_ location: URL) -> Window {
        var result = self
        result.directory = location
        return result
    }

    func check(_ bounds: CGRect? = nil) throws {
        guard inputs == inputCounts(), NSEvent.pressedMouseButtons == 0 else { throw Stop.userInput }
        guard !app.isTerminated, app.isActive,
            NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
            let focused = attribute(browser, kAXFocusedWindowAttribute), CFEqual(focused, element),
            title(element) == expected, attribute(element, kAXRoleAttribute) as? String == kAXWindowRole,
            attribute(element, kAXModalAttribute) as? Bool != true,
            !elements(element).contains(where: { attribute($0, kAXRoleAttribute) as? String == kAXSheetRole })
        else { throw Stop.wrongWindow(#line) }
        if let bounds, try frame(element) != bounds { throw Stop.wrongWindow(#line) }
    }

    // Synchronous AX calls to a busy Finder can stall the sender and change the
    // typing cadence. During the burst, verify the top window with WindowServer
    // metadata. A sheet or dialog in front of the fixture invalidates the take.
    @discardableResult
    func checkFront(_ window: SCWindow, knownLabels: Set<CGWindowID>? = nil) throws -> Set<CGWindowID> {
        guard inputs == inputCounts(), NSEvent.pressedMouseButtons == 0 else { throw Stop.userInput }
        guard app.isActive, NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
            throw Stop.wrongWindow(#line)
        }
        guard
            let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { throw Stop.wrongWindow(#line) }
        let items = info.filter {
            $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier
                && $0[kCGWindowLayer as String] as? Int == 0
        }
        guard let i = items.firstIndex(where: { $0[kCGWindowNumber as String] as? CGWindowID == window.windowID }),
            let rect = items[i][kCGWindowBounds as String] as? [String: Any],
            CGRect(dictionaryRepresentation: rect as CFDictionary) == window.frame
        else { throw Stop.wrongWindow(#line) }
        let labels = Set(items[..<i].compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        guard labels.count == i else { throw Stop.wrongWindow(#line) }
        if i > 0 {
            // Finder can draw a small label (66 × 20 points here) in front of
            // this window. Confirm the focused window again before proceeding.
            // Any sheet, another normal window or a focus change ends the take.
            guard
                items[..<i].allSatisfy({ item in
                    guard let raw = item[kCGWindowBounds as String] as? [String: Any],
                        let box = CGRect(dictionaryRepresentation: raw as CFDictionary)
                    else { return false }
                    return box.width <= 128 && box.height <= 24
                })
            else { throw Stop.wrongWindow(#line) }
            // During a burst, only the previously verified tiny windows may
            // remain visible. Re-querying Finder's full AX tree per keystroke
            // serializes the inputs behind its own filename selection work.
            if let knownLabels {
                guard labels.isSubset(of: knownLabels) else { throw Stop.wrongWindow(#line) }
                return labels
            }
            guard let focus = attribute(browser, kAXFocusedWindowAttribute), CFEqual(focus, element),
                attribute(element, kAXModalAttribute) as? Bool != true,
                !elements(element).contains(where: { attribute($0, kAXRoleAttribute) as? String == kAXSheetRole })
            else { throw Stop.wrongWindow(#line) }
        }
        return labels
    }

    func key(_ code: CGKeyCode, flags: CGEventFlags = [], text: String? = nil) throws -> UInt64 {
        var tick: UInt64 = 0
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
                throw Stop.permissions
            }
            event.flags = flags
            if let text {
                let bytes = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: bytes.count, unicodeString: bytes)
            }
            event.postToPid(app.processIdentifier)
            if down { tick = mach_absolute_time() }
        }
        return tick
    }

    func closeFixture() throws {
        if directory == container, title(element) == showing(folder).expected {
            try showing(folder).check()
        } else {
            try check()
        }
        guard finder, let button = attribute(element, kAXCloseButtonAttribute),
            CFGetTypeID(button) == AXUIElementGetTypeID(),
            AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success
        else { throw Stop.wrongWindow(#line) }
    }
}

func screens(_ pid: pid_t) async throws -> [SCWindow] {
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
    return content.windows.filter { $0.owningApplication?.processID == pid && $0.windowLayer == 0 }
}

// A stationary pointer can display a tooltip over a fixture. Keep the
// disposable window away from the pointer when the current screen permits.
@MainActor func positionFixture(_ window: AXUIElement, rect: CGRect) async {
    guard let pointer = CGEvent(source: nil)?.location, rect.insetBy(dx: -10, dy: -10).contains(pointer),
        let desktop = NSScreen.screens.first?.frame.maxY
    else { return }
    for screen in NSScreen.screens {
        let area = screen.visibleFrame
        let box = CGRect(x: area.minX, y: desktop - area.maxY, width: area.width, height: area.height).insetBy(
            dx: 4, dy: 4)
        guard box.contains(CGPoint(x: rect.midX, y: rect.midY)), box.width >= rect.width, box.height >= rect.height
        else { continue }
        for y in [box.maxY - rect.height, box.minY] {
            for x in [box.minX, box.maxX - rect.width] {
                var origin = CGPoint(x: x, y: y)
                guard !CGRect(origin: origin, size: rect.size).insetBy(dx: -10, dy: -10).contains(pointer),
                    let next = AXValueCreate(.cgPoint, &origin)
                else { continue }
                if AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, next) == .success {
                    try? await Task.sleep(for: .milliseconds(400))
                }
                return
            }
        }
    }
}

@MainActor func openFixture(_ test: Process?, start: URL, inputs: [UInt32]) async throws -> Window {
    let finder = test == nil
    let app: NSRunningApplication
    var previous = [AXUIElement]()
    var oldIDs = Set<CGWindowID>()
    if let test {
        guard inputCounts() == inputs else { throw Stop.userInput }
        try test.run()
        for _ in 0..<50 {
            if NSRunningApplication(processIdentifier: test.processIdentifier) != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        guard let launched = NSRunningApplication(processIdentifier: test.processIdentifier) else { throw Stop.launch }
        app = launched
    } else {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        else {
            throw Stop.launch
        }
        app = running
        let browser = AXUIElementCreateApplication(app.processIdentifier)
        guard let windows = attribute(browser, kAXWindowsAttribute) as? [AXUIElement] else {
            throw Stop.wrongWindow(#line)
        }
        previous = windows
        let originals = try await screens(app.processIdentifier)
        let reserved = [folder.lastPathComponent, start.lastPathComponent]
        guard !previous.contains(where: { reserved.contains(title($0) ?? "") }),
            !originals.contains(where: { reserved.contains($0.title ?? "") })
        else { throw Stop.existingWindow }
        oldIDs = Set(originals.map(\.windowID))
        guard inputCounts() == inputs else { throw Stop.userInput }
        try command("/usr/bin/open", start == folder ? ["-b", "com.apple.finder", folder.path] : ["-R", folder.path])
    }
    let browser = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(browser, 1)
    for _ in 0..<60 {
        try await Task.sleep(for: .milliseconds(100))
        guard inputCounts() == inputs else { throw Stop.userInput }
        guard app.isActive, let focused = attribute(browser, kAXFocusedWindowAttribute),
            CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { continue }
        let win = Window(
            app: app, browser: browser, element: focused as! AXUIElement, inputs: inputs, finder: finder,
            directory: start)
        guard title(win.element) == win.expected else { continue }
        try win.check()
        let before = try frame(win.element)
        let windows = try await screens(app.processIdentifier)
        guard let current = windows.first(where: { $0.title == win.expected && $0.frame == before }) else { continue }
        guard !previous.contains(where: { CFEqual($0, win.element) }), !oldIDs.contains(current.windowID) else {
            throw Stop.existingWindow
        }
        try win.check()
        var requested = size
        _ = AXUIElementSetAttributeValue(win.element, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &requested)!)
        try await Task.sleep(for: .milliseconds(900))
        try win.check()
        await positionFixture(win.element, rect: try frame(win.element))
        try win.check()
        if finder, fileTable(win.element, in: start) == nil {
            _ = try win.key(19, flags: .maskCommand)  // ⌘2, List view in the fresh fixture window only.
        }
        try await Task.sleep(for: .milliseconds(1600))
        try win.check()
        return win
    }
    throw Stop.launch
}

struct Frame {
    let tick: UInt64
    let pixels: Data
}

// Keep only the allowlisted rectangle. Never persist whole windows, even to a
// temporary file. Copy rows without stride padding and encode after the take.
final class Recorder: NSObject, SCStreamOutput {
    let queue = DispatchQueue(label: "local.rove.lookup", qos: .userInitiated)
    let rect: CGRect
    private var frames = [Frame]()
    private var invalid = false

    init(_ rect: CGRect) { self.rect = rect }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !invalid, sample.isValid,
            let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let meta = list.first, meta[.status] as? Int == SCFrameStatus.complete.rawValue
        else { return }
        let stride = Int(rect.width) * 4
        let count = stride * Int(rect.height)
        guard let tick = meta[.displayTime] as? UInt64, tick > (frames.last?.tick ?? 0),
            let image = sample.imageBuffer, CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA,
            CVPixelBufferGetWidth(image) == Int(size.width) * scale,
            CVPixelBufferGetHeight(image) == Int(size.height) * scale,
            CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess
        else {
            invalid = true
            return
        }
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(image) else {
            invalid = true
            return
        }
        let sourceStride = CVPixelBufferGetBytesPerRow(image)
        let start = base + Int(rect.minY) * sourceStride + Int(rect.minX) * 4
        var pixels = Data(count: count)
        pixels.withUnsafeMutableBytes { dst in
            for y in 0..<Int(rect.height) {
                memcpy(dst.baseAddress! + y * stride, start + y * sourceStride, stride)
            }
        }
        // The window server reports updates outside the recording rectangle as
        // well. Preserve the first timestamp of each distinct crop and hold it
        // until its pixels change. The player uses timestamps, never frame count.
        if frames.last?.pixels == pixels { return }
        guard (frames.count + 1) * count < 512 * 1024 * 1024 else {
            invalid = true
            return
        }
        frames.append(Frame(tick: tick, pixels: pixels))
    }

    func snapshot() throws -> [Frame] {
        try queue.sync {
            guard !invalid, !frames.isEmpty else {
                print("Recorder invalid", invalid, "samples", frames.count, "size", rect.size)
                throw Stop.invalidFrames(#line)
            }
            return frames
        }
    }
}

enum Action: String {
    case lookup, first
    case reopen = "repeat"

    var labels: [String] { self == .lookup ? query.map(String.init) : ["⌘↓"] }
}

struct Take {
    let action: Action
    let frames: [Frame]
    let keys: [UInt64]
    let end: UInt64
    let crop: CGRect
    let clip: CGRect
    let selected: CGRect
    let visibleMS: Double?

    func save(_ directory: URL) throws {
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        let width = Int(crop.width)
        let height = Int(crop.height)
        let bitmap = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        func stamp(_ tick: UInt64, _ field: String, _ value: String) -> [String: Any] {
            ["ms": (Double(tick) - Double(keys[0])) * msPerTick, "tick": tick, field: value]
        }
        var times = [[String: Any]]()
        for (index, frame) in frames.enumerated() {
            let name = String(format: "%04d.png", index)
            try autoreleasepool {
                guard let provider = CGDataProvider(data: frame.pixels as CFData),
                    let image = CGImage(
                        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: bitmap),
                        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
                    let clipped = image.cropping(to: clip),
                    let out = CGImageDestinationCreateWithURL(
                        directory.appendingPathComponent(name) as CFURL, "public.png" as CFString, 1, nil)
                else { throw Stop.output }
                CGImageDestinationAddImage(out, clipped, nil)
                guard CGImageDestinationFinalize(out) else { throw Stop.output }
            }
            times.append(stamp(frame.tick, "file", name))
        }
        var manifest: [String: Any] = [
            "width": Int(clip.width), "height": Int(clip.height), "scale": scale, "msPerTick": msPerTick,
            "action": action.rawValue, "target": action == .lookup ? target : folder.lastPathComponent,
            "selectedRow": ["x": 0, "y": selected.minY, "width": clip.width, "height": selected.height],
            "keys": zip(keys, action.labels).map { stamp($0, "key", $1) }, "frames": times,
            "endMS": Double(end - keys[0]) * msPerTick,
        ]
        if action == .lookup { manifest["query"] = query }
        if let visibleMS { manifest["stableRowsMS"] = visibleMS }
        try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            .write(to: directory.appendingPathComponent("manifest.json"), options: .withoutOverwriting)
    }
}

// Verify the first ten rows by name. Check the lettering of three separated
// rows as well, so an AX update with an empty list cannot pass. These timings
// describe this take only. They are distinct from the published benchmark.
func paintedRows(
    _ table: AXUIElement, window: CGRect, crop: CGRect, safe: CGRect, frames: [Frame], start: UInt64
) throws -> Double {
    let rows = try visibleRows(table, window: window)
    guard rows.count >= 10, let before = frames.last(where: { $0.tick < start }), let last = frames.last else {
        throw Stop.invalidFrames(#line)
    }
    let stride = Int(crop.width) * scale * 4
    var stable = start
    for (index, row) in rows.prefix(10).enumerated() {
        guard filename(row)?.hasPrefix(String(format: "Ledger-%05d-", index)) == true else { throw Stop.wrongList }
        guard [2, 5, 9].contains(index) else { continue }
        let cell = try nameCell(row).intersection(safe)
        guard cell.width >= 170, cell.height >= 12 else {
            print("safe cell", index, cell.size)
            throw Stop.unsafeCrop(#line)
        }
        let x = Int(ceil(cell.minX - crop.minX)) * scale
        let y0 = Int(ceil(cell.minY - crop.minY + 2)) * scale
        let y1 = Int(floor(cell.maxY - crop.minY - 2)) * scale
        var changes = [Int]()
        for y in y0..<y1 {
            for col in (x + 54 * scale)..<(x + 165 * scale) {
                let i = y * stride + col * 4 + 1
                if abs(Int(before.pixels[i]) - Int(last.pixels[i])) >= 60 { changes.append(i) }
            }
        }
        guard changes.count >= 100 else {
            print("Unconfirmed row", index, "pixel changes", changes.count)
            throw Stop.invalidFrames(#line)
        }
        var tick: UInt64?
        for image in frames.reversed() where image.tick >= start {
            var matches = 0
            for i in changes where abs(Int(image.pixels[i]) - Int(last.pixels[i])) <= 26 { matches += 1 }
            guard matches * 10 >= changes.count * 9 else { break }
            tick = image.tick
        }
        guard let tick else { throw Stop.invalidFrames(#line) }
        stable = max(stable, tick)
    }
    return Double(stable - start) * msPerTick
}

@MainActor func perform(_ action: Action, in win: Window, window: SCWindow) async throws -> [UInt64] {
    let labels = try win.checkFront(window)
    if action != .lookup {
        guard let table = fileTable(win.element, in: container) else { throw Stop.wrongList }
        _ = try selectedFolder(table)
        try win.check(window.frame)
        return [try win.key(125, flags: .maskCommand)]
    }
    let codes: [CGKeyCode] = [37, 14, 2, 5, 14, 15, 27, 21, 29, 18, 20, 28]
    var keys = [UInt64]()
    for (code, letter) in zip(codes, query) {
        if let first = keys.first {
            let remaining = Double(keys.count) * 55 - Double(mach_absolute_time() - first) * msPerTick
            if remaining > 0 { try await Task.sleep(for: .milliseconds(remaining)) }
        }
        try win.checkFront(window, knownLabels: labels)
        keys.append(try win.key(code, text: String(letter)))
    }
    return keys
}

@MainActor func record(_ win: Window, action: Action) async throws -> Take {
    let bounds = try frame(win.element)
    let windows = try await screens(win.app.processIdentifier)
    let matches = windows.filter { $0.frame == bounds && $0.title == win.expected && $0.isOnScreen }
    guard bounds.size == size, matches.count == 1, let window = matches.first else {
        print("Fixture window points", bounds.size, "matches", matches.count)
        throw Stop.wrongWindow(#line)
    }
    try win.check(bounds)
    guard let table = fileTable(win.element, in: win.directory) else { throw Stop.wrongList }
    let opening = action != .lookup
    let parentRow = opening ? try selectedFolder(table) : nil
    let crop = try cropRect(table, window: bounds, opening: opening)
    let transform = CGAffineTransform(scaleX: CGFloat(scale), y: CGFloat(scale))
    let local = crop.offsetBy(dx: -bounds.minX, dy: -bounds.minY).applying(transform)
    guard local == local.integral else { throw Stop.unsafeCrop(#line) }
    let recorder = Recorder(local)
    let config = SCStreamConfiguration()
    config.width = Int(size.width) * scale
    config.height = Int(size.height) * scale
    config.pixelFormat = kCVPixelFormatType_32BGRA
    config.colorSpaceName = CGColorSpace.sRGB
    config.minimumFrameInterval = CMTime(value: 1, timescale: 120)
    config.queueDepth = 6
    config.showsCursor = false
    config.scalesToFit = true
    config.capturesAudio = false
    config.ignoreShadowsSingleWindow = true
    config.ignoreGlobalClipSingleWindow = true
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let stream = SCStream(filter: filter, configuration: config, delegate: nil)
    try stream.addStreamOutput(recorder, type: .screen, sampleHandlerQueue: recorder.queue)
    try win.check(bounds)
    try await stream.startCapture()
    let keys: [UInt64]
    let end: UInt64
    do {
        try await Task.sleep(for: .milliseconds(opening ? 1000 : 850))
        _ = try recorder.snapshot()
        try win.check(bounds)
        keys = try await perform(action, in: win, window: window)
        for _ in 0..<(opening ? 25 : 15) {
            try await Task.sleep(for: .milliseconds(opening ? 100 : 150))
            try win.checkFront(window)
        }
        end = mach_absolute_time()
        try await stream.stopCapture()
    } catch {
        try? await stream.stopCapture()
        throw error
    }
    let child = win.showing(folder)
    try child.check(bounds)
    let frames = try recorder.snapshot().filter { $0.tick <= end }
    guard let first = frames.first, let last = frames.last, first.tick < keys[0], last.tick > keys.last!,
        first.pixels != last.pixels
    else { throw Stop.invalidFrames(#line) }
    let marker: CGRect
    let safe: CGRect
    var visibleMS: Double?
    if let parentRow {
        guard let contents = fileTable(win.element) else { throw Stop.wrongList }
        safe = try crop.intersection(cropRect(contents, window: bounds))
        print("Crop", crop.size, "overlap", safe.size, "marker", safe.intersection(parentRow).height)
        guard safe.width >= 185, safe.height >= 340, safe.intersection(parentRow).height >= 12 else {
            throw Stop.unsafeCrop(#line)
        }
        marker = parentRow
        visibleMS = try paintedRows(contents, window: bounds, crop: crop, safe: safe, frames: frames, start: keys[0])
    } else {
        let selected = elements(table, kAXSelectedRowsAttribute)
        guard selected.count == 1, let row = selected.first, let name = filename(row),
            name == target || name == (target as NSString).deletingPathExtension
        else { throw Stop.wrongSelection }
        marker = try nameCell(row)
        print(
            "Selection in crop", marker.offsetBy(dx: -crop.minX, dy: -crop.minY), "size", crop.size, "relative top",
            marker.minY - bounds.minY)
        guard marker.minX <= crop.minX, marker.maxX >= crop.maxX,
            marker.minY >= crop.minY - 2, marker.maxY <= crop.maxY + 2
        else { throw Stop.unsafeCrop(#line) }
        safe = crop
    }
    let clip = safe.offsetBy(dx: -crop.minX, dy: -crop.minY).applying(transform)
    let label = marker.intersection(safe).offsetBy(dx: -safe.minX, dy: -safe.minY).applying(transform)
    try child.check(bounds)
    print(
        win.finder ? "Finder" : "Rove", action.rawValue, Int(clip.width), "×", Int(clip.height), frames.count, "frames")
    if let visibleMS { print("Stable filename rows after ⌘↓", visibleMS, "ms") }
    return Take(
        action: action, frames: frames, keys: keys, end: end, crop: local, clip: clip, selected: label,
        visibleMS: visibleMS)
}

@MainActor func capture(_ win: Window) async throws -> [Take] {
    if win.directory == folder { return [try await record(win, action: .lookup)] }
    try win.check()
    guard let table = fileTable(win.element, in: container) else { throw Stop.wrongList }
    if elements(table, kAXSelectedRowsAttribute).isEmpty {
        try win.check()
        _ = try win.key(125)  // Select the sole child. The inspector may begin reading it now.
    }
    try await Task.sleep(for: .milliseconds(500))
    let first = try await record(win, action: .first)
    try win.showing(folder).check()
    _ = try win.key(126, flags: .maskCommand)
    try await Task.sleep(for: .milliseconds(1000))
    try win.check()
    let second = try await record(win, action: .reopen)
    guard first.clip.size == second.clip.size else { throw Stop.unsafeCrop(#line) }
    return [first, second]
}

@MainActor func run() async throws {
    var args = CommandLine.arguments.dropFirst()
    let opening = args.first == "--open"
    if opening { args = args.dropFirst() }
    guard args.count == 2, let path = args.first, let destination = args.last else { throw Stop.usage }
    guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess(), CGPreflightPostEventAccess() else {
        throw Stop.permissions
    }
    let source = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    let out = URL(fileURLWithPath: destination, isDirectory: true)
    guard source.pathExtension == "app", !fm.fileExists(atPath: out.path) else { throw Stop.usage }
    try verifyFixture()
    let id = "local.rove.lookup." + UUID().uuidString.lowercased()
    let scratch = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(id)
    try fm.createDirectory(at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer {
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            UserDefaults.standard.removePersistentDomain(forName: id)
            try? fm.removeItem(at: scratch)
        }
    }
    let start = opening ? container : folder
    let test = try prepare(source, in: scratch, id: id, start: start)
    let inputs = inputCounts()
    print("Checking Finder fixture")
    let finder = try await openFixture(nil, start: start, inputs: inputs)
    let finderTakes: [Take]
    do {
        finderTakes = try await capture(finder)
    } catch {
        try? finder.closeFixture()
        throw error
    }
    try finder.closeFixture()
    defer { if test.isRunning { test.terminate() } }
    print("Checking Rove fixture")
    let rove = try await openFixture(test, start: start, inputs: inputs)
    let roveTakes = try await capture(rove)
    guard rove.app.terminate() else { throw Stop.launch }
    for _ in 0..<60 where test.isRunning { try await Task.sleep(for: .milliseconds(100)) }
    guard !test.isRunning else { throw Stop.launch }
    try verifyFixture()
    try fm.createDirectory(at: out, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    for (a, b) in zip(finderTakes, roveTakes) {
        let directory = opening ? out.appendingPathComponent(a.action.rawValue) : out
        if opening { try fm.createDirectory(at: directory, withIntermediateDirectories: false) }
        try a.save(directory.appendingPathComponent("finder"))
        try b.save(directory.appendingPathComponent("rove"))
    }
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        try await run()
        exit(0)
    } catch {
        print("Recording failed:", error)
        exit(1)
    }
}
RunLoop.main.run()
