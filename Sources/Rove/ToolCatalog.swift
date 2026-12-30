import AppKit
import Observation

/// Keep executable paths and arguments separate all the way to execve. Discovery
/// checks the local filesystem only and never runs a shell or the discovered CLI.
struct AgentTool: Identifiable, Hashable, Sendable {
    let name: String
    let path: String
    let command: String
    var id: String { path }

    var mode: String {
        switch command {
        case "codex": "Read-only sandbox"
        case "claude", "gemini": "Plan mode"
        default: "CLI defaults"
        }
    }

    var acceptsQuestion: Bool { ["codex", "claude", "opencode", "gemini"].contains(command) }

    func arguments(question: String?) -> [String] {
        let input = question?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard acceptsQuestion, !input.isEmpty else { return [] }
        let prompt = "Inspect the current directory without making changes. " + input
        switch command {
        case "codex": return ["--sandbox", "read-only", prompt]
        case "claude": return ["--permission-mode", "plan", prompt]
        case "opencode": return ["--prompt", prompt]
        case "gemini": return ["--approval-mode", "plan", "--prompt-interactive", prompt]
        default: return []
        }
    }
}

struct ToolDiscovery: Sendable {
    static let known = [
        ("claude", "Claude Code"), ("codex", "Codex"), ("opencode", "OpenCode"),
        ("gemini", "Gemini CLI"), ("copilot", "GitHub Copilot"), ("pi", "Pi"),
        ("aider", "Aider"), ("cursor-agent", "Cursor Agent"), ("agent", "Agent"),
        ("amp", "Amp"), ("goose", "Goose"), ("qwen", "Qwen Code"), ("kiro-cli", "Kiro CLI"),
        ("droid", "Droid"), ("crush", "Crush"), ("vibe", "Mistral Vibe"),
    ]
    let paths: [String]
    let agents: [AgentTool]
    var path: String { paths.joined(separator: ":") }

    static func directories() -> [String] {
        let user = FileManager.default.homeDirectoryForCurrentUser
        let paths = ProcessInfo.processInfo.environment["PATH"]?.split(separator: ":").map(String.init) ?? []
        let relative = [
            ".local/bin", ".bun/bin", ".opencode/bin", ".codex/bin", ".cargo/bin", ".npm-global/bin",
            ".local/share/pnpm", "Library/pnpm", "Library/Application Support/fnm/aliases/default/bin",
            ".volta/bin", ".asdf/shims", ".local/share/mise/shims", "bin",
        ]
        var result = relative.map { user.path + "/" + $0 } + ["/opt/homebrew/bin", "/usr/local/bin"]
        let nvm = user.appendingPathComponent(".nvm/versions/node", isDirectory: true)
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvm.path) {
            result += versions.filter { $0.hasPrefix("v") }.sorted {
                $0.localizedStandardCompare($1) == .orderedDescending
            }
            .prefix(4).map { nvm.path + "/" + $0 + "/bin" }
        }
        var seen = Set<String>()
        return (result + paths + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).filter {
            $0.hasPrefix("/") && !$0.contains(":") && seen.insert($0).inserted
        }
    }

    static func discover(paths: [String], custom: [String] = []) -> ToolDiscovery {
        let paths = paths.filter { $0.hasPrefix("/") && !$0.contains(":") }
        var agents = [AgentTool]()
        var seen = Set<String>()
        for (command, label) in known {
            guard let path = paths.lazy.map({ $0 + "/" + command }).first(where: executable) else { continue }
            let target = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            guard seen.insert(target).inserted else { continue }
            let name = command == "agent" && target.contains("/.grok/") ? "Grok Agent" : label
            agents.append(AgentTool(name: name, path: path, command: command))
        }
        for file in custom where file.hasPrefix("/") && executable(file) {
            let url = URL(fileURLWithPath: file)
            if seen.insert(url.resolvingSymlinksInPath().path).inserted {
                agents.append(AgentTool(name: url.lastPathComponent, path: file, command: "custom"))
            }
        }
        return ToolDiscovery(paths: paths, agents: agents)
    }

    static func executable(_ path: String) -> Bool {
        var info = stat()
        return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG && access(path, X_OK) == 0
    }
}

@Observable @MainActor
final class ToolCatalog {
    private(set) var discovery = ToolDiscovery(
        paths: ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"], agents: [])
    var agents: [AgentTool] { discovery.agents }
    private(set) var terminals = [ExternalTerminal: URL]()
    private(set) var handlers = [String]()
    var preference = defaults.string(forKey: "terminal") ?? "" {
        didSet { defaults.set(preference, forKey: "terminal") }
    }
    var automaticTerminal: ExternalTerminal {
        ExternalTerminal.select(override: "", handlers: handlers, installed: Array(terminals.keys))
    }
    var preferredTerminal: ExternalTerminal {
        ExternalTerminal.select(override: preference, handlers: handlers, installed: Array(terminals.keys))
    }
    var available: [ExternalTerminal] { ExternalTerminal.allCases.filter { terminals[$0] != nil } }
    var destinations: [ExternalTerminal] { available.filter { $0 == .rex || $0 == .ghostty } }
    func refreshTerminals() {
        var installed = [ExternalTerminal: URL]()
        for terminal in ExternalTerminal.allCases {
            installed[terminal] = NSWorkspace.shared.urlForApplication(withBundleIdentifier: terminal.id)
        }
        terminals = installed
        handlers = ExternalTerminal.handlers()
    }
    private(set) var scanning = false
    private(set) var custom = defaults.stringArray(forKey: "customTools") ?? []

    func refresh() {
        guard !scanning else { return }
        scanning = true
        let extra = custom
        Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                ToolDiscovery.discover(paths: ToolDiscovery.directories(), custom: extra)
            }.value
            guard let self else { return }
            self.discovery = result
            self.refreshTerminals()
            self.scanning = false
            if extra != self.custom { self.refresh() }
        }
    }

    func addTool(_ window: NSWindow?) {
        guard let window else { return }
        let dialog = NSOpenPanel()
        dialog.prompt = "Add Tool"
        dialog.message = "Choose a command-line executable to start in the active folder."
        dialog.showsHiddenFiles = true
        dialog.canChooseDirectories = false
        dialog.allowsMultipleSelection = false
        dialog.directoryURL = home.appendingPathComponent(".local/bin", isDirectory: true)
        dialog.beginSheetModal(for: window) { [weak self] answer in
            guard let self, answer == .OK, let url = dialog.url else { return }
            if !ToolDiscovery.executable(url.path) {
                let alert = NSAlert()
                alert.messageText = "Choose an executable file"
                alert.informativeText =
                    "Select the command-line tool itself. Application bundles and plain text files can’t run here."
                alert.beginSheetModal(for: window)
                return
            }
            if !self.custom.contains(url.path) {
                self.custom.append(url.path)
                defaults.set(self.custom, forKey: "customTools")
            }
            self.refresh()
        }
    }

    func remove(_ path: String) {
        custom.removeAll { $0 == path }
        defaults.set(custom, forKey: "customTools")
        refresh()
    }
}
