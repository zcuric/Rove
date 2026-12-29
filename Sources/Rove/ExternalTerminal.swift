import AppKit
import UniformTypeIdentifiers

enum ExternalTerminal: String, CaseIterable, Identifiable, Sendable {
    case rex = "com.superlogical.rex"
    case ghostty = "com.mitchellh.ghostty"
    case iterm = "com.googlecode.iterm2"
    case warp = "dev.warp.Warp-Stable"
    case terminal = "com.apple.Terminal"

    var id: String { rawValue }
    var name: String {
        switch self {
        case .rex: "Rex"
        case .ghostty: "Ghostty"
        case .terminal: "Terminal"
        case .iterm: "iTerm"
        case .warp: "Warp"
        }
    }

    /// macOS has file associations rather than one terminal preference. Honor
    /// specific .command / executable handlers, then prefer available terminals.
    static func select(override: String, handlers: [String], installed: [Self]) -> Self {
        if let app = Self(rawValue: override), installed.contains(app) { return app }
        for id in handlers {
            if let app = Self(rawValue: id), app != .terminal && installed.contains(app) { return app }
        }
        return allCases.first(where: { installed.contains($0) }) ?? .terminal
    }

    @MainActor static func handlers() -> [String] {
        let types = [UTType(filenameExtension: "command"), UTType.unixExecutable].compactMap { $0 }
        return types.compactMap { type in
            guard let url = NSWorkspace.shared.urlForApplication(toOpen: type) else { return nil }
            return Bundle(url: url)?.bundleIdentifier
        }
    }
}

struct ExternalLaunch {
    let spec: TerminalLaunch
    var arguments: [String] {
        ["/usr/bin/env", "-C", spec.folder.path, "PATH=" + spec.path, spec.executable] + spec.arguments
    }
    var ghosttyArguments: [String] {
        ["--working-directory=" + spec.folder.path, "--initial-window=true", "--wait-after-command=true", "-e"]
            + arguments
    }
    /// Rex's documented new-session API accepts a single shell command. Quote
    /// every word, including the executable and all user-provided text.
    var shellCommand: String {
        arguments.map(PathFormat.shellWord).joined(separator: " ")
    }

    /// RexS/NewS defaults to a new *local* session even when the frontmost Rex
    /// tab is on a remote host. No keystroke simulation or reuse of a live shell.
    static func sendToRex(pid: pid_t, folder: URL, command: String) throws {
        func code(_ name: String) -> UInt32 { name.utf8.reduce(0) { ($0 << 8) | UInt32($1) } }
        let event = NSAppleEventDescriptor(
            eventClass: code("RexS"), eventID: code("NewS"),
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: folder.path), forKeyword: code("RxAt"))
        event.setParam(NSAppleEventDescriptor(string: command), forKeyword: code("RxRn"))
        let response = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 60)
        if let number = response.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value, number != 0 {
            let reason =
                response.paramDescriptor(forKeyword: keyErrorString)?.stringValue
                ?? "Rex couldn’t open the requested session."
            throw NSError(
                domain: NSOSStatusErrorDomain, code: Int(number), userInfo: [NSLocalizedDescriptionKey: reason])
        }
    }
}

@MainActor
extension Workspace {
    func openTerminal(at folder: URL, using selection: ExternalTerminal? = nil) {
        // The first user action can precede background tool discovery.
        if selection == nil, catalog.terminals.isEmpty { catalog.refreshTerminals() }
        let selected = selection ?? catalog.preferredTerminal
        guard
            let app = catalog.terminals[selected]
                ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: selected.id)
        else {
            error = "Couldn’t locate \(selected.name). Choose another terminal in the terminal menu."
            catalog.refresh()
            return
        }
        NSWorkspace.shared.open([folder], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) {
            [weak self] _, failure in
            if let failure { Task { @MainActor in self?.error = failure.localizedDescription } }
        }
    }

    func launchExternal(_ spec: TerminalLaunch, in terminal: ExternalTerminal) {
        guard let url = catalog.terminals[terminal] else {
            error = "\(terminal.name) is unavailable. Choose a terminal and try again."
            return
        }
        let launch = ExternalLaunch(spec: spec)
        let config = NSWorkspace.OpenConfiguration()
        if terminal == .ghostty {
            config.createsNewApplicationInstance = true
            config.activates = true
            config.arguments = launch.ghosttyArguments
        } else if terminal != .rex {
            error = "Start this assistant in Rex, Ghostty, or Rove."
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: config) { [weak self] running, failure in
            if let failure {
                Task { @MainActor in self?.error = failure.localizedDescription }
                return
            }
            if terminal == .rex, let pid = running?.processIdentifier {
                let folder = spec.folder
                let command = launch.shellCommand
                Task { @MainActor [weak self] in
                    do {
                        try await Task.detached(priority: .userInitiated) {
                            try ExternalLaunch.sendToRex(pid: pid, folder: folder, command: command)
                        }.value
                    } catch {
                        self?.error =
                            "Rex couldn’t start the assistant. Check System Settings → Privacy & Security → Automation, or choose Rove in the launcher.\n\n"
                            + error.localizedDescription
                    }
                }
            }
        }
    }
}
