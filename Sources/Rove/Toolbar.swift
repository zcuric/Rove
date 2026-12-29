import SwiftUI
import UniformTypeIdentifiers

/// The payload has no file access and is only exchanged within Rove.
private struct BarItem: Codable, Transferable {
    let value: String
    init(_ action: Action) { value = action.rawValue }
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "local.rove.bar-item")).visibility(.ownProcess)
    }
}

private struct MovableTool: ViewModifier {
    let prefs: Preferences
    let action: Action
    @State private var target = false
    func body(content: Content) -> some View {
        content.contentShape(Rectangle())
            .overlay(
                RoundedRectangle(cornerRadius: 8).strokeBorder(target ? Color.tint : .clear, lineWidth: 2)
                    .allowsHitTesting(false)
            )
            .draggable(BarItem(action)) {
                Label(action.rawValue, systemImage: action.symbol).padding(8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
            .dropDestination(for: BarItem.self) { payload, _ in
                guard let token = payload.first, let item = Action(rawValue: token.value),
                    let slot = prefs.toolbar.firstIndex(of: action)
                else { return false }
                prefs.place(item, at: slot)
                return true
            } isTargeted: {
                target = $0
            }
    }
}

struct TabTools: View {
    let w: Workspace
    let width: CGFloat
    private var prefs: Preferences { w.preferences }
    private func cost(_ action: Action) -> CGFloat { action == .console || action == .split ? 51 : 36 }
    private var visibleCount: Int {
        let items = prefs.toolbar
        guard items.reduce(CGFloat.zero, { $0 + cost($1) }) > width else { return items.count }
        var space = width - 34
        for (index, item) in items.enumerated() {
            space -= cost(item)
            if space < 0 { return index }
        }
        return items.count
    }

    var body: some View {
        let count = visibleCount
        HStack(spacing: 5) {
            ForEach(prefs.toolbar.prefix(count), id: \.self) { action in
                control(action)
                    .modifier(MovableTool(prefs: prefs, action: action))
                    .contextMenu { customize(action) }
            }
            if count < prefs.toolbar.count {
                Menu {
                    actions(Array(prefs.toolbar.dropFirst(count)))
                    Divider()
                    Button("Customize Toolbar…") { w.showSettings(.toolbar) }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 26, height: 28)
                }
                .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize().help("More tools")
            }
        }.fixedSize()
    }

    @ViewBuilder private func control(_ action: Action) -> some View {
        switch action {
        case .console: TerminalTools(w: w)
        case .split:
            HStack(spacing: 0) {
                Tool(
                    w.page.right == nil ? "rectangle.split.2x1" : w.page.splitIcon,
                    w.page.right == nil ? "Split right   ⌘\\   ·   Pane commands   ⌃W" : "Close split",
                    active: w.page.right != nil,
                    size: 15, width: 28
                ) { if w.page.right == nil { w.performPaneCommand(.vertical) } else { w.split() } }
                Menu {
                    if w.enabled(.openSide) {
                        actions([.openSide, .openBelow])
                        Divider()
                    }
                    actions([.split, .stack, .paneCommands])
                    if w.page.right != nil {
                        actions([.swap, .switchPane, .compare])
                        Divider()
                        actions([.copyAcross, .moveAcross])
                    }
                    Divider()
                    actions([.verticalTabs, .duplicateTab, .reopen, .newWindow])
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).frame(width: 17, height: 28)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Panes and tabs")
            }
        case .shelf:
            Tool(
                w.shelf.isEmpty ? "tray" : "tray.full", w.label(.shelf) + "   " + action.hint,
                active: w.shelfVisible, size: 15
            ) { w.perform(.shelf) }
            .dropDestination(for: URL.self) { urls, _ in
                guard urls.contains(where: \.isFileURL) else { return false }
                w.collect(urls)
                return true
            }
        default:
            Tool(action.symbol, w.label(action) + "   " + action.hint, active: selected(action), size: 15) {
                w.perform(action)
            }.disabled(!w.enabled(action))
        }
    }

    private func selected(_ action: Action) -> Bool {
        switch action {
        case .inspector: w.inspector
        case .hidden: w.pane.hidden
        case .pin: w.pinned(w.pinURL)
        case .stack: w.page.stacked && w.page.right != nil
        case .verticalTabs: w.verticalTabs
        case .list: w.pane.mode == .list
        case .columnsView: w.pane.mode == .columns
        case .galleryView: w.pane.mode == .gallery
        case .grid: w.pane.grid
        case .flat: w.pane.flat
        case .compare: w.page.comparing
        default: false
        }
    }

    private func actions(_ list: [Action]) -> some View {
        ForEach(list, id: \.self) { action in
            Button {
                w.perform(action)
            } label: {
                Label(w.label(action), systemImage: action.symbol)
            }.disabled(!w.enabled(action))
        }
    }
    @ViewBuilder private func customize(_ action: Action) -> some View {
        let slot = prefs.toolbar.firstIndex(of: action) ?? 0
        Button("Move Left") { prefs.place(action, at: slot - 1) }.disabled(slot == 0)
        Button("Move Right") { prefs.place(action, at: slot + 1) }.disabled(slot + 1 == prefs.toolbar.count)
        Button("Remove from Toolbar") { prefs.hide(action) }
        Divider()
        Button("Customize Toolbar…") { w.showSettings(.toolbar) }
    }
}

struct ToolbarSettings: View {
    let w: Workspace
    @Bindable var prefs: Preferences
    var body: some View {
        Form {
            Section {
                if prefs.toolbar.isEmpty { Text("No buttons on the tab bar").foregroundStyle(.secondary) }
                ForEach(prefs.toolbar, id: \.self) { action in
                    current(action).modifier(MovableTool(prefs: prefs, action: action))
                }
            } header: {
                HStack {
                    Text("On the tab bar")
                    Spacer()
                    Button("Restore Defaults") { prefs.toolbar = Preferences.initialTools }
                        .buttonStyle(.borderless).font(.body)
                }
            } footer: {
                Text(
                    "Drag buttons here or on the tab bar to reorder them. Buttons that don’t fit appear in the More menu."
                )
            }
            Section("Add a button") {
                LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 5) {
                    ForEach(Preferences.tools.filter { !prefs.toolbar.contains($0) }, id: \.self) { action in
                        Button {
                            prefs.place(action, at: prefs.toolbar.count)
                        } label: {
                            HStack {
                                Image(systemName: action.symbol).foregroundStyle(Color.accentColor).frame(width: 20)
                                Text(action.rawValue).lineLimit(1)
                                Spacer()
                                Image(systemName: "plus.circle").foregroundStyle(.secondary)
                            }.frame(height: 32).padding(.horizontal, 8)
                        }.buttonStyle(Press())
                    }
                }
            }
        }
    }
    private func current(_ action: Action) -> some View {
        let slot = prefs.toolbar.firstIndex(of: action) ?? 0
        return HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
            Image(systemName: action.symbol).foregroundStyle(Color.accentColor).frame(width: 20)
            Text(action.rawValue)
            Spacer()
            Text(action.hint).foregroundStyle(.secondary).font(.callout)
            Tool("chevron.up", "Move earlier", size: 11, width: 23) { prefs.place(action, at: slot - 1) }
                .disabled(slot == 0)
            Tool("chevron.down", "Move later", size: 11, width: 23) { prefs.place(action, at: slot + 1) }
                .disabled(slot + 1 >= prefs.toolbar.count)
            Tool("minus.circle", "Remove " + action.rawValue, size: 14, width: 23) { prefs.hide(action) }
        }
    }
}
