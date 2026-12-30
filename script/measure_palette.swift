// Run from the project root after ./script/build_and_run.sh --build-only.
// Optionally pass the path to another local build of Rove to compare it.
// ScreenCaptureKit samples only the dedicated sample window. The script
// keeps a few timing and color counters per frame and discards pixel data.
import AppKit
import CoreGraphics
import CoreMedia
import CoreVideo
import ScreenCaptureKit

guard CGPreflightPostEventAccess(), CGPreflightScreenCaptureAccess() else {
    print("Screen or keyboard access not enabled. No prompt requested.")
    exit(2)
}
_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
_ = NSScreen.main?.frame
struct Stamp {
    let seconds: Double
    let highlight: Int
    let light: Int
    var showsPalette: Bool { highlight >= 16 && light > 130 }
}
var tb = mach_timebase_info_data_t()
mach_timebase_info(&tb)
let secondsPerTick = Double(tb.numer) / Double(tb.denom) * 1e-9
final class Observer: NSObject, SCStreamOutput {
    let events = DispatchQueue(label: "local.rove.verify")
    var points = [Stamp]()
    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
            let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let metadata = list.first, let tick = metadata[.displayTime] as? UInt64, tick > 0,
            let status = metadata[.status] as? Int, status == SCFrameStatus.complete.rawValue,
            let image = sample.imageBuffer
        else { return }
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let buffer = CVPixelBufferGetBaseAddress(image)?.assumingMemoryBound(to: UInt8.self) else { return }
        let width = CVPixelBufferGetWidth(image)
        let height = CVPixelBufferGetHeight(image)
        let stride = CVPixelBufferGetBytesPerRow(image)
        let columns = (width * 38 / 100)..<(width * 60 / 100)
        var highlight = 0
        var run = 0
        var light = 0
        for y in (height * 15 / 100)..<(height * 35 / 100) {
            var filled = 0
            for x in columns {
                let i = y * stride + x * 4
                // The selected row is a broad midtone against the dark
                // canvas. Accept any system accent, including Graphite.
                let peak = max(buffer[i], buffer[i + 1], buffer[i + 2])
                if peak > 33 && peak < 128 { filled += 1 }
                if buffer[i] > 137 && buffer[i + 2] > 137 { light += 1 }
            }
            run = filled * 4 > columns.count * 3 ? run + 1 : 0
            highlight = max(highlight, run)
        }
        points.append(Stamp(seconds: Double(tick) * secondsPerTick, highlight: highlight, light: light))
    }
}
enum Stop: Error {
    case invalidBundle, missingWindow, lostFocus
    case unverifiedTransition(Int)
}
@MainActor func run() async throws {
    let fm = FileManager.default
    let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
    let original =
        CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) }
        ?? cwd.appendingPathComponent("dist/Rove.app")
    guard CommandLine.arguments.count <= 2, let app = Bundle(url: original),
        app.object(forInfoDictionaryKey: "CFBundleExecutable") as? String == "Rove",
        let build = app.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    else { throw Stop.invalidBundle }
    print("Rove build", build)
    let scratch = fm.temporaryDirectory.appendingPathComponent("RoveMeasure-" + UUID().uuidString)
    let bundle = scratch.appendingPathComponent("RoveMeasure.app")
    let fixture = scratch.appendingPathComponent("Sample")
    try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: scratch) }
    try fm.createDirectory(at: fixture, withIntermediateDirectories: false)
    for folder in ["Archive", "Photos", "Projects", "src"] {
        try fm.createDirectory(at: fixture.appendingPathComponent(folder), withIntermediateDirectories: false)
    }
    for file in ["Report-A.md", "Report-B.md"] {
        try Data("Report".utf8).write(to: fixture.appendingPathComponent(file))
    }
    try fm.copyItem(at: original, to: bundle)
    let plist = bundle.appendingPathComponent("Contents/Info.plist")
    guard
        var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
            as? [String: Any]
    else { throw Stop.invalidBundle }
    let identifier = "local.rove.test.palette." + UUID().uuidString
    info["CFBundleIdentifier"] = identifier
    defer { UserDefaults.standard.removePersistentDomain(forName: identifier) }
    for key in ["NSServices", "CFBundleDocumentTypes", "UTExportedTypeDeclarations"] {
        info.removeValue(forKey: key)
    }
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
    let sign = Process()
    sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    sign.arguments = ["--force", "--sign", "-", "--timestamp=none", bundle.path]
    try sign.run()
    sign.waitUntilExit()
    guard sign.terminationStatus == 0 else { throw Stop.invalidBundle }
    let test = Process()
    test.executableURL = bundle.appendingPathComponent("Contents/MacOS/Rove")
    test.arguments = [
        "-startup", "Choose folder…", "-startPath", fixture.path, "-windowStyle", "Liquid Glass", "-verticalTabs", "NO",
        "-browserMode", "list", "-finderKeys", "NO", "-appearance", "Dark",
    ]
    try test.run()
    let pid = test.processIdentifier
    defer {
        if test.isRunning { test.terminate() }
        test.waitUntilExit()
    }
    var target: SCWindow?
    for _ in 0..<20 {
        try await Task.sleep(nanoseconds: 250_000_000)
        let available = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        if let match = available.windows.first(where: {
            $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.width > 500
        }) {
            target = match
            break
        }
    }
    guard let window = target else { throw Stop.missingWindow }
    try await Task.sleep(nanoseconds: 1_000_000_000)
    // The sample app opens with no selection. In the center of the dark
    // window, only the open palette has a wide selection band and bright labels.
    let params = SCStreamConfiguration()
    params.width = Int(window.frame.width)
    params.height = Int(window.frame.height)
    params.minimumFrameInterval = CMTime(value: 1, timescale: 120)
    params.ignoreShadowsSingleWindow = true
    params.pixelFormat = kCVPixelFormatType_32BGRA
    params.showsCursor = false
    params.capturesAudio = false
    params.queueDepth = 3
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let stream = SCStream(filter: filter, configuration: params, delegate: nil)
    let observer = Observer()
    try stream.addStreamOutput(observer, type: .screen, sampleHandlerQueue: observer.events)
    try await stream.startCapture()
    try await Task.sleep(nanoseconds: 450_000_000)
    func key(_ key: CGKeyCode) throws -> Double {
        guard test.isRunning, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            throw Stop.lostFocus
        }
        var time: Double = 0
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)!
            event.flags = key == 40 ? .maskCommand : []
            if down { time = Double(mach_absolute_time()) * secondsPerTick }
            event.postToPid(pid)
        }
        return time
    }
    var samples = [(Double, Double)]()
    for _ in 0..<12 {
        let start = try key(40)
        try await Task.sleep(nanoseconds: 240_000_000)
        let end = try key(53)
        samples.append((start, end))
        try await Task.sleep(nanoseconds: 150_000_000)
    }
    try await stream.stopCapture()
    let frames = observer.events.sync { observer.points }
    var visible = [Double]()
    for (index, sample) in samples.enumerated() {
        let (begin, end) = sample
        let next = index + 1 < samples.count ? samples[index + 1].0 : Double.infinity
        let span = frames.filter { $0.seconds >= begin && $0.seconds < end }
        // Require a closed-open-closed transition for every shortcut. Count
        // the first frame that stays open through the Escape keypress.
        guard begin > 0, end > begin,
            let before = frames.last(where: { $0.seconds < begin }), !before.showsPalette,
            let after = frames.last(where: { $0.seconds >= end && $0.seconds < next }), !after.showsPalette,
            let match = span.reversed().prefix(while: \.showsPalette).last
        else { throw Stop.unverifiedTransition(index + 1) }
        visible.append((match.seconds - begin) * 1000)
    }
    print("Visible frame ms", visible.map { String(format: "%.2f", $0) })
    let warm = visible.dropFirst().sorted()
    print(
        String(
            format: "First press %.2f ms, median of %d repeat presses %.2f ms",
            visible[0], Int32(warm.count), warm[warm.count / 2]))
}
Task {
    do {
        try await run()
        exit(0)
    } catch {
        print(error)
        exit(1)
    }
}
RunLoop.main.run()
