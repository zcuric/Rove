import GhosttyTerminal
import SwiftUI

struct TerminalTools: View {
    let w: Workspace
    var body: some View {
        HStack(spacing: 0) {
            let primary = w.preferences.externalByDefault ? Action.terminal : Action.console
            Tool(
                "terminal", w.label(primary) + "   " + primary.hint, active: w.page.consoleVisible,
                size: 15, width: 28
            ) { w.perform(primary) }
            Menu {
                Button(w.label(.console)) { w.toggleConsole() }
                Button("New Terminal Tab Here") { w.startShell() }
                Button(w.label(.terminal)) { w.openTerminal(at: w.pane.root) }
                Divider()
                Button("Inspect Folder with AI…") { w.inspect() }
                ForEach(w.catalog.agents) { tool in
                    Button(tool.name + "…") { w.inspect(tool) }
                }
                Divider()
                Menu("Open Folder Externally") {
                    ForEach(w.catalog.available) { app in
                        Button(app.name) { w.openTerminal(at: w.pane.root, using: app) }
                    }
                }
                Menu("Default External Terminal") {
                    Picker(
                        "Terminal",
                        selection: Binding(get: { w.catalog.preference }, set: { w.catalog.preference = $0 })
                    ) {
                        Text("Automatic").tag("")
                        ForEach(w.catalog.available) { app in Text(app.name).tag(app.id) }
                    }.labelsHidden().pickerStyle(.inline)
                }
                Divider()
                Button("Add CLI…") { w.catalog.addTool(w.window) }
                if !w.catalog.custom.isEmpty {
                    Menu("Remove CLI") {
                        ForEach(w.catalog.custom, id: \.self) { path in
                            Button(URL(fileURLWithPath: path).lastPathComponent) { w.catalog.remove(path) }
                        }
                    }
                }
                Button("Rescan for Tools") { w.catalog.refresh() }
            } label: {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).frame(width: 17, height: 28)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("AI assistants and terminals")
        }
    }
}

/// Keep inactive surfaces attached to the window so libghostty can drain
/// process notifications. Only the selected tab gets a display link or resize.
private struct SessionSurface: NSViewRepresentable {
    let w: Workspace
    let sessions: [TerminalSession]
    let selected: TerminalSession?

    final class Host: NSView {
        weak var selected: TerminalSession?
        override func layout() {
            super.layout()
            if let selected, bounds.width > 0, bounds.height > 0 { selected.view.frame = bounds }
        }

        func update(_ sessions: [TerminalSession], active: TerminalSession?, workspace: Workspace) {
            for view in subviews where !sessions.contains(where: { $0.view === view }) {
                view.removeFromSuperview()
            }
            for item in sessions {
                if item.view.superview !== self {
                    item.view.isHidden = true
                    addSubview(item.view)
                    item.view.setSurfaceVisible(false)
                }
            }
            guard selected !== active || active?.started == false else { return }
            if let selected, selected !== active {
                selected.view.setSurfaceVisible(false)
                selected.view.isHidden = true
            }
            selected = active
            guard let active else { return }
            active.view.isHidden = false
            needsLayout = true
            DispatchQueue.main.async { [weak self, weak active, weak workspace] in
                guard let self, let active, let workspace, self.selected === active, self.window != nil,
                    workspace.page.consoleVisible, workspace.page.session === active
                else { return }
                self.layoutSubtreeIfNeeded()
                active.start()
                active.view.setSurfaceVisible(true)
                if workspace.assistant == nil && !workspace.palette.visible && workspace.gallery == nil
                    && workspace.reader == nil
                {
                    active.focus()
                }
            }
        }
    }

    func makeNSView(context: Context) -> Host { Host() }
    func updateNSView(_ host: Host, context: Context) { host.update(sessions, active: selected, workspace: w) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Host, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 600, height: 230))
    }
}

struct Console: View {
    let w: Workspace
    let page: Page
    let maxHeight: CGFloat
    @State private var startHeight: CGFloat?

    var body: some View {
        let sessions = w.tabs.flatMap(\.sessions)
        let active = page.consoleVisible ? page.session : nil
        if !sessions.isEmpty {
            VStack(spacing: 0) {
                if let active {
                    Rule()
                    header(active)
                    Rule()
                }
                SessionSurface(w: w, sessions: sessions, selected: active)
                    .padding(.leading, active == nil ? 0 : 9).padding(.vertical, active == nil ? 0 : 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                    .background(Color(nsColor: .pair(0xf8f9fb, 0x141519)))
            }
            .frame(height: active == nil ? 0 : min(page.consoleHeight, maxHeight)).clipped()
            .allowsHitTesting(active != nil).accessibilityHidden(active == nil)
            .overlay(alignment: .top) { if active != nil { resizeHandle } }
        }
    }

    private func header(_ session: TerminalSession) -> some View {
        HStack(spacing: 5) {
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(page.sessions) { item in
                            SessionTab(w: w, item: item, selected: item === session).id(item.id)
                        }
                        Tool("plus", "New terminal tab in " + w.pane.root.displayName + "   ⌃⌘J", size: 13, width: 26) {
                            w.startShell()
                        }
                    }.frame(height: 37)
                }.scrollIndicators(.never).onChange(of: session.id, initial: true) { _, id in reader.scrollTo(id) }
            }
            if session.finished {
                Text(session.detail).foregroundStyle(Color.muted).font(.caption)
            }
            if session.location.path != w.pane.root.path {
                Button {
                    w.terminalHere(w.pane.root)
                } label: {
                    Label(w.pane.root.displayName, systemImage: "terminal").lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(Color.tint).padding(.horizontal, 7).frame(height: 26)
                }.buttonStyle(Press()).frame(maxWidth: 140).help("Open the current folder in a terminal tab")
            }
            Tool("folder", "Browse " + session.location.compactPath, size: 14, width: 27) {
                w.pane.go(session.location)
            }
            Tool("sparkles", "Inspect active folder   ⇧⌘J", size: 14, width: 27) { w.inspect() }
            Tool(
                "arrow.up.right.square", "Open this directory in " + w.catalog.preferredTerminal.name,
                size: 14, width: 27
            ) { w.openTerminal(at: session.location) }
            Rule(vertical: true).frame(height: 16)
            Tool("chevron.down", "Hide panel and keep sessions running   ⌘J", size: 12, width: 27) { w.toggleConsole() }
        }.font(.system(size: 12)).lineLimit(1).padding(.horizontal, 9).frame(height: 37)
            .windowSurface(Color.chrome)
    }

    private var resizeHandle: some View {
        Color.clear.frame(height: 7).offset(y: -3).contentShape(Rectangle())
            .onHover { if $0 { NSCursor.resizeUpDown.push() } else { NSCursor.pop() } }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged {
                    if startHeight == nil { startHeight = min(maxHeight, page.consoleHeight) }
                    page.consoleHeight = min(maxHeight, max(120, (startHeight ?? 0) - $0.translation.height))
                }.onEnded { _ in startHeight = nil }
            )
            .onTapGesture(count: 2) { page.consoleHeight = page.consoleHeight >= maxHeight ? 225 : maxHeight }
    }
}

private struct SessionTab: View {
    let w: Workspace
    let item: TerminalSession
    let selected: Bool
    @State private var hovered = false
    private var caption: String {
        let name = item.location.displayName
        let prior = w.page.sessions.prefix { $0 !== item }.filter {
            $0.title == item.title && $0.location.displayName == name
        }.count
        return prior == 0 ? name : name + " · \(prior + 1)"
    }

    var body: some View {
        HStack(spacing: 3) {
            Button {
                w.showSession(item)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: item.finished ? "stop.circle" : item.agent ? "sparkles" : "terminal")
                        .foregroundStyle(selected && !item.finished ? Color.tint : Color.muted)
                    if item.agent {
                        Text(item.title).fontWeight(.semibold)
                        Text("·").foregroundStyle(Color.muted)
                    }
                    Text(caption).truncationMode(.middle)
                        .fontWeight(selected ? .medium : .regular)
                        .foregroundStyle(selected ? Color.ink : Color.muted)
                }.frame(maxWidth: 190, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 9).frame(height: 27).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel(item.title + " in " + caption)
                .accessibilityAddTraits(selected ? .isSelected : [])
            Tool("xmark", "End this terminal session", size: 10, width: 23) { w.closeSession(item) }
                .opacity(selected || hovered ? 1 : 0.35)
        }.fixedSize(horizontal: true, vertical: false)
            .background(selected ? Color.chosen : hovered ? Color.hover : .clear, in: RoundedRectangle(cornerRadius: 6))
            .onHover { hovered = $0 }
            .help(item.title + "  ·  " + item.location.compactPath)
            .contextMenu {
                Button("Open in Browser") { w.pane.go(item.location) }
                Button("New Terminal Tab Here") { w.startShell(item.location) }
                Button("Open in " + w.catalog.preferredTerminal.name) { w.openTerminal(at: item.location) }
                Button("Copy Path") { w.copyPaths([item.location]) }
                Divider()
                Button("End Session") { w.closeSession(item) }
            }
    }
}
