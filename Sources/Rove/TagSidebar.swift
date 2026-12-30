import RoveCore
import SwiftUI

/// The label palette is supplied by macOS. Reading it does not enumerate
/// or open any of the user's files.
@MainActor struct SystemTags {
    static let shared = SystemTags(
        names: NSWorkspace.shared.fileLabels, colors: NSWorkspace.shared.fileLabelColors)
    let names: [String]
    let colors: [String: NSColor]

    init(names: [String], colors: [NSColor]) {
        var labels = [String]()
        var palette = [String: NSColor]()
        var seen = Set<String>()
        // Finder's display order differs from the legacy label numbers.
        for id in [6, 7, 5, 2, 4, 3, 1] where names.indices.contains(id) {
            let name = names[id]
            guard FinderTag.isValid(name), seen.insert(FinderTag.key(name)).inserted else { continue }
            labels.append(name)
            if colors.indices.contains(id) { palette[FinderTag.key(name)] = colors[id] }
        }
        self.names = labels
        self.colors = palette
    }
}

extension Preferences {
    var favoriteTags: [String] {
        guard let sidebarTags else { return SystemTags.shared.names }
        var seen = Set<String>()
        return sidebarTags.filter { Self.validTag($0) && seen.insert(FinderTag.key($0)).inserted }
    }

    func includesTag(_ tag: String) -> Bool {
        favoriteTags.contains { FinderTag.matches($0, tag) }
    }

    static func validTag(_ tag: String) -> Bool {
        FinderTag.isValid(tag)
    }

    func addTag(_ name: String) {
        let tag = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.validTag(tag) else { return }
        if !includesTag(tag) { sidebarTags = favoriteTags + [tag] }
        collapsed.remove("Tags")
        showTags = true
    }

    func hideTag(_ name: String) {
        sidebarTags = favoriteTags.filter { !FinderTag.matches($0, name) }
    }
}

extension Workspace {
    func isFilteringTag(_ name: String) -> Bool {
        if name == "*" { return FinderTag.matches(pane.query, "tag:*") }
        if FinderTag.matches(pane.query, FinderTag.query(name)) { return true }
        return !name.contains(where: \.isWhitespace) && !name.contains("\"")
            && FinderTag.matches(pane.query, "tag:" + name)
    }

    func findTag(_ name: String, recursive: Bool = false) {
        let query = name == "*" ? "tag:*" : FinderTag.query(name)
        if isFilteringTag(name) && pane.recursive == recursive {
            pane.clearSearch()
        } else {
            pane.go(pane.root, query: query, recursive: recursive)
        }
    }

    /// Finder's number shortcuts operate on the whole selection. Resolve
    /// the localized name once so a changed sidebar cannot retarget the job.
    func keyboardTag(_ number: Int) -> Bool {
        guard (0...7).contains(number), enabled(.tags) else { return false }
        let urls = pane.selected.map(\.url)
        guard !urls.isEmpty, urls.allSatisfy(\.isLocalFileReference) else { return false }
        if number == 0 {
            run(.clearTags(urls), "Removing tags")
        } else {
            let names = preferences.favoriteTags
            guard number <= names.count else { return false }
            run(.toggleTag(urls, names[number - 1]), "Updating tags")
        }
        return true
    }

    @discardableResult func applyTag(_ name: String, to urls: [URL], remove: Bool = false) -> Bool {
        guard Preferences.validTag(name), activity == nil, !urls.isEmpty, urls.allSatisfy(\.isLocalFileReference) else {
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
            ForEach(Array(prefs.favoriteTags.enumerated()), id: \.element) { index, tag in
                TagDestination(w: w, tag: tag, shortcut: index < 7 ? "⌃\(index + 1)" : nil)
            }
            TagDestination(w: w, tag: "*")
        }
    }
}

private struct TagDestination: View {
    let w: Workspace
    let tag: String
    var shortcut: String? = nil
    @State private var hovering = false
    private var any: Bool { tag == "*" }
    private var active: Bool {
        w.isFilteringTag(tag)
    }
    private var title: String {
        if !any { return tag }
        return active && w.pane.recursive ? "Tagged with Subfolders" : "Tagged in This Folder"
    }
    private var hint: String {
        let folder = w.pane.root.displayName
        let query = any ? "all tagged items" : "items tagged “\(tag)”"
        var hint = "Find \(query) in “\(folder)”"
        if active {
            hint =
                w.pane.recursive
                ? "Filtering “\(folder)” and its subfolders. Click to search just this folder."
                : "Filtering “\(folder)”. Click to clear the filter."
        }
        if !any { hint += "\nDrop files to add “\(tag)”." }
        if let shortcut { hint += "\n\(shortcut) toggles this tag on the selection." }
        return hint
    }

    var body: some View {
        let action = Button {
            w.findTag(tag)
        } label: {
            HStack(spacing: 10) {
                Group {
                    if let color = SystemTags.shared.colors[FinderTag.key(tag)] {
                        Circle().fill(Color(nsColor: color)).frame(width: 12, height: 12)
                    } else {
                        Image(systemName: any ? "tag" : "circle").font(.system(size: 13))
                    }
                }.frame(width: 18)
                Text(title).lineLimit(1)
                    .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                Spacer(minLength: 0)
                if let shortcut {
                    Text(shortcut).font(.caption).foregroundStyle(.secondary)
                }
            }.foregroundStyle(active ? Color.tint : Color.ink)
                .padding(.horizontal, 10).frame(height: 31)
        }.buttonStyle(Press(active: active || hovering, radius: 7))
            .accessibilityLabel(title)
            .accessibilityAddTraits(active ? .isSelected : [])
            .help(hint)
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
            action
        } else {
            action.dropDestination(for: URL.self) { urls, _ in
                w.applyTag(tag, to: urls)
            } isTargeted: {
                hovering = $0
            }
        }
    }
}
