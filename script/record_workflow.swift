// From the checkout root, with an existing signed Rove build:
//   swift script/record_workflow.swift dist/Rove.app .build/VisTake [--split]
// Leave the keyboard and pointer idle. Needs existing Accessibility, event
// posting and screen recording access. No display, pointer or audio capture.
// The output directory must be new. manifest.json times are milliseconds from
// the first displayed frame of workflow.mov. The clip uses variable frame times.
import AVFoundation
import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

enum Stop: Error {
    case usage, permissions, invalidBundle, launch, userInput, wrongWindow, wrongList, invalidFrames
    case timeout(String)
    case output, quit, defaultChanged
}

let fm = FileManager.default
let title = "Vis Island"
let album = "Harbour photos"
let original = "Chart of Vis.md"
let target = "Field notes.md"
let photo = "Adriatic light.jpg"
let size = CGSize(width: 1000, height: 640)
let width = Int(size.width) * 2
let height = Int(size.height) * 2
let msPerTick: Double = {
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    return Double(timebase.numer) / Double(timebase.denom) * 1e-6
}()

let documents = [
    "Wind forecast.txt": "Light north wind before sunrise. Shelter on the south shore.",
    original: "# Vis Island\n\nKomiža to Stiniva via the southern headlands.",
    "Crew list.csv": "Name,Watch\nMarta,Dawn\nLuka,Afternoon",
    "Deck checklist.md": "# Before leaving the quay\n\n- Water\n- Lines\n- Fenders",
    "Dinner in Komiža.md": "# Supper\n\nFresh bread, olives and grilled sardines.",
    "Ferry times.csv": "Departure,Arrival\n08:00,10:20",
    target: """
    # Stiniva at first light

    **Komiža to Stiniva** · Saturday, 06:20

    The sea was still dark when we slipped the lines. By the time we reached the cove,
    a thin strip of sunlight had touched the tops of the cliffs.

    ## On the water

    - 06:20 — Leave the harbour under sail.
    - 07:10 — Round the headland and look for the narrow opening.
    - 07:40 — Drop anchor in clear water and swim ashore.

    > From the boat, the beach looked like a white thread between two walls of stone.
    """,
    "Fishing log.md": "# Morning catch\n\nTwo small mackerel, released off the headland.",
    "Island waypoints.csv": "Stop,Time\nKomiža,06:20\nStiniva,07:40",
    "Logbook.md": "# Day two\n\nGlass at dawn. The wind filled in before noon.",
    "Marina contacts.txt": "Call the harbour office before arrival.",
    "Swim stops.md": "# Coves\n\n- Stiniva\n- Srebrna\n- Rukavac",
    "Water supplies.csv": "Item,Quantity\nWater,12 L\nIce,2 kg",
]

// Draw a small original seascape for the optional photo viewer sequence.
// No image library, network request, camera or user's files are involved.
func makePhoto(_ file: URL, variant: Int) throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard
        let canvas = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw Stop.output }
    func color(_ rgb: Int, alpha: CGFloat = 1) -> CGColor {
        CGColor(
            red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }
    func gradient(_ bottom: CGFloat, _ top: CGFloat, _ colors: [Int]) {
        let gradient = CGGradient(colorsSpace: space, colors: colors.map { color($0) } as CFArray, locations: nil)!
        canvas.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: bottom), end: CGPoint(x: 0, y: top), options: [])
    }
    func polygon(_ points: [CGPoint], _ rgb: Int) {
        canvas.setFillColor(color(rgb))
        canvas.addLines(between: points)
        canvas.closePath()
        canvas.fillPath()
    }
    gradient(530, 1280, [0xffc798, 0xf6b69b, 0x84b9cc, 0x29648b])
    let sun = CGFloat(630 + variant * 240)
    canvas.setFillColor(color(0xfff4ce))
    canvas.fillEllipse(in: CGRect(x: sun - 105, y: 680, width: 210, height: 210))
    polygon(
        [
            .init(x: 0, y: 530), .init(x: 0, y: 770), .init(x: 220, y: 704), .init(x: 440, y: 648),
            .init(x: 680, y: 589), .init(x: 840, y: 612), .init(x: 1060, y: 641), .init(x: 1320, y: 606),
            .init(x: 1660, y: 736), .init(x: 2000, y: 804), .init(x: 2000, y: 530),
        ], 0x507684)
    polygon(
        [
            .init(x: 0, y: 530), .init(x: 0, y: 689), .init(x: 180, y: 623), .init(x: 430, y: 553),
            .init(x: 930, y: 530), .init(x: 1340, y: 562), .init(x: 1690, y: 639), .init(x: 2000, y: 721),
            .init(x: 2000, y: 530),
        ], 0x26485a)
    gradient(0, 530, [0x092e49, 0x0c6379, 0x50acb2, 0xf2ab81])
    // Short, scattered glints widen as the water approaches the viewer.
    for i in 0..<540 {
        let y = CGFloat((i * 239) % 529)
        let lateral = CGFloat((i * 127) % 419 - 209) * (1.2 - y / 600)
        let x = i.isMultiple(of: 3) ? CGFloat((i * 157) % width) : sun + lateral
        canvas.setFillColor(color(0xffe6bc, alpha: i.isMultiple(of: 3) ? 0.18 : 0.53))
        canvas.fill(CGRect(x: x, y: y, width: CGFloat(12 + (i * 13) % 82), height: 2))
    }
    let x = CGFloat(1260 - variant * 180)
    canvas.setFillColor(color(0x102e42))
    canvas.fill(CGRect(x: x, y: 352, width: 6, height: 500))
    polygon([.init(x: x - 12, y: 824), .init(x: x - 12, y: 428), .init(x: x - 203, y: 428)], 0xfff4d8)
    polygon([.init(x: x + 17, y: 792), .init(x: x + 17, y: 428), .init(x: x + 187, y: 428)], 0xfffdf5)
    polygon(
        [
            .init(x: x - 240, y: 398), .init(x: x + 218, y: 398), .init(x: x + 155, y: 350),
            .init(x: x - 194, y: 350),
        ], 0x0b2637)
    guard let image = canvas.makeImage(),
        let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
    else { throw Stop.output }
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { throw Stop.output }
}

func prepare(_ source: URL, scratch: URL, id: String) throws -> URL {
    func sign(_ args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = args
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Stop.invalidBundle }
    }
    try sign(["--verify", "--deep", "--strict", "--all-architectures", source.path])
    let bundle = scratch.appendingPathComponent("Workflow.app", isDirectory: true)
    try fm.copyItem(at: source, to: bundle)
    let plist = bundle.appendingPathComponent("Contents/Info.plist")
    guard plist.resolvingSymlinksInPath().path == plist.path,
        var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
            as? [String: Any],
        info["CFBundleIdentifier"] as? String == "local.rove.desktop", info["CFBundleExecutable"] as? String == "Rove"
    else { throw Stop.invalidBundle }
    info["CFBundleIdentifier"] = id
    for key in ["NSServices", "CFBundleDocumentTypes", "UTExportedTypeDeclarations"] {
        info.removeValue(forKey: key)
    }
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
    try sign(["--force", "--sign", "-", "--timestamp=none", bundle.path])
    let folder = scratch.appendingPathComponent(title, isDirectory: true)
    let photos = folder.appendingPathComponent(album, isDirectory: true)
    try fm.createDirectory(at: photos, withIntermediateDirectories: true)
    for (name, text) in documents {
        try Data(text.utf8).write(to: folder.appendingPathComponent(name), options: .withoutOverwriting)
    }
    for (index, name) in [photo, "Beneath the cliffs.jpg", "Sailing home.jpg"].enumerated() {
        try makePhoto(photos.appendingPathComponent(name), variant: index)
    }
    let setup: [String: Any] = [
        "welcomeCompleted": true, "startup": "Choose folder…", "startPath": folder.path,
        "appearance": "Dark", "windowStyle": "Classic", "browserMode": "list", "rowDensity": "Standard",
        "sidebar": false, "showStorage": false, "pathBar": false, "inspector": false, "statusBar": true,
        "hideExtensions": false, "hidden": false, "foldersFirst": true, "finderKeys": false,
        "rememberFolderViews": false, "rememberRecent": false, "rememberShelf": false, "showRecent": false,
        "quickTooltips": false, "formatMarkdown": true, "previewDocuments": true, "systemQuickLook": false,
        "openPhotos": true, "filmstrip": false, "autoSize": true, "preloadFolders": false,
    ]
    UserDefaults.standard.setPersistentDomain(setup, forName: id)
    UserDefaults.standard.synchronize()
    return bundle
}

func attribute(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else { return nil }
    return value
}

func children(_ node: AXUIElement, _ key: String = kAXChildrenAttribute) -> [AXUIElement] {
    attribute(node, key) as? [AXUIElement] ?? []
}

func tables(_ node: AXUIElement, depth: Int = 0) -> [AXUIElement] {
    guard depth < 22 else { return [] }
    let role = attribute(node, kAXRoleAttribute) as? String
    if role == kAXTableRole || role == kAXOutlineRole { return [node] }
    if role == kAXToolbarRole { return [] }
    return children(node).flatMap { tables($0, depth: depth + 1) }
}

func contains(_ node: AXUIElement, _ label: String, role: String? = nil, depth: Int = 0) -> Bool {
    guard depth < 22 else { return false }
    let kind = attribute(node, kAXRoleAttribute) as? String
    if role == nil || kind == role {
        for key in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
            if let value = attribute(node, key) as? String, value.contains(label) { return true }
        }
    }
    if kind == kAXToolbarRole || (role != nil && (kind == kAXTableRole || kind == kAXOutlineRole)) { return false }
    return children(node).contains { contains($0, label, role: role, depth: depth + 1) }
}

func selected(_ table: AXUIElement, _ name: String) -> Bool {
    let selection = children(table, kAXSelectedRowsAttribute)
    guard selection.count == 1, let row = selection.first, contains(row, name) else { return false }
    return children(table, kAXVisibleRowsAttribute).contains { CFEqual($0, row) }
}

func frame(_ node: AXUIElement) throws -> CGRect {
    var rect = CGRect.zero
    guard let p = attribute(node, kAXPositionAttribute), let s = attribute(node, kAXSizeAttribute),
        CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
        AXValueGetValue(p as! AXValue, .cgPoint, &rect.origin), AXValueGetValue(s as! AXValue, .cgSize, &rect.size)
    else { throw Stop.wrongWindow }
    return rect
}

func inputCounts() -> [UInt32] {
    [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .mouseMoved, .scrollWheel].map {
        CGEventSource.counterForEventType(.hidSystemState, eventType: $0)
    }
}

@MainActor struct Window {
    let app: NSRunningApplication
    let browser: AXUIElement
    let element: AXUIElement
    let inputs: [UInt32]
    let screen: SCWindow

    func check() throws {
        guard inputs == inputCounts(), NSEvent.pressedMouseButtons == 0 else { throw Stop.userInput }
        guard app.isActive, !app.isTerminated,
            NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
            let focus = attribute(browser, kAXFocusedWindowAttribute), CFEqual(focus, element),
            children(browser, kAXWindowsAttribute).count == 1,
            attribute(element, kAXModalAttribute) as? Bool != true,
            !children(element).contains(where: { attribute($0, kAXRoleAttribute) as? String == kAXSheetRole }),
            let label = attribute(element, kAXTitleAttribute) as? String,
            [title + " — Rove", album + " — Rove"].contains(label), try frame(element) == screen.frame
        else { throw Stop.wrongWindow }
    }

    func key(_ code: CGKeyCode, flags: CGEventFlags = [], text: String? = nil) throws -> UInt64 {
        try check()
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

    func wait(_ stage: String, until condition: () -> Bool) async throws {
        for _ in 0..<50 {
            try check()
            if condition() { return }
            try await Task.sleep(for: .milliseconds(65))
        }
        throw Stop.timeout(stage)
    }

    func hold(_ ms: Int) async throws {
        let end = ContinuousClock.now.advanced(by: .milliseconds(ms))
        while ContinuousClock.now < end {
            try check()
            try await Task.sleep(
                until: min(end, ContinuousClock.now.advanced(by: .milliseconds(90))), clock: .continuous)
        }
    }

    func editing(_ query: String) -> Bool {
        guard let raw = attribute(browser, kAXFocusedUIElementAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID()
        else { return false }
        let field = raw as! AXUIElement
        return attribute(field, kAXRoleAttribute) as? String == kAXTextFieldRole
            && (attribute(field, kAXValueAttribute) as? String ?? "") == query
    }

    func browse(_ name: String) -> Bool {
        let lists = tables(element)
        guard lists.count == 1, let table = lists.first, selected(table, name),
            let focused = attribute(browser, kAXFocusedUIElementAttribute), CFEqual(focused, table)
        else { return false }
        let rows = children(table, kAXRowsAttribute)
        return rows.count == documents.count + 1
            && zip(rows, [album] + documents.keys.sorted()).allSatisfy { contains($0.0, $0.1) }
    }
}

@MainActor func prepareWindow(_ app: NSRunningApplication, inputs: [UInt32]) async throws -> Window {
    let browser = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(browser, 0.5)
    for _ in 0..<80 {
        try await Task.sleep(for: .milliseconds(80))
        guard inputCounts() == inputs else { throw Stop.userInput }
        let windows = children(browser, kAXWindowsAttribute)
        guard app.isActive, NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
            windows.count == 1, let element = windows.first,
            attribute(element, kAXTitleAttribute) as? String == title + " — Rove",
            let focused = attribute(browser, kAXFocusedWindowAttribute), CFEqual(focused, element),
            attribute(element, kAXRoleAttribute) as? String == kAXWindowRole
        else { continue }
        var requested = size
        guard let value = AXValueCreate(.cgSize, &requested),
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value) == .success
        else { throw Stop.wrongWindow }
        try await Task.sleep(for: .milliseconds(550))
        let bounds = try frame(element)
        guard bounds.size == size else { throw Stop.wrongWindow }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let matches = content.windows.filter {
            $0.owningApplication?.processID == app.processIdentifier && $0.windowLayer == 0 && $0.isOnScreen
                && $0.frame == bounds && $0.title == title + " — Rove"
        }
        guard matches.count == 1, let screen = matches.first else { throw Stop.wrongWindow }
        let window = Window(app: app, browser: browser, element: element, inputs: inputs, screen: screen)
        try await window.wait("Generated list") {
            let lists = tables(element)
            guard lists.count == 1, let table = lists.first,
                let focus = attribute(browser, kAXFocusedUIElementAttribute), CFEqual(focus, table)
            else { return false }
            let rows = children(table, kAXRowsAttribute)
            return rows.count == documents.count + 1
                && zip(rows, [album] + documents.keys.sorted()).allSatisfy { contains($0.0, $0.1) }
        }
        // Establish the original selection before opening the recorder.
        _ = try window.key(125)
        try await window.wait("First row") { window.browse(album) }
        _ = try window.key(125)
        try await window.wait("Original selection") { window.browse(original) }
        try await window.hold(450)
        return window
    }
    throw Stop.launch
}

// Encode directly on the capture queue. Retain only timestamps, not a
// multi-gigabyte array of raw frames. Publish nothing until AX checks pass.
final class Movie: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "local.rove.workflow", qos: .userInitiated)
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let pixels: AVAssetWriterInputPixelBufferAdaptor
    private var ticks = [UInt64]()
    private var lastImage: CVPixelBuffer?
    private var failed = false
    private var dropped = 0

    init(_ url: URL) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 20_000_000, AVVideoAllowFrameReorderingKey: false,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                ],
            ])
        input.expectsMediaDataInRealTime = true
        pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        super.init()
        guard writer.canAdd(input) else { throw Stop.output }
        writer.add(input)
        guard writer.startWriting() else { throw Stop.output }
        writer.startSession(atSourceTime: .zero)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !failed, sample.isValid,
            let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let meta = list.first, meta[.status] as? Int == SCFrameStatus.complete.rawValue
        else { return }
        guard let tick = meta[.displayTime] as? UInt64, tick > (ticks.last ?? 0),
            let image = sample.imageBuffer, CVPixelBufferGetWidth(image) == width,
            CVPixelBufferGetHeight(image) == height, CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA
        else {
            failed = true
            return
        }
        guard input.isReadyForMoreMediaData else {
            dropped += 1
            return
        }
        let seconds = Double(tick - (ticks.first ?? tick)) * msPerTick / 1000
        if pixels.append(image, withPresentationTime: CMTime(seconds: seconds, preferredTimescale: 60_000)) {
            ticks.append(tick)
            lastImage = image
        } else {
            failed = true
        }
    }

    func snapshot() throws -> [UInt64] {
        try queue.sync {
            guard !failed, !ticks.isEmpty, writer.status == .writing else { throw Stop.invalidFrames }
            return ticks
        }
    }

    func finish(at end: UInt64, events: [(String, UInt64)]) async throws -> Data {
        let frames = try snapshot()
        guard let start = frames.first, let last = frames.last, let image = lastImage,
            let firstAction = events.first, let finalKey = events.dropLast().last,
            start < firstAction.1, last > finalKey.1, end > last, frames.count >= 10
        else { throw Stop.invalidFrames }
        func ms(_ tick: UInt64) -> Double { Double(tick - start) * msPerTick }
        // ScreenCaptureKit may not deliver another frame while the image is
        // stationary. Hold that last real frame through the closing beat.
        let holdMS = ms(end) - 1000 / 30
        if holdMS > ms(last) {
            guard input.isReadyForMoreMediaData,
                pixels.append(image, withPresentationTime: CMTime(seconds: holdMS / 1000, preferredTimescale: 60_000))
            else { throw Stop.output }
        }
        writer.endSession(atSourceTime: CMTime(seconds: ms(end) / 1000, preferredTimescale: 60_000))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw Stop.output }
        let manifest: [String: Any] = [
            "width": width, "height": height, "scale": 2, "endMS": ms(end), "droppedFrames": dropped,
            "framesMS": frames.map(ms), "events": events.map { ["event": $0.0, "ms": ms($0.1)] as [String: Any] },
        ]
        return try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
    }

    func cancel() { writer.cancelWriting() }
}

@MainActor func record(_ window: Window, to output: URL, split: Bool) async throws -> Data {
    let movie = try Movie(output)
    let config = SCStreamConfiguration()
    config.width = width
    config.height = height
    config.pixelFormat = kCVPixelFormatType_32BGRA
    config.colorSpaceName = CGColorSpace.sRGB
    config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    config.queueDepth = 5
    config.showsCursor = false
    config.scalesToFit = true
    config.capturesAudio = false
    config.ignoreShadowsSingleWindow = true
    config.ignoreGlobalClipSingleWindow = true
    let stream = SCStream(
        filter: SCContentFilter(desktopIndependentWindow: window.screen), configuration: config, delegate: nil)
    try stream.addStreamOutput(movie, type: .screen, sampleHandlerQueue: movie.queue)
    var events = [(String, UInt64)]()
    func key(_ name: String, _ code: CGKeyCode, flags: CGEventFlags = [], text: String? = nil) throws {
        events.append((name, try window.key(code, flags: flags, text: text)))
    }
    func mark(_ name: String) {
        events.append((name, mach_absolute_time()))
        print("Verified", name)
        fflush(stdout)
    }
    try window.check()
    try await stream.startCapture()
    do {
        try await window.hold(1500)
        _ = try movie.snapshot()
        guard window.browse(original) else { throw Stop.wrongList }
        try key("⌘F", 3, flags: .maskCommand)
        try await window.wait("Search focus") { window.editing("") }
        try await window.hold(360)
        let codes: [CGKeyCode] = [3, 34, 14, 37, 2]
        for (code, letter) in zip(codes, "field") {
            try key(String(letter), code, text: String(letter))
            try await window.hold(205)
        }
        try await window.wait("Only Field notes.md") {
            guard window.editing("field"), let table = tables(window.element).first else { return false }
            return children(table, kAXRowsAttribute).count == 1 && selected(table, target)
        }
        mark("Single search result")
        try key("↓", 125)
        try await window.hold(620)
        try key("Space · Show preview", 49)
        try await window.wait("Formatted Field notes.md") {
            contains(window.element, "Close preview", role: kAXButtonRole)
                && contains(window.element, target, role: kAXStaticTextRole)
                && contains(window.element, "Stiniva at first light", role: kAXTextAreaRole)
                && !contains(window.element, "# Stiniva", role: kAXTextAreaRole)
        }
        mark("Formatted Markdown visible")
        try await window.hold(4200)
        try key("Space · Close preview", 49)
        try await window.wait("Return to result") {
            guard let table = tables(window.element).first else { return false }
            return selected(table, target) && !contains(window.element, "Close preview", role: kAXButtonRole)
        }
        try await window.hold(950)
        try key("Escape", 53)
        try await window.wait("Original selection restored") { window.browse(original) }
        mark("Original selection restored")
        try await window.hold(split ? 1750 : 3200)
        if split {
            try key("↑", 126)
            try await window.wait("Photo folder selected") { window.browse(album) }
            try await window.hold(390)
            try key("⌃W", 13, flags: .maskControl)
            try await window.wait("Pane commands") {
                contains(window.element, "Pane Commands", role: kAXStaticTextRole)
            }
            try await window.hold(620)
            try key("V · Split right", 9, text: "v")
            try await window.wait("Photos alongside Vis Island") {
                let lists = tables(window.element)
                guard lists.count == 2, lists.contains(where: { selected($0, album) }),
                    let right = lists.first(where: { children($0, kAXRowsAttribute).count == 3 }),
                    let focused = attribute(window.browser, kAXFocusedUIElementAttribute), CFEqual(focused, right)
                else { return false }
                return children(right, kAXRowsAttribute).first.map { contains($0, photo) } == true
            }
            mark("Split view")
            try await window.hold(900)
            try key("↓", 125)
            try await window.wait("Photo selection") { tables(window.element).contains { selected($0, photo) } }
            try await window.hold(600)
            try key("Space · Photo viewer", 49)
            try await window.wait("Generated image in Rove") {
                contains(window.element, "Close image viewer", role: kAXButtonRole)
                    && contains(window.element, photo, role: kAXStaticTextRole)
                    && contains(window.element, "×", role: kAXStaticTextRole)
                    && contains(window.element, "filmstrip", role: kAXButtonRole)
            }
            mark("Image viewer")
            try await window.hold(2100)
        }
        try window.check()
        try await stream.stopCapture()
        try window.check()
        return try await movie.finish(at: mach_absolute_time(), events: events)
    } catch {
        try? await stream.stopCapture()
        movie.cancel()
        throw error
    }
}

@MainActor func run() async throws {
    let args = Array(CommandLine.arguments.dropFirst())
    guard args.count == 2 || (args.count == 3 && args.last == "--split") else { throw Stop.usage }
    guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess(), CGPreflightPostEventAccess() else {
        throw Stop.permissions
    }
    let source = URL(fileURLWithPath: args[0], isDirectory: true).resolvingSymlinksInPath()
    let out = URL(fileURLWithPath: args[1], isDirectory: true)
    guard source.pathExtension == "app", !fm.fileExists(atPath: out.path) else { throw Stop.usage }
    let workspace = NSWorkspace.shared
    let prior = workspace.urlForApplication(toOpen: UTType.folder)
    let id = "local.rove.workflow." + UUID().uuidString.lowercased()
    let scratch = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(id, isDirectory: true)
    try fm.createDirectory(at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer {
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            UserDefaults.standard.removePersistentDomain(forName: id)
            try? fm.removeItem(at: scratch)
        }
    }
    let bundle = try prepare(source, scratch: scratch, id: id)
    let config = NSWorkspace.OpenConfiguration()
    config.arguments = [
        "-startup", "Choose folder…", "-startPath", scratch.appendingPathComponent(title).path,
        "-showStorage", "NO", "-bookmarks", "<>", "-AppleLanguages", "(en)",
    ]
    let inputs = inputCounts()
    guard NSEvent.pressedMouseButtons == 0 else { throw Stop.userInput }
    let app = try await workspace.openApplication(at: bundle, configuration: config)
    guard app.bundleIdentifier == id, app.bundleURL?.resolvingSymlinksInPath().path == bundle.path else {
        throw Stop.launch
    }
    let file = scratch.appendingPathComponent("workflow.mov")
    let result: Result<Data, Error>
    do {
        let window = try await prepareWindow(app, inputs: inputs)
        result = .success(try await record(window, to: file, split: args.count == 3))
    } catch { result = .failure(error) }
    if !app.isTerminated { app.terminate() }
    for _ in 0..<75 where !app.isTerminated { try await Task.sleep(for: .milliseconds(80)) }
    guard app.isTerminated else { throw Stop.quit }
    guard workspace.urlForApplication(toOpen: UTType.folder) == prior else { throw Stop.defaultChanged }
    let manifest = try result.get()
    try fm.createDirectory(at: out, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    try fm.moveItem(at: file, to: out.appendingPathComponent("workflow.mov"))
    try manifest.write(to: out.appendingPathComponent("manifest.json"), options: .withoutOverwriting)
    print("Saved the verified Rove take. Folder handler unchanged.")
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        try await run()
        exit(0)
    } catch {
        print("Workflow recording failed:", error)
        exit(1)
    }
}
RunLoop.main.run()
