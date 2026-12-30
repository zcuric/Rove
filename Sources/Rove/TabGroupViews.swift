import SwiftUI

extension TabGroup.Tint {
    var color: Color {
        switch self {
        case .blue: .blue
        case .purple: .purple
        case .green: .green
        case .orange: .orange
        case .pink: .pink
        case .teal: .teal
        case .red: .red
        case .gray: .gray
        }
    }
}

struct TabGroupHeader: View {
    let w: Workspace
    let group: TabGroup
    let count: Int
    @State private var targeted = false

    static func width(for group: TabGroup) -> CGFloat {
        min(158, max(86, 54 + 6.5 * CGFloat(group.name.count)))
    }

    var body: some View {
        let color = group.tint.color
        let verb = group.collapsed ? "Expand" : "Collapse"
        let label = "\(verb) \(group.name), \(count) \(count == 1 ? "tab" : "tabs")"
        Button {
            w.toggleGroup(group.id)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: group.collapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 10, weight: .bold)).frame(width: 11)
                Text(verbatim: group.name)
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    .allowsTightening(true).minimumScaleFactor(0.9)
                Spacer(minLength: 0)
                Text(verbatim: String(count)).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .padding(.horizontal, 4).frame(minWidth: 17, minHeight: 17)
                    .background(color.opacity(0.23), in: Capsule())
            }
            .foregroundStyle(Color.ink)
            .padding(.leading, 7).padding(.trailing, 6)
            .frame(height: 27)
            .background(color.opacity(targeted ? 0.32 : 0.14), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8).strokeBorder(
                    color.opacity(targeted ? 1 : 0.47), lineWidth: targeted ? 2 : 1)
            }
            .frame(height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label + "\nRight-click to edit. Drop a tab here to add it.")
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: group.tint.rawValue.capitalized))
        .dropDestination(for: DraggedTab.self) { payload, _ in
            guard let source = payload.first else { return false }
            return w.addTab(source.id, toGroup: group.id)
        } isTargeted: {
            targeted = $0
        }
        .contextMenu {
            Button("New Tab in Group") { w.newTab(inGroup: group.id) }
            Button("Edit Group…") { w.beginTabGroup(.group(group.id)) }
            Button(group.collapsed ? "Expand Group" : "Collapse Group") { w.toggleGroup(group.id) }
            Divider()
            Button("Ungroup") { w.ungroup(group.id) }
            Button("Close Group") { w.closeTabs(.group(group.id)) }
        }
    }
}

struct TabGroupEditor: View {
    let w: Workspace
    let edit: TabGroupEdit
    @State private var draft: String
    @State private var tint: TabGroup.Tint
    @FocusState private var focused: Bool

    init(w: Workspace, edit: TabGroupEdit) {
        self.w = w
        self.edit = edit
        _draft = State(initialValue: edit.name)
        _tint = State(initialValue: edit.tint)
    }

    private var editing: Bool {
        if case .group = edit.target { return true }
        return false
    }

    private var explanation: String {
        switch edit.target {
        case .folders(let folders):
            return folders.count == 1
                ? "Open this folder in a new tab." : "Open \(folders.count) folders in separate tabs."
        case .tab(let id):
            return w.tabs.first(where: { $0.id == id })?.tabTitle ?? ""
        case .group:
            return "Choose a name and color for these tabs."
        }
    }

    private func submit() {
        w.finishTabGroup(edit, name: draft, tint: tint)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill").font(.system(size: 25))
                    .foregroundStyle(tint.color).frame(width: 42, height: 42)
                    .background(tint.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 3) {
                    Text(editing ? "Edit Tab Group" : "New Tab Group").font(.headline)
                    Text(verbatim: explanation).foregroundStyle(.secondary).truncationMode(.middle).lineLimit(1)
                }
            }
            TextField("Group name", text: $draft).controlSize(.large).focused($focused)
                .accessibilityLabel("Group name")
                .onSubmit { submit() }
                .onChange(of: draft) { _, value in
                    if value.count > 48 { draft = String(value.prefix(48)) }
                }
            HStack(spacing: 12) {
                ForEach(TabGroup.Tint.allCases, id: \.self) { candidate in
                    Button {
                        tint = candidate
                    } label: {
                        Circle().fill(candidate.color).frame(width: 22, height: 22)
                            .overlay {
                                if tint == candidate {
                                    Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy))
                                        .foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 1)
                                }
                            }
                            .frame(width: 30, height: 30)
                            .overlay {
                                Circle().strokeBorder(tint == candidate ? candidate.color : .clear, lineWidth: 2)
                            }
                            .contentShape(Circle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: candidate.rawValue.capitalized))
                        .accessibilityAddTraits(tint == candidate ? .isSelected : [])
                        .help(candidate.rawValue.capitalized)
                }
            }
            HStack(spacing: 10) {
                Spacer()
                Button("Cancel") { w.groupEditor = nil }.keyboardShortcut(.cancelAction)
                Button(editing ? "Save" : "Create Group") { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(TabGroup.title(draft).isEmpty)
            }.controlSize(.large)
        }
        .padding(24).frame(width: 400).onAppear { focused = true }
    }
}
