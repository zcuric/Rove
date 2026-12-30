// Run from the repository root after building. Needs existing Accessibility access.
// Use --previews to test Space and Markdown. Leave the keyboard and mouse idle during the check.
// Launch Services targets a temporary app explicitly. Never set the default handler.
import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

enum CheckError: Error {
    case usage, accessibilityRequired, badBundle, invalidSignature, isolationFailed
    case timeout(String)
    case differentProcess, defaultChanged, quitFailed, unexpectedArchitecture
    case screenRecordingRequired, hiddenFlagUnavailable
    case blankCells([String])
    case badFixture
    case interrupted(String)
}

func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value
}

func codesign(_ arguments: [String]) throws {
    let signer = Process()
    signer.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    signer.arguments = arguments
    try signer.run()
    signer.waitUntilExit()
    guard signer.terminationStatus == 0 else { throw CheckError.invalidSignature }
}

/// Launch two synthetic folders. None of the user's saved tabs or files participate.
@MainActor func prepareSplit(_ folders: [URL], domain: String) throws {
    func pane(_ folder: URL) throws -> [String: Any] {
        for name in [".DS_Store", ".localized", ".unicode-ž.md", "Invisible.txt", folder.lastPathComponent + ".txt"] {
            let file = folder.appendingPathComponent(name)
            try Data("Hidden row fixture".utf8).write(to: file)
            if name == "Invisible.txt", chflags(file.path, UInt32(UF_HIDDEN)) != 0 {
                throw CheckError.hiddenFlagUnavailable
            }
        }
        return [
            "path": folder.path, "grid": false, "mode": "list", "order": "Name", "ascending": true,
            "columns": ["Name", "Date modified", "Kind", "Size"], "adaptive": false, "iconSize": 96,
        ]
    }
    let layout: [String: Any] = [
        "left": try pane(folders[0]), "right": try pane(folders[1]), "ratio": 0.5, "stacked": true, "activeRight": true,
    ]
    UserDefaults.standard.setPersistentDomain(
        [
            "hidden": false, "layouts": try JSONSerialization.data(withJSONObject: [layout]), "tab": 0,
            "sidebar": false, "inspector": false, "rememberFolderViews": false, "hideExtensions": false,
        ], forName: domain)
    UserDefaults.standard.synchronize()
}

@MainActor func postKey(
    to app: NSRunningApplication, _ code: CGKeyCode, _ flags: CGEventFlags = [], character: String? = nil
) async throws {
    guard !app.isTerminated else { throw CheckError.differentProcess }
    for down in [true, false] {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
            throw CheckError.timeout("key event")
        }
        event.flags = flags
        if let character {
            let bytes = Array(character.utf16)
            event.keyboardSetUnicodeString(stringLength: bytes.count, unicodeString: bytes)
        }
        event.postToPid(app.processIdentifier)
    }
    try await Task.sleep(for: .milliseconds(150))
}

/// Use a fresh domain so Rove can save and restore its Markdown setting
/// normally. Command-line overrides would prevent the picker from changing it.
@MainActor func preparePreviews(_ folder: URL, domain: String) throws {
    UserDefaults.standard.setPersistentDomain(
        [
            "browserMode": "list", "previewDocuments": true, "formatMarkdown": true, "systemQuickLook": false,
            "hideExtensions": false, "hidden": false, "inspector": false, "rememberFolderViews": false,
        ], forName: domain)
    UserDefaults.standard.synchronize()
    let note = "# Field notes\n\nA **quick look** at the coast.\n"
    try Data(note.utf8).write(to: folder.appendingPathComponent("01 Field notes.md"))
    try Data([0, 2, 12, 75, 33, 45, 38]).write(to: folder.appendingPathComponent("02 Dataset.roveunknown"))
    try Data(#"{\rtf1\ansi A small {\b RTF} note.}"#.utf8).write(to: folder.appendingPathComponent("03 Traveler.rtf"))

    guard
        let bitmap = CGContext(
            data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CheckError.badFixture }
    bitmap.setFillColor(red: 0.1, green: 0.4, blue: 0.7, alpha: 1)
    bitmap.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
    guard let image = bitmap.makeImage(),
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw CheckError.badFixture }
    try png.write(to: folder.appendingPathComponent("04 Blue.png"))

    var box = CGRect(x: 0, y: 0, width: 240, height: 320)
    guard let pdf = CGContext(folder.appendingPathComponent("05 Pages.pdf") as CFURL, mediaBox: &box, nil)
    else { throw CheckError.badFixture }
    for shade: CGFloat in [0.25, 0.75] {
        pdf.beginPDFPage(nil)
        pdf.setFillColor(gray: shade, alpha: 1)
        pdf.fill(box.insetBy(dx: 20, dy: 20))
        pdf.endPDFPage()
    }
    pdf.closePDF()
}

@MainActor func checkPreviews(_ app: NSRunningApplication, browser: AXUIElement, in window: AXUIElement) async throws {
    func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    func matches(_ element: AXUIElement, _ role: String) -> Bool {
        attribute(element, kAXRoleAttribute) as? String == role
    }
    func find(_ roles: [String], _ label: String, in element: AXUIElement, depth: Int = 0) -> AXUIElement? {
        guard depth < 24 else { return nil }
        if let role = attribute(element, kAXRoleAttribute) as? String, roles.contains(role) {
            for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
                if let value = attribute(element, key) as? String, value.contains(label) { return element }
            }
        }
        for child in children(element) {
            if let match = find(roles, label, in: child, depth: depth + 1) { return match }
        }
        return nil
    }
    func reading() -> Bool { find([kAXButtonRole], "Close preview", in: window) != nil }
    func text(_ value: String) -> Bool { find([kAXTextAreaRole], value, in: window) != nil }
    // Test a row other than the file being read. Its name must not
    // be available to VoiceOver while a full-window preview covers it.
    func browserAccessible() -> Bool {
        find([kAXCellRole], "03 Traveler.rtf", in: window) != nil
    }
    func panel() -> AXUIElement? {
        let windows = attribute(browser, kAXWindowsAttribute) as? [AXUIElement] ?? []
        return windows.first {
            !CFEqual($0, window) && attribute($0, kAXTitleAttribute) as? String == "Quick Look"
        }
    }

    // Never redirect input or bring the app back to the front. Detect
    // physical input by event counts without recording the keys themselves.
    func inputCounts() -> [UInt32] {
        [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel].map {
            CGEventSource.counterForEventType(.hidSystemState, eventType: $0)
        }
    }
    let initial = inputCounts()
    func ensureActive() throws {
        guard !app.isTerminated, app.isActive,
            NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
        else { throw CheckError.interrupted("Test app lost focus") }
        guard inputCounts() == initial, NSEvent.pressedMouseButtons == 0 else {
            throw CheckError.interrupted("Keyboard or mouse input")
        }
    }
    func verifyTarget(_ expected: AXUIElement) throws {
        try ensureActive()
        guard let focused = attribute(browser, kAXFocusedWindowAttribute), CFEqual(focused, expected),
            matches(expected, kAXWindowRole), attribute(expected, kAXModalAttribute) as? Bool != true,
            attribute(expected, kAXSubroleAttribute) as? String != kAXSystemDialogSubrole,
            !children(expected).contains(where: { matches($0, kAXSheetRole) })
        else { throw CheckError.interrupted("Unexpected window or modal dialog") }
    }
    func key(_ code: CGKeyCode, _ flags: CGEventFlags = [], character: String? = nil, in target: AXUIElement? = nil)
        async throws
    {
        try verifyTarget(target ?? window)
        try await postKey(to: app, code, flags, character: character)
    }
    func wait(_ title: String, for condition: () -> Bool) async throws {
        for _ in 0..<40 {
            try ensureActive()
            if condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw CheckError.timeout(title)
    }
    func press(_ title: String) throws {
        guard let control = find([kAXRadioButtonRole, kAXButtonRole, kAXCheckBoxRole], title, in: window) else {
            throw CheckError.timeout("Missing Markdown control " + title)
        }
        try verifyTarget(window)
        guard AXUIElementPerformAction(control, kAXPressAction as CFString) == .success else {
            throw CheckError.timeout("Cannot press " + title)
        }
    }
    func closePanel(_ name: String) async throws {
        try await wait("Quick Look for " + name) {
            guard let quickLook = panel(), let focused = attribute(browser, kAXFocusedWindowAttribute) else {
                return false
            }
            return CFEqual(focused, quickLook) && !reading()
        }
        guard let quickLook = panel() else { throw CheckError.interrupted("Quick Look already closed") }
        try await key(49, in: quickLook)
        try await wait("Close Quick Look for " + name) {
            guard let focused = attribute(browser, kAXFocusedWindowAttribute) else { return false }
            return CFEqual(focused, window) && panel() == nil
        }
    }

    try await wait("Preview fixtures") {
        find([kAXStaticTextRole, kAXCellRole], "01 Field notes.md", in: window) != nil
    }
    for command in [false, true] {
        let picker = command ? "Command palette" : "Quick Open"
        let label = "Matching files"
        if command {
            try await key(40, .maskCommand)
            try await key(19, character: "@")
        } else {
            try await key(35, .maskControl)
        }
        try await wait(picker) { find([kAXTableRole], label, in: window) != nil }
        for (code, letter) in [(3, "f"), (34, "i"), (14, "e"), (37, "l"), (2, "d"), (49, " "), (45, "n")] {
            try await key(CGKeyCode(code), character: letter)
        }
        try await wait(picker + " result and editable Space") {
            guard let list = find([kAXTableRole], label, in: window) else { return false }
            return find([kAXCellRole], "01 Field notes.md", in: list) != nil
                && find([kAXTextFieldRole], command ? "@field n" : "field n", in: window) != nil
        }
        try await key(125)
        try await key(49)
        try await wait(picker + " embedded preview") { !reading() && text("quick look") && !text("**quick look**") }
        try await key(49)
        try await wait(picker + " hide preview") {
            find([kAXTableRole], label, in: window) != nil && !text("quick look")
        }
        try await key(125)
        try await key(0, .maskCommand)
        try await key(49, character: " ")
        try await key(45, character: "n")
        try await wait(picker + " replace selected text") {
            find([kAXTextFieldRole], " n", in: window) != nil && !text("quick look")
        }
        let lastLabel = command ? "Suggestions" : label
        try await wait(picker + " switched to text entry") { find([kAXTableRole], lastLabel, in: window) != nil }
        try await key(53)
        try await wait(picker + " closed") { find([kAXTableRole], lastLabel, in: window) == nil }
        print("Verified typing spaces, navigating, preview, dismissal and Select All in " + picker)
    }
    try await key(125)
    for (mode, code) in [("List", 19), ("Icons", 18), ("Columns", 20), ("Gallery", 21)] {
        let horizontal = mode == "Icons" || mode == "Gallery"
        try await key(CGKeyCode(code), .maskCommand)
        try await key(49)
        try await wait(mode + " formatted preview") { reading() && text("quick look") && !text("**quick look**") }
        try press("Source")
        try await wait(mode + " Markdown source") { reading() && text("**quick look**") }
        try await key(49)
        try await wait(mode + " close source") { !reading() }
        try await key(49)
        try await wait(mode + " remembered source") { reading() && text("**quick look**") }
        try press("Formatted")
        try await wait(mode + " restore formatted") { reading() && text("quick look") && !text("**quick look**") }
        try await key(49)
        try await wait(mode + " close reader") { !reading() }
        try await key(horizontal ? 124 : 125)
        try await key(49)
        try await closePanel(mode + " unknown file")
        try await key(horizontal ? 123 : 126)
        print("Verified Markdown, Space and native Quick Look in " + mode)
    }

    try await key(19, .maskCommand)
    try await wait("Accessible browser before preview") { browserAccessible() }
    try await key(49)
    try await wait("Open reader for handoff") { reading() && !browserAccessible() }
    try await key(125)
    try await closePanel("reader handoff")
    try await key(125)
    try await key(49)
    try await closePanel("RTF")
    try await key(125)
    try await key(49)
    try await wait("Photo viewer") {
        find([kAXButtonRole], "filmstrip", in: window) != nil && !browserAccessible()
    }
    try await key(49)
    try await wait("Close photo viewer") {
        find([kAXButtonRole], "filmstrip", in: window) == nil && browserAccessible()
    }
    try await key(125)
    try await key(49)
    try await wait("PDF page 1") { reading() && find([kAXStaticTextRole], "Page 1 of 2", in: window) != nil }
    try await key(124)
    try await wait("PDF page 2") { find([kAXStaticTextRole], "Page 2 of 2", in: window) != nil }
    try await key(49)
    try await wait("Close PDF") { !reading() && browserAccessible() }
    // Open only the chooser and dismiss it. Never start an assistant.
    try await key(38, [.maskCommand, .maskShift])
    try await wait("Inspect Folder chooser") {
        find([kAXButtonRole], "Add CLI", in: window) != nil && !browserAccessible()
    }
    try await key(53)
    try await wait("Close chooser") {
        find([kAXButtonRole], "Add CLI", in: window) == nil && browserAccessible()
    }
    print("Verified accessibility of the browser after the reader, photo viewer and assistant chooser.")
    try await key(3, .maskCommand)
    for (code, letter) in [(3, "f"), (34, "i"), (14, "e"), (37, "l"), (2, "d"), (49, " "), (45, "n")] {
        try await key(CGKeyCode(code), character: letter)
    }
    try await wait("Space inside a query") { find([kAXTextFieldRole], "field n", in: window) != nil }
    try await key(125)
    try await key(49)
    try await wait("Space on a search result") { reading() && text("quick look") }
    try await key(49)
    try await wait("Close search result") { !reading() }
    print("Verified reader handoff, RTF, photo viewer, PDF paging and search.")
}

@available(macOS 14, *)
@MainActor func checkHidden(_ app: NSRunningApplication, in window: AXUIElement) async throws {
    func elements(_ view: AXUIElement, _ key: String = kAXChildrenAttribute) -> [AXUIElement] {
        attribute(view, key) as? [AXUIElement] ?? []
    }
    func tables(_ view: AXUIElement) -> [AXUIElement] {
        if attribute(view, kAXRoleAttribute) as? String == kAXTableRole { return [view] }
        return elements(view).flatMap(tables)
    }
    func frame(_ view: AXUIElement) throws -> CGRect {
        var rect = CGRect.zero
        guard let point = attribute(view, kAXPositionAttribute), let size = attribute(view, kAXSizeAttribute),
            CFGetTypeID(point) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
            AXValueGetValue(point as! AXValue, .cgPoint, &rect.origin),
            AXValueGetValue(size as! AXValue, .cgSize, &rect.size), !rect.isEmpty
        else { throw CheckError.timeout("missing cell geometry") }
        return rect
    }
    func key(_ code: CGKeyCode, _ flags: CGEventFlags = [], character: String? = nil) async throws {
        try await postKey(to: app, code, flags, character: character)
    }
    func lists(_ count: Int) async throws -> [AXUIElement] {
        for _ in 0..<50 {
            try await Task.sleep(for: .milliseconds(80))
            let views = tables(window)
            if views.count == 2, views.allSatisfy({ elements($0, kAXRowsAttribute).count == count }) {
                return try views.sorted { try frame($0).minY < frame($1).minY }
            }
        }
        throw CheckError.timeout("expected \(count) rows in each pane")
    }

    // Missing layers can leave correct accessibility values and a blue
    // selection covering completely empty cells. Inspect only this window,
    // at one pixel per point, in memory. Ignore the icon in the name column.
    func checkPixels(_ views: [AXUIElement], order: [String]) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let bounds = try frame(window)
        guard
            let target = content.windows.first(where: {
                $0.owningApplication?.processID == app.processIdentifier && $0.windowLayer == 0
                    && abs($0.frame.width - bounds.width) < 2 && abs($0.frame.height - bounds.height) < 2
            })
        else { throw CheckError.isolationFailed }
        let config = SCStreamConfiguration()
        config.width = Int(bounds.width)
        config.height = Int(bounds.height)
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: target), configuration: config)
        let bitmap = NSBitmapImageRep(cgImage: image)
        func legible(_ cell: CGRect, name: Bool) -> Bool {
            let rect = cell.offsetBy(dx: -bounds.minX, dy: -bounds.minY).insetBy(dx: 4, dy: 3)
            guard rect.width > 35, rect.height > 4, rect.minY >= 0, rect.maxY <= CGFloat(bitmap.pixelsHigh),
                rect.minX >= 0, rect.maxX <= CGFloat(bitmap.pixelsWide)
            else { return false }
            var count = 0
            for y in Int(rect.minY)..<Int(rect.maxY) {
                for x in (Int(rect.minX) + (name ? 30 : 0))..<Int(rect.maxX) {
                    if let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                        min(pixel.redComponent, pixel.greenComponent, pixel.blueComponent) > 0.38
                    {
                        count += 1
                        if count >= 7 { return true }
                    }
                }
            }
            return false
        }
        var missing = [String]()
        var selectedHidden = false
        for (pane, list) in views.enumerated() {
            let selected = elements(list, kAXSelectedRowsAttribute)
            let expected: Set = [".DS_Store", ".localized", ".unicode-ž.md", "Invisible.txt", order[pane] + ".txt"]
            var names = Set<String>()
            func filename(_ cell: AXUIElement) -> String? {
                for key in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
                    if let name = attribute(cell, key) as? String, expected.contains(name) { return name }
                }
                for child in elements(cell) {
                    if let name = filename(child) { return name }
                }
                return nil
            }
            for row in elements(list, kAXRowsAttribute) {
                let cells = elements(row).filter { attribute($0, kAXRoleAttribute) as? String == kAXCellRole }
                guard cells.count == 4 else { throw CheckError.timeout("expected four columns, got \(cells.count)") }
                guard let name = filename(cells[0]) else { throw CheckError.timeout("missing filename") }
                names.insert(name)
                if name.hasPrefix(".") || name == "Invisible.txt" {
                    if selected.contains(where: { CFEqual($0, row) }) { selectedHidden = true }
                }
                for (column, cell) in cells.enumerated() where try !legible(frame(cell), name: column == 0) {
                    missing.append("pane \(pane + 1) \(name) column \(column + 1)")
                }
            }
            guard names == expected else {
                throw CheckError.timeout("unexpected files in " + order[pane])
            }
        }
        guard missing.isEmpty else { throw CheckError.blankCells(missing) }
        guard selectedHidden else { throw CheckError.timeout("no hidden row selected") }
        print("Verified 40 painted cells across two panes, including a selected hidden row.")
    }

    func divider(_ view: AXUIElement) -> AXUIElement? {
        for key in [kAXDescriptionAttribute, kAXTitleAttribute] {
            if attribute(view, key) as? String == "Resize split" { return view }
        }
        for child in elements(view) {
            if let result = divider(child) { return result }
        }
        return nil
    }
    let initial = try await lists(1)
    let height = try frame(initial[0]).height
    for action in [kAXIncrementAction, kAXDecrementAction] {
        guard let handle = divider(window),
            attribute(handle, kAXRoleAttribute) as? String == kAXSliderRole,
            [kAXValueAttribute, kAXValueDescriptionAttribute].contains(where: {
                (attribute(handle, $0) as? String)?.contains("%") == true
            }),
            AXUIElementPerformAction(handle, action as CFString) == .success
        else { throw CheckError.timeout("split adjustment or percentage unavailable") }
        try await Task.sleep(for: .milliseconds(210))
        let adjusted = try await lists(1)
        let change = try frame(adjusted[0]).height - height
        guard action == kAXIncrementAction ? change > 5 : abs(change) < 3 else {
            throw CheckError.timeout("split did not respond to adjustment")
        }
    }
    print("Verified accessible split sizing and percentage.")
    for pass in 0..<2 {
        if pass == 1 {
            try await key(13, .maskControl)
            try await key(7, character: "x")
        }
        try await key(47, [.maskCommand, .maskShift])
        let panes = try await lists(5)
        try await key(125)
        try await key(125)
        try await checkPixels(panes, order: pass == 0 ? ["Documents", "Desktop"] : ["Desktop", "Documents"])
        try await key(47, [.maskCommand, .maskShift])
        _ = try await lists(1)
    }
}

@MainActor func verify() async throws {
    let args = CommandLine.arguments.dropFirst()
    let intel = args.contains("--intel")
    let hidden = args.contains("--hidden")
    let previews = args.contains("--previews")
    guard !(previews && hidden) else { throw CheckError.usage }
    let paths = args.filter { $0 != "--intel" && $0 != "--hidden" && $0 != "--previews" }
    guard paths.count <= 1, paths.first?.hasPrefix("--") != true else { throw CheckError.usage }
    guard AXIsProcessTrusted() else { throw CheckError.accessibilityRequired }
    guard !hidden || CGPreflightScreenCaptureAccess() else { throw CheckError.screenRecordingRequired }
    let sourcePath = paths.first ?? "dist/Rove.app"
    let source = URL(fileURLWithPath: sourcePath, isDirectory: true).resolvingSymlinksInPath()
    guard Bundle(url: source)?.bundleIdentifier == "local.rove.desktop" else { throw CheckError.badBundle }
    try codesign(["--verify", "--deep", "--strict", "--all-architectures", source.path])

    let fm = FileManager.default
    let workspace = NSWorkspace.shared
    let prior = workspace.urlForApplication(toOpen: UTType.folder)
    let id = "local.rove.foldertest." + UUID().uuidString.lowercased()
    let temp = fm.temporaryDirectory.appendingPathComponent(id, isDirectory: true)
    try fm.createDirectory(at: temp, withIntermediateDirectories: false)
    defer {
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            try? fm.removeItem(at: temp)
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
    }

    let bundle = temp.appendingPathComponent("RoveTest.app", isDirectory: true)
    try fm.copyItem(at: source, to: bundle)
    let plist = bundle.appendingPathComponent("Contents/Info.plist")
    guard
        var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
            as? [String: Any], info["CFBundleExecutable"] as? String == "Rove",
        let types = info["CFBundleDocumentTypes"] as? [[String: Any]],
        types.contains(where: {
            ($0["LSItemContentTypes"] as? [String])?.contains(UTType.folder.identifier) == true
                && $0["LSHandlerRank"] as? String == "Alternate"
        })
    else { throw CheckError.badBundle }
    info["CFBundleIdentifier"] = id
    info.removeValue(forKey: "NSServices")
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
    try codesign(["--force", "--sign", "-", "--timestamp=none", bundle.path])

    let names =
        previews
        ? ["Preview fixtures"] : hidden ? ["Documents", "Desktop"] : ["First folder", "One & Two", "Photos 2026"]
    let destinations = try names.map { name in
        let url = temp.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }
    let config = NSWorkspace.OpenConfiguration()
    if intel { config.architecture = CPU_TYPE_X86_64 }
    config.arguments = [
        "-startup", "Choose folder…", "-startPath", previews ? destinations[0].path : temp.path, "-showStorage", "NO",
        "-bookmarks", "<>", "-rememberRecent", "NO", "-rememberShelf", "NO",
    ]
    if previews {
        try preparePreviews(destinations[0], domain: id)
        config.arguments += ["-AppleLanguages", "(en)"]
    }
    let instance: NSRunningApplication
    if hidden {
        try prepareSplit(destinations, domain: id)
        config.arguments = [
            "-startup", "Previous tabs", "-appearance", "Dark", "-showStorage", "NO", "-bookmarks", "<>",
        ]
        instance = try await workspace.openApplication(at: bundle, configuration: config)
    } else {
        instance = try await workspace.open([destinations[0]], withApplicationAt: bundle, configuration: config)
    }
    guard instance.bundleIdentifier == id,
        instance.bundleURL?.resolvingSymlinksInPath().path == bundle.resolvingSymlinksInPath().path
    else { throw CheckError.isolationFailed }
    defer { if !instance.isTerminated { instance.terminate() } }
    if intel {
        guard instance.executableArchitecture == NSBundleExecutableArchitectureX86_64 else {
            throw CheckError.unexpectedArchitecture
        }
        print("Verified that the x86_64 executable is running.")
    }
    let browser = AXUIElementCreateApplication(instance.processIdentifier)
    AXUIElementSetMessagingTimeout(browser, 0.5)

    @discardableResult func expect(_ folder: URL) async throws -> AXUIElement {
        for _ in 0..<80 {
            try await Task.sleep(nanoseconds: 80_000_000)
            let windows = attribute(browser, kAXWindowsAttribute) as? [AXUIElement] ?? []
            if windows.count == 1, let window = windows.first,
                let title = attribute(window, kAXTitleAttribute) as? String,
                title == folder.lastPathComponent + " — Rove"
            {
                print("Verified \(folder.lastPathComponent) in one test window")
                return window
            }
        }
        throw CheckError.timeout(folder.lastPathComponent)
    }
    var failure: Error?
    do {
        if previews {
            try await checkPreviews(instance, browser: browser, in: expect(destinations[0]))
        } else if hidden {
            guard #available(macOS 14, *) else { throw CheckError.usage }
            try await checkHidden(instance, in: expect(destinations[1]))
        } else {
            try await expect(destinations[0])
            for next in [1, 2, 0, 0] {
                let handle = try await workspace.open(
                    [destinations[next]], withApplicationAt: bundle, configuration: .init())
                guard handle.processIdentifier == instance.processIdentifier else { throw CheckError.differentProcess }
                try await expect(destinations[next])
            }
            print("Five folder opens verified.")
        }
    } catch {
        // Wait for this isolated copy to close before deleting its fixture,
        // including when verifying an older release that still has the bug.
        failure = error
    }
    instance.terminate()
    for _ in 0..<75 {
        if instance.isTerminated { break }
        try await Task.sleep(nanoseconds: 80_000_000)
    }
    guard instance.isTerminated else { throw CheckError.quitFailed }
    guard workspace.urlForApplication(toOpen: UTType.folder) == prior else { throw CheckError.defaultChanged }
    if let failure { throw failure }
    print("The default folder app is unchanged.")
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        try await verify()
        exit(0)
    } catch {
        print("Folder opening check failed", error)
        exit(1)
    }
}
RunLoop.main.run()
