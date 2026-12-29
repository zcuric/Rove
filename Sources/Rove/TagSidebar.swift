import RoveCore
import SwiftUI

/// The label palette is supplied by macOS. Reading it does not enumerate
/// or open any of the user's files.
@MainActor private struct SystemTags {
    static let shared = SystemTags()
    let names: [String]
    let colors: [String: NSColor]

    init() {
        let workspace = NSWorkspace.shared
        var labels = [String]()
        var palette = [String: NSColor]()
        for (name, color) in zip(workspace.fileLabels, workspace.fileLabelColors).dropFirst() {
            let key = name.lowercased()
            guard !key.isEmpty, palette[key] == nil else { continue }
            labels.append(name)
            palette[key] = color
        }
        names = labels
        colors = palette
    }
}

extension Preferences {
    var favoriteTags: [String] { sidebarTags ?? SystemTags.shared.names }

    func includesTag(_ tag: String) -> Bool {
        favoriteTags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    static func validTag(_ tag: String) -> Bool {
        !tag.isEmpty && tag != "*" && tag.utf8.count <= 255 && !tag.contains(where: \.isNewline)
    }

    func addTag(_ name: String) {
        let tag = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.validTag(tag) else { return }
        if !includesTag(tag) { sidebarTags = favoriteTags + [tag] }
        collapsed.remove("Tags")
        showTags = true
    }

    func hideTag(_ name: String) {
        sidebarTags = favoriteTags.filter { $0.caseInsensitiveCompare(name) != .orderedSame }
    }
}

extension Workspace {
    func findTag(_ name: String, recursive: Bool = false) {
        let query = name == "*" ? "tag:*" : FilterDraft.tagQuery(name)
        if pane.query == query && pane.recursive == recursive {
            pane.clearSearch()
        } else {
            pane.go(pane.root, query: query, recursive: recursive)
        }
    }

    @discardableResult func applyTag(_ name: String, to urls: [URL], remove: Bool = false) -> Bool {
        guard Preferences.validTag(name), activity == nil, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else {
            return false
        }
        let change = FileAction.tags(urls, adding: remove ? [] : [name], removing: remove ? [name] : [])
        run(change, "Updating tags")
        return true
    }
}

struct FavoriteTagButton: View {
    let tag: String
    let prefs: Preferences
    var body: some View {
        if prefs.showTags && prefs.includesTag(tag) {
            Button("Remove Tag from Sidebar") { prefs.hideTag(tag) }
        } else if Preferences.validTag(tag) {
            Button("Pin Tag in Sidebar") { prefs.addTag(tag) }
        }
    }
}

struct TagSection<Title: View>: View {
    let w: Workspace
    let title: Title
    let expanded: Bool
    @State private var adding = false
    @State private var draft = ""
    private var name: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var prefs: Preferences { w.preferences }

    var body: some View {
        HStack(spacing: 0) {
            title
            Tool("plus", "Add a tag to the sidebar", size: 12, width: 23) {
                draft = ""
                adding = true
            }.popover(isPresented: $adding, arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Add Sidebar Tag").font(.headline)
                    TextField("Tag name", text: $draft).controlSize(.large)
                    HStack {
                        Spacer()
                        Button("Cancel") { adding = false }.keyboardShortcut(.cancelAction)
                        Button("Add") {
                            prefs.addTag(name)
                            adding = false
                        }.keyboardShortcut(.defaultAction).disabled(!Preferences.validTag(name))
                    }
                }.frame(width: 230).padding(16)
            }
        }.padding(.trailing, 4)
        if expanded {
            ForEach(prefs.favoriteTags, id: \.self) { tag in
                TagDestination(w: w, tag: tag)
            }
            TagDestination(w: w, tag: "*")
        }
    }
}

private struct TagDestination: View {
    let w: Workspace
    let tag: String
    @State private var hovering = false
    private var any: Bool { tag == "*" }
    private var active: Bool {
        w.pane.query.caseInsensitiveCompare(any ? "tag:*" : FilterDraft.tagQuery(tag)) == .orderedSame
    }

    var body: some View {
        let action = Button {
            w.findTag(tag)
        } label: {
            HStack(spacing: 10) {
                Group {
                    if let color = SystemTags.shared.colors[tag.lowercased()] {
                        Circle().fill(Color(nsColor: color)).frame(width: 12, height: 12)
                    } else {
                        Image(systemName: any ? "tag" : "circle").font(.system(size: 13))
                    }
                }.frame(width: 18)
                Text(any ? "All Tagged Items" : tag).lineLimit(1)
                    .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                Spacer(minLength: 0)
            }.foregroundStyle(active ? Color.tint : Color.ink)
                .padding(.horizontal, 10).frame(height: 31)
        }.buttonStyle(Press(active: active || hovering, radius: 7))
            .contextMenu {
                Button("Search This Folder") { w.findTag(tag) }
                Button("Include Subfolders") { w.findTag(tag, recursive: true) }
                if !any {
                    Divider()
                    Button("Add Tag to Selection") { w.applyTag(tag, to: w.pane.selected.map(\.url)) }
                        .disabled(!w.enabled(.tags))
                    Button("Remove Tag from Selection") {
                        w.applyTag(tag, to: w.pane.selected.map(\.url), remove: true)
                    }
                    .disabled(!w.enabled(.tags))
                    Divider()
                    FavoriteTagButton(tag: tag, prefs: w.preferences)
                }
            }
        if any {
            action.help("Find tagged items in this folder")
        } else {
            action.help("Find \(tag) in this folder, or drop files to add this tag")
                .dropDestination(for: URL.self) { urls, _ in
                    w.applyTag(tag, to: urls)
                } isTargeted: {
                    hovering = $0
                }
        }
    }
}
