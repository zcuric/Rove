// Run from the repository root on an idle Mac with Accessibility access.
// swift script/verify_transfer.swift [--intel] [--stacked] [dist/Rove.app]
// Only the private test copy receives events. Exit 2 means the refresh
// finished before we could verify the overlap. It is not a passing result.
import AppKit
import UniformTypeIdentifiers

enum CheckError: Error {
    case usage, access, badBundle, invalidSignature, isolationFailed, defaultChanged, quitFailed
    case interrupted(String)
    case timeout(String)
    case missedOverlap(String)
    case wrongTransfer(String)
}

private let payload = "02 Payload.txt"
private let candidate = "01 Candidate.txt"
private let marker = "03 Marker.txt"
private let originalCount = 15_002

func codesign(_ arguments: [String]) throws {
    let signer = Process()
    signer.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    signer.arguments = arguments
    try signer.run()
    signer.waitUntilExit()
    guard signer.terminationStatus == 0 else { throw CheckError.invalidSignature }
}

func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value
}

func children(_ element: AXUIElement, _ key: String = kAXChildrenAttribute) -> [AXUIElement] {
    attribute(element, key) as? [AXUIElement] ?? []
}

func tables(_ element: AXUIElement, depth: Int = 0) -> [AXUIElement] {
    guard depth < 22 else { return [] }
    let role = attribute(element, kAXRoleAttribute) as? String
    if role == kAXTableRole || role == kAXOutlineRole { return [element] }
    if role == kAXToolbarRole { return [] }
    return children(element).flatMap { tables($0, depth: depth + 1) }
}

func rowCount(_ table: AXUIElement) -> Int? {
    var rows = 0
    guard AXUIElementGetAttributeValueCount(table, kAXRowsAttribute as CFString, &rows) == .success else {
        return nil
    }
    return rows
}

// Limit the AX request to the first few visible rows even for the large pane.
func firstRows(_ table: AXUIElement, _ limit: Int) -> [AXUIElement] {
    var rows: CFArray?
    if AXUIElementCopyAttributeValues(table, kAXRowsAttribute as CFString, 0, limit, &rows) == .success,
        let result = rows as? [AXUIElement], result.count == limit
    {
        return result
    }
    return Array(children(table, kAXVisibleRowsAttribute).prefix(limit))
}

func filename(_ element: AXUIElement, depth: Int = 0) -> String? {
    guard depth < 8 else { return nil }
    for key in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
        if let text = attribute(element, key) as? String, text.hasSuffix(".txt") { return text }
    }
    for child in children(element) {
        if let name = filename(child, depth: depth + 1) { return name }
    }
    return nil
}

func selected(_ table: AXUIElement) -> AXUIElement? {
    let rows = children(table, kAXSelectedRowsAttribute)
    return rows.count == 1 ? rows[0] : nil
}

func prepare(_ left: URL, _ right: URL, domain: String, stacked: Bool) throws {
    func pane(_ folder: URL) -> [String: Any] {
        [
            "path": folder.path, "grid": false, "mode": "list", "order": "Name", "ascending": true,
            "columns": ["Name"], "adaptive": false, "iconSize": 96,
        ]
    }
    for folder in [left, right] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    }
    for name in [payload, candidate, marker] {
        let folder = name == payload ? left : right
        try Data(name.utf8).write(to: folder.appendingPathComponent(name), options: .withoutOverwriting)
    }
    for index in 0..<(originalCount - 2) {
        let path = right.appendingPathComponent("z\(index).tmp")
        try Data().write(to: path, options: .withoutOverwriting)
    }
    let layout: [String: Any] = [
        "left": pane(left), "right": pane(right), "ratio": 0.5, "stacked": stacked, "activeRight": false,
    ]
    UserDefaults.standard.setPersistentDomain(
        [
            "layouts": try JSONSerialization.data(withJSONObject: [layout]), "tab": 0,
            "hidden": false, "sidebar": false, "inspector": false, "autoSize": false, "hideExtensions": false,
            "rememberFolderViews": false, "rememberRecent": false, "rememberShelf": false, "showStorage": false,
        ], forName: domain)
    UserDefaults.standard.synchronize()
}

@MainActor func exercise(_ app: NSRunningApplication, left: URL, right: URL) async throws {
    let browser = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(browser, 0.5)
    let fm = FileManager.default
    func exists(_ folder: URL, _ name: String) -> Bool {
        fm.fileExists(atPath: folder.appendingPathComponent(name).path)
    }
    func frontmost() -> Bool {
        !app.isTerminated && app.isActive
            && NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    }
    func inputCounts() -> [UInt32] {
        [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel].map {
            CGEventSource.counterForEventType(.hidSystemState, eventType: $0)
        }
    }
    let initial = inputCounts()
    var fixture: (window: AXUIElement, source: AXUIElement, target: AXUIElement)?
    for _ in 0..<90 {
        try await Task.sleep(for: .milliseconds(80))
        guard inputCounts() == initial else { throw CheckError.interrupted("Input during launch") }
        let windows = children(browser, kAXWindowsAttribute)
        guard frontmost(), windows.count == 1, let window = windows.first,
            attribute(window, kAXTitleAttribute) as? String == left.lastPathComponent + " — Rove"
        else { continue }
        let views = tables(window)
        guard views.count == 2, let source = views.first(where: { rowCount($0) == 1 }),
            let target = views.first(where: { rowCount($0) == originalCount }),
            firstRows(source, 1).compactMap({ filename($0) }) == [payload],
            firstRows(target, 2).compactMap({ filename($0) }) == [candidate, marker]
        else { continue }
        fixture = (window, source, target)
        break
    }
    guard let (window, source, target) = fixture else { throw CheckError.timeout("Two fixture tables") }

    func requireActive() throws {
        guard frontmost(), inputCounts() == initial, NSEvent.pressedMouseButtons == 0 else {
            throw CheckError.interrupted("Lost foreground or user input")
        }
    }
    func checkWindow() throws {
        try requireActive()
        guard let focused = attribute(browser, kAXFocusedWindowAttribute), CFEqual(focused, window),
            attribute(window, kAXModalAttribute) as? Bool != true,
            !children(window).contains(where: { attribute($0, kAXRoleAttribute) as? String == kAXSheetRole })
        else { throw CheckError.interrupted("Unexpected focused window") }
    }
    func select(_ row: AXUIElement, in table: AXUIElement, racing: Bool = false) throws {
        try requireActive()
        guard AXUIElementSetAttributeValue(table, kAXSelectedRowsAttribute as CFString, [row] as CFArray) == .success,
            let actual = selected(table), CFEqual(actual, row)
        else {
            if racing { throw CheckError.missedOverlap("Could not confirm candidate during refresh") }
            throw CheckError.interrupted("Could not verify AX selection")
        }
    }
    func focus(_ table: AXUIElement) async throws {
        try checkWindow()
        guard AXUIElementSetAttributeValue(table, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
        else { throw CheckError.interrupted("Could not focus the fixture table") }
        for _ in 0..<20 {
            try requireActive()
            if let focused = attribute(browser, kAXFocusedUIElementAttribute), CFEqual(focused, table) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CheckError.interrupted("Unconfirmed table focus")
    }
    func move(from table: AXUIElement, expecting name: String) throws {
        try checkWindow()
        guard let row = selected(table), filename(row) == name,
            let focused = attribute(browser, kAXFocusedUIElementAttribute), CFEqual(focused, table)
        else { throw CheckError.interrupted("Selection or focus changed before F6") }
        for down in [true, false] {
            try requireActive()
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 97, keyDown: down) else {
                throw CheckError.interrupted("Could not create F6")
            }
            event.flags = .maskSecondaryFn
            event.postToPid(app.processIdentifier)
        }
    }
    let before = firstRows(target, 2)
    guard before.count == 2, let first = firstRows(source, 1).first,
        children(target, kAXSelectedRowsAttribute).isEmpty,
        !exists(right, payload), !exists(left, candidate)
    else { throw CheckError.interrupted("Unexpected initial selection or fixture") }
    try select(first, in: source)
    try await focus(source)
    print("Moving \(payload) into a \(originalCount)-row list. Waiting for the filesystem commit and left refresh.")
    try move(from: source, expecting: payload)

    // The real rename is the trigger. A published empty source list is a
    // second witness that the operation has reached the UI refresh path.
    // The overlap requires both signals, regardless of how long the scan takes.
    let start = ProcessInfo.processInfo.systemUptime
    var committed = false
    while ProcessInfo.processInfo.systemUptime - start < 3 {
        try requireActive()
        if exists(right, payload), !exists(left, payload), rowCount(source) == 0 {
            committed = true
            break
        }
        try await Task.sleep(for: .milliseconds(1))
    }
    guard committed else { throw CheckError.timeout("No committed move with empty source list") }
    // The candidate remains the first row in either ordering. Check the
    // destination count last so a late selection cannot produce a pass.
    try select(before[0], in: target, racing: true)
    guard rowCount(target) == originalCount else {
        throw CheckError.missedOverlap("Destination changed during the AX selection")
    }
    print("Observed empty source and old destination count with \(candidate) selected after the rename.")

    // Wait for the new row order and a stable selection. Keep the actual
    // selection intact, even when it is the wrong one, for the return F6.
    var last: String?
    var settled: String?
    for _ in 0..<70 {
        try await Task.sleep(for: .milliseconds(35))
        try requireActive()
        guard rowCount(target) == originalCount + 1,
            firstRows(target, 3).compactMap({ filename($0) }) == [candidate, payload, marker],
            let row = selected(target), let name = filename(row), name == candidate || name == payload
        else {
            last = nil
            continue
        }
        if last == name {
            settled = name
            break
        }
        last = name
    }
    guard let settled else { throw CheckError.timeout("Refreshed destination selection") }
    print("After refresh, selected \(settled).")
    try await focus(target)
    try move(from: target, expecting: settled)
    var moved: String?
    for _ in 0..<70 {
        try await Task.sleep(for: .milliseconds(40))
        try requireActive()
        guard rowCount(source) == 1, rowCount(target) == originalCount,
            let row = firstRows(source, 1).first, let name = filename(row),
            name == payload || name == candidate
        else { continue }
        moved = name
        break
    }
    guard let moved else { throw CheckError.timeout("Return F6") }
    let stayed = moved == candidate ? payload : candidate
    guard exists(left, moved), !exists(right, moved), exists(right, stayed), !exists(left, stayed),
        exists(right, marker), try Data(contentsOf: left.appendingPathComponent(moved)) == Data(moved.utf8),
        try Data(contentsOf: right.appendingPathComponent(stayed)) == Data(stayed.utf8)
    else { throw CheckError.wrongTransfer("Unexpected fixture contents") }
    print("Return F6 moved \(moved).")
    guard settled == candidate, moved == candidate else {
        throw CheckError.wrongTransfer("Expected \(candidate), selected \(settled), moved \(moved)")
    }
}

@MainActor func verify() async throws {
    let flags = CommandLine.arguments.dropFirst()
    let intel = flags.contains("--intel")
    let stacked = flags.contains("--stacked")
    let args = flags.filter { $0 != "--intel" && $0 != "--stacked" }
    guard args.count <= 1, args.first?.hasPrefix("--") != true else { throw CheckError.usage }
    guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { throw CheckError.access }
    let source = URL(fileURLWithPath: args.first ?? "dist/Rove.app", isDirectory: true).resolvingSymlinksInPath()
    guard Bundle(url: source)?.bundleIdentifier == "local.rove.desktop" else { throw CheckError.badBundle }
    try codesign(["--verify", "--deep", "--strict", "--all-architectures", source.path])
    let fm = FileManager.default
    let workspace = NSWorkspace.shared
    let prior = workspace.urlForApplication(toOpen: UTType.folder)
    let id = "local.rove.transfertest." + UUID().uuidString.lowercased()
    let temp = fm.temporaryDirectory.appendingPathComponent(id, isDirectory: true)
    try fm.createDirectory(at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer {
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            try? fm.removeItem(at: temp)
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
    }
    let bundle = temp.appendingPathComponent("RoveTest.app", isDirectory: true)
    try fm.copyItem(at: source, to: bundle)
    let plist = bundle.appendingPathComponent("Contents/Info.plist")
    let base = bundle.resolvingSymlinksInPath()
    guard plist.resolvingSymlinksInPath() == base.appendingPathComponent("Contents/Info.plist"),
        bundle.appendingPathComponent("Contents/MacOS/Rove").resolvingSymlinksInPath()
            == base.appendingPathComponent("Contents/MacOS/Rove"),
        var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
            as? [String: Any], info["CFBundleExecutable"] as? String == "Rove"
    else { throw CheckError.badBundle }
    info["CFBundleIdentifier"] = id
    info.removeValue(forKey: "NSServices")
    info.removeValue(forKey: "CFBundleDocumentTypes")
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
    try codesign(["--force", "--sign", "-", "--timestamp=none", bundle.path])
    let left = temp.appendingPathComponent("Left fixture", isDirectory: true)
    let right = temp.appendingPathComponent("Right fixture", isDirectory: true)
    try prepare(left, right, domain: id, stacked: stacked)
    let config = NSWorkspace.OpenConfiguration()
    if intel { config.architecture = CPU_TYPE_X86_64 }
    config.arguments = ["-startup", "Previous tabs", "-showStorage", "NO", "-bookmarks", "<>"]
    guard NSEvent.pressedMouseButtons == 0 else { throw CheckError.interrupted("Mouse button pressed") }
    let app = try await workspace.openApplication(at: bundle, configuration: config)
    guard app.bundleIdentifier == id,
        app.bundleURL?.resolvingSymlinksInPath().path == bundle.resolvingSymlinksInPath().path
    else { throw CheckError.isolationFailed }
    var failure: Error?
    do {
        if intel && app.executableArchitecture != NSBundleExecutableArchitectureX86_64 {
            throw CheckError.isolationFailed
        }
        let architecture = app.executableArchitecture == NSBundleExecutableArchitectureX86_64 ? "x86_64" : "arm64"
        print("Verified", architecture, stacked ? "stacked" : "side by side")
        try await exercise(app, left: left, right: right)
    } catch { failure = error }
    if !app.isTerminated { app.terminate() }
    for _ in 0..<75 where !app.isTerminated { try await Task.sleep(for: .milliseconds(80)) }
    guard app.isTerminated else { throw CheckError.quitFailed }
    guard workspace.urlForApplication(toOpen: UTType.folder) == prior else { throw CheckError.defaultChanged }
    if let failure { throw failure }
    print("F6 moved the file selected during the refresh. The default folder app is unchanged.")
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        try await verify()
        exit(0)
    } catch CheckError.missedOverlap(let reason) {
        print("No confirmed overlap. \(reason)")
        exit(2)
    } catch {
        print("Transfer check failed", error)
        exit(1)
    }
}
RunLoop.main.run()
