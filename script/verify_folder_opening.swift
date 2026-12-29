// Run from the repository root after building. Needs existing Accessibility access.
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

    _ = try await lists(1)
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
    let paths = args.filter { $0 != "--intel" && $0 != "--hidden" }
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

    let names = hidden ? ["Documents", "Desktop"] : ["First folder", "One & Two", "Photos 2026"]
    let destinations = try names.map { name in
        let url = temp.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }
    let config = NSWorkspace.OpenConfiguration()
    if intel { config.architecture = CPU_TYPE_X86_64 }
    config.arguments = [
        "-startup", "Choose folder…", "-startPath", temp.path, "-showStorage", "NO",
        "-bookmarks", "<>", "-rememberRecent", "NO", "-rememberShelf", "NO",
    ]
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
        if hidden {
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
