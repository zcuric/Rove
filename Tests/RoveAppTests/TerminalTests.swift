import AppKit
import GhosttyTerminal
import XCTest

@testable import Rove

final class TerminalTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
        "Rove's & # ; \(UUID().uuidString)", isDirectory: true)
    let question = "file 'with' quotes\n$PWD ; $(touch should-not-exist) \"*\""
    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    func testPreferredTerminal() {
        let options: [ExternalTerminal] = [.terminal, .ghostty, .rex]
        let ghost = ExternalTerminal.ghostty.id
        XCTAssertEqual(ExternalTerminal.select(override: "", handlers: [ghost], installed: options), .ghostty)
        XCTAssertEqual(
            ExternalTerminal.select(override: ExternalTerminal.rex.id, handlers: [ghost], installed: options), .rex)
        XCTAssertEqual(
            ExternalTerminal.select(override: "", handlers: [ExternalTerminal.terminal.id], installed: options), .rex)
        XCTAssertEqual(ExternalTerminal.select(override: ghost, handlers: [], installed: [.terminal]), .terminal)
    }

    func testDiscoveryNeverExecutesAndIgnoresRelativePaths() throws {
        let cli = root.appendingPathComponent("claude")
        try "#!/bin/sh\ntouch should-not-exist\n".write(to: cli, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let found = ToolDiscovery.discover(paths: [".", "", root.path])
        XCTAssertEqual(found.agents.map(\.path), [cli.path])
        XCTAssertEqual(found.paths, [root.path])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("should-not-exist").path))
        for tool in ["claude", "codex", "opencode", "gemini"] {
            let item = AgentTool(name: tool, path: cli.path, command: tool)
            let args = item.arguments(question: question)
            XCTAssertTrue(args.last?.hasSuffix(question) == true)
            XCTAssertEqual(item.arguments(question: nil), [])
        }
    }

    private var probe: TerminalLaunch {
        TerminalLaunch(
            title: "Probe", folder: root, executable: "/bin/sh",
            arguments: ["-c", #"printf '%s\n%s' "$PWD" "$1" > observation"#, "test", question],
            path: "/usr/bin:/bin")
    }

    private func checkResult() throws {
        let result = try String(contentsOf: root.appendingPathComponent("observation"), encoding: .utf8)
        let lines = result.split(separator: "\n", maxSplits: 1)
        XCTAssertEqual(URL.folder(String(lines[0])).resolvingSymlinksInPath().path, root.resolvingSymlinksInPath().path)
        XCTAssertEqual(lines.dropFirst().first.map(String.init), question)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("should-not-exist").path))
    }

    func testExternalArgumentsAndRexQuoting() throws {
        let external = ExternalLaunch(spec: probe)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-f", "-c", external.shellCommand]
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        try checkResult()
        let args = external.ghosttyArguments
        XCTAssertEqual(args.first, "--working-directory=" + root.path)
        XCTAssertEqual(args.last, question)
        XCTAssertEqual(args.filter { $0 == "-e" }.count, 1)
    }

    @MainActor private func attach(_ session: TerminalSession) -> NSWindow {
        _ = NSApplication.shared
        let frame = NSRect(x: -6000, y: -6000, width: 800, height: 300)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = session.view
        window.orderBack(nil)
        session.start()
        return window
    }

    @MainActor func testRealPTYWorkingDirectoryAndArguments() async throws {
        let session = TerminalSession(probe)
        let window = attach(session)
        defer {
            session.terminate()
            window.orderOut(nil)
            window.contentView = nil
        }
        // Ghostty keeps an explicitly launched command's final output visible
        // until a key is pressed so a short-lived CLI remains readable.
        try await eventually(5) { session.finished || session.screenText?.contains("Press any key") == true }
        try checkResult()
        if !session.finished { _ = session.view.sendKey(TerminalKeyPress(.enter)) }
        try await eventually(3) { session.finished }
        XCTAssertEqual(session.detail, "Exited")
    }

    @MainActor func testMissingDirectoryDoesNotLaunchInWrongPlace() async throws {
        _ = NSApplication.shared
        let absent = root.appendingPathComponent("missing", isDirectory: true)
        let session = TerminalSession(
            TerminalLaunch(
                title: "Missing", folder: absent, executable: "/usr/bin/true",
                arguments: [], path: "/bin:/usr/bin"))
        let window = attach(session)
        defer {
            session.terminate()
            window.orderOut(nil)
            window.contentView = nil
        }
        try await eventually(5) { session.finished }
        XCTAssertEqual(session.detail, "Folder or executable unavailable")
        XCTAssertNil(session.screenText)
    }

    /// Opt-in smoke test. Runs a fixed probe instead of starting a real assistant.
    @MainActor func testGhosttyLaunch() async throws {
        guard ProcessInfo.processInfo.environment["ROVE_GHOSTTY_PROBE"] == "1" else {
            throw XCTSkip("Set ROVE_GHOSTTY_PROBE=1 for a separate, temporary Ghostty window")
        }
        let app = try XCTUnwrap(NSWorkspace.shared.urlForApplication(withBundleIdentifier: ExternalTerminal.ghostty.id))
        let config = NSWorkspace.OpenConfiguration()
        let existing = Set(
            NSRunningApplication.runningApplications(withBundleIdentifier: ExternalTerminal.ghostty.id).map(
                \.processIdentifier))
        config.activates = true
        config.createsNewApplicationInstance = true
        // The probe can write its result just before its shell exits.
        // Never ask for quit confirmation in this isolated test instance.
        config.arguments =
            [
                "--config-default-files=false", "--abnormal-command-exit-runtime=0",
                "--quit-after-last-window-closed=true", "--confirm-close-surface=false",
            ]
            + ExternalLaunch(spec: probe).ghosttyArguments.filter {
                $0 != "--wait-after-command=true"
            }
        let child = try await NSWorkspace.shared.openApplication(at: app, configuration: config)
        guard !existing.contains(child.processIdentifier) else {
            XCTFail("Expected a separate Ghostty process")
            return
        }
        defer {
            if !child.isTerminated && child.bundleIdentifier == ExternalTerminal.ghostty.id { child.terminate() }
        }
        let result = root.appendingPathComponent("observation")
        try await eventually(10) { FileManager.default.fileExists(atPath: result.path) }
        try checkResult()
        print("Ghostty executed the probe in the requested folder and preserved the argument.")
        // macOS may keep the terminal app alive after its last window closes.
        if !child.isTerminated { child.terminate() }
        try await eventually(6) { child.isTerminated || (kill(child.processIdentifier, 0) != 0 && errno == ESRCH) }
    }
}
