// Run with swift script/measure_startup.swift [--repeat N] [--reopen N] [--tabs N] [--vertical] [app paths...]
// Add --check-tab-targets with --tabs 48 to check the last two tabs and their close buttons after timing.
// Measures a new process through a populated, accessible list, including launch
// and layout. Each copy has a private defaults domain and the same small folder.
// Reopening is timed separately and must reuse the process. No keystrokes or
// screen contents are captured. A new process need not imply a cold disk cache.
import AppKit

enum Failure: Error {
    case usage, access, invalidBundle, processExited, noPopulatedList, noClose, newProcess, quitTimeout
    case wrongRows, selectedTabNotVisible
    case tabTargetNotReachable(String)
}

func read(_ node: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, attribute as CFString, &value) == .success else { return nil }
    return value
}
func children(_ node: AXUIElement, _ key: String = kAXChildrenAttribute) -> [AXUIElement] {
    read(node, key) as? [AXUIElement] ?? []
}
func names(_ node: AXUIElement, depth: Int = 0) -> [String] {
    guard depth < 8 else { return [] }
    if let value = read(node, kAXValueAttribute) as? String { return [value] }
    return children(node).flatMap { names($0, depth: depth + 1) }
}
func fileTable(_ node: AXUIElement, count: Int, depth: Int = 0) -> AXUIElement? {
    guard depth < 20 else { return nil }
    let role = read(node, kAXRoleAttribute) as? String
    if role == kAXTableRole || role == kAXOutlineRole {
        if children(node, kAXRowsAttribute).count == count {
            return node
        }
        return nil
    }
    for child in children(node) {
        if let match = fileTable(child, count: count, depth: depth + 1) { return match }
    }
    return nil
}
// Only inspect the PID, layer and dimensions. Waiting for the browser to
// appear before querying AX also avoids forcing Accessibility to load
// during the app's initial view construction.
func onScreen(_ pid: pid_t) -> Bool {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
    return (list as? [[String: Any]])?.contains { row in
        guard row[kCGWindowOwnerPID as String] as? Int32 == pid,
            row[kCGWindowLayer as String] as? Int == 0,
            let bounds = row[kCGWindowBounds as String] as? [String: Any],
            let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
        else { return false }
        return frame.width >= 800 && frame.height >= 480
    } ?? false
}
func now() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }
func pause(_ ms: Int) async throws { try await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000) }

// Run after the timed portion. A restored folder can be correct even if the
// strip has scrolled to the first tab and left its selection offscreen.
func tabTargetIsVisible(
    in window: AXUIElement, app: AXUIElement, vertical: Bool, folder: String = "Sample", selected: Bool = true,
    closeTitle: String? = nil, checkEdges: Bool = false
) -> Bool {
    func rect(_ view: AXUIElement) -> CGRect? {
        var r = CGRect.zero
        guard let p = read(view, kAXPositionAttribute), let s = read(view, kAXSizeAttribute),
            CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
            AXValueGetValue(p as! AXValue, .cgPoint, &r.origin),
            AXValueGetValue(s as! AXValue, .cgSize, &r.size), !r.isEmpty
        else { return nil }
        return r
    }
    guard let bounds = rect(window) else { return false }
    func find(_ view: AXUIElement, depth: Int) -> Bool {
        guard depth < 22 else { return false }
        let role = read(view, kAXRoleAttribute) as? String
        if role == kAXTableRole || role == kAXOutlineRole { return false }
        if role == kAXButtonRole {
            if let closeTitle {
                guard
                    read(view, kAXTitleAttribute) as? String == closeTitle
                        || read(view, kAXDescriptionAttribute) as? String == closeTitle
                else { return false }
            } else {
                guard (read(view, kAXSelectedAttribute) as? Bool == true) == selected,
                    (read(view, kAXHelpAttribute) as? String)?.hasSuffix("/" + folder) == true
                else { return false }
            }
            guard let tab = rect(view), bounds.contains(tab) else { return false }
            guard vertical ? tab.minX < bounds.minX + 200 : tab.minY < bounds.minY + 52 else { return false }
            // A nested scroll view or a glass container can cover a visible button.
            let points = checkEdges ? [tab.minY + 3, tab.midY, tab.maxY - 3] : [tab.midY]
            return points.allSatisfy { y in
                var result: AXUIElement?
                guard AXUIElementCopyElementAtPosition(app, Float(tab.midX), Float(y), &result) == .success
                else { return false }
                for _ in 0..<6 {
                    guard let hit = result else { return false }
                    if CFEqual(hit, view) { return true }
                    guard let parent = read(hit, kAXParentAttribute),
                        CFGetTypeID(parent) == AXUIElementGetTypeID()
                    else { return false }
                    result = (parent as! AXUIElement)
                }
                return false
            }
        }
        return children(view).contains { find($0, depth: depth + 1) }
    }
    return find(window, depth: 0)
}

@MainActor
final class Sample {
    let bundle: URL
    let fixture: URL
    let vertical: Bool
    let tabs: [String]
    let domain = "local.rove.test.launch." + UUID().uuidString
    let fm = FileManager.default
    let files = (1...14).map { String(format: "Sample-%02d.txt", $0) }
    var build = ""

    init(_ source: URL, root: URL, count: Int, vertical: Bool) throws {
        let scratch = root.appendingPathComponent(domain)
        bundle = scratch.appendingPathComponent("Rove.app")
        fixture = scratch.appendingPathComponent("Sample")
        self.vertical = vertical
        try fm.createDirectory(at: fixture, withIntermediateDirectories: true)
        var saved = [String]()
        for i in 1..<count {
            let folder = scratch.appendingPathComponent("Tab-\(i)", isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
            saved.append(folder.path)
        }
        tabs = saved + [fixture.path]
        for file in files { try Data(file.utf8).write(to: fixture.appendingPathComponent(file)) }
        try fm.copyItem(at: source, to: bundle)
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        guard
            var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
                as? [String: Any], info["CFBundleExecutable"] as? String == "Rove",
            let version = info["CFBundleVersion"] as? String
        else { throw Failure.invalidBundle }
        build = version
        info["CFBundleIdentifier"] = domain
        for key in ["NSServices", "CFBundleDocumentTypes", "UTExportedTypeDeclarations"] {
            info.removeValue(forKey: key)
        }
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", "--timestamp=none", bundle.path]
        try sign.run()
        sign.waitUntilExit()
        guard sign.terminationStatus == 0 else { throw Failure.invalidBundle }
    }

    func measure(index: Int, sample: Int, reopen: Int, checkTargets: Bool) async throws {
        UserDefaults.standard.setPersistentDomain(
            [
                "tabs": tabs, "tab": tabs.count - 1, "startup": "Previous tabs", "browserMode": "list",
                "sidebar": true, "inspector": true, "windowStyle": "Liquid Glass", "hidden": false,
                "rememberRecent": false, "showRecent": false, "bookmarks": Data(), "rememberShelf": false,
                "verticalTabs": vertical,
            ], forName: domain)
        UserDefaults.standard.synchronize()
        let process = Process()
        process.executableURL = bundle.appendingPathComponent("Contents/MacOS/Rove")
        let start = now()
        try process.run()
        let pid = process.processIdentifier
        defer {
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        // The current pane normally has focus. Asking for it directly
        // avoids walking every toolbar and sidebar element on each poll.
        func currentTable(_ win: AXUIElement, count: Int) -> AXUIElement? {
            if let value = read(app, kAXFocusedUIElementAttribute), CFGetTypeID(value) == AXUIElementGetTypeID() {
                let focus = value as! AXUIElement
                if let role = read(focus, kAXRoleAttribute) as? String, role == kAXTableRole || role == kAXOutlineRole,
                    children(focus, kAXRowsAttribute).count == count
                {
                    return focus
                }
            }
            return fileTable(win, count: count)
        }
        func ready(_ begin: Double, attempt: Int, extra: String?) async throws -> AXUIElement {
            while !onScreen(pid) {
                guard process.isRunning else { throw Failure.processExited }
                guard now() - begin < 6000 else { throw Failure.noPopulatedList }
                try await pause(5)
            }
            let windowTime = now()
            while now() - begin < 6000 {
                guard process.isRunning else { throw Failure.processExited }
                if let win = children(app, kAXWindowsAttribute).first(where: {
                    (read($0, kAXTitleAttribute) as? String)?.contains("Sample") == true
                }) {
                    let expected = extra.map { [$0] + files } ?? files
                    if let table = currentTable(win, count: expected.count),
                        let row = children(table, kAXRowsAttribute).first, names(row).contains(expected[0])
                    {
                        let end = now()
                        // Keep the original finish line, then reject the
                        // entire trial if any other row is stale or missing.
                        let rows = children(table, kAXRowsAttribute)
                        guard rows.count == expected.count,
                            zip(rows, expected).allSatisfy({ names($0.0).contains($0.1) })
                        else { throw Failure.wrongRows }
                        if tabs.count > 1 {
                            try await pause(120)
                            guard tabTargetIsVisible(in: win, app: app, vertical: vertical) else {
                                throw Failure.selectedTabNotVisible
                            }
                            if checkTargets {
                                for index in tabs.indices.suffix(2) {
                                    let folder = URL(fileURLWithPath: tabs[index]).lastPathComponent
                                    let close = "Close Tab \(index + 1), \(folder)"
                                    guard
                                        tabTargetIsVisible(
                                            in: win, app: app, vertical: vertical, folder: folder,
                                            selected: index == tabs.count - 1, checkEdges: true)
                                    else { throw Failure.tabTargetNotReachable(folder) }
                                    guard
                                        tabTargetIsVisible(
                                            in: win, app: app, vertical: vertical, closeTitle: close, checkEdges: true)
                                    else { throw Failure.tabTargetNotReachable(close) }
                                }
                            }
                        }
                        let times = String(format: "%.2f,%.2f", windowTime - begin, end - begin)
                        print("ready,\(index),\(build),\(sample),\(attempt),\(times)")
                        fflush(stdout)
                        return win
                    }
                }
                try await pause(4)
            }
            throw Failure.noPopulatedList
        }
        var window = try await ready(start, attempt: 0, extra: nil)
        guard let running = NSRunningApplication(processIdentifier: pid), running.bundleIdentifier == domain
        else { throw Failure.processExited }
        for attempt in 0..<reopen {
            try await pause(270)
            guard let close = read(window, kAXCloseButtonAttribute),
                CFGetTypeID(close) == AXUIElementGetTypeID(),
                AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString) == .success
            else { throw Failure.noClose }
            for _ in 0..<60 {
                if !onScreen(pid), children(app, kAXWindowsAttribute).isEmpty { break }
                try await pause(10)
            }
            guard !onScreen(pid), children(app, kAXWindowsAttribute).isEmpty else { throw Failure.noClose }
            let change = !attempt.isMultiple(of: 2)
            let name = "Added-\(attempt).txt"
            let path = fixture.appendingPathComponent(name)
            if change { try Data("new".utf8).write(to: path) }
            try await pause(430)
            guard process.isRunning else { throw Failure.processExited }
            let config = NSWorkspace.OpenConfiguration()
            let begin = now()
            let opened = try await NSWorkspace.shared.openApplication(at: bundle, configuration: config)
            guard opened.processIdentifier == pid else { throw Failure.newProcess }
            window = try await ready(begin, attempt: attempt + 1, extra: change ? name : nil)
            if change { try fm.removeItem(at: path) }
        }
        try await pause(340)
        guard running.terminate() else { throw Failure.quitTimeout }
        for _ in 0..<100 {
            if !process.isRunning { return }
            try await pause(20)
        }
        throw Failure.quitTimeout
    }
}
@MainActor func main() async throws {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    guard AXIsProcessTrusted() else { throw Failure.access }
    var args = Array(CommandLine.arguments.dropFirst())
    func option(_ flag: String, _ fallback: Int) throws -> Int {
        guard let i = args.firstIndex(of: flag) else { return fallback }
        guard args.indices.contains(i + 1), let n = Int(args[i + 1]), (0...100).contains(n) else { throw Failure.usage }
        args.removeSubrange(i...i + 1)
        return n
    }
    let trials = try option("--repeat", 5)
    let count = try option("--tabs", 1)
    guard trials > 0, (1...48).contains(count) else { throw Failure.usage }
    let vertical = args.contains("--vertical")
    let checkTargets = args.contains("--check-tab-targets")
    guard !checkTargets || count >= 2 else { throw Failure.usage }
    args.removeAll { $0 == "--vertical" || $0 == "--check-tab-targets" }
    let reopen = try option("--reopen", 0)
    guard !args.contains(where: { $0.hasPrefix("--") }) else { throw Failure.usage }
    if args.isEmpty { args = ["dist/Rove.app"] }
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("RoveLaunch-" + UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    var copies = [Sample]()
    defer {
        for copy in copies { UserDefaults.standard.removePersistentDomain(forName: copy.domain) }
    }
    for arg in args {
        copies.append(try Sample(URL(fileURLWithPath: arg), root: root, count: count, vertical: vertical))
    }
    print("event,variant,build,trial,reopen,window_ms,file_list_ms")
    for trial in 0..<trials {
        for position in copies.indices {
            let i = (position + trial) % copies.count
            try await copies[i].measure(index: i, sample: trial + 1, reopen: reopen, checkTargets: checkTargets)
        }
    }
}
do { try await main() } catch {
    print("Stopped:", error)
    exit(1)
}
