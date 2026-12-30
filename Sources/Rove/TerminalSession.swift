import AppKit
import GhosttyTerminal
import Observation

struct TerminalLaunch: Sendable {
    let title: String
    let folder: URL
    let executable: String
    let arguments: [String]
    let path: String
    var agent = false
    var loginShell = false

    static func shell(in folder: URL, path: String) -> Self {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let executable = shell.hasPrefix("/") && ToolDiscovery.executable(shell) ? shell : "/bin/zsh"
        return TerminalLaunch(
            title: (executable as NSString).lastPathComponent, folder: folder,
            executable: executable, arguments: ["-l"], path: path, loginShell: true)
    }

    var surfaceOptions: TerminalSurfaceOptions {
        // A nil command uses Ghostty's normal login-shell integration (including OSC 7).
        // Custom CLIs must do a checked chdir even if the directory goes away
        // after we open the panel. Keep all user input in quoted arguments.
        let command = loginShell ? nil : ExternalLaunch(spec: self).shellCommand
        return TerminalSurfaceOptions(
            backend: .exec, fontSize: 13, workingDirectory: folder.path,
            envVars: ["PATH": path], command: command, waitAfterCommand: false,
            context: .split, resizeThrottleMilliseconds: 12)
    }
}

/// A session owns its Metal surface across SwiftUI view swaps. Hide the
/// renderer when detached, leaving the PTY and scrollback alive.
@Observable @MainActor
final class TerminalSession: Identifiable, TerminalSurfaceLifecycleDelegate, TerminalSurfaceCloseDelegate,
    TerminalSurfacePwdDelegate, TerminalSurfaceTitleDelegate, TerminalSurfaceClipboardConfirmationDelegate
{
    nonisolated let id = UUID()
    let title: String
    let folder: URL
    let agent: Bool
    var detail = ""
    var reportedFolder: URL?
    var location: URL { reportedFolder ?? folder }
    private(set) var finished = false
    private(set) var started = false
    var running: Bool { started && !finished }
    @ObservationIgnored var onClose: (() -> Void)?
    @ObservationIgnored private(set) var paneID: UUID?

    /// The PTY and its view outlive a tab merge or a move between windows.
    /// Always route a terminal close to the tab that owns it now.
    func bind(to tab: Page, pane: Pane) {
        paneID = pane.id
        onClose = { [weak self, weak tab] in
            guard let self, let tab, tab.sessions.contains(where: { $0 === self }) else { return }
            tab.left.owner?.closeSession(self, in: tab)
        }
    }
    @ObservationIgnored private var launch: TerminalLaunch?
    @ObservationIgnored let view: AppTerminalView
    @ObservationIgnored private weak var surface: TerminalSurface?
    var screenText: String? { surface?.readScreenText() }

    // One controller for the entire app, first initialized when a terminal is requested.
    private static let controller: TerminalController = {
        let theme = TerminalTheme(
            light: .alabaster.background("F8F9FB").foreground("1E222B").selectionBackground("DBEBFF"),
            dark: .afterglow.background("141519").foreground("E7EBF2").selectionBackground("334E70"))
        return TerminalController(theme: theme) {
            $0.withFontSize(13)
            $0.withCustom("abnormal-command-exit-runtime", "0")
            $0.withCustom("clipboard-read", "deny")
            $0.withCustom("clipboard-write", "ask")
            $0.withCustom("confirm-close-surface", "false")
            $0.withCustom("keybind", "cmd+k=unbind")
            $0.withCustom("keybind", "cmd+w=unbind")
            $0.withCustom("keybind", "cmd+t=unbind")
        }
    }()

    init(_ launch: TerminalLaunch) {
        self.launch = launch
        title = launch.title
        folder = launch.folder
        agent = launch.agent
        view = AppTerminalView(frame: NSRect(x: 0, y: 0, width: 820, height: 245))
        view.delegate = self
        view.setAccessibilityLabel(title + " in " + folder.displayName)
    }

    func start() {
        guard !started, let spec = launch, view.window != nil else { return }
        launch = nil
        started = true
        guard spec.folder.directory, ToolDiscovery.executable(spec.executable) else {
            detail = "Folder or executable unavailable"
            finished = true
            return
        }
        view.configuration = spec.surfaceOptions
        let appearance = view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
        Self.controller.setColorScheme(appearance == .darkAqua ? .dark : .light)
        view.controller = Self.controller
        if surface == nil {
            detail = "Terminal couldn’t start"
            finished = true
        }
    }

    func focus() {
        guard view.window != nil else { return }
        view.setSurfaceVisible(true)
        _ = view.acquireProgrammaticFocus()
    }

    func terminate() {
        launch = nil
        finished = true
        view.setSurfaceVisible(false)
        view.delegate = nil
        view.controller = nil
        surface = nil
    }

    func terminalDidAttachSurface(_ surface: TerminalSurface) { self.surface = surface }
    func terminalDidDetachSurface() { surface = nil }
    func terminalDidClose(processAlive: Bool) {
        // A delegate callback can arrive from within the Ghostty render pass.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.finished else { return }
            if processAlive {
                self.onClose?()
            } else {
                self.finished = true
                self.detail = "Exited"
            }
        }
    }

    func terminalDidChangeTitle(_ title: String) {
        if !finished { detail = String(title.prefix(160)) }
    }
    func terminalDidChangeWorkingDirectory(_ path: String) {
        if path.hasPrefix("/") {
            reportedFolder = URL.folder(path)
        } else if let url = URL(string: path), url.isFileURL,
            url.host == nil || url.host == "" || url.host == "localhost"
        {
            reportedFolder = url
        }
    }

    func terminalDidRequestClipboardConfirmation(_ request: TerminalClipboardConfirmationRequest) {
        guard request.kind == .paste, let window = view.window, window.attachedSheet == nil else {
            request.respond(allow: false)
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard self?.view.window === window, window.attachedSheet == nil else {
                request.respond(allow: false)
                return
            }
            let alert = NSAlert()
            alert.messageText = "Paste into this terminal?"
            alert.informativeText = "The pasted text could run commands.\n\n" + String(request.contents.prefix(480))
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Paste")
            alert.beginSheetModal(for: window) { answer in request.respond(allow: answer == .alertSecondButtonReturn) }
        }
    }
}

@MainActor
extension Workspace {
    var terminalFocused: Bool {
        guard let responder = window?.firstResponder else { return false }
        return responder is TerminalView
    }

    func startShell(_ folder: URL? = nil) {
        launch(.shell(in: folder ?? pane.root, path: catalog.discovery.path))
    }

    func inspect(_ tool: AgentTool? = nil, in url: URL? = nil) {
        assistant = AssistantRequest(folder: url ?? pane.root, suggested: tool)
    }

    func startAgent(_ tool: AgentTool, folder: URL, question: String? = nil, in external: ExternalTerminal? = nil) {
        guard ToolDiscovery.executable(tool.path) else {
            catalog.refresh()
            error = "\(tool.name) is no longer installed at \(tool.path)."
            return
        }
        let spec = TerminalLaunch(
            title: tool.name, folder: folder, executable: tool.path,
            arguments: tool.arguments(question: question),
            path: catalog.discovery.path, agent: true)
        if let external { launchExternal(spec, in: external) } else { launch(spec) }
    }

    func launch(_ spec: TerminalLaunch) {
        let tab = page
        let session = TerminalSession(spec)
        session.bind(to: tab, pane: tab.active)
        tab.sessions.append(session)
        showSession(session)
        // The view starts after layout, so the first reported PTY size is real.
    }

    func showSession(_ session: TerminalSession) {
        page.consoleID = session.id
        page.consoleVisible = true
        if session.view.window != nil && !session.view.isHidden { session.focus() }
    }

    func terminalHere(_ folder: URL) {
        if let match = page.sessions.last(where: { !$0.finished && !$0.agent && $0.location.path == folder.path }) {
            showSession(match)
        } else {
            startShell(folder)
        }
    }

    func toggleConsole() {
        if page.consoleVisible {
            page.consoleVisible = false
            pane.focus()
        } else if let session = page.session, !session.finished, session.location.path == pane.root.path {
            showSession(session)
        } else {
            terminalHere(pane.root)
        }
    }

    func closeSession(_ session: TerminalSession, in page: Page? = nil) {
        let tab = page ?? self.page
        guard confirmEnd([session]) else { return }
        session.terminate()
        tab.sessions.removeAll { $0.id == session.id }
        if tab.consoleID == session.id { tab.consoleID = tab.sessions.last?.id }
        if tab.sessions.isEmpty {
            tab.consoleVisible = false
            if tab === self.page { pane.focus() }
        }
    }

    func confirmEnd(_ sessions: [TerminalSession]) -> Bool {
        let running = sessions.filter(\.running)
        guard !running.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText =
            running.count == 1 ? "End the running terminal session?" : "End \(running.count) terminal sessions?"
        alert.informativeText =
            "Closing will interrupt commands running in "
            + running.prefix(4).map { $0.title + " · " + $0.folder.displayName }.joined(separator: ", ") + "."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "End Session" + (running.count > 1 ? "s" : ""))
        return alert.runModal() == .alertSecondButtonReturn
    }

}
