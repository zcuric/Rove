import RoveCore
import SwiftUI

/// The shelf holds paths in memory. Adding, removing and clearing never change
/// the files or the system clipboard. Only an explicit transfer starts I/O.
@MainActor extension Workspace {
    func collect(_ urls: [URL]) {
        var seen = Set(shelf.map(\.path))
        let items = urls.filter { $0.isFileURL && seen.insert($0.path).inserted }
        shelf.append(contentsOf: items)
        shelfVisible = true
        flash(items.isEmpty ? "Already on the shelf" : "Added \(items.count) to shelf")
    }

    func transferShelf(move: Bool, into folder: URL? = nil) {
        let sources = shelf
        let destination = folder ?? pane.root
        guard !sources.isEmpty else { return }
        let action: FileAction = move ? .move(sources, destination) : .copy(sources, destination)
        run(action, move ? "Moving" : "Copying") { [weak self] in
            if move {
                let paths = Set(sources.map(\.path))
                self?.shelf.removeAll { paths.contains($0.path) }
            }
        }
    }
}

/// One destination for the entire menu, independent of which pane has focus.
/// Reading the pasteboard waits until the user actually chooses Paste or Move.
@MainActor struct FolderTransfers {
    let w: Workspace
    let folder: URL
    var title: String {
        let name = folder.displayName
        let label = name.count > 30 ? String(name.prefix(17)) + "…" + String(name.suffix(10)) : name
        return "Transfer to “\(label)”"
    }

    var commands: [Action] {
        w.shelf.isEmpty ? [.paste, .moveHere] : [.paste, .moveHere, .copyShelf, .moveShelf, .shelfAlias]
    }

    func label(_ action: Action) -> String {
        switch action {
        case .paste: "Paste Here"
        case .moveHere: "Move Copied Items Here"
        default: action.rawValue
        }
    }

    func perform(_ action: Action, from board: NSPasteboard = Workspace.filePasteboard) {
        guard w.activity == nil, w.enabled(action) else { return }
        switch action {
        case .paste, .moveHere: w.paste(move: action == .moveHere, from: board, into: folder)
        case .copyShelf, .moveShelf: w.transferShelf(move: action == .moveShelf, into: folder)
        case .shelfAlias: w.run(.aliases(w.shelf, into: folder), "Creating aliases")
        default: return
        }
    }

    func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "folder.badge.plus", accessibilityDescription: nil)
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        for action in commands {
            if action == .copyShelf { menu.addItem(.separator()) }
            let child = BlockItem(label(action), symbol: action.symbol) { perform(action) }
            child.isEnabled = w.activity == nil
            menu.addItem(child)
        }
        item.submenu = menu
        return item
    }
}

extension FolderTransfers: View {
    var body: some View {
        Menu {
            ForEach(commands, id: \.self) { action in
                if action == .copyShelf { Divider() }
                Button(label(action), systemImage: action.symbol) { perform(action) }
            }
        } label: {
            Label(title, systemImage: "folder.badge.plus")
        }.disabled(w.activity != nil)
    }
}

struct TransferShelf: View {
    let w: Workspace
    @State private var hovering = false
    var body: some View {
        VStack(spacing: 0) {
            Rule()
            HStack(spacing: 10) {
                Menu {
                    ForEach([Action.shelfPreview, .shelfPaths, .shelfAlias], id: \.self) { action in
                        Button(w.label(action)) { w.perform(action) }.disabled(!w.enabled(action))
                    }
                    Divider()
                    Toggle(
                        "Keep Items Across Launches",
                        isOn: Binding(
                            get: { w.preferences.rememberShelf },
                            set: {
                                w.preferences.rememberShelf = $0
                                w.library.saveShelf()
                            }))
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tray.full").foregroundStyle(Color.tint)
                        Text("Shelf").fontWeight(.semibold)
                        if !w.shelf.isEmpty {
                            Text(w.shelf.count.formatted()).foregroundStyle(Color.muted).monospacedDigit()
                        }
                    }
                }.menuStyle(.borderlessButton).fixedSize().help("Shelf actions")
                Rule(vertical: true).frame(height: 17)
                if w.shelf.isEmpty {
                    Text("Drop files here or press ⌘B to collect a selection.")
                        .foregroundStyle(Color.muted).lineLimit(1)
                    Spacer(minLength: 0)
                } else {
                    ScrollViewReader { reader in
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 6) {
                                ForEach(w.shelf, id: \.path) { url in
                                    HStack(spacing: 5) {
                                        FileArtwork(url, folder: url.hasDirectoryPath).scaledToFit().frame(
                                            width: 19, height: 19)
                                        Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle).frame(
                                            maxWidth: 130)
                                        Tool("xmark", "Remove from shelf", size: 9, width: 18) {
                                            w.shelf.removeAll { $0.path == url.path }
                                        }
                                    }.padding(.leading, 7).padding(.trailing, 3).frame(height: 28)
                                        .background(Color.hover, in: RoundedRectangle(cornerRadius: 6))
                                        .help(url.compactPath).id(url.path)
                                        .onDrag { NSItemProvider(object: url as NSURL) }
                                        .contextMenu {
                                            Button("Show in Rove") {
                                                w.pane.go(url.deletingLastPathComponent(), select: [url])
                                            }
                                            Button("Quick Look") { w.preview.show([url]) }
                                            Button("Copy Path") { w.copyPaths([url]) }
                                            Button("Copy Shell-Quoted Path") { w.copyPaths([url], format: .shell) }
                                            Button("Remove from Shelf") { w.shelf.removeAll { $0.path == url.path } }
                                        }
                                }
                            }.frame(height: 33)
                        }.scrollIndicators(.never).onChange(of: w.shelf.last) { _, url in
                            if let url { reader.scrollTo(url.path, anchor: .trailing) }
                        }
                    }
                    Button("Copy Here") { w.transferShelf(move: false) }
                        .toolHelp(
                            "Copy Here", detail: "Copy to \(w.pane.root.compactPath)", shortcut: Action.copyShelf.hint
                        )
                        .disabled(w.activity != nil)
                    Button("Move Here") { w.transferShelf(move: true) }
                        .toolHelp("Move Here", detail: "Move to \(w.pane.root.compactPath)")
                        .disabled(w.activity != nil)
                    Button("Clear") { w.shelf.removeAll() }.buttonStyle(.plain)
                        .foregroundStyle(Color.muted).toolHelp("Clear Shelf", detail: "Remove all paths from the shelf")
                }
                Tool("chevron.down", "Hide Shelf", shortcut: Action.shelf.hint, size: 11, width: 22) {
                    w.shelfVisible = false
                }
            }.font(.system(size: 12.5)).padding(.horizontal, 14).frame(height: 45)
                .windowSurface(Color.chrome).background(hovering ? Color.chosen : .clear)
                .dropDestination(for: URL.self) { urls, _ in
                    guard urls.contains(where: \.isFileURL) else { return false }
                    w.collect(urls)
                    return true
                } isTargeted: {
                    hovering = $0
                }
        }
    }
}
