import SwiftUI

struct AssistantRequest: Identifiable {
    let id = UUID()
    let folder: URL
    let suggested: AgentTool?
}

extension Workspace {
    func dismissAssistant() {
        assistant = nil
        pane.focus()
    }
}

struct AssistantView: View {
    let w: Workspace
    let request: AssistantRequest
    @State private var choice: String
    @State private var destination: String
    @State private var question = ""
    @FocusState private var editing: Bool
    private var installed: [AgentTool] { w.catalog.agents }
    private var tool: AgentTool? { installed.first { $0.id == choice } ?? installed.first }
    private var external: ExternalTerminal? { ExternalTerminal(rawValue: destination) }
    private var sending: Bool {
        tool?.acceptsQuestion == true && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init(w: Workspace, request: AssistantRequest) {
        self.w = w
        self.request = request
        _choice = State(initialValue: request.suggested?.id ?? defaults.string(forKey: "lastAgent") ?? "")
        let preferred = defaults.string(forKey: "assistantDestination") ?? ""
        _destination = State(initialValue: w.catalog.destinations.contains { $0.id == preferred } ? preferred : "")
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.30).contentShape(Rectangle()).onTapGesture { w.dismissAssistant() }
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles").foregroundStyle(Color.tint).font(.system(size: 19))
                    Text("Inspect Folder").font(.system(size: 17, weight: .semibold))
                    Spacer()
                    Tool("arrow.clockwise", "Rescan for installed tools", size: 13) { w.catalog.refresh() }
                    Tool("xmark", "Cancel", shortcut: "Esc", size: 13) { w.dismissAssistant() }
                }
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill").foregroundStyle(Color.tint)
                    Text(request.folder.compactPath).font(.system(size: 13, weight: .medium))
                        .truncationMode(.middle).lineLimit(1).help(request.folder.path)
                }
                Rule()
                if let tool {
                    HStack(spacing: 18) {
                        Picker("Assistant", selection: Binding(get: { tool.id }, set: { choice = $0 })) {
                            ForEach(installed) { agent in Text(agent.name).tag(agent.id) }
                        }.help(tool.path)
                        Picker("Open in", selection: $destination) {
                            Text("Terminal Panel").tag("")
                            ForEach(w.catalog.destinations) { app in Text(app.name).tag(app.id) }
                        }
                    }
                    if tool.acceptsQuestion {
                        HStack(spacing: 7) {
                            preset("Overview", "Summarize how this folder is organized and identify the key files.")
                            preset(
                                "Find clutter",
                                "Find likely generated files, caches and duplicates. Explain what is safe to review.")
                            preset(
                                "Project map",
                                "Map the main modules and entry points. Explain how to build and test this project.")
                        }
                        ZStack(alignment: .topLeading) {
                            if question.isEmpty {
                                Text("Ask a question, or leave blank for an interactive session.")
                                    .foregroundStyle(Color.muted).padding(.leading, 5)
                            }
                            TextEditor(text: $question).scrollContentBackground(.hidden).focused($editing)
                                .accessibilityLabel("Optional question")
                        }.font(.system(size: 13)).padding(10).frame(height: 93)
                            .background(Color.rail, in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(editing ? Color.tint : Color.line))
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "terminal")
                        Text(sending ? tool.mode : "Interactive · CLI defaults")
                        Spacer(minLength: 4)
                        Text(URL(fileURLWithPath: tool.path).compactPath)
                            .lineLimit(1).truncationMode(.middle).help(tool.path)
                    }.font(.system(size: 11.5)).foregroundStyle(Color.muted)
                    Text(
                        "Uses your installed CLI and account. Your question and files the tool reads may be sent to its configured provider."
                    )
                    .font(.system(size: 12)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(
                        w.catalog.scanning
                            ? "Looking for command-line assistants…"
                            : "Choose an installed CLI executable, or install Claude Code, Codex or OpenCode and rescan."
                    )
                    .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                }
                Rule()
                HStack {
                    Button("Add CLI…") { w.catalog.addTool(w.window) }
                    Spacer()
                    Button("Cancel") { w.dismissAssistant() }.keyboardShortcut(.cancelAction)
                    Button(
                        sending ? "Ask in " + (external?.name ?? "Panel") : "Start in " + (external?.name ?? "Panel")
                    ) {
                        start()
                    }.buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: [.command])
                        .disabled(tool == nil || question.utf8.count > 16_384 || question.contains("\0"))
                        .toolHelp("Start", shortcut: "⌘↩")
                }
            }.padding(22).frame(width: 535).background(Color.canvas, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.line))
                .shadow(color: .black.opacity(0.26), radius: 25, y: 8)
        }.onAppear { editing = true }
    }
    private func preset(_ title: String, _ text: String) -> some View {
        Button(title) {
            question = text
            editing = true
        }.controlSize(.small)
    }
    private func start() {
        guard let tool else { return }
        w.assistant = nil
        defaults.set(tool.id, forKey: "lastAgent")
        defaults.set(destination, forKey: "assistantDestination")
        w.startAgent(tool, folder: request.folder, question: sending ? question : nil, in: external)
        if external != nil { w.pane.focus() }
    }
}
