// Run from the repository root after building. Needs existing Accessibility access.
// Launch Services targets a temporary app explicitly. Never set the default handler.
import AppKit
import UniformTypeIdentifiers

enum CheckError: Error {
    case usage, accessibilityRequired, badBundle, invalidSignature, isolationFailed
    case timeout(String), differentProcess, defaultChanged, quitFailed, unexpectedArchitecture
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

@MainActor func verify() async throws {
    let args = CommandLine.arguments.dropFirst()
    let intel = args.first == "--intel"
    let paths = args.dropFirst(intel ? 1 : 0)
    guard paths.count <= 1, paths.first?.hasPrefix("--") != true else { throw CheckError.usage }
    guard AXIsProcessTrusted() else { throw CheckError.accessibilityRequired }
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
    guard var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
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

    let destinations = try ["First folder", "One & Two", "Photos 2026"].map { name in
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
    let instance = try await workspace.open([destinations[0]], withApplicationAt: bundle, configuration: config)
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

    func expect(_ folder: URL) async throws {
        for _ in 0..<80 {
            try await Task.sleep(nanoseconds: 80_000_000)
            let windows = attribute(browser, kAXWindowsAttribute) as? [AXUIElement] ?? []
            if windows.count == 1, let window = windows.first,
                let title = attribute(window, kAXTitleAttribute) as? String,
                title == folder.lastPathComponent + " — Rove"
            {
                print("Verified \(folder.lastPathComponent) in one test window")
                return
            }
        }
        throw CheckError.timeout(folder.lastPathComponent)
    }
    try await expect(destinations[0])
    for next in [1, 2, 0, 0] {
        let handle = try await workspace.open([destinations[next]], withApplicationAt: bundle, configuration: .init())
        guard handle.processIdentifier == instance.processIdentifier else { throw CheckError.differentProcess }
        try await expect(destinations[next])
    }
    instance.terminate()
    for _ in 0..<75 {
        if instance.isTerminated { break }
        try await Task.sleep(nanoseconds: 80_000_000)
    }
    guard instance.isTerminated else { throw CheckError.quitFailed }
    guard workspace.urlForApplication(toOpen: UTType.folder) == prior else { throw CheckError.defaultChanged }
    print("Five folder opens verified. The default folder app is unchanged.")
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
