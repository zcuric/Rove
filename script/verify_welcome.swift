// swift script/verify_welcome.swift [--screenshots NEW_DIRECTORY] [dist/Rove.app]
// Leave the keyboard and pointer idle. Requires existing Accessibility access.
// Screen Recording is needed only for PNGs of the isolated app's own windows.
// Never open a file picker, change folder associations or answer a system dialog.
import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

enum Failure: Error {
    case usage, accessibilityRequired, screenRecordingRequired, signature, wrongBundle
    case interrupted, unexpectedWindow, unexpectedField, captureTarget, changedDefault, quitFailed
    case timeout(String)
    case action(String)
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

func find(_ node: AXUIElement, _ label: String, _ roles: [String] = [kAXButtonRole], depth: Int = 0) -> AXUIElement? {
    guard depth < 22, let kind = role(node) else { return nil }
    func matches(_ item: AXUIElement) -> Bool {
        [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].contains {
            attr(item, $0) as? String == label
        }
    }
    if roles.contains(kind) {
        if matches(node) { return node }
        if let text = element(node, kAXTitleUIElementAttribute), matches(text) { return node }
        // A grouped SwiftUI Form can expose its label and switch as
        // siblings. Match only a row with exactly one possible switch.
        if kind == kAXCheckBoxRole || kind == "AXSwitch", let parent = element(node, kAXParentAttribute) {
            let peers = children(parent)
            if peers.filter({ roles.contains(role($0) ?? "") }).count == 1,
                peers.contains(where: { role($0) == kAXStaticTextRole && matches($0) })
            {
                return node
            }
        }
    }
    for child in children(node) {
        if let result = find(child, label, roles, depth: depth + 1) { return result }
    }
    return nil
}

// Counts only. Never record the user's keystrokes or pointer coordinates.
struct Idle {
    private static func counts() -> [UInt32] {
        [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .mouseMoved].map {
            CGEventSource.counterForEventType(.hidSystemState, eventType: $0)
        }
    }
    private let baseline = counts()

    @MainActor func check() throws {
        guard baseline == Self.counts(), NSEvent.pressedMouseButtons == 0,
            NSEvent.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
        else { throw Failure.interrupted }
    }
}

@MainActor struct Tour {
    let app: NSRunningApplication
    let ax: AXUIElement
    let idle: Idle
    let output: URL?

    func check(_ window: AXUIElement? = nil) throws {
        try idle.check()
        guard !app.isTerminated, app.isActive,
            NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
        else { throw Failure.interrupted }
        guard let window else { return }
        guard let focused = element(ax, kAXFocusedWindowAttribute), CFEqual(focused, window),
            role(window) == kAXWindowRole, attr(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
            attr(window, kAXModalAttribute) as? Bool != true,
            !children(window).contains(where: { role($0) == kAXSheetRole })
        else { throw Failure.unexpectedWindow }
    }

    func wait(_ step: String, in window: AXUIElement? = nil, until ready: () -> Bool) async throws {
        for _ in 0..<65 {
            try check(window)
            if ready() { return }
            try await Task.sleep(for: .milliseconds(90))
        }
        if let window, let title = attr(window, kAXTitleAttribute) as? String,
            ["Welcome to Rove", "General"].contains(title)
        {
            let allowed = Set([
                "Try Rove", "Skip setup", "Continue", "Back", "Close", "Finder shortcuts",
                "Rove shortcuts", "Search sample files", "Island of Vis", "Preview selected file", "Close preview",
                "Afterglow.jpg", "Field notes.md", "Choose Folder…", "Start browsing", "Use Rove…",
                "Use Finder keyboard shortcuts", "macOS integration", "Finder Services",
            ])
            var summary = [String]()
            func visit(_ node: AXUIElement, _ depth: Int) {
                guard depth < 22, let kind = role(node) else { return }
                let labels = [
                    kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXPlaceholderValueAttribute,
                ]
                .compactMap { attr(node, $0) as? String }.filter(allowed.contains)
                if !labels.isEmpty || kind == kAXCheckBoxRole || kind == "AXSwitch" {
                    let toggle = (attr(node, kAXValueAttribute) as? NSNumber)?.stringValue ?? ""
                    summary.append(kind + " " + labels.joined(separator: "/") + " " + toggle)
                }
                for item in children(node) { visit(item, depth + 1) }
            }
            visit(window, 0)
            for label in summary.prefix(25) { print("Control", label) }
            if let field = element(ax, kAXFocusedUIElementAttribute) { print("Focus role", role(field) ?? "unknown") }
        }
        throw Failure.timeout(step)
    }

    func window(_ title: String, count: Int = 1) async throws -> AXUIElement {
        var match: AXUIElement?
        try await wait(title) {
            guard let focused = element(ax, kAXFocusedWindowAttribute),
                attr(focused, kAXTitleAttribute) as? String == title,
                let windows = attr(ax, kAXWindowsAttribute) as? [AXUIElement], windows.count == count,
                windows.contains(where: { CFEqual(focused, $0) })
            else { return false }
            match = focused
            return true
        }
        guard let match else { throw Failure.unexpectedWindow }
        try check(match)
        return match
    }

    func press(_ label: String, in window: AXUIElement, control: AXUIElement? = nil) async throws {
        let target = control ?? find(window, label)
        var pid: pid_t = 0
        guard let target, AXUIElementGetPid(target, &pid) == .success, pid == app.processIdentifier,
            attr(target, kAXEnabledAttribute) as? Bool != false
        else { throw Failure.action(label) }
        try check(window)
        guard AXUIElementPerformAction(target, kAXPressAction as CFString) == .success else {
            throw Failure.action(label)
        }
        try await Task.sleep(for: .milliseconds(230))
    }

    func editing(_ query: String) -> Bool {
        guard let field = element(ax, kAXFocusedUIElementAttribute), role(field) == kAXTextFieldRole,
            attr(field, kAXDescriptionAttribute) as? String == "Search sample files"
                || attr(field, kAXPlaceholderValueAttribute) as? String == "Search sample files"
        else { return false }
        return (attr(field, kAXValueAttribute) as? String ?? "") == query
    }

    // Only the verified sample field receives these events. No global input.
    func key(_ code: CGKeyCode, text: String? = nil, query: String, in window: AXUIElement) async throws {
        guard editing(query) else { throw Failure.unexpectedField }
        try check(window)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
                throw Failure.accessibilityRequired
            }
            event.flags = []
            if let text {
                let utf16 = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
            }
            event.postToPid(app.processIdentifier)
        }
        try await Task.sleep(for: .milliseconds(100))
    }

    func capture(_ name: String, _ window: AXUIElement) async throws {
        guard let output else { return }
        guard #available(macOS 14, *) else { throw Failure.captureTarget }
        try await Task.sleep(for: .milliseconds(240))
        try check(window)
        var frame = CGRect.zero
        guard let origin = attr(window, kAXPositionAttribute), let size = attr(window, kAXSizeAttribute),
            CFGetTypeID(origin) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
            AXValueGetValue(origin as! AXValue, .cgPoint, &frame.origin),
            AXValueGetValue(size as! AXValue, .cgSize, &frame.size), !frame.isEmpty
        else { throw Failure.captureTarget }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let candidates = content.windows.filter {
            $0.owningApplication?.processID == app.processIdentifier && $0.windowLayer == 0
                && abs($0.frame.minX - frame.minX) < 1 && abs($0.frame.minY - frame.minY) < 1
                && abs($0.frame.width - frame.width) < 1 && abs($0.frame.height - frame.height) < 1
        }
        guard candidates.count == 1, let target = candidates.first else { throw Failure.captureTarget }
        let config = SCStreamConfiguration()
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let scale = CGFloat(filter.pointPixelScale)
        config.width = Int(frame.width * scale)
        config.height = Int(frame.height * scale)
        config.scalesToFit = true
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        try check(window)
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter, configuration: config)
        try check(window)
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw Failure.captureTarget
        }
        try png.write(to: output.appendingPathComponent(name + ".png"), options: .withoutOverwriting)
    }

    func setup(_ folder: URL, bundle: URL) async throws {
        let tour = try await window("Welcome to Rove")
        try await wait("First page", in: tour) {
            find(tour, "Try Rove") != nil && find(tour, "Skip setup", [kAXButtonRole, "AXLink"]) != nil
        }
        try await capture("01-welcome", tour)
        try await press("Try Rove", in: tour)
        try await wait("Search auto-focus", in: tour) { editing("") && find(tour, "Afterglow.jpg") != nil }
        try await capture("02-samples", tour)
        var query = ""
        for (code, letter): (CGKeyCode, String) in [(3, "f"), (34, "i"), (14, "e"), (37, "l"), (2, "d")] {
            try await key(code, text: letter, query: query, in: tour)
            query += letter
            try await wait("Typing “\(query)”", in: tour) { editing(query) }
        }
        try await wait("One matching file", in: tour) {
            find(tour, "Field notes.md") != nil && find(tour, "Afterglow.jpg") == nil
                && find(tour, "Itinerary.csv") == nil && find(tour, "Packing list.txt") == nil
        }
        try await key(125, query: query, in: tour)
        try await key(49, query: query, in: tour)
        try await wait("Space preview", in: tour) {
            find(tour, "Close preview") != nil && find(tour, "Island of Vis", [kAXStaticTextRole]) != nil
        }
        try await capture("03-preview", tour)
        try await key(53, query: query, in: tour)
        try await wait("Escape dismisses preview", in: tour) {
            editing(query) && find(tour, "Preview selected file") != nil && find(tour, "Close preview") == nil
        }
        try await key(53, query: query, in: tour)
        try await wait("Escape clears the query", in: tour) { editing("") && find(tour, "Afterglow.jpg") != nil }
        try await press("Back", in: tour)
        try await wait("Back to start", in: tour) { find(tour, "Try Rove") != nil }
        try await press("Try Rove", in: tour)
        try await wait("Return to samples", in: tour) { editing("") && find(tour, "Continue") != nil }
        try await press("Continue", in: tour)
        try await wait("Choose shortcuts", in: tour) { find(tour, "Finder shortcuts") != nil }
        try await press("Finder shortcuts", in: tour)
        try await capture("04-shortcuts", tour)
        try await press("Continue", in: tour)
        try await wait("Folder setup", in: tour) {
            find(tour, "Choose Folder…") != nil && find(tour, "Start browsing") != nil && find(tour, "Use Rove…") != nil
        }
        try await capture("05-folders", tour)
        print("Verified sample search, Space, Escape, Back and folder setup.")

        // A direct first-run finish would open Home. Supply an explicit incoming
        // folder instead. This must replace the tour in the same process.
        try check(tour)
        let request = NSWorkspace.OpenConfiguration()
        request.addsToRecentItems = false
        let live = try await NSWorkspace.shared.open([folder], withApplicationAt: bundle, configuration: request)
        guard live.processIdentifier == app.processIdentifier else { throw Failure.wrongBundle }
        _ = try await browser(folder)
        print("Verified an incoming folder replaces setup.")
    }

    func browser(_ folder: URL) async throws -> AXUIElement {
        let main = try await window(folder.lastPathComponent + " — Rove")
        try await wait("Generated file row", in: main) {
            find(main, "Ferry ticket.txt", [kAXCellRole, kAXStaticTextRole, kAXRowRole]) != nil
        }
        return main
    }

    func menu(_ label: String, help: Bool, from window: AXUIElement) async throws {
        try check(window)
        guard let bar = element(ax, kAXMenuBarAttribute),
            let top = children(bar).first(where: {
                role($0) == kAXMenuBarItemRole && attr($0, kAXTitleAttribute) as? String == (help ? "Help" : "Rove")
            }),
            let command = find(top, label, [kAXMenuItemRole])
        else { throw Failure.action(label) }
        try await press(label, in: window, control: command)
    }

    // The test bundle has its own home, preferences and browser. Only send
    // fixed search text after matching the focused field in its settings window.
    func settingsKey(
        _ code: CGKeyCode, _ window: AXUIElement, modifiers: CGEventFlags = [], text: String? = nil,
        field: String? = nil, value: String = ""
    ) async throws {
        if let field {
            guard focusedSetting(field, value) else { throw Failure.unexpectedField }
        } else if modifiers != .maskCommand {
            throw Failure.unexpectedField
        }
        try check(window)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
                throw Failure.accessibilityRequired
            }
            event.flags = modifiers
            if let text {
                let characters = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: characters.count, unicodeString: characters)
            }
            event.postToPid(app.processIdentifier)
        }
        try await Task.sleep(for: .milliseconds(130))
    }

    func focusedSetting(_ label: String, _ value: String) -> Bool {
        guard let field = element(ax, kAXFocusedUIElementAttribute), role(field) == kAXTextFieldRole,
            [kAXDescriptionAttribute, kAXTitleAttribute, kAXPlaceholderValueAttribute].contains(where: {
                attr(field, $0) as? String == label
            })
        else { return false }
        return (attr(field, kAXValueAttribute) as? String ?? "") == value
    }

    func settingsTour(_ settings: AXUIElement) async throws {
        func expect(_ title: String) async throws {
            try await wait("Settings → " + title, in: settings) {
                attr(settings, kAXTitleAttribute) as? String == title
            }
        }
        try await press("Appearance", in: settings)
        try await expect("Appearance")
        try await capture("07-appearance", settings)
        try await settingsKey(3, settings, modifiers: .maskCommand)
        try await wait("⌘F in Settings", in: settings) { focusedSetting("Search settings", "") }
        try await settingsKey(8, settings, text: "columns", field: "Search settings")
        try await wait("Settings matches", in: settings) { focusedSetting("Search settings", "columns") }
        try await capture("08-settings-search", settings)
        try await settingsKey(36, settings, field: "Search settings", value: "columns")
        try await expect("Browsing")
        try await wait("List columns", in: settings) { find(settings, "Restore Default Columns") != nil }
        try await capture("09-columns", settings)
        try await settingsKey(33, settings, modifiers: .maskCommand)
        try await expect("Appearance")
        try await settingsKey(30, settings, modifiers: .maskCommand)
        try await expect("Browsing")
        try await press("Shortcuts", in: settings)
        try await expect("Shortcuts")
        try await capture("10-shortcuts", settings)
        try await settingsKey(3, settings, modifiers: .maskCommand)
        try await wait("Focus sidebar search again", in: settings) { focusedSetting("Search settings", "") }
        try await settingsKey(8, settings, text: "cmd p", field: "Search settings")
        try await wait("Find ⌘P from any page", in: settings) { focusedSetting("Search settings", "cmd p") }
        try await settingsKey(36, settings, field: "Search settings", value: "cmd p")
        try await wait("Filtered guide", in: settings) {
            find(settings, "cmd p", [kAXTextFieldRole]) != nil && !focusedSetting("Search settings", "")
        }
        try await wait("⌘P opens This Mac", in: settings) {
            find(settings, "Quick Open · This Mac", [kAXStaticTextRole, kAXGroupRole, "AXUnknown"]) != nil
        }
        try await capture("11-shortcut-search", settings)
        try await settingsKey(3, settings, modifiers: .maskCommand)
        try await wait("Focus settings after shortcut", in: settings) { focusedSetting("Search settings", "") }
        try await settingsKey(15, settings, text: "rex", field: "Search settings")
        try await wait("Find a terminal by name", in: settings) { focusedSetting("Search settings", "rex") }
        try await settingsKey(36, settings, field: "Search settings", value: "rex")
        try await expect("Terminal")
        try await settingsKey(3, settings, modifiers: .maskCommand)
        try await wait("Focus settings after terminal", in: settings) { focusedSetting("Search settings", "") }
        try await settingsKey(8, settings, text: "codex", field: "Search settings")
        try await wait("Find a tool by name", in: settings) { focusedSetting("Search settings", "codex") }
        try await settingsKey(36, settings, field: "Search settings", value: "codex")
        try await wait("Tool controls", in: settings) {
            attr(settings, kAXTitleAttribute) as? String == "Terminal" && find(settings, "Add CLI…") != nil
        }
        try await press("General", in: settings)
        try await expect("General")
        print("Verified the Settings sidebar, ⌘F, section lookup, history and shortcut guide.")
    }

    func replay(_ folder: URL) async throws {
        let main = try await browser(folder)
        print("Verified a new process restored the generated folder without showing setup.")
        try await menu("Settings…", help: false, from: main)
        let settings = try await window("General", count: 2)
        try await capture("06-general", settings)
        try await wait("Persisted Finder shortcuts in General", in: settings) {
            guard let toggle = find(settings, "Use Finder keyboard shortcuts", [kAXCheckBoxRole, "AXSwitch"]),
                let checked = attr(toggle, kAXValueAttribute) as? NSNumber
            else { return false }
            return checked.boolValue && find(settings, "Use Rove…") != nil
        }
        try await settingsTour(settings)
        guard let close = element(settings, kAXCloseButtonAttribute) else { throw Failure.unexpectedWindow }
        try await press("Close Settings", in: settings, control: close)
        try await wait("Return to browser") {
            guard let focused = element(ax, kAXFocusedWindowAttribute) else { return false }
            return CFEqual(focused, main)
        }
        try await menu("Welcome to Rove…", help: true, from: main)
        let tour = try await window("Welcome to Rove", count: 2)
        for label in ["Try Rove", "Continue", "Continue", "Done"] {
            try await wait("Replay \(label)", in: tour) { find(tour, label) != nil }
            try await press(label, in: tour)
        }
        guard CFEqual(try await browser(folder), main) else { throw Failure.unexpectedWindow }
        print("Verified Finder shortcuts in Settings and Help → Welcome to Rove… → Done.")
        try await checkSettingsOwner(main, folder: folder)
    }

    /// Keep Settings up while closing its original browser behind a second one.
    /// Reopening Settings with the menu would reassign it and mask this regression.
    func checkSettingsOwner(_ original: AXUIElement, folder: URL) async throws {
        try await menu("Settings…", help: false, from: original)
        let settings = try await window("General", count: 2)
        try await press("Sidebar", in: settings)
        let label = "Show sidebar in this window"
        func sidebarSwitch() -> AXUIElement? { find(settings, label, [kAXCheckBoxRole, "AXSwitch"]) }
        try await wait("Sidebar section", in: settings) { attr(settings, kAXTitleAttribute) as? String == "Sidebar" }
        try await capture("12-sidebar", settings)
        try await wait("Sidebar switch", in: settings) { sidebarSwitch() != nil }
        try await settingsKey(45, settings, modifiers: .maskCommand)
        let surviving = try await window(folder.lastPathComponent + " — Rove", count: 3)
        guard !CFEqual(original, surviving) else { throw Failure.unexpectedWindow }
        try await wait("New browser", in: surviving) {
            find(surviving, "Show Sidebar") != nil || find(surviving, "Hide Sidebar") != nil
        }
        let visible = find(surviving, "Hide Sidebar") != nil
        // Only close the first, generated browser in this isolated test process.
        var pid: pid_t = 0
        guard let current = attr(ax, kAXWindowsAttribute) as? [AXUIElement], current.count == 3,
            current.contains(where: { CFEqual(original, $0) }),
            find(original, "Ferry ticket.txt", [kAXCellRole, kAXStaticTextRole, kAXRowRole]) != nil,
            let close = element(original, kAXCloseButtonAttribute),
            AXUIElementGetPid(close, &pid) == .success, pid == app.processIdentifier
        else { throw Failure.unexpectedWindow }
        try check(surviving)
        guard AXUIElementPerformAction(close, kAXPressAction as CFString) == .success else {
            throw Failure.action("Close first browser")
        }
        try await wait("Remaining browser", in: surviving) {
            guard let windows = attr(ax, kAXWindowsAttribute) as? [AXUIElement] else { return false }
            return windows.count == 2 && windows.contains(where: { CFEqual(settings, $0) })
        }
        try check(surviving)
        guard AXUIElementPerformAction(settings, kAXRaiseAction as CFString) == .success,
            CFEqual(try await window("Sidebar", count: 2), settings), let toggle = sidebarSwitch()
        else { throw Failure.unexpectedWindow }
        try await press(label, in: settings, control: toggle)
        try await wait("Sidebar toggled in remaining browser", in: settings) {
            find(surviving, visible ? "Show Sidebar" : "Hide Sidebar") != nil
        }
        print("Verified Settings now controls the remaining browser after its original window closes.")
    }
}

enum Launch { case setup, restored, external }

@MainActor func run(_ mode: Launch, id: String, bundle: URL, folder: URL, output: URL?, idle: Idle) async throws {
    let home = folder.deletingLastPathComponent()
    let workspace = NSWorkspace.shared
    let config = NSWorkspace.OpenConfiguration()
    config.addsToRecentItems = false
    config.createsNewApplicationInstance = true
    config.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    // None of these flags select a startup mode or count as an existing profile.
    config.arguments = [
        "-AppleLanguages", "(en)", "-sidebar", "NO", "-inspector", "NO", "-showStorage", "NO",
        "-rememberRecent", "NO", "-rememberShelf", "NO", "-iconPreviews", "NO", "-hideExtensions", "NO",
    ]
    try idle.check()
    guard NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { throw Failure.wrongBundle }
    let app: NSRunningApplication
    if mode == .external {
        app = try await workspace.open([folder], withApplicationAt: bundle, configuration: config)
    } else {
        app = try await workspace.openApplication(at: bundle, configuration: config)
    }
    guard app.bundleIdentifier == id, app.bundleURL?.resolvingSymlinksInPath().path == bundle.path else {
        throw Failure.wrongBundle
    }
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 0.6)
    let tour = Tour(app: app, ax: ax, idle: idle, output: output)
    var failure: Error?
    do {
        for _ in 0..<90 {
            try idle.check()
            if app.isActive || app.isTerminated { break }
            try await Task.sleep(for: .milliseconds(80))
        }
        try tour.check()
        switch mode {
        case .setup: try await tour.setup(folder, bundle: bundle)
        case .restored: try await tour.replay(folder)
        case .external:
            _ = try await tour.browser(folder)
            print("Verified a fresh external open led directly to the generated folder.")
        }
    } catch { failure = error }

    // Quit only the verified throwaway copy. Never act on another process's
    // windows or dismiss a permission prompt during failure cleanup.
    if !app.isTerminated { app.terminate() }
    for _ in 0..<75 {
        if app.isTerminated { break }
        try await Task.sleep(for: .milliseconds(80))
    }
    guard app.isTerminated else { throw Failure.quitFailed }
    if let failure { throw failure }
}

@MainActor func verify(_ source: URL, external: Bool, output: URL?, idle: Idle) async throws {
    let fm = FileManager.default
    let id = "local.rove.welcometest." + UUID().uuidString.lowercased()
    let temp = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(id, isDirectory: true)
    try fm.createDirectory(at: temp, withIntermediateDirectories: false)
    defer {
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            try? fm.removeItem(at: temp)
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
    }
    let bundle = temp.appendingPathComponent("Rove.app", isDirectory: true)
    try fm.copyItem(at: source, to: bundle)
    let plist = bundle.appendingPathComponent("Contents/Info.plist")
    guard plist.resolvingSymlinksInPath().path == plist.path,
        var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
            as? [String: Any],
        info["CFBundleExecutable"] as? String == "Rove", info["CFBundleIdentifier"] as? String == "local.rove.desktop"
    else { throw Failure.wrongBundle }
    info["CFBundleIdentifier"] = id
    info.removeValue(forKey: "NSServices")
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(
        to: plist, options: .atomic)
    try sign(["--force", "--sign", "-", "--timestamp=none", bundle.path])

    let home = temp.appendingPathComponent("Home", isDirectory: true)
    try fm.createDirectory(at: home.appendingPathComponent("Library/Preferences"), withIntermediateDirectories: true)
    let folder = home.appendingPathComponent(external ? "Incoming" : "Island trip", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    try Data("10:30 to Vis\n".utf8).write(
        to: folder.appendingPathComponent("Ferry ticket.txt"), options: .withoutOverwriting)
    for mode: Launch in (external ? [.external] : [.setup, .restored]) {
        try await run(mode, id: id, bundle: bundle, folder: folder, output: output, idle: idle)
    }
}

@MainActor func main() async throws {
    var args = Array(CommandLine.arguments.dropFirst())
    var output: URL?
    if args.first == "--screenshots" {
        guard args.count >= 2, !args[1].isEmpty, !args[1].hasPrefix("-") else { throw Failure.usage }
        guard CGPreflightScreenCaptureAccess() else { throw Failure.screenRecordingRequired }
        output = URL(fileURLWithPath: args[1], isDirectory: true)
        args.removeFirst(2)
    }
    guard args.count <= 1, args.first?.hasPrefix("-") != true else { throw Failure.usage }
    guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { throw Failure.accessibilityRequired }
    let source = URL(fileURLWithPath: args.first ?? "dist/Rove.app", isDirectory: true).resolvingSymlinksInPath()
    guard Bundle(url: source)?.bundleIdentifier == "local.rove.desktop" else { throw Failure.wrongBundle }
    try sign(["--verify", "--deep", "--strict", "--all-architectures", source.path])
    if let output { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false) }

    let prior = NSWorkspace.shared.urlForApplication(toOpen: UTType.folder)
    let idle = Idle()
    var failure: Error?
    do {
        try await verify(source, external: false, output: output, idle: idle)
        try await verify(source, external: true, output: nil, idle: idle)
    } catch { failure = error }
    guard NSWorkspace.shared.urlForApplication(toOpen: UTType.folder) == prior else { throw Failure.changedDefault }
    if let failure { throw failure }
    print("Default folder application unchanged.")
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        try await main()
        exit(0)
    } catch {
        print("Welcome check failed", error)
        exit(1)
    }
}
RunLoop.main.run()
