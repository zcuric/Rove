import SwiftUI
import UniformTypeIdentifiers

/// The payload has no file access and is only exchanged within Rove.
struct BarItem: Transferable {
    static let type = UTType(exportedAs: "local.rove.bar-item")
    let action: Action
    init(_ action: Action) { self.action = action }
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(contentType: type) { item in
            Data(item.action.rawValue.utf8)
        } importing: { data in
            guard let action = Action(rawValue: String(decoding: data, as: UTF8.self)) else {
                throw CocoaError(.coderInvalidValue)
            }
            return Self(action)
        }.visibility(.ownProcess)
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
                guard let item = payload.first?.action,
                    let slot = prefs.toolbar.firstIndex(of: action)
                else { return false }
                prefs.place(item, at: slot)
                return true
            } isTargeted: {
                target = $0
            }
    }
}

struct ToolbarSettings: View {
    let w: Workspace
    @Bindable var prefs: Preferences
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            SettingsBlock(.buttons) {
                SettingsSwitch(
                    .quickTooltips,
                    "Turn off to use the standard macOS timing.", isOn: $prefs.quickTooltips)
                if prefs.toolbar.isEmpty {
                    SettingsRule()
                    Text("No buttons on the tab bar").foregroundStyle(Color.muted).frame(minHeight: 38)
                }
                ForEach(prefs.toolbar, id: \.self) { action in
                    SettingsRule()
                    current(action).frame(minHeight: 38)
                        .modifier(MovableTool(prefs: prefs, action: action))
                }
                SettingsRule()
                Button("Restore Defaults") { prefs.toolbar = Preferences.initialTools }
                    .disabled(prefs.toolbar == Preferences.initialTools)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .trailing)
            }
            SettingsFooter(
                "Drag buttons here or on the tab bar to reorder them. Extra buttons appear in the overflow menu.")
        }
        SettingsBlock(.availableButtons) {
            let available = Preferences.tools.filter { !prefs.toolbar.contains($0) }
            if available.isEmpty {
                Text("All buttons are on the tab bar.").foregroundStyle(Color.muted).frame(minHeight: 38)
            }
            LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 4) {
                ForEach(available, id: \.self) { action in
                    Button {
                        prefs.place(action, at: prefs.toolbar.count)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: action.symbol).foregroundStyle(Color.tint).frame(width: 18)
                            Text(action.rawValue).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Image(systemName: "plus.circle").foregroundStyle(Color.muted)
                        }
                        .frame(minHeight: 32).padding(.horizontal, 5)
                        .multilineTextAlignment(.leading)
                    }.buttonStyle(Press())
                        .accessibilityLabel("Add " + action.rawValue)
                        .help("Add " + action.rawValue + " to the tab bar")
                }
            }.padding(.vertical, 7)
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
            Tool("chevron.up", "Move " + action.rawValue + " earlier", size: 11, width: 23) {
                prefs.place(action, at: slot - 1)
            }
            .disabled(slot == 0)
            Tool("chevron.down", "Move " + action.rawValue + " later", size: 11, width: 23) {
                prefs.place(action, at: slot + 1)
            }
            .disabled(slot + 1 >= prefs.toolbar.count)
            Tool("minus.circle", "Remove " + action.rawValue, size: 14, width: 23) { prefs.hide(action) }
        }
    }
}

extension Workspace {
    func toolDetail(_ action: Action) -> String? {
        switch action {
        case .sidebar: sidebar ? "Hide the sidebar" : "Show the sidebar"
        case .terminal: "Open this folder in " + catalog.preferredTerminal.name
        case .console: page.consoleVisible ? "Hide terminal panel" : "Show terminal panel"
        case .inspector:
            if !inspectorFits {
                "Widen the window or stack the panes to show the inspector"
            } else {
                inspector ? "Hide inspector" : "Show inspector"
            }
        case .hidden: pane.hidden ? "Hide hidden files" : "Show hidden files"
        case .list: "Show files as a list"
        case .grid: "Show files as icons"
        case .columnsView: "Browse folders in columns"
        case .galleryView: "Show files in a gallery"
        case .quickOpen: "Find and open indexed files on this Mac"
        case .searchMac: "Search indexed filenames on this Mac with Spotlight"
        case .palette: "Search commands"
        case .verticalTabs: verticalTabs ? "Move tabs to the top" : "Move tabs to the sidebar"
        case .pin: pinned(pinURL) ? "Unpin this folder" : "Pin this folder"
        case .folder: "Create a folder"
        case .file: "Create a file"
        case .reload: "Refresh this folder"
        default: nil
        }
    }
}
