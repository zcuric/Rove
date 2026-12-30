// Compile alongside navigation.swift as main.swift, with -D QUICK_OPEN.
// Isolated app instances, generated names and the same frame test as navigation.
import AppKit
import CoreMedia
import ScreenCaptureKit

private func matchingFiles(_ node: AXUIElement, depth: Int = 0) -> AXUIElement? {
    guard depth < 16 else { return nil }
    let role = read(node, kAXRoleAttribute) as? String
    if role == "AXTable" {
        return read(node, kAXDescriptionAttribute) as? String == "Matching files" ? node : nil
    }
    guard role != "AXOutline", role != "AXRow" else { return nil }
    for child in ((read(node, kAXChildrenAttribute) as? [AXUIElement]) ?? []).reversed() {
        if let found = matchingFiles(child, depth: depth + 1) { return found }
    }
    return nil
}

private func emptyPickerField(_ app: AXUIElement) throws -> AXUIElement {
    guard let raw = read(app, kAXFocusedUIElementAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID()
    else { throw Failure.wrongWindow }
    let field = raw as! AXUIElement
    guard read(field, kAXRoleAttribute) as? String == kAXTextFieldRole,
        read(field, kAXValueAttribute) as? String == ""
    else { throw Failure.invalidTransition }
    return field
}

private func selectedFile(_ table: AXUIElement, expected: URL) throws -> CGRect {
    guard let rows = read(table, kAXSelectedRowsAttribute) as? [AXUIElement],
        rows.count == 1, let label = ledgerName(rows[0])
    else { throw Failure.invalidTransition }
    // VoiceOver reads the localized file size after the filename in build 27.
    // Verify both fields when present. Never accept a filename prefix match.
    let name = expected.lastPathComponent
    let value = label.trimmingCharacters(in: .whitespaces)
    if value != name {
        guard let bytes = try expected.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            value == name + " " + ByteCountFormatter().string(fromByteCount: Int64(bytes))
        else {
            print("Unexpected selection for", name, "in Quick Open")
            throw Failure.invalidTransition
        }
    }
    return try rowFrame(rows[0])
}

@MainActor private func checkTerminal(_ terminal: NSRunningApplication) throws {
    guard !terminal.isTerminated, terminal.isActive,
        NSWorkspace.shared.frontmostApplication?.processIdentifier == terminal.processIdentifier
    else { throw Failure.wrongWindow }
}

// fzf exposes its current item to actions. Record it only after collecting
// all frames for a query. No terminal output is needed from another shell.
@MainActor private func currentFZF(_ app: NSRunningApplication, file: URL) async throws -> String {
    try checkTerminal(app)
    try Data().write(to: file)
    _ = try post(app.processIdentifier, key: 16, flags: .maskControl)
    for _ in 0..<80 {
        try await pause(20)
        if let s = try? String(contentsOf: file, encoding: .utf8), s.hasSuffix("\n") {
            return String(s.dropLast())
        }
    }
    throw Failure.invalidTransition
}

// Measure two adjacent transitions. The two bands can span an odd number
// of capture pixels when the display scales the terminal. The start of the
// second band locates row two without rounding the height of row one.
@MainActor private func fzfRow(
    _ terminal: NSRunningApplication, file: URL, names: [String], observer: Sampler, width: Int, height: Int
) async throws -> CGRect {
    func move(_ key: CGKeyCode, to index: Int) async throws -> Frame {
        try checkTerminal(terminal)
        _ = try post(terminal.processIdentifier, key: key, flags: .maskControl)
        try await pause(250)
        guard try await currentFZF(terminal, file: file) == names[index],
            let frame = try observer.take().last, frame.luma.count == width * height
        else { throw Failure.invalidTransition }
        return frame
    }
    func changedRows(from before: Frame, to after: Frame) -> [Int] {
        var changed = [Int]()
        for row in 0..<height {
            var count = 0
            for x in 20..<width {
                let i = row * width + x
                if abs(Int(before.luma[i]) - Int(after.luma[i])) >= 5 { count += 1 }
            }
            if count > 110 { changed.append(row) }
        }
        if arguments.contains("--trace") { print("Diagnostic highlight", changed.prefix(100)) }
        return changed
    }
    func band(from before: Frame, to after: Frame) throws -> Range<Int> {
        let changed = changedRows(from: before, to: after)
        guard let first = changed.first, let last = changed.last, first > 0,
            (24...72).contains(changed.count), last - first + 1 == changed.count
        else { throw Failure.wrongWindow }
        return first..<(last + 1)
    }
    guard let first = try observer.take().last, first.luma.count == width * height else { throw Failure.noFrames }
    let second = try await move(45, to: 1)
    let third = try await move(45, to: 2)
    let back = try await move(35, to: 1)
    let reset = try await move(35, to: 0)
    let upper = try band(from: first, to: second)
    let lower = try band(from: second, to: third)
    // Fractional scaling blends pixels across each edge. Use only pixels
    // exclusive to the first band. The first-to-third change independently
    // verifies that those pixels belong to the first row.
    let step = lower.lowerBound - upper.lowerBound
    let bottom = lower.upperBound - upper.upperBound
    let overlap = upper.upperBound - lower.lowerBound
    guard try band(from: third, to: back) == lower, try band(from: back, to: reset) == upper,
        (12...36).contains(step), abs(step - bottom) <= 1, abs(overlap - step) <= 4
    else { throw Failure.wrongWindow }
    let outside = changedRows(from: first, to: third)
    let gap = zip(outside, outside.dropFirst()).filter { $1 > $0 + 1 }
    guard let (end, start) = gap.first, gap.count == 1, start - end > step / 2,
        outside.first == upper.lowerBound, outside.last == lower.upperBound - 1,
        end >= lower.lowerBound - 1, start <= upper.upperBound,
        abs((end - upper.lowerBound + 1) - (lower.upperBound - start)) <= 1,
        changedRows(from: third, to: reset) == outside
    else { throw Failure.wrongWindow }
    return CGRect(x: 0, y: upper.lowerBound, width: width, height: step)
}

@MainActor private func startFZF(_ scratch: URL, names: [String], binary: String) async throws -> NSRunningApplication {
    let bundle = "com.mitchellh.ghostty"
    guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle), binary.hasPrefix("/"),
        URL(fileURLWithPath: binary).lastPathComponent == "fzf", fm.isExecutableFile(atPath: binary)
    else { throw Failure.launch }
    try (names.joined(separator: "\n") + "\n").write(
        to: scratch.appendingPathComponent("names"), atomically: true, encoding: .utf8)
    let existing = Set(NSRunningApplication.runningApplications(withBundleIdentifier: bundle).map(\.processIdentifier))
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    config.createsNewApplicationInstance = true
    config.arguments = [
        "--config-default-files=false", "--abnormal-command-exit-runtime=0",
        "--quit-after-last-window-closed=true", "--confirm-close-surface=false",
        "--initial-window=true", "--working-directory=" + scratch.path, "-e", "/usr/bin/env",
        "-C", scratch.path, "FZF_DEFAULT_OPTS=", "FZF_DEFAULT_OPTS_FILE=/dev/null", "SHELL=/bin/sh",
        "/bin/sh", "-c",
        #"exec "$1" --sync -i --scheme=path --layout=reverse --info=inline --no-separator --bind 'ctrl-y:execute-silent(/bin/echo {} > selected)' < names"#,
        "quick-open-benchmark", binary,
    ]
    let instance = try await NSWorkspace.shared.openApplication(at: app, configuration: config)
    guard !existing.contains(instance.processIdentifier), instance.bundleIdentifier == bundle else {
        throw Failure.launch
    }
    return instance
}

@MainActor func quickOpenRun() async throws {
    setbuf(stdout, nil)
    guard arguments.count >= 3, ["rove", "fzf"].contains(arguments[0]),
        let size = Int(arguments[1]), [1000, 10000, 50000].contains(size),
        let runs = Int(arguments[2]), (1...51).contains(runs)
    else { throw Failure.usage }
    let rove = arguments[0] == "rove"
    guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess(), CGPreflightPostEventAccess() else {
        throw Failure.permissions
    }
    let folder = root.appendingPathComponent("BenchmarkScratch/RoveFixture\(size)/Records\(size)", isDirectory: true)
    let names = try fm.contentsOfDirectory(atPath: folder.path).filter { !$0.hasPrefix(".") }.sorted()
    guard folder.resolvingSymlinksInPath().path == folder.path, names.count == size,
        names.enumerated().allSatisfy({ $1.hasPrefix(String(format: "Ledger-%05d-", $0)) && !$1.contains("\n") })
    else { throw Failure.badFixture }
    let scratch = fm.temporaryDirectory.appendingPathComponent("QuickOpen-" + UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
    let file = scratch.appendingPathComponent("selected")
    var test: Process?
    var terminal: NSRunningApplication?
    defer {
        if let test, test.isRunning {
            test.terminate()
            test.waitUntilExit()
        }
        if let terminal, !terminal.isTerminated { terminal.terminate() }
        if rove {
            UserDefaults.standard.removePersistentDomain(forName: benchmarkID)
            UserDefaults.standard.synchronize()
        }
        try? fm.removeItem(at: scratch)
    }
    let pid: pid_t
    if rove {
        let launched = try prepareRove(scratch, folder: folder)
        test = launched
        pid = launched.processIdentifier
    } else {
        guard arguments.count >= 4 else { throw Failure.usage }
        let launched = try await startFZF(scratch, names: names, binary: arguments[3])
        terminal = launched
        pid = launched.processIdentifier
    }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 1)
    try await pause(1800)
    guard let client = NSRunningApplication(processIdentifier: pid),
        let element = read(app, kAXFocusedWindowAttribute)
    else { throw Failure.wrongWindow }
    let focus = element as! AXUIElement
    // A background app can still expose its last focused window. It can
    // receive Delete while missing the menu shortcut for Select All.
    func checkActive() throws {
        guard client.isActive, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            print("Picker lost foreground focus. Session interrupted.")
            throw Failure.wrongWindow
        }
    }
    func check() throws {
        try checkActive()
        guard (test?.isRunning ?? false) || terminal?.isTerminated == false,
            let current = read(app, kAXFocusedWindowAttribute), CFEqual(current, focus)
        else {
            throw Failure.wrongWindow
        }
        if rove && !matches(read(focus, kAXTitleAttribute) as? String ?? "", folder.lastPathComponent) {
            throw Failure.wrongWindow
        }
    }
    try check()
    var origin = CGPoint(x: 80, y: 58)
    var target = CGSize(width: 1200, height: 720)
    _ = AXUIElementSetAttributeValue(focus, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
    _ = AXUIElementSetAttributeValue(focus, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &target)!)
    try await pause(400)
    try check()
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    let windows = content.windows.filter {
        $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.width > 480 && $0.frame.height > 260
    }
    guard windows.count == 1, let window = windows.first else { throw Failure.wrongWindow }
    print("Geometry", arguments[0], window.frame.size)
    guard abs(window.frame.width - target.width) < 1, abs(window.frame.height - target.height) < 1 else {
        throw Failure.wrongWindow
    }
    let table: AXUIElement?
    var rect = CGRect.zero
    if let terminal {
        let name = try await currentFZF(terminal, file: file)
        guard name == names[0] else { throw Failure.invalidTransition }
        table = nil
    } else {
        _ = try post(pid, key: 35, flags: .maskControl)
        try await pause(400)
        try check()
        guard var files = matchingFiles(focus) else { throw Failure.wrongWindow }
        let field = try emptyPickerField(app)
        // Older builds open on Here with the first fixture already selected.
        // Only cycle a positively identified, empty This Mac picker.
        if ((read(files, kAXSelectedRowsAttribute) as? [AXUIElement]) ?? []).isEmpty {
            guard
                [kAXDescriptionAttribute, kAXTitleAttribute, kAXPlaceholderValueAttribute].contains(where: {
                    read(field, $0) as? String == "Search indexed filenames"
                })
            else { throw Failure.invalidTransition }
            _ = try post(pid, key: 48)  // Tab selects Here before capture or typing.
            try await pause(400)
            try check()
            _ = try emptyPickerField(app)
            guard let local = matchingFiles(focus) else { throw Failure.wrongWindow }
            files = local
        }
        let row = try selectedFile(files, expected: folder.appendingPathComponent(names[0]))
        table = files
        rect = row.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY)
    }
    let config = SCStreamConfiguration()
    config.width = Int(window.frame.width)
    config.height = Int(window.frame.height)
    config.showsCursor = false
    config.capturesAudio = false
    config.minimumFrameInterval = CMTime(value: 1, timescale: 120)
    config.queueDepth = 6
    config.pixelFormat = kCVPixelFormatType_32BGRA
    let stream = SCStream(
        filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: nil)
    let area = Region(x: rect.minX / window.frame.width, y: 0, width: 340 / window.frame.width, height: 1)
    let width = Int(Double(config.width) * (area.x + area.width)) - Int(Double(config.width) * area.x)
    let observer = Sampler(area)
    try stream.addStreamOutput(observer, type: .screen, sampleHandlerQueue: observer.queue)
    try await stream.startCapture()
    let code: [Character: CGKeyCode] = [
        "l": 37, "d": 2, "g": 5, "r": 15, "0": 29, "1": 18, "2": 19,
        "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25,
    ]
    do {
        try await pause(550)
        if let terminal {
            rect = try await fzfRow(
                terminal, file: file, names: names, observer: observer, width: width, height: config.height)
        }
        print("Verified first row", rect)
        print("app,items,iteration,target,selected_ms,changed_pixels")
        for iteration in 0...runs {
            try check()
            _ = try observer.take()
            // Each of the 21 queries must replace the first row in both
            // pickers. Ending in 8 avoids measuring an unchanged selection.
            let number = ((size * 4 / 5 + 130 + iteration * 7910) % size) + 8
            let query = String(format: "ldgr%05d", number)
            var submitted = 0.0
            for char in query {
                guard let key = code[char] else { throw Failure.usage }
                if submitted > 0 { try await pause(55) }
                try checkActive()
                submitted = try post(pid, key: key, text: String(char))
            }
            try await pause(650)
            let frames = try observer.take()
            try check()
            if let table {
                guard let focused = read(app, kAXFocusedUIElementAttribute),
                    read(focused as! AXUIElement, kAXValueAttribute) as? String == query
                else { throw Failure.invalidTransition }
                let row = try selectedFile(table, expected: folder.appendingPathComponent(names[number]))
                if arguments.contains("--trace") {
                    print("Selected result", names[number], row.minY - window.frame.minY)
                }
                guard row.minY - window.frame.minY == rect.minY else {
                    throw Failure.invalidTransition
                }
            } else if let terminal {
                guard try await currentFZF(terminal, file: file) == names[number] else {
                    throw Failure.invalidTransition
                }
            }
            let (elapsed, changed) = try selectionTime(
                frames, start: submitted, rect: rect, width: width, height: config.height)
            print("\(arguments[0]),\(size),\(iteration),\(query),\(String(format:"%.3f",elapsed)),\(changed)")
            fflush(stdout)
            if rove {
                _ = try post(pid, key: 0, flags: .maskCommand)
                try await pause(55)
                try checkActive()
                _ = try post(pid, key: 51)
            } else {
                _ = try post(pid, key: 32, flags: .maskControl)
            }
            try await pause(350)
            try check()
            if rove {
                guard let focused = read(app, kAXFocusedUIElementAttribute),
                    read(focused as! AXUIElement, kAXValueAttribute) as? String == ""
                else {
                    print("Query did not clear after trial", iteration)
                    throw Failure.invalidTransition
                }
            }
        }
    } catch {
        try? await stream.stopCapture()
        throw error
    }
    try await stream.stopCapture()
    if let terminal {
        try checkTerminal(terminal)
        _ = try post(pid, key: 53)
    }
}
