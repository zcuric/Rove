// Run from Rove, with existing Accessibility, event posting and Screen Recording access.
// xcrun swift -O benchmarks/spotlight.swift [--ax-only] [dist/Rove.app]
// Leave keyboard and pointer idle. One full filename event per trial. Never presses Return.
import AppKit
import ScreenCaptureKit

enum Failure: Error {
    case usage, permissions, badBundle, signature, interrupted, unexpectedWindow, unexpectedFocus
    case fixture, captureTarget, quit, unexpectedQuery, expectedSystemResult, unconfirmedFrame
    case timeout(String)
}

let note = "Sample.md"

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

let query = "TextEdit.app"
let knownCell = "TextEdit.app /System/Applications"
let millisecondsPerTick: Double = {
    var tb = mach_timebase_info_data_t()
    mach_timebase_info(&tb)
    return Double(tb.numer) / Double(tb.denom) * 1e-6
}()

// The middle of row 1 is empty until a selection draws. Observe the mean
// color of that strip, independent of the user's accent or appearance.
// Keep only a timestamp and three aggregate values, never an image or text.
final class Band: NSObject, SCStreamOutput, @unchecked Sendable {
    private struct Sample {
        let tick: UInt64
        let red: Int, green: Int, blue: Int
        func delta(_ other: Sample) -> Int {
            max(abs(red - other.red), abs(green - other.green), abs(blue - other.blue))
        }
    }

    let queue = DispatchQueue(label: "local.rove.spotvisible", qos: .userInitiated)
    let region: CGRect
    private let width: Int, height: Int
    private let x: StrideTo<Int>, y: StrideTo<Int>
    private var samples = [Sample]()

    init(region: CGRect, scale: CGFloat, config: SCStreamConfiguration) {
        self.region = region
        width = config.width
        height = config.height
        x = stride(from: Int(region.minX * scale), to: Int(region.maxX * scale), by: 4)
        y = stride(from: Int(region.minY * scale), to: Int(region.maxY * scale), by: 3)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
            let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let meta = list.first, let tick = meta[.displayTime] as? UInt64, tick > 0,
            let status = meta[.status] as? Int,
            status == SCFrameStatus.complete.rawValue || status == SCFrameStatus.started.rawValue,
            let image = sample.imageBuffer, CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA,
            CVPixelBufferGetWidth(image) == width, CVPixelBufferGetHeight(image) == height,
            CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess
        else { return }
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let pixels = CVPixelBufferGetBaseAddress(image)?.assumingMemoryBound(to: UInt8.self) else { return }
        let pitch = CVPixelBufferGetBytesPerRow(image)
        var r = 0
        var g = 0
        var b = 0
        var count = 0
        for row in y {
            for column in x {
                let i = row * pitch + column * 4
                b += Int(pixels[i])
                g += Int(pixels[i + 1])
                r += Int(pixels[i + 2])
                count += 1
            }
        }
        guard count > 0 else { return }
        samples.append(Sample(tick: tick, red: r / count, green: g / count, blue: b / count))
    }

    func ready(since tick: UInt64) -> Bool { queue.sync { (samples.last?.tick ?? 0) > tick } }

    func visible(since start: UInt64) throws -> Double {
        try queue.sync {
            defer { samples.removeAll(keepingCapacity: true) }
            guard let blank = samples.last(where: { $0.tick < start }),
                let final = samples.last, final.tick > start, final.delta(blank) >= 10,
                let first = samples.reversed().prefix(while: {
                    $0.tick > start && $0.delta(final) * 2 < final.delta(blank)
                }).last
            else { throw Failure.unconfirmedFrame }
            return Double(first.tick - start) * millisecondsPerTick
        }
    }
}

@MainActor struct TestWindow {
    let app: NSRunningApplication
    let ax: AXUIElement
    let folder: URL
    let inputs: [UInt32]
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
        expecting: () -> Bool
    ) throws -> UInt64 {
        try check(window)
        guard expecting() else { throw Failure.unexpectedFocus }
        var start: UInt64 = 0
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
                throw Failure.permissions
            }
            event.flags = flags
            if let text {
                let bytes = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: bytes.count, unicodeString: bytes)
            }
            if down { start = mach_absolute_time() }
            event.postToPid(app.processIdentifier)
        }
        return start
    }

    @available(macOS 14, *)
    func captureTarget(_ window: AXUIElement, frame: CGRect) async throws -> (SCContentFilter, SCStreamConfiguration) {
        try check(window)
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let candidates = content.windows.filter {
            $0.owningApplication?.processID == app.processIdentifier && $0.windowLayer == 0
                && $0.isOnScreen && $0.title == folder.lastPathComponent + " — Rove"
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

    func editing(_ field: AXUIElement, _ value: String) -> Bool {
        guard let current = focus, CFEqual(current, field), role(field) == kAXTextFieldRole else { return false }
        return (attr(field, kAXValueAttribute) as? String ?? "") == value
    }

    // Do not enumerate search hits. Validate only the selected cell against
    // the exact static label used by PaletteRow for the system application.
    func systemRow(_ results: AXUIElement) -> AXUIElement? {
        guard let rows = attr(results, kAXSelectedRowsAttribute) as? [AXUIElement],
            rows.count == 1, let row = rows.first,
            let cell = find(row, label: knownCell),
            [kAXDescriptionAttribute, kAXTitleAttribute, kAXValueAttribute].contains(where: {
                attr(cell, $0) as? String == knownCell
            })
        else { return nil }
        return row
    }

    @MainActor func measure(_ window: AXUIElement, list: AXUIElement, visual: Bool) async throws {
        guard #available(macOS 14, *) else { throw Failure.captureTarget }
        let frame = try rect(window)
        var stream: SCStream?
        var band: Band?
        var visible = [Double]()
        var accessible = [Double]()
        func fixtureActive() -> Bool {
            guard let current = focus, CFEqual(current, list) else { return false }
            return selected()
        }

        do {
            try await Task.sleep(for: .milliseconds(800))
            for trial in 1...8 {
                let opened = try key(window, 3, [.maskCommand, .maskAlternate], expecting: fixtureActive)
                try await Task.sleep(for: .milliseconds(160))
                try check(window)
                try await wait("This Mac picker", window) {
                    guard let field = focus, editing(field, "") else { return false }
                    return find(window, role: kAXTableRole, label: "Matching files") != nil
                        && (find(window, label: "Type a filename to search this Mac.") != nil
                            || find(window, role: kAXTextFieldRole, label: "Search indexed filenames") != nil)
                }
                guard let editor = focus, let results = find(window, role: kAXTableRole, label: "Matching files")
                else { throw Failure.unexpectedFocus }
                if visual && stream == nil {
                    // Palette.swift positions the search field at y=18 and results at
                    // y=68 with 38pt rows. Confirm the ROI against AX after selection.
                    let region = CGRect(
                        x: frame.width / 2 - 60,
                        y: try rect(editor).minY - frame.minY + 62, width: 120, height: 12)
                    guard CGRect(origin: .zero, size: frame.size).contains(region), region.minY > 66
                    else { throw Failure.captureTarget }
                    let (filter, config) = try await captureTarget(window, frame: frame)
                    config.queueDepth = 5
                    config.pixelFormat = kCVPixelFormatType_32BGRA
                    config.minimumFrameInterval = CMTime(value: 1, timescale: 120)
                    let probe = Band(region: region, scale: CGFloat(filter.pointPixelScale), config: config)
                    let capture = SCStream(filter: filter, configuration: config, delegate: nil)
                    try capture.addStreamOutput(probe, type: .screen, sampleHandlerQueue: probe.queue)
                    try check(window)
                    try await capture.startCapture()
                    stream = capture
                    band = probe
                }
                if let band {
                    try await wait("Blank picker frame", window) { band.ready(since: opened) }
                }
                for _ in 0..<4 {
                    try await Task.sleep(for: .milliseconds(35))
                    try check(window)
                }
                guard try rect(window) == frame else { throw Failure.captureTarget }
                let start = try key(
                    window, 17, text: query,
                    expecting: {
                        editing(editor, "") && (attr(results, kAXRowsAttribute) as? [AXUIElement])?.isEmpty == true
                    })
                let deadline = ContinuousClock.now.advanced(by: .seconds(4))
                var match: AXUIElement?
                while ContinuousClock.now < deadline {
                    try check(window)
                    guard let current = focus, CFEqual(current, editor) else { throw Failure.unexpectedFocus }
                    match = systemRow(results)
                    if match != nil { break }
                    try await Task.sleep(for: .milliseconds(2))
                }
                let seen = mach_absolute_time()
                guard editing(editor, query) else { throw Failure.unexpectedQuery }
                guard let match else { throw Failure.expectedSystemResult }
                let axTime = Double(seen - start) * millisecondsPerTick
                accessible.append(axTime)
                if let band {
                    let actual = try rect(match).offsetBy(dx: -frame.minX, dy: -frame.minY)
                    guard actual.contains(band.region) else { throw Failure.captureTarget }
                }
                for _ in 0..<5 {
                    try await Task.sleep(for: .milliseconds(35))
                    try check(window)
                }
                guard try rect(window) == frame, systemRow(results) != nil else { throw Failure.expectedSystemResult }
                if let band {
                    let displayTime = try band.visible(since: start)
                    visible.append(displayTime)
                    print("Trial", trial, String(format: "AX %.2f ms  displayed %.2f ms", axTime, displayTime))
                } else {
                    print("Trial", trial, String(format: "AX %.2f ms", axTime))
                }
                _ = try key(window, 53, expecting: { editing(editor, query) && systemRow(results) != nil })
                try await wait("Back to generated fixture", window, until: fixtureActive)
            }
        } catch {
            try? await stream?.stopCapture()
            throw error
        }
        try await stream?.stopCapture()
        for (name, samples) in [("AX", accessible), ("Displayed", visible)] where samples.count == 8 {
            let warm = samples.dropFirst().sorted()
            print(
                name,
                String(
                    format: "first %.2f ms, warm median %.2f ms, warm min %.2f ms, warm max %.2f ms",
                    samples[0], warm[3], warm[0], warm[6]))
        }
    }

    func exercise(visual: Bool) async throws {
        try await waitForLaunch()
        guard let window = windows.first else { throw Failure.unexpectedWindow }
        func fileList() -> AXUIElement? { find(window, role: kAXTableRole) ?? find(window, role: kAXOutlineRole) }
        try await wait("Disposable fixture", window) { fileList().flatMap { find($0, label: note) } != nil }
        guard let list = fileList(), let rows = attr(list, kAXRowsAttribute) as? [AXUIElement],
            rows.count == 1, let row = rows.first, find(row, label: note) != nil
        else { throw Failure.fixture }
        try check(window)
        guard AXUIElementSetAttributeValue(list, kAXSelectedRowsAttribute as CFString, [row] as CFArray) == .success,
            AXUIElementSetAttributeValue(list, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
        else { throw Failure.unexpectedFocus }
        try await wait("Fixture list focus", window, until: selected)
        try await measure(window, list: list, visual: visual)
    }

    func waitForLaunch() async throws {
        for _ in 0..<90 {
            guard inputs == inputCounts(), !app.isTerminated else { throw Failure.interrupted }
            if app.isActive, windows.count == 1, let window = windows.first,
                attr(window, kAXTitleAttribute) as? String == folder.lastPathComponent + " — Rove"
            {
                break
            }
            try await Task.sleep(for: .milliseconds(80))
        }
    }
}

@MainActor func verify() async throws {
    var args = Array(CommandLine.arguments.dropFirst())
    let visual = args.first != "--ax-only"
    if !visual { args.removeFirst() }
    guard !visual || CGPreflightScreenCaptureAccess() else { throw Failure.permissions }
    guard args.count <= 1, args.first?.hasPrefix("-") != true else { throw Failure.usage }
    guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { throw Failure.permissions }
    let source = URL(fileURLWithPath: args.first ?? "dist/Rove.app", isDirectory: true).resolvingSymlinksInPath()
    guard Bundle(url: source)?.bundleIdentifier == "local.rove.desktop" else { throw Failure.badBundle }
    try sign(["--verify", "--deep", "--strict", "--all-architectures", source.path])

    let fm = FileManager.default
    let id = "local.rove.spotvisible." + UUID().uuidString.lowercased()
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
    let folder = home.appendingPathComponent("Spot samples", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("Generated\n".utf8).write(to: folder.appendingPathComponent(note), options: .withoutOverwriting)
    let config = NSWorkspace.OpenConfiguration()
    config.addsToRecentItems = false
    config.createsNewApplicationInstance = true
    config.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    config.arguments = [
        "-startup", "Choose folder…", "-startPath", folder.path, "-browserMode", "list",
        "-sidebar", "NO", "-inspector", "NO", "-showTags", "NO", "-hideExtensions", "NO",
        "-showStorage", "NO", "-rememberRecent", "NO", "-rememberShelf", "NO", "-bookmarks", "<>",
        "-finderKeys", "NO", "-previewDocuments", "YES", "-formatMarkdown", "YES", "-autoSize", "NO",
    ]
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
    let test = TestWindow(app: app, ax: ax, folder: folder, inputs: counts)
    var failure: Error?
    do { try await test.exercise(visual: visual) } catch { failure = error }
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
        print("Spotlight timing failed", failure)
        exit(1)
    } catch {
        print("Spotlight timing failed with error code", (error as NSError).code)
        exit(1)
    }
}
RunLoop.main.run()
