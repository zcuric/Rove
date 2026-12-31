// swift script/verify_copy.swift [--stage preview|clipboard|split|tab]
//   [--native-drag] [--vertical | --stacked] [--volume /Volumes/NAME]
//   [--join left|right|top|bottom] [--screenshots NEW_DIRECTORY] [dist/Rove.app]
// --join with --native-drag --stage tab drags the tab instead of the selected file.
// It verifies both pane positions, the selection and the original file contents.
// Leave the Mac idle. Requires existing Accessibility and event access.
// By default, only keyboard stages run and events are directed to the test process.
// Use --native-drag --stage tab OR --native-drag --stage split for a session-level
// mouse gesture. These checks move the pointer within the verified test window.
// Only --screenshots needs Screen Recording. No full display capture.
// Use a mounted disposable volume only. No disk images are attached or detached.
// Clipboard requires a special build. Production copies skip that stage entirely.
import AVFoundation
import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

enum Failure: Error {
    case usage, permissions, badBundle, signature, privateBoardRequired, unsafeVolume
    case interrupted
    case wrongWindow(Int)
    case badFixture, wrongSelection, unexpectedClipboard, capture, quit, defaultChanged
    case timeout(String)
    case transfer(String)
}

enum Stage: String, CaseIterable {
    case preview, clipboard, split, tab
}

let fm = FileManager.default
let marker = "RoveIsolatedPasteboardV1"
let wave = "01 Seabirds.wav"
let aac = "02 Promenade.m4a"
let anchor = "03 Tide.wav"
let sourceNames = [wave, aac]

enum JoinSide: String {
    case left, right, top, bottom

    func point(in button: CGRect) -> CGPoint {
        switch self {
        case .left: CGPoint(x: button.minX + button.width * 0.20, y: button.midY)
        case .right: CGPoint(x: button.maxX - button.width * 0.10, y: button.midY)
        case .top: CGPoint(x: button.midX, y: button.minY + 4)
        case .bottom: CGPoint(x: button.midX, y: button.maxY - 4)
        }
    }

    func matches(_ a: CGRect, _ b: CGRect) -> Bool {
        switch self {
        case .left: a.maxX <= b.minX
        case .right: a.minX >= b.maxX
        case .top: a.maxY <= b.minY
        case .bottom: a.minY >= b.maxY
        }
    }
}

struct Options {
    var nativeDrag = false
    var vertical = false
    var stacked = false
    var stage: Stage?
    var join: JoinSide?
    var volume: URL?
    var output: URL?
    let source: URL

    init() throws {
        var path: String?
        var args = CommandLine.arguments.dropFirst().makeIterator()
        while let option = args.next() {
            switch option {
            case "--vertical": vertical = true
            case "--stacked": stacked = true
            case "--native-drag":
                guard !nativeDrag else { throw Failure.usage }
                nativeDrag = true
            case "--join":
                guard join == nil, let value = args.next(), let side = JoinSide(rawValue: value) else {
                    throw Failure.usage
                }
                join = side
            case "--stage":
                guard stage == nil, let value = args.next(), let selected = Stage(rawValue: value) else {
                    throw Failure.usage
                }
                stage = selected
            case "--volume":
                guard volume == nil, let value = args.next(), value.hasPrefix("/Volumes/") else { throw Failure.usage }
                let location = URL(fileURLWithPath: value, isDirectory: true)
                let resolved = location.resolvingSymlinksInPath()
                guard resolved.path == location.path, resolved.deletingLastPathComponent().path == "/Volumes",
                    try resolved.resourceValues(forKeys: [.isVolumeKey]).isVolume == true,
                    try resolved.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly == false
                else { throw Failure.unsafeVolume }
                volume = resolved
            case "--screenshots":
                guard output == nil, let value = args.next(), !value.hasPrefix("-"), !value.isEmpty else {
                    throw Failure.usage
                }
                guard CGPreflightScreenCaptureAccess() else { throw Failure.permissions }
                output = URL(fileURLWithPath: value, isDirectory: true)
            default:
                guard !option.hasPrefix("-"), path == nil else { throw Failure.usage }
                path = option
            }
        }
        source = URL(fileURLWithPath: path ?? "dist/Rove.app", isDirectory: true).resolvingSymlinksInPath()
    }
}

func sign(_ arguments: [String]) throws {
    let signer = Process()
    signer.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    signer.arguments = arguments
    try signer.run()
    signer.waitUntilExit()
    guard signer.terminationStatus == 0 else { throw Failure.signature }
}

// Each test generates two playable formats. Silence keeps Quick Look unobtrusive.
func silence(_ url: URL, seconds: Int) throws {
    let compressed = url.pathExtension == "m4a"
    let settings: [String: Any] = [
        AVFormatIDKey: compressed ? kAudioFormatMPEG4AAC : kAudioFormatLinearPCM,
        AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
    ]
    var config = settings
    if compressed {
        config[AVEncoderBitRateKey] = 64_000
    } else {
        config[AVLinearPCMBitDepthKey] = 16
        config[AVLinearPCMIsFloatKey] = false
        config[AVLinearPCMIsBigEndianKey] = false
    }
    let audio = try AVAudioFile(forWriting: url, settings: config)
    let count = AVAudioFrameCount(seconds * 44_100)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: count),
        let samples = buffer.floatChannelData
    else { throw Failure.badFixture }
    buffer.frameLength = count
    samples[0].update(repeating: 0, count: Int(count))
    try audio.write(from: buffer)
}

func newFolder(_ folder: URL) throws {
    try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
}

struct Fixture {
    let stage: Stage
    let left: URL
    let right: URL
    let originals: [String: Data]

    init(_ stage: Stage, root: URL, destination: URL) throws {
        self.stage = stage
        left = root.appendingPathComponent("Audio \(stage.rawValue)", isDirectory: true)
        right = destination.appendingPathComponent("Exports \(stage.rawValue)", isDirectory: true)
        try newFolder(left)
        try newFolder(right)
        var data = [String: Data]()
        for (index, name) in (sourceNames + [anchor]).enumerated() {
            let item = (name == anchor ? right : left).appendingPathComponent(name)
            try silence(item, seconds: index + 1)
            guard try AVAudioFile(forReading: item).length > 0 else { throw Failure.badFixture }
            data[name] = try Data(contentsOf: item)
        }
        originals = data
    }

    var expected: [String] { (stage == .clipboard ? sourceNames : [aac]) + [anchor] }

    func arguments(vertical: Bool, stacked: Bool) throws -> [String] {
        func pane(_ directory: URL) -> [String: Any] {
            [
                "path": directory.path, "grid": false, "mode": "list", "order": "Name", "ascending": true,
                "columns": ["Name"], "adaptive": false, "iconSize": 96,
            ]
        }
        var tab: [String: Any] = ["left": pane(left), "ratio": 0.5, "stacked": stacked, "activeRight": false]
        var layouts = [tab]
        if stage == .split {
            layouts[0]["right"] = pane(right)
        } else if stage != .preview {
            tab["left"] = pane(right)
            layouts.append(tab)
        }
        // An argument-domain data value survives redirection of the test home's
        // preferences. It contains only the generated absolute fixture paths.
        let data = try JSONSerialization.data(withJSONObject: layouts)
        let encoded = "<" + data.map { String(format: "%02x", $0) }.joined() + ">"
        return [
            "-layouts", encoded, "-startup", "Previous tabs", "-tab", "0", "-bookmarks", "<>",
            "-AppleLanguages", "(en)", "-sidebar", vertical ? "YES" : "NO", "-inspector", "NO", "-hidden", "NO",
            "-finderKeys", "NO", "-verticalTabs", vertical ? "YES" : "NO", "-showTabBar", "YES", "-showStorage", "NO",
            "-iconPreviews", "NO", "-rememberRecent", "NO", "-rememberShelf", "NO",
            "-rememberFolderViews", "NO", "-hideExtensions", "NO", "-autoSize", "NO",
        ]
    }

    func verify(_ directory: URL, names: [String]) throws {
        let files = try fm.contentsOfDirectory(atPath: directory.path).filter { !$0.hasPrefix("._") }
        guard files.sorted() == names else {
            throw Failure.transfer("Unexpected files in \(directory.lastPathComponent)")
        }
        for name in names {
            let url = directory.appendingPathComponent(name)
            guard url.resolvingSymlinksInPath().path == url.path, try Data(contentsOf: url) == originals[name] else {
                throw Failure.transfer("Contents changed for \(name)")
            }
        }
    }
}

func attr(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else { return nil }
    return value
}

func children(_ node: AXUIElement, _ key: String = kAXChildrenAttribute) -> [AXUIElement] {
    attr(node, key) as? [AXUIElement] ?? []
}

func element(_ node: AXUIElement, _ key: String) -> AXUIElement? {
    guard let value = attr(node, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

func role(_ node: AXUIElement) -> String? { attr(node, kAXRoleAttribute) as? String }
func title(_ node: AXUIElement) -> String? { attr(node, kAXTitleAttribute) as? String }

func matches(_ node: AXUIElement, _ label: String) -> Bool {
    [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute].contains { attr(node, $0) as? String == label }
}

func find(_ node: AXUIElement, depth: Int = 0, includingToolbar: Bool = false, where predicate: (AXUIElement) -> Bool)
    -> [AXUIElement]
{
    guard depth < 22 else { return [] }
    if predicate(node) { return [node] }
    if !includingToolbar && role(node) == kAXToolbarRole { return [] }
    return children(node).flatMap { find($0, depth: depth + 1, includingToolbar: includingToolbar, where: predicate) }
}

func tables(_ window: AXUIElement) -> [AXUIElement] {
    find(window) { role($0) == kAXTableRole || role($0) == kAXOutlineRole }
}

func filename(_ row: AXUIElement) -> String? {
    for name in sourceNames + [anchor] {
        if !find(row, where: { matches($0, name) }).isEmpty { return name }
    }
    return nil
}

func rows(_ table: AXUIElement, _ key: String = kAXRowsAttribute) -> [String] {
    children(table, key).map { filename($0) ?? "?" }
}

func bounds(_ node: AXUIElement) throws -> CGRect {
    var box = CGRect.zero
    guard let p = attr(node, kAXPositionAttribute), let s = attr(node, kAXSizeAttribute),
        CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
        AXValueGetValue(p as! AXValue, .cgPoint, &box.origin), AXValueGetValue(s as! AXValue, .cgSize, &box.size),
        !box.isEmpty
    else { throw Failure.wrongWindow(#line) }
    return box
}

func inputCounts() -> [UInt32] {
    [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .mouseMoved].map {
        CGEventSource.counterForEventType(.hidSystemState, eventType: $0)
    }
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

@MainActor final class Gesture {
    var held = false
    var started = false
}
@MainActor struct Driver {
    let gesture = Gesture()
    let join: JoinSide?
    let app: NSRunningApplication
    let ax: AXUIElement
    let fixture: Fixture
    let inputs: [UInt32]
    let output: URL?
    let board: NSPasteboard?
    var leftTitle: String { fixture.left.lastPathComponent + " — Rove" }
    var rightTitle: String { fixture.right.lastPathComponent + " — Rove" }
    var windows: [AXUIElement] { children(ax, kAXWindowsAttribute) }

    func active() throws {
        let counts = inputCounts()
        guard counts[0] == inputs[0], counts[2...] == inputs[2...],
            counts[1] == inputs[1] || (gesture.started && counts[1] == inputs[1] &+ 1),
            NSEvent.pressedMouseButtons == 0 || (gesture.held && NSEvent.pressedMouseButtons == 1),
            NSEvent.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty,
            !app.isTerminated, app.isActive,
            NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
        else { throw Failure.interrupted }
    }

    func check(_ window: AXUIElement, panel: Bool = false, caller: Int = #line) throws {
        try active()
        guard let focused = element(ax, kAXFocusedWindowAttribute), CFEqual(focused, window),
            role(window) == kAXWindowRole, attr(window, kAXModalAttribute) as? Bool != true,
            attr(window, kAXSubroleAttribute) as? String != kAXSystemDialogSubrole,
            !children(window).contains(where: { role($0) == kAXSheetRole }),
            let label = title(window),
            panel
                ? (label == "Quick Look" && windows.count == 2)
                : ([leftTitle, rightTitle].contains(label) && windows.count == 1)
        else {
            print(
                "Windows", windows.count, "focus",
                element(ax, kAXFocusedWindowAttribute).map { CFEqual($0, window) } ?? false, "title",
                title(window) == leftTitle || title(window) == rightTitle, "sheet",
                children(window).contains { role($0) == kAXSheetRole })
            for box in windows {
                if let area = try? bounds(box) {
                    print("Geometry", area.size, "expected", title(box) == leftTitle || title(box) == rightTitle)
                }
            }
            throw Failure.wrongWindow(caller)
        }
    }

    func wait(_ step: String, until ready: () -> Bool) async throws {
        for _ in 0..<90 {
            try active()
            if ready() { return }
            try await Task.sleep(for: .milliseconds(70))
        }
        throw Failure.timeout(step)
    }

    func capture(_ window: AXUIElement, _ step: String, panel: Bool = false) async throws {
        guard let output else { return }
        guard #available(macOS 14, *) else { throw Failure.capture }
        try await Task.sleep(for: .milliseconds(200))
        try check(window, panel: panel)
        let rect = try bounds(window)
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let matches = content.windows.filter {
            $0.owningApplication?.processID == app.processIdentifier && (panel || $0.windowLayer == 0)
                && abs($0.frame.minX - rect.minX) < 1 && abs($0.frame.minY - rect.minY) < 1
                && abs($0.frame.width - rect.width) < 1 && abs($0.frame.height - rect.height) < 1
        }
        guard matches.count == 1, let screen = matches.first else { throw Failure.capture }
        let config = SCStreamConfiguration()
        config.width = Int(rect.width * 2)
        config.height = Int(rect.height * 2)
        config.showsCursor = false
        config.scalesToFit = true
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        try check(window, panel: panel)
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: screen), configuration: config)
        try check(window, panel: panel)
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw Failure.capture
        }
        try png.write(
            to: output.appendingPathComponent(fixture.stage.rawValue + "-" + step + ".png"),
            options: .withoutOverwriting)
    }

    func focus(_ table: AXUIElement, selection: [String], in window: AXUIElement) async throws {
        try check(window)
        let choices = children(table, kAXRowsAttribute).filter { row in
            guard let name = filename(row) else { return false }
            return selection.contains(name)
        }
        guard choices.count == selection.count,
            AXUIElementSetAttributeValue(table, kAXSelectedRowsAttribute as CFString, choices as CFArray) == .success,
            AXUIElementSetAttributeValue(table, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
        else { throw Failure.wrongSelection }
        try await wait("Focused table with \(selection)") {
            focused(table) && rows(table, kAXSelectedRowsAttribute) == selection
        }
    }

    func focused(_ node: AXUIElement) -> Bool {
        guard let current = element(ax, kAXFocusedUIElementAttribute) else { return false }
        return CFEqual(current, node)
    }

    func key(
        _ code: CGKeyCode, _ window: AXUIElement, flags: CGEventFlags = [], text: String? = nil, panel: Bool = false
    )
        async throws
    {
        try check(window, panel: panel)
        if code == 8 || code == 9 {
            let copying = code == 8
            guard let board, board.name.rawValue == app.bundleIdentifier, fixture.stage == .clipboard,
                title(window) == (copying ? leftTitle : rightTitle), tables(window).count == 1,
                let table = tables(window).first, focused(table),
                rows(table) == (copying ? sourceNames : [anchor]),
                rows(table, kAXSelectedRowsAttribute) == (copying ? sourceNames : []),
                copying || copiedFiles(board)
            else { throw Failure.unexpectedClipboard }
        }
        try active()
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
                throw Failure.permissions
            }
            event.flags = flags
            if let text {
                let utf16 = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
            }
            event.postToPid(app.processIdentifier)
        }
        try await Task.sleep(for: .milliseconds(120))
    }

    func copiedFiles(_ board: NSPasteboard) -> Bool {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = board.readObjects(forClasses: [NSURL.self], options: options) as? [URL]
        return urls?.map(\.path) == sourceNames.map { fixture.left.appendingPathComponent($0).path }
    }

    func clipboard(_ window: AXUIElement) async throws {
        guard let board else { throw Failure.privateBoardRequired }
        let before = board.changeCount
        try await key(8, window, flags: .maskCommand, text: "c")
        try await wait("⌘C wrote exactly the two generated file URLs") {
            board.changeCount != before && copiedFiles(board)
        }
        let version = board.changeCount
        try await key(48, window, flags: .maskControl)
        try await wait("Control-Tab focused Exports") {
            title(window) == rightTitle && tables(window).contains(where: { rows($0) == [anchor] && focused($0) })
        }
        try await capture(window, "02-target")
        guard board.changeCount == version else { throw Failure.unexpectedClipboard }
        try await key(9, window, flags: .maskCommand, text: "v")
    }

    func preview(_ window: AXUIElement) async throws {
        try await key(35, window, flags: .maskShift, text: "P")
        try await wait("Shift-P typed P and filtered the list to \(aac)") {
            guard let field = element(ax, kAXFocusedUIElementAttribute), role(field) == kAXTextFieldRole,
                attr(field, kAXValueAttribute) as? String == "P"
            else { return false }
            return tables(window).contains { rows($0) == [aac] && rows($0, kAXSelectedRowsAttribute) == [aac] }
        }
        try await capture(window, "02-search")
        try await key(53, window)
        try await wait("Escape restored the original audio selection") {
            tables(window).contains {
                focused($0) && rows($0) == sourceNames && rows($0, kAXSelectedRowsAttribute) == [aac]
            }
        }
        try await key(35, window, flags: [.maskCommand, .maskShift], text: "P")
        try await wait("⇧⌘P focused the command palette") {
            guard let field = element(ax, kAXFocusedUIElementAttribute), role(field) == kAXTextFieldRole
            else { return false }
            return attr(field, kAXDescriptionAttribute) as? String == "Search commands, tabs and files"
                || attr(field, kAXPlaceholderValueAttribute) as? String == "Search commands, tabs and files"
        }
        try await key(53, window)
        try await wait("Escape restored the selected track") {
            tables(window).contains { focused($0) && rows($0, kAXSelectedRowsAttribute) == [aac] }
        }
        print("Shift-P typed P. ⇧⌘P opened commands and Escape restored the selected track.")
        try await key(49, window)
        func panel() -> AXUIElement? { windows.first { !CFEqual($0, window) && title($0) == "Quick Look" } }
        try await wait("Space opened Quick Look") {
            guard let preview = panel(), let focused = element(ax, kAXFocusedWindowAttribute) else { return false }
            return CFEqual(preview, focused)
        }
        guard let preview = panel() else { throw Failure.wrongWindow(#line) }
        try await capture(preview, "03-quick-look", panel: true)
        try await key(49, preview, panel: true)
        try await wait("Space returned to the selected \(aac) row") {
            panel() == nil && tables(window).contains { focused($0) && rows($0, kAXSelectedRowsAttribute) == [aac] }
        }
        try check(window)
        print("Space opened and closed the test app's Quick Look panel.")
    }

    func tab(_ window: AXUIElement, source: Bool = false) throws -> AXUIElement {
        let name = (source ? fixture.left : fixture.right).lastPathComponent
        let box = try bounds(window)
        let found = find(window, includingToolbar: true) {
            guard role($0) == kAXButtonRole, matches($0, name), let frame = try? bounds($0) else { return false }
            return frame.midY < box.minY + 55 || frame.midX < box.minX + 200
        }
        guard let tab = found.first else { throw Failure.timeout("Folder tab") }
        return tab
    }

    // Local physical drag proof. Only over the two verified controls in this app.
    func drag(_ source: AXUIElement, in window: AXUIElement) async throws {
        try check(window)
        let rect = try bounds(window)
        guard focused(source), let row = children(source, kAXSelectedRowsAttribute).first, filename(row) == aac,
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]],
            let front = list.first(where: { $0[kCGWindowLayer as String] as? Int == 0 }),
            front[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier,
            let details = front[kCGWindowBounds as String] as? [String: Any],
            CGRect(dictionaryRepresentation: details as CFDictionary) == rect,
            let number = front[kCGWindowNumber as String] as? CGWindowID
        else { throw Failure.wrongWindow(#line) }
        // Check window identity and geometry throughout each gesture, including
        // just before releasing. Don't issue any drag outside this disposable window.
        func visible(_ point: CGPoint) throws {
            guard rect.insetBy(dx: 4, dy: 4).contains(point),
                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                    as? [[String: Any]],
                let front = list.first(where: { $0[kCGWindowLayer as String] as? Int == 0 }),
                front[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier,
                let bounds = front[kCGWindowBounds as String] as? [String: Any],
                CGRect(dictionaryRepresentation: bounds as CFDictionary) == rect,
                front[kCGWindowNumber as String] as? CGWindowID == number
            else { throw Failure.wrongWindow(#line) }
        }
        let line = try bounds(join == nil ? row : tab(window, source: true))
        let start = CGPoint(x: line.minX + min(75, line.width / 2), y: line.midY)
        func target() throws -> CGPoint {
            if fixture.stage == .tab {
                let box = try bounds(tab(window))
                return join?.point(in: box) ?? CGPoint(x: box.midX, y: box.midY)
            }
            guard let destination = tables(window).first(where: { rows($0) == [anchor] }),
                let marker = children(destination, kAXRowsAttribute).first
            else { throw Failure.wrongWindow(#line) }
            let box = try bounds(marker)
            return CGPoint(x: box.midX, y: box.midY)
        }
        func send(_ type: CGEventType, _ point: CGPoint, from previous: CGPoint) throws {
            try active()
            guard rect.insetBy(dx: 2, dy: 2).contains(point),
                let event = CGEvent(
                    mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            else { throw Failure.wrongWindow(#line) }
            event.flags = []
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(number))
            event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(number))
            event.setDoubleValueField(.mouseEventDeltaX, value: point.x - previous.x)
            event.setDoubleValueField(.mouseEventDeltaY, value: point.y - previous.y)
            try visible(point)
            if type == .leftMouseDown {
                guard !gesture.started, point == start else { throw Failure.wrongWindow(#line) }
                gesture.held = true
                gesture.started = true
            } else {
                guard gesture.held else { throw Failure.wrongWindow(#line) }
            }
            event.post(tap: .cgSessionEventTap)
            if type == .leftMouseUp { gesture.held = false }
        }
        let end = try target()
        try visible(start)
        try visible(end)
        // The entire path stays in the test window. If interrupted send Escape
        // and a private release only to this PID, and quit this test instance.
        defer {
            if gesture.held {
                for down in [true, false] {
                    CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.postToPid(app.processIdentifier)
                }
                CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: start, mouseButton: .left)?
                    .postToPid(app.processIdentifier)
            }
        }
        let session = NSPasteboard(name: .drag)
        let before = session.changeCount
        try check(window)
        try send(.leftMouseDown, start, from: start)
        try await Task.sleep(for: .milliseconds(130))
        var previous = start
        for index in 1...22 {
            let t = CGFloat(index) / 22
            let point = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            try send(.leftMouseDragged, point, from: previous)
            previous = point
            try await Task.sleep(for: .milliseconds(23))
        }
        try check(window)
        let destination = try target()
        try send(.leftMouseDragged, destination, from: previous)
        try await Task.sleep(for: .milliseconds(140))
        try check(window)
        print(session.changeCount != before ? "AppKit started dragging" : "No native drag was registered")
        try await capture(window, "02-hover")
        guard try bounds(window) == rect else { throw Failure.wrongWindow(#line) }
        let final = try target()
        guard final == end, final == destination else { throw Failure.wrongWindow(#line) }
        try send(.leftMouseUp, final, from: destination)
        try await Task.sleep(for: .milliseconds(360))
        try check(window)
        try await capture(window, "02-drop")
        if fixture.stage == .tab && join == nil && title(window) == leftTitle {
            let button = try tab(window)
            try check(window)
            guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else {
                throw Failure.wrongWindow(#line)
            }
        }
    }

    func exercise() async throws {
        for _ in 0..<90 {
            guard inputs == inputCounts() else { throw Failure.interrupted }
            if app.isActive || app.isTerminated { break }
            try await Task.sleep(for: .milliseconds(80))
        }
        try await wait("One fixture window") { windows.count == 1 && windows.first.map(title) == leftTitle }
        guard let window = windows.first else { throw Failure.wrongWindow(#line) }
        try check(window)
        await positionFixture(window, rect: try bounds(window))
        try check(window)
        try await wait("Generated file rows") {
            let views = tables(window)
            return views.count == (fixture.stage == .split ? 2 : 1)
                && views.contains { rows($0) == sourceNames }
                && (fixture.stage != .split || views.contains { rows($0) == [anchor] })
        }
        guard let source = tables(window).first(where: { rows($0) == sourceNames }) else {
            throw Failure.wrongSelection
        }
        try await focus(source, selection: fixture.stage == .clipboard ? sourceNames : [aac], in: window)
        try await capture(window, "01-selection")
        switch fixture.stage {
        case .preview: try await preview(window)
        case .clipboard: try await clipboard(window)
        case .split, .tab: try await drag(source, in: window)
        }
        if let join {
            try await wait("Joined both original tabs at \(join.rawValue)") {
                let views = tables(window)
                guard views.count == 2, let from = views.first(where: { rows($0) == sourceNames }),
                    let to = views.first(where: { rows($0) == [anchor] }),
                    let a = try? bounds(from), let b = try? bounds(to)
                else { return false }
                return join.matches(a, b) && rows(from, kAXSelectedRowsAttribute) == [aac] && title(window) == leftTitle
            }
            try await capture(window, "03-result")
            print("Verified tab split at \(join.rawValue) and retained active selection.")
        } else if fixture.stage != .preview {
            try await wait("Destination table contains \(fixture.expected)") {
                tables(window).contains { rows($0) == fixture.expected }
            }
            try await capture(window, "03-result")
        }
        try check(window)
        try fixture.verify(fixture.left, names: sourceNames)
        try fixture.verify(fixture.right, names: fixture.stage == .preview || join != nil ? [anchor] : fixture.expected)
        print("Verified \(fixture.stage.rawValue), including exact source and destination bytes.")
    }
}

@MainActor func run(_ options: Options, stage: Stage, inputs: [UInt32]) async throws {
    let id = "local.rove.copytest." + UUID().uuidString.lowercased()
    let temp = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(id, isDirectory: true)
    try newFolder(temp)
    var scratch: URL?
    defer {
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            if let scratch { try? fm.removeItem(at: scratch) }
            try? fm.removeItem(at: temp)
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
    }
    let bundle = temp.appendingPathComponent("Rove.app", isDirectory: true)
    try fm.copyItem(at: options.source, to: bundle)
    let plist = bundle.appendingPathComponent("Contents/Info.plist")
    let executable = bundle.appendingPathComponent("Contents/MacOS/Rove")
    guard plist.resolvingSymlinksInPath().path == plist.path,
        executable.resolvingSymlinksInPath().path == executable.path,
        var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
            as? [String: Any],
        info["CFBundleIdentifier"] as? String == "local.rove.desktop", info["CFBundleExecutable"] as? String == "Rove"
    else { throw Failure.badBundle }
    info["CFBundleIdentifier"] = id
    info.removeValue(forKey: "NSServices")
    info.removeValue(forKey: "CFBundleDocumentTypes")
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(
        to: plist, options: .atomic)
    try sign(["--force", "--sign", "-", "--timestamp=none", bundle.path])

    // Both markers must come from the supplied build. This driver never
    // enables a general clipboard fallback or reads the general board.
    var board: NSPasteboard?
    if stage == .clipboard {
        guard info[marker] as? Bool == true,
            try Data(contentsOf: executable, options: .mappedIfSafe).range(of: Data(marker.utf8)) != nil
        else {
            if options.stage == .clipboard { throw Failure.privateBoardRequired }
            print("Skipped clipboard. This build lacks the isolated test pasteboard.")
            return
        }
        board = NSPasteboard(name: .init(id))
    }
    defer { board?.releaseGlobally() }

    if let volume = options.volume, stage != .preview {
        let directory = volume.appendingPathComponent(id, isDirectory: true)
        try newFolder(directory)
        scratch = directory
    }
    let home = temp.appendingPathComponent("Home", isDirectory: true)
    try newFolder(home)
    let fixture = try Fixture(stage, root: home, destination: scratch ?? home)
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    config.addsToRecentItems = false
    config.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    config.arguments = try fixture.arguments(vertical: options.vertical, stacked: options.stacked)
    guard inputCounts() == inputs, NSEvent.pressedMouseButtons == 0 else { throw Failure.interrupted }
    let app = try await NSWorkspace.shared.openApplication(at: bundle, configuration: config)
    guard app.bundleIdentifier == id, app.bundleURL?.resolvingSymlinksInPath().path == bundle.path,
        app.executableURL?.resolvingSymlinksInPath().path == executable.path
    else { throw Failure.badBundle }
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 0.6)
    let driver = Driver(
        join: options.join, app: app, ax: ax, fixture: fixture, inputs: inputs, output: options.output, board: board)
    var failure: Error?
    do {
        try await driver.exercise()
    } catch { failure = error }
    if !app.isTerminated { app.terminate() }
    for _ in 0..<75 where !app.isTerminated { try await Task.sleep(for: .milliseconds(80)) }
    guard app.isTerminated else { throw Failure.quit }
    if let failure { throw failure }
}

@MainActor func verify() async throws {
    let options = try Options()
    guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { throw Failure.permissions }
    guard Bundle(url: options.source)?.bundleIdentifier == "local.rove.desktop" else { throw Failure.badBundle }
    try sign(["--verify", "--deep", "--strict", "--all-architectures", options.source.path])
    let pointer = options.stage == .split || options.stage == .tab
    guard pointer == options.nativeDrag, !options.vertical || options.stage == .tab,
        !options.stacked || options.stage == .split, options.join == nil || options.stage == .tab
    else { throw Failure.usage }
    if pointer {
        print("Native drag requested. Leave the Mac idle for five seconds to start.")
        let start = ContinuousClock.now
        while true {
            let recent = [
                CGEventType.keyDown, .leftMouseDown, .otherMouseDown, .rightMouseDown, .mouseMoved,
                .scrollWheel, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .flagsChanged,
            ]
            .contains { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) < 5 }
            if !recent, NSEvent.pressedMouseButtons == 0 { break }
            guard start.duration(to: .now) < .seconds(45) else { throw Failure.interrupted }
            try await Task.sleep(for: .milliseconds(300))
        }
    }
    if let output = options.output { try newFolder(output) }

    let prior = NSWorkspace.shared.urlForApplication(toOpen: UTType.folder)
    let inputs = inputCounts()
    let stages: [Stage] = options.stage.map { [$0] } ?? [.preview, .clipboard]
    for stage in stages {
        print("Checking \(stage.rawValue)…")
        try await run(options, stage: stage, inputs: inputs)
        guard NSWorkspace.shared.urlForApplication(toOpen: UTType.folder) == prior else { throw Failure.defaultChanged }
    }
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        try await verify()
        exit(0)
    } catch {
        print("Copy verification failed", error)
        exit(1)
    }
}
RunLoop.main.run()
