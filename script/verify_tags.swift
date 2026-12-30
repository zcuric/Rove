// From the repository root, leave the keyboard and pointer idle and run
// swift script/verify_tags.swift [--shortcuts] [--screenshots NEW_DIRECTORY] [dist/Rove.app]
// swift script/verify_tags.swift --subfolders [--screenshots NEW_DIRECTORY] [dist/Rove.app]
// swift script/verify_tags.swift --columns [--screenshots NEW_DIRECTORY] [dist/Rove.app]
// --columns alternates between 73 matches and one, checking column edges and selection.
// --subfolders runs only the toolbar search check, using generated, tagged WAVs.
// xcrun swift -O script/verify_tags.swift --frames [dist/Rove.app]
// --frames checks visible changes during repeated edits and never saves images.
// Requires existing Accessibility access. PNGs and --frames need Screen Recording.
// PID-targeted events test Rove's handling once macOS delivers the shortcut.
// They cannot tell whether Mission Control intercepts physical Control-number keys.
import AVFoundation
import AppKit
import ScreenCaptureKit

enum Failure: Error {
    case usage, permissions, badBundle, signature, interrupted, unexpectedWindow, unexpectedFocus
    case missingPalette, fixture, captureTarget, quit, unstableResults, unstableColumns
    case timeout(String)
}

let note = "Pier notes.md"
let other = "Bay.md"
let sample = Data("# Pier notes\n\nA calm morning by the ferry.\n".utf8)
let songs = ["Pier Dawn.wav", "Pier Wave.wav", "Pier.wav"]

func album(_ folder: URL) -> URL {
    folder.appendingPathComponent("Albums/Live", isDirectory: true)
}

func createAlbum(_ folder: URL, red: String) throws {
    let tracks = album(folder)
    try FileManager.default.createDirectory(at: tracks, withIntermediateDirectories: true)
    let song = tracks.appendingPathComponent(songs[0])
    do {
        let file = try AVAudioFile(
            forWriting: song,
            settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            ])
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 44_100),
            let samples = buffer.floatChannelData
        else { throw Failure.fixture }
        buffer.frameLength = buffer.frameCapacity
        samples[0].update(repeating: 0, count: Int(buffer.frameLength))
        try file.write(from: buffer)
    }
    try (song as NSURL).setResourceValue([red], forKey: .tagNamesKey)
    try FileManager.default.copyItem(at: song, to: tracks.appendingPathComponent(songs[1]))
    for name in songs.prefix(2) {
        guard try Tags(tracks.appendingPathComponent(name)).names == [red] else { throw Failure.fixture }
    }
}

func sign(_ arguments: [String]) throws {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    task.arguments = arguments
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw Failure.signature }
}

func attr(_ node: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, name as CFString, &value) == .success else { return nil }
    return value
}

func element(_ node: AXUIElement, _ name: String) -> AXUIElement? {
    guard let value = attr(node, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

func children(_ node: AXUIElement) -> [AXUIElement] {
    attr(node, kAXChildrenAttribute) as? [AXUIElement] ?? []
}

func role(_ node: AXUIElement) -> String? { attr(node, kAXRoleAttribute) as? String }

func find(_ node: AXUIElement, role wanted: String? = nil, label: String? = nil, depth: Int = 0) -> AXUIElement? {
    guard depth < 22, let kind = role(node) else { return nil }
    if wanted == nil || kind == wanted {
        guard let label else { return node }
        for key in [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute] {
            if let text = attr(node, key) as? String, text.contains(label) { return node }
        }
    }
    for child in children(node) {
        if let match = find(child, role: wanted, label: label, depth: depth + 1) { return match }
    }
    return nil
}

// Recreate the URL for each read. A cached resource value can outlive a tag edit.
// Some volumes expose a tag's color through the metadata suffix while the legacy
// label number stays zero. Never read or print metadata outside the two fixtures.
struct Tags {
    let names: [String]
    let label: Int
    let stored: [String]

    init(_ url: URL) throws {
        let fresh = URL(fileURLWithPath: url.path, isDirectory: false)
        guard fresh.resolvingSymlinksInPath().path == fresh.path else { throw Failure.fixture }
        let values = try fresh.resourceValues(forKeys: [.tagNamesKey, .labelNumberKey])
        names = values.tagNames ?? []
        label = values.labelNumber ?? 0
        var data = Data(count: 4096)
        let size = data.withUnsafeMutableBytes {
            getxattr(fresh.path, "com.apple.metadata:_kMDItemUserTags", $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW)
        }
        if size > 0 {
            stored = try PropertyListSerialization.propertyList(from: data.prefix(size), format: nil) as? [String] ?? []
        } else {
            stored = []
        }
    }

    var empty: Bool { names.isEmpty && label == 0 && stored.isEmpty }

    func red(_ localized: String) -> Bool {
        guard names == [localized], label == 0 || label == 6 else { return false }
        if stored.isEmpty || stored == names { return label == 6 }
        return stored == [localized + "\n6"]
    }
}

func inputCounts() -> [UInt32] {
    [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .mouseMoved].map {
        CGEventSource.counterForEventType(.hidSystemState, eventType: $0)
    }
}

func rect(_ node: AXUIElement) throws -> CGRect {
    var frame = CGRect.zero
    guard let origin = attr(node, kAXPositionAttribute), let size = attr(node, kAXSizeAttribute),
        CFGetTypeID(origin) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
        AXValueGetValue(origin as! AXValue, .cgPoint, &frame.origin),
        AXValueGetValue(size as! AXValue, .cgSize, &frame.size), !frame.isEmpty
    else { throw Failure.captureTarget }
    return frame
}

// Compare just the result rows and upper inspector. Keep the first and last
// sample grids in memory, never the window image. All state belongs to queue.
final class FrameProbe: NSObject, SCStreamOutput, @unchecked Sendable {
    private struct Metrics {
        var count = 0, broad = 0, blanks = 0
        var peakStep = 0.0, peakBaseline = 0.0
    }

    private final class Region {
        let name: String
        let x: StrideTo<Int>, y: StrideTo<Int>
        var first: [UInt32] = []
        var last: [UInt32] = []
        var baseEdges = 0
        var metrics = [Metrics](repeating: Metrics(), count: 4)

        init(_ name: String, _ points: CGRect, scale: CGFloat) {
            self.name = name
            let step = max(2, Int(scale * 1.5))
            x = stride(from: Int(points.minX * scale), to: Int(points.maxX * scale), by: step)
            y = stride(from: Int(points.minY * scale), to: Int(points.maxY * scale), by: step)
        }

        // Ignore small differences in antialiasing and translucent materials.
        private func changed(_ a: UInt32, _ b: UInt32) -> Bool {
            if a == b { return false }
            return abs(Int(a & 255) - Int(b & 255)) >= 20
                || abs(Int((a >> 8) & 255) - Int((b >> 8) & 255)) >= 20
                || abs(Int((a >> 16) & 255) - Int((b >> 16) & 255)) >= 20
        }

        func inspect(_ pixels: UnsafePointer<UInt32>, pitch: Int, phase: Int) {
            var current = [UInt32]()
            current.reserveCapacity(last.count)
            var steps = 0
            var deviation = 0
            var edges = 0
            for row in y {
                let start = current.count
                for column in x {
                    let color = pixels[row * pitch + column]
                    let i = current.count
                    if i > start && changed(color, current[i - 1]) { edges += 1 }
                    if !last.isEmpty {
                        if changed(color, last[i]) { steps += 1 }
                        if changed(color, first[i]) { deviation += 1 }
                    }
                    current.append(color)
                }
            }
            if first.isEmpty {
                first = current
                baseEdges = edges
            }
            last = current
            let step = Double(steps) / Double(current.count)
            let delta = Double(deviation) / Double(current.count)
            metrics[phase].count += 1
            metrics[phase].peakStep = max(metrics[phase].peakStep, step)
            metrics[phase].peakBaseline = max(metrics[phase].peakBaseline, delta)
            if step >= 0.08 { metrics[phase].broad += 1 }
            if edges * 8 < baseEdges && delta > 0.005 { metrics[phase].blanks += 1 }
        }

        func report() -> Bool {
            print(name, "pixels/frame", first.count, "baseline edges", baseEdges)
            for (i, phase) in ["baseline", "writes", "writes+edit", "settle"].enumerated() {
                let m = metrics[i]
                print(
                    " ", phase, "frames", m.count,
                    String(format: "peak step %.3f%% vs baseline %.3f%%", m.peakStep * 100, m.peakBaseline * 100),
                    "steps ≥8%", m.broad, "near-blank", m.blanks)
            }
            // A stable window may emit no new frames during unrelated writes.
            // Require sampling during edits and reject repeated large changes
            // or a loss of more than seven eighths of the initial edge detail.
            return baseEdges >= 15 && metrics[2].count >= 5
                && metrics.allSatisfy { $0.blanks == 0 } && metrics.reduce(0) { $0 + $1.broad } < 4
        }
    }

    let queue = DispatchQueue(label: "local.rove.framecheck", qos: .userInitiated)
    private let regions: [Region]
    private let width: Int, height: Int
    private var phase = 0
    private var invalid = 0

    init(_ config: SCStreamConfiguration, scale: CGFloat, names: CGRect, inspector: CGRect) {
        width = config.width
        height = config.height
        regions = [Region("Song rows", names, scale: scale), Region("Inspector", inspector, scale: scale)]
    }

    func mark(_ phase: Int) { queue.sync { self.phase = phase } }
    var ready: Bool { queue.sync { !regions[0].first.isEmpty } }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
            let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let raw = list.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw),
            status == .complete || status == .started
        else { return }
        guard let image = sample.imageBuffer,
            CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA,
            CVPixelBufferGetWidth(image) == width, CVPixelBufferGetHeight(image) == height,
            CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess
        else {
            invalid += 1
            return
        }
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let pixels = CVPixelBufferGetBaseAddress(image)?.assumingMemoryBound(to: UInt32.self) else {
            invalid += 1
            return
        }
        let pitch = CVPixelBufferGetBytesPerRow(image) / 4
        for region in regions { region.inspect(pixels, pitch: pitch, phase: phase) }
    }

    func report() -> Bool {
        queue.sync {
            print("Incomplete pixel buffers", invalid)
            return regions.map { $0.report() }.allSatisfy { $0 }
        }
    }
}

@MainActor struct TestWindow {
    let app: NSRunningApplication
    let ax: AXUIElement
    let folder: URL
    let inputs: [UInt32]
    let output: URL?
    let frames: Bool
    var target: URL { folder.appendingPathComponent(note) }
    var control: URL { folder.appendingPathComponent(other) }
    var windows: [AXUIElement] { attr(ax, kAXWindowsAttribute) as? [AXUIElement] ?? [] }
    var focus: AXUIElement? { element(ax, kAXFocusedUIElementAttribute) }

    func check(_ window: AXUIElement) throws {
        guard inputCounts() == inputs, NSEvent.pressedMouseButtons == 0, app.isActive, !app.isTerminated,
            NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
            NSEvent.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty
        else { throw Failure.interrupted }
        guard windows.count == 1, let focused = element(ax, kAXFocusedWindowAttribute), CFEqual(focused, window),
            attr(window, kAXTitleAttribute) as? String == folder.lastPathComponent + " — Rove",
            role(window) == kAXWindowRole, attr(window, kAXModalAttribute) as? Bool != true,
            attr(window, kAXSubroleAttribute) as? String != kAXSystemDialogSubrole,
            !children(window).contains(where: { role($0) == kAXSheetRole })
        else { throw Failure.unexpectedWindow }
    }

    func wait(_ step: String, _ window: AXUIElement, until ready: () throws -> Bool) async throws {
        for _ in 0..<70 {
            try check(window)
            if try ready() { return }
            try await Task.sleep(for: .milliseconds(80))
        }
        throw Failure.timeout(step)
    }

    func selected() -> Bool {
        guard let table = focus, role(table) == kAXTableRole || role(table) == kAXOutlineRole,
            let rows = attr(table, kAXSelectedRowsAttribute) as? [AXUIElement], rows.count == 1,
            let first = rows.first
        else { return false }
        return find(first, label: note) != nil
    }

    func key(
        _ window: AXUIElement, _ code: CGKeyCode, _ flags: CGEventFlags = [], text: String? = nil,
        delay: Int = 160, expecting: (() -> Bool)? = nil
    ) async throws {
        try check(window)
        guard expecting?() ?? selected() else { throw Failure.unexpectedFocus }
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
                throw Failure.permissions
            }
            event.flags = flags
            if let text {
                let bytes = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: bytes.count, unicodeString: bytes)
            }
            event.postToPid(app.processIdentifier)
        }
        try await Task.sleep(for: .milliseconds(delay))
    }

    @available(macOS 14, *)
    func captureTarget(_ window: AXUIElement, frame: CGRect) async throws -> (SCContentFilter, SCStreamConfiguration) {
        try check(window)
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let candidates = content.windows.filter {
            $0.owningApplication?.processID == app.processIdentifier && $0.windowLayer == 0
                && $0.isOnScreen && (!frames || $0.title == folder.lastPathComponent + " — Rove")
                && abs($0.frame.minX - frame.minX) < 1 && abs($0.frame.minY - frame.minY) < 1
                && abs($0.frame.width - frame.width) < 1 && abs($0.frame.height - frame.height) < 1
        }
        guard candidates.count == 1, let target = candidates.first else { throw Failure.captureTarget }
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        guard (1...4).contains(scale) else { throw Failure.captureTarget }
        config.width = Int(frame.width * scale)
        config.height = Int(frame.height * scale)
        config.scalesToFit = true
        config.showsCursor = false
        config.capturesAudio = false
        if #available(macOS 14.2, *) { config.includeChildWindows = false }
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        try check(window)
        guard try rect(window) == frame else { throw Failure.captureTarget }
        return (filter, config)
    }

    func capture(_ name: String, _ window: AXUIElement) async throws {
        guard let output else { return }
        guard #available(macOS 14, *) else { throw Failure.captureTarget }
        try await Task.sleep(for: .milliseconds(240))
        try check(window)
        let (filter, config) = try await captureTarget(window, frame: rect(window))
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter, configuration: config)
        try check(window)
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw Failure.captureTarget
        }
        try png.write(to: output.appendingPathComponent(name + ".png"), options: .withoutOverwriting)
    }

    func shortcuts(_ window: AXUIElement) async throws {
        func quickOpen() -> Bool { editing("") && find(window, role: kAXTableRole, label: "Matching files") != nil }
        func reading() -> Bool {
            find(window, role: kAXButtonRole, label: "Close preview") != nil
                && find(window, role: kAXTextAreaRole, label: "A calm morning by the ferry.") != nil
        }

        try await key(window, 35, .maskCommand, text: "p")
        try await wait("⌘P Quick Open", window, until: quickOpen)
        try await key(window, 53, expecting: quickOpen)
        try await wait("Quick Open dismissed", window, until: selected)
        try await key(window, 35, .maskShift, text: "P")
        try await wait("⇧P entered a capital P", window) { editing("P") }
        try await key(window, 53, expecting: { editing("P") })
        try await wait("Search dismissed", window, until: selected)
        try await key(window, 49)
        try await wait("Space opened the selected note", window, until: reading)
        try await key(window, 49, expecting: reading)
        try await wait("Space closed the preview", window, until: selected)
        print("Verified ⌘P Quick Open, ⇧P search and Space preview.")
    }

    func rows(_ table: AXUIElement) -> [AXUIElement]? { attr(table, kAXRowsAttribute) as? [AXUIElement] }
    func focused(_ node: AXUIElement) -> Bool { focus.map { CFEqual($0, node) } == true }
    func editing(_ value: String) -> Bool {
        guard let field = focus, role(field) == kAXTextFieldRole else { return false }
        return (attr(field, kAXValueAttribute) as? String ?? "") == value
    }
    func selectedSong(_ table: AXUIElement) -> String? {
        guard let selection = attr(table, kAXSelectedRowsAttribute) as? [AXUIElement],
            selection.count == 1, let row = selection.first
        else { return nil }
        return songs.first { find(row, label: $0) != nil }
    }

    func verifyFrames(_ window: AXUIElement, _ list: AXUIElement, _ editor: AXUIElement, _ chosen: String) async throws
    {
        try await Task.sleep(for: .milliseconds(650))
        try check(window)
        guard #available(macOS 14, *), let visibleRows = rows(list), visibleRows.count == 2,
            focused(editor), editing("pier"), selectedSong(list) == chosen
        else { throw Failure.unexpectedFocus }
        let frame = try rect(window)
        let bounds = CGRect(origin: .zero, size: frame.size)
        let rowBounds = try rect(visibleRows[0]).union(rect(visibleRows[1]))
            .offsetBy(dx: -frame.minX, dy: -frame.minY)
        let names = CGRect(
            x: max(rowBounds.minX + 6, 8), y: rowBounds.minY + 1,
            width: min(390, rowBounds.width - 15), height: rowBounds.height - 2)
        let inspector = CGRect(
            x: bounds.width - 240, y: max(names.minY - 24, 95),
            width: 220, height: min(350, bounds.height - names.minY - 70))
        guard bounds.contains(names), bounds.contains(inspector), names.minY > 66, names.width >= 150,
            names.height > 32, names.height < 155, inspector.height > 100, inspector.minX > names.maxX
        else { throw Failure.captureTarget }

        let (filter, config) = try await captureTarget(window, frame: frame)
        config.queueDepth = 5
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.minimumFrameInterval = CMTime(value: 1, timescale: 120)
        let probe = FrameProbe(config, scale: CGFloat(filter.pointPixelScale), names: names, inspector: inspector)
        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream.addStreamOutput(probe, type: .screen, sampleHandlerQueue: probe.queue)
        try check(window)
        guard try rect(window) == frame else { throw Failure.captureTarget }
        try await stream.startCapture()
        var samples = 0
        var writes = 0
        var empty = 0
        var missing = 0
        var wrong = 0
        var edits = 0
        var lostFocus = 0
        defer {
            print(
                "AX samples", samples, "writes", writes, "edits", edits, "empty", empty, "incomplete", missing,
                "focus gaps", lostFocus, "selection gaps", wrong)
        }
        do {
            try await wait("First window frame", window) { probe.ready }
            for _ in 0..<10 {
                try await Task.sleep(for: .milliseconds(30))
                try check(window)
            }
            let tracks = album(folder)
            guard tracks.resolvingSymlinksInPath().path == tracks.path else { throw Failure.fixture }
            let start = ContinuousClock.now
            var nextWrite = start
            var nextEdit = start.advanced(by: .seconds(2))
            var expected = "pier"
            var phase = 1
            probe.mark(phase)
            while ContinuousClock.now - start < .milliseconds(5900) {
                try check(window)
                let now = ContinuousClock.now
                let elapsed = now - start
                if phase == 1 && elapsed >= .seconds(2) {
                    phase = 2
                    probe.mark(phase)
                }
                if phase == 2 && elapsed >= .milliseconds(5200) {
                    phase = 3
                    probe.mark(phase)
                }
                if phase != 3, now >= nextWrite {
                    try Data([0]).write(
                        to: tracks.appendingPathComponent("noise-\(writes).txt"), options: .withoutOverwriting)
                    writes += 1
                    nextWrite = now.advanced(by: .milliseconds(42))
                }
                samples += 1
                if !focused(editor) {
                    lostFocus += 1
                    throw Failure.unexpectedFocus
                }
                let count = rows(list)?.count
                if count == 0 { empty += 1 } else if count != 2 { missing += 1 }
                if selectedSong(list) != chosen { wrong += 1 }
                if phase == 2, now >= nextEdit, edits < 18 {
                    let erase = expected == "pier"
                    try await key(
                        window, erase ? 51 : 15, text: erase ? nil : "r", delay: 6,
                        expecting: { focused(editor) && editing(expected) })
                    expected = erase ? "pie" : "pier"
                    edits += 1
                    nextEdit = now.advanced(by: .milliseconds(155))
                }
                try await Task.sleep(for: .milliseconds(9))
            }
            try check(window)
            guard try rect(window) == frame, focused(editor), editing(expected), selectedSong(list) == chosen
            else { throw Failure.unstableResults }
        } catch {
            try? await stream.stopCapture()
            _ = probe.report()
            throw error
        }
        try await stream.stopCapture()
        let measured = probe.report()
        guard measured, samples >= 45, writes >= 30, edits >= 10, empty + missing + wrong == 0
        else { throw Failure.unstableResults }
    }

    func subfolderSearch(_ window: AXUIElement) async throws {
        func table() -> AXUIElement? { find(window, role: kAXTableRole) ?? find(window, role: kAXOutlineRole) }
        try await wait("Album list", window) { table().flatMap { find($0, label: "Albums") } != nil }
        guard let list = table(),
            focused(list)
                || AXUIElementSetAttributeValue(list, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
        else { throw Failure.unexpectedFocus }
        try await wait("List focus", window) { focused(list) }
        try await key(window, 35, text: "p", expecting: { focused(list) })
        try await wait("Type to search", window) { editing("p") }
        try await key(window, 34, text: "i", expecting: { editing("p") })
        try await key(window, 51, expecting: { editing("pi") })
        try await key(window, 34, text: "i", expecting: { editing("p") })
        try await key(window, 14, text: "e", expecting: { editing("pi") })
        try await key(window, 15, text: "r", expecting: { editing("pie") })
        try await wait("No direct matches", window) { editing("pier") && find(window, label: "No matches") != nil }
        guard let editor = focus,
            let scope = find(window, role: kAXRadioButtonRole, label: "Subfolders")
                ?? find(window, role: kAXButtonRole, label: "Subfolders")
                ?? find(window, role: kAXCheckBoxRole, label: "Subfolders")
        else { throw Failure.unexpectedFocus }
        try check(window)
        guard editing("pier"), AXUIElementPerformAction(scope, kAXPressAction as CFString) == .success
        else { throw Failure.unexpectedFocus }
        try await wait("Two nested songs", window) {
            rows(list)?.count == 2 && songs.prefix(2).allSatisfy { find(list, label: $0) != nil }
        }
        guard let second = rows(list)?.last, let chosen = songs.first(where: { find(second, label: $0) != nil })
        else { throw Failure.fixture }
        // Full Keyboard Access can move focus to the segmented control on AXPress.
        // Place it in the search field once, before observing automatic refreshes.
        if focused(scope) {
            try check(window)
            guard AXUIElementSetAttributeValue(editor, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
            else { throw Failure.unexpectedFocus }
        }
        try await key(window, 125, expecting: { focused(editor) && editing("pier") })
        try await wait("Second song selected", window) { selectedSong(list) == chosen }
        if frames { return try await verifyFrames(window, list, editor, chosen) }
        try await capture("subfolders", window)

        // Poll the original table and search editor throughout several watch intervals.
        // The shorter third name should reorder the results while keeping selection by URL.
        let tracks = album(folder)
        let start = ContinuousClock.now
        var nextWrite = start
        var samples = 0
        var writes = 0
        var empty = 0
        var missing = 0
        var lostFocus = 0
        var lostSelection = 0
        var inserted = false
        var appeared: ContinuousClock.Instant?
        defer {
            print(
                "AX samples", samples, "writes", writes, "empty", empty, "missing or incomplete", missing,
                "focus gaps", lostFocus, "selection gaps", lostSelection, "new match", appeared != nil)
        }
        while ContinuousClock.now - start < .seconds(9) {
            try check(window)
            let now = ContinuousClock.now
            if now - start >= .seconds(3), !inserted {
                try FileManager.default.copyItem(
                    at: tracks.appendingPathComponent(songs[0]), to: tracks.appendingPathComponent(songs[2]))
                inserted = true
            }
            if now >= nextWrite, now - start < .seconds(5) {
                try Data([0]).write(
                    to: tracks.appendingPathComponent("noise-\(writes).txt"), options: .withoutOverwriting)
                writes += 1
                nextWrite = now.advanced(by: .milliseconds(130))
            }
            samples += 1
            if !focused(editor) || !editing("pier") { lostFocus += 1 }
            if selectedSong(list) != chosen { lostSelection += 1 }
            let count = rows(list)?.count
            if count == 0 {
                empty += 1
            } else if inserted, count == 3 {
                if appeared == nil, find(list, label: songs[2]) != nil { appeared = now }
            } else if count != 2 || appeared != nil {
                missing += 1
            }
            if let appeared, now - appeared > .seconds(1), now - start >= .seconds(5) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard appeared != nil else { throw Failure.timeout("New song appeared in live results") }
        guard samples >= 30, writes >= 15, empty + missing + lostFocus + lostSelection == 0 else {
            throw Failure.unstableResults
        }
        try await capture("updated", window)
    }

    func checkColumns(_ window: AXUIElement) async throws {
        func sampleList() -> AXUIElement? {
            guard let list = find(window, role: kAXTableRole) ?? find(window, role: kAXOutlineRole),
                let rows = rows(list), rows.count == 74, rows.contains(where: { find($0, label: note) != nil })
            else { return nil }
            return list
        }
        try await wait("Generated sample list", window) { sampleList() != nil }
        guard let list = sampleList(), let row = rows(list)?.first(where: { find($0, label: note) != nil }) else {
            throw Failure.fixture
        }
        try check(window)
        guard AXUIElementSetAttributeValue(list, kAXSelectedRowsAttribute as CFString, [row] as CFArray) == .success,
            AXUIElementSetAttributeValue(list, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
        else { throw Failure.unexpectedFocus }
        try await wait("Selected original note", window, until: selected)
        try await key(window, 3, .maskCommand)
        try await wait("Current folder search", window) { editing("") }
        func edges() throws -> [CGFloat] {
            guard let columns = attr(list, kAXColumnsAttribute) as? [AXUIElement], columns.count > 1 else {
                throw Failure.fixture
            }
            return try columns.flatMap { column in
                let frame = try rect(column)
                return [frame.minX, frame.maxX]
            }
        }
        try await key(window, 35, text: "p", expecting: { editing("") })
        try await key(window, 34, text: "i", expecting: { editing("p") })
        try await key(window, 14, text: "e", expecting: { editing("pi") })
        try await key(window, 15, text: "r", expecting: { editing("pie") })
        try await wait("Many matches", window) { editing("pier") && rows(list)?.count == 73 }
        try await capture("01-filtered", window)
        let before = try edges()
        var shifts = 0
        for pass in 0..<4 {
            try await key(window, 45, text: "n", expecting: { editing("pier") })
            try await wait("One matching note", window) {
                guard editing("piern"), rows(list)?.count == 1,
                    let items = attr(list, kAXSelectedRowsAttribute) as? [AXUIElement], items.count == 1
                else { return false }
                return find(items[0], label: note) != nil
            }
            if pass == 0 { try await capture("02-narrow", window) }
            let after = try edges()
            if pass == 0 { print("Name widths", before[1] - before[0], after[1] - after[0]) }
            if before != after { shifts += 1 }
            try await key(window, 51, expecting: { editing("piern") })
            try await wait("Matches after Delete", window) { editing("pier") && rows(list)?.count == 73 }
            if try edges() != before { shifts += 1 }
        }
        try await key(window, 53, expecting: { editing("pier") })
        try await wait("Original list and selection", window) { rows(list)?.count == 74 && selected() }
        print("Verified 4 edits, 4 deletions and restored selection. Column shifts", shifts)
        guard shifts == 0 else { throw Failure.unstableColumns }
    }

    func exercise(red: String, alsoShortcuts: Bool, subfolders: Bool, columns: Bool) async throws {
        for _ in 0..<90 {
            guard inputs == inputCounts(), !app.isTerminated else { throw Failure.interrupted }
            if app.isActive, windows.count == 1, let window = windows.first,
                attr(window, kAXTitleAttribute) as? String == folder.lastPathComponent + " — Rove"
            {
                break
            }
            try await Task.sleep(for: .milliseconds(80))
        }
        guard let window = windows.first else { throw Failure.unexpectedWindow }
        if columns { return try await checkColumns(window) }
        if subfolders { return try await subfolderSearch(window) }
        func pair() -> (AXUIElement, AXUIElement)? {
            guard let table = find(window, role: kAXTableRole) ?? find(window, role: kAXOutlineRole),
                let rows = attr(table, kAXRowsAttribute) as? [AXUIElement], rows.count == 2,
                rows.contains(where: { find($0, label: other) != nil }),
                let row = rows.first(where: { find($0, label: note) != nil })
            else { return nil }
            return (table, row)
        }
        try await wait("Two sample Markdown files", window) { pair() != nil }
        guard let (table, row) = pair(), try Tags(target).empty, try Tags(control).empty else { throw Failure.fixture }
        try check(window)
        guard AXUIElementSetAttributeValue(table, kAXSelectedRowsAttribute as CFString, [row] as CFArray) == .success,
            AXUIElementSetAttributeValue(table, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
        else { throw Failure.unexpectedFocus }
        try await wait("Selected target file", window, until: selected)

        func verify(_ step: String, tagged: Bool) async throws {
            do {
                try await wait(step, window) {
                    let actual = try Tags(target)
                    return (tagged ? actual.red(red) : actual.empty) && selected()
                }
            } catch Failure.timeout {
                let actual = try Tags(target)
                print(
                    "Observed tag count", actual.names.count, "label number", actual.label,
                    "expected localized red", actual.names == [red], "selected", selected())
                throw Failure.timeout(step)
            }
            guard try Tags(control).empty, try Data(contentsOf: target) == sample,
                try Data(contentsOf: control) == sample
            else { throw Failure.fixture }
            print("Verified", step)
        }

        try await key(window, 18, .maskControl, text: "1")
        try await verify("⌃1 applied localized red (label 6)", tagged: true)
        try await capture("red", window)
        try await key(window, 18, .maskControl, text: "1")
        try await verify("⌃1 removed red", tagged: false)
        try await key(window, 18, .maskControl, text: "1")
        try await verify("⌃1 reapplied red", tagged: true)
        try await key(window, 29, .maskControl, text: "0")
        try await verify("⌃0 cleared tags", tagged: false)
        try await key(window, 6, .maskCommand, text: "z")
        try await verify("⌘Z restored red", tagged: true)
        if alsoShortcuts { try await shortcuts(window) }
    }
}

@MainActor func verify() async throws {
    var args = Array(CommandLine.arguments.dropFirst())
    let shortcuts = args.contains("--shortcuts")
    let columns = args.contains("--columns")
    let frames = args.contains("--frames")
    let subfolders = frames || args.contains("--subfolders")
    guard !columns || (!shortcuts && !subfolders), !subfolders || !shortcuts,
        !frames || (!args.contains("--screenshots") && !args.contains("--subfolders"))
    else { throw Failure.usage }
    if frames && !CGPreflightScreenCaptureAccess() { throw Failure.permissions }
    args.removeAll { $0 == "--columns" || $0 == "--shortcuts" || $0 == "--subfolders" || $0 == "--frames" }
    var output: URL?
    if args.first == "--screenshots" {
        guard args.count >= 2, !args[1].isEmpty, !args[1].hasPrefix("-") else { throw Failure.usage }
        guard CGPreflightScreenCaptureAccess() else { throw Failure.permissions }
        output = URL(fileURLWithPath: args[1], isDirectory: true)
        args.removeFirst(2)
    }
    guard args.count <= 1, args.first?.hasPrefix("-") != true else { throw Failure.usage }
    guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { throw Failure.permissions }
    let labels = NSWorkspace.shared.fileLabels
    guard labels.indices.contains(6), !labels[6].isEmpty, NSWorkspace.shared.fileLabelColors.indices.contains(6)
    else { throw Failure.missingPalette }
    let source = URL(fileURLWithPath: args.first ?? "dist/Rove.app", isDirectory: true).resolvingSymlinksInPath()
    guard Bundle(url: source)?.bundleIdentifier == "local.rove.desktop" else { throw Failure.badBundle }
    try sign(["--verify", "--deep", "--strict", "--all-architectures", source.path])

    let fm = FileManager.default
    let id = "local.rove.tagtest." + UUID().uuidString.lowercased()
    let temp = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(id, isDirectory: true)
    try fm.createDirectory(at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer {
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            try? fm.removeItem(at: temp)
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
    }
    let bundle = temp.appendingPathComponent("Rove.app", isDirectory: true)
    try fm.copyItem(at: source, to: bundle)
    let plist = bundle.appendingPathComponent("Contents/Info.plist")
    let executable = bundle.appendingPathComponent("Contents/MacOS/Rove")
    guard plist.resolvingSymlinksInPath().path == plist.path,
        executable.resolvingSymlinksInPath().path == executable.path,
        var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
            as? [String: Any],
        info["CFBundleExecutable"] as? String == "Rove", info["CFBundleIdentifier"] as? String == "local.rove.desktop"
    else { throw Failure.badBundle }
    info["CFBundleIdentifier"] = id
    info.removeValue(forKey: "NSServices")
    info.removeValue(forKey: "CFBundleDocumentTypes")
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(
        to: plist, options: .atomic)
    try sign(["--force", "--sign", "-", "--timestamp=none", bundle.path])

    let home = temp.appendingPathComponent("Home", isDirectory: true)
    let folder = home.appendingPathComponent("Tag samples", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    if subfolders {
        try createAlbum(folder, red: labels[6])
    } else {
        for name in [note, other] {
            try sample.write(to: folder.appendingPathComponent(name), options: .withoutOverwriting)
        }
    }
    if columns {
        for i in 1...72 {
            try sample.write(to: folder.appendingPathComponent("Pier sample \(i).md"), options: .withoutOverwriting)
        }
    }
    if let output { try fm.createDirectory(at: output, withIntermediateDirectories: false) }
    let config = NSWorkspace.OpenConfiguration()
    config.addsToRecentItems = false
    config.createsNewApplicationInstance = true
    config.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    config.arguments = [
        "-startup", "Choose folder…", "-startPath", folder.path, "-browserMode", "list",
        "-sidebar", "NO", "-inspector", "YES", "-showTags", "YES", "-hideExtensions", "NO",
        "-showStorage", "NO", "-rememberRecent", "NO", "-rememberShelf", "NO", "-bookmarks", "<>",
        "-finderKeys", "NO", "-previewDocuments", "YES", "-formatMarkdown", "YES", "-autoSize", "NO",
    ]
    if frames { config.arguments += ["-inspectorWidth", "265"] }
    let counts = inputCounts()
    try await Task.sleep(for: .milliseconds(650))
    guard counts == inputCounts(), NSEvent.pressedMouseButtons == 0,
        NSEvent.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty
    else { throw Failure.interrupted }
    let app = try await NSWorkspace.shared.openApplication(at: bundle, configuration: config)
    guard app.bundleIdentifier == id, app.bundleURL?.resolvingSymlinksInPath().path == bundle.path,
        app.executableURL?.resolvingSymlinksInPath().path == executable.path
    else { throw Failure.badBundle }
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 0.6)
    let test = TestWindow(app: app, ax: ax, folder: folder, inputs: counts, output: output, frames: frames)
    var failure: Error?
    do {
        try await test.exercise(red: labels[6], alsoShortcuts: shortcuts, subfolders: subfolders, columns: columns)
    } catch {
        failure = error
    }
    if !app.isTerminated { app.terminate() }
    for _ in 0..<75 where !app.isTerminated { try await Task.sleep(for: .milliseconds(80)) }
    guard app.isTerminated else { throw Failure.quit }
    if let failure { throw failure }
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        try await verify()
        exit(0)
    } catch let failure as Failure {
        print("Tags check failed", failure)
        exit(1)
    } catch {
        print("Tags check failed with error code", (error as NSError).code)
        exit(1)
    }
}
RunLoop.main.run()
