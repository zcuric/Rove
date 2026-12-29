import AppKit
import RoveCore
import SwiftUI

extension Workspace {
    func openFromClick(_ item: Entry, modifiers: NSEvent.ModifierFlags) {
        if item.isDirectory && modifiers.contains(.command) {
            newTab(item.url)
        } else if item.isDirectory && modifiers.contains(.option) {
            newWindow(item.url)
        } else {
            open(item)
        }
    }
    func createSmartFolder() {
        newTab(pane.root)
        flash("Search this folder, then press ⌘S to pin the search")
        DispatchQueue.main.async { [weak self] in self?.searchField?.begin() }
    }

    var ejectTarget: URL? {
        let selection = pane.selection
        var path = pane.root.path
        if selection.count == 1, let index = selection.first, pane.rows.indices.contains(index) {
            path = pane.rows[index].id
        }
        guard path.hasPrefix("/Volumes/"), let name = path.dropFirst(9).split(separator: "/").first else { return nil }
        return URL.folder("/Volumes/" + name)
    }
    func eject(_ url: URL) {
        guard let window, activity == nil, url.deletingLastPathComponent().path == "/Volumes" else { return }
        let prompt = NSAlert()
        prompt.messageText = "Eject “\(url.displayName)”?"
        prompt.informativeText = "Close any files and finish copying before ejecting the volume."
        prompt.addButton(withTitle: "Eject")
        prompt.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        prompt.beginSheetModal(for: window) { [weak self] answer in
            guard let self, answer == .alertFirstButtonReturn else { return }
            self.activity = "Ejecting \(url.displayName)…"
            Task {
                defer { self.activity = nil }
                do {
                    try await Task.detached(priority: .userInitiated) {
                        let volume = try url.resourceValues(forKeys: [
                            .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsLocalKey,
                            .isVolumeKey, .isSymbolicLinkKey,
                        ])
                        guard volume.isVolume == true, volume.isSymbolicLink != true,
                            volume.volumeIsEjectable == true || volume.volumeIsRemovable == true
                                || volume.volumeIsLocal == false
                        else {
                            throw CocoaError(.featureUnsupported)
                        }
                        try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                    }.value
                    if self.pane.root.path == url.path || self.pane.root.path.hasPrefix(url.path + "/") {
                        self.pane.go(.folder("/Volumes"))
                    }
                    self.flash("Ejected \(url.displayName)")
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    func openCloudDrive() {
        let cloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        if cloud.directory { pane.go(cloud) } else { openFinderLocation("iCloud Drive") }
    }

    /// The system owns these virtual locations. Find the installed helper
    /// inside Finder rather than attempting to synthesize its contents.
    func openFinderLocation(_ name: String) {
        guard
            let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.finder")?
                .appendingPathComponent("Contents/Applications", isDirectory: true)
                .appendingPathComponent(name + ".app", isDirectory: true), app.directory
        else {
            error = "This version of Finder doesn’t provide a \(name) window."
            return
        }
        NSWorkspace.shared.openApplication(at: app, configuration: .init()) { [weak self] _, error in
            if let error { Task { @MainActor in self?.error = error.localizedDescription } }
        }
    }

    func shareItems() {
        guard let anchor = pane.listView, !pane.selection.isEmpty else { return }
        let picker = NSSharingServicePicker(items: pane.selected.map(\.url))
        let visible = anchor.visibleRect
        var rect = NSRect(x: visible.midX, y: visible.midY, width: 1, height: 1)
        if let table = anchor as? NSTableView, let row = pane.selection.first, row < table.numberOfRows {
            let frame = table.rect(ofRow: row).intersection(visible)
            if !frame.isEmpty { rect = frame }
        }
        picker.show(relativeTo: rect, of: anchor, preferredEdge: .maxY)
    }

    func showOriginal() {
        guard let entry = pane.firstSelected else { return }
        let source = pane
        Task {
            do {
                let target = try await Task.detached(priority: .userInitiated) {
                    if entry.isLink { return entry.url.resolvingSymlinksInPath() }
                    return try URL(resolvingAliasFileAt: entry.url, options: [.withoutUI, .withoutMounting])
                }.value
                guard pane === source else { return }
                if target.path == entry.id {
                    flash("Select a Finder alias or symbolic link")
                } else {
                    source.go(target.deletingLastPathComponent(), select: [target])
                }
            } catch {
                self.error = "Couldn’t locate the original for “\(entry.name)”. \(error.localizedDescription)"
            }
        }
    }

    func showInfo() {
        let selected = pane.selected
        InfoController.show(self, urls: selected.isEmpty ? [pane.root] : selected.map(\.url))
    }
}

struct ConnectDialog: View {
    let w: Workspace
    @State private var address = ""
    @FocusState private var focus: Bool
    static func server(_ input: String) -> URL? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = trimmed.contains("://") ? trimmed : "smb://" + trimmed
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
            ["smb", "afp", "nfs", "ftp", "cifs"].contains(scheme),
            let host = parts.host, !host.isEmpty, parts.password == nil, parts.fragment == nil,
            parts.query == nil
        else { return nil }
        return parts.url
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label("Connect to Server", systemImage: "network").font(.title3.bold())
            TextField("smb://server/share", text: $address).focused($focus).controlSize(.large)
            Text(
                "Enter a server name or an SMB, AFP, NFS, or FTP address. macOS handles sign-in. Mounted drives appear in Locations."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { w.dialog = nil }.keyboardShortcut(.cancelAction)
                Button("Connect") {
                    guard let url = Self.server(address) else { return }
                    w.dialog = nil
                    if !NSWorkspace.shared.open(url) { w.error = "Couldn’t open this server address." }
                }.keyboardShortcut(.defaultAction).disabled(Self.server(address) == nil)
            }
        }.frame(width: 425).padding(22).onAppear { focus = true }
    }
}

struct TagEditor: View {
    let w: Workspace
    let items: [Entry]
    @State private var draft = ""
    @State private var existing = [String: Int]()
    @State private var removals = Set<String>()
    @State private var loading = true
    @State private var failure: String?
    @FocusState private var focus: Bool
    private var additions: [String] {
        draft.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label("Edit Finder Tags", systemImage: "tag").font(.title3.bold())
            Text(items.count == 1 ? items[0].name : "\(items.count) selected items")
                .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
            TextField("Add tags, separated by commas", text: $draft).controlSize(.large).focused($focus)
            if loading { ProgressView().controlSize(.small) }
            if let failure { Text(failure).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            if !existing.isEmpty {
                Text("Existing tags").font(.headline)
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(existing.keys.sorted(), id: \.self) { tag in
                            let removed = removals.contains(tag)
                            HStack {
                                Image(systemName: "tag").foregroundStyle(.secondary)
                                Text(tag).strikethrough(removed)
                                if items.count > 1 { Text("\(existing[tag] ?? 0) items").foregroundStyle(.secondary) }
                                Spacer()
                                Button(removed ? "Keep" : "Remove") {
                                    if removed { removals.remove(tag) } else { removals.insert(tag) }
                                }.buttonStyle(.borderless)
                            }.frame(height: 25)
                        }
                    }
                }.frame(height: min(174, CGFloat(existing.count) * 29))
            }
            HStack {
                Spacer()
                Button("Cancel") { w.dialog = nil }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    let change = FileAction.tags(items.map(\.url), adding: additions, removing: Array(removals))
                    w.dialog = nil
                    w.run(change, "Updating tags")
                }.keyboardShortcut(.defaultAction).disabled(
                    loading || failure != nil || (removals.isEmpty && additions.isEmpty))
            }
        }.frame(width: 410).padding(22)
            .task {
                focus = true
                let lookup = Task.detached(priority: .userInitiated) { [items] in
                    var result = [String: Int]()
                    for entry in items {
                        try Task.checkCancellation()
                        let values = try entry.url.resourceValues(forKeys: [.tagNamesKey])
                        for tag in values.tagNames ?? [] { result[tag, default: 0] += 1 }
                    }
                    return result
                }
                do {
                    existing = try await withTaskCancellationHandler(
                        operation: { try await lookup.value },
                        onCancel: { lookup.cancel() })
                } catch { failure = error.localizedDescription }
                loading = false
            }
    }
}

@MainActor private final class InfoController: NSWindowController, NSWindowDelegate {
    private static var openPanels = [ObjectIdentifier: InfoController]()
    static func show(_ w: Workspace, urls: [URL]) {
        guard let first = urls.first else { return }
        let name = urls.count == 1 ? first.displayName : "\(urls.count) Items"
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 490),
            styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = name + " Info"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.minSize = NSSize(width: 320, height: 350)
        if urls.count == 1 { window.representedURL = first }
        let content = NSHostingView(rootView: ItemInformation(w: w, urls: urls, title: name))
        content.sizingOptions = []
        window.contentView = content
        let controller = InfoController(window: window)
        window.delegate = controller
        if let owner = w.window, let visible = owner.screen?.visibleFrame {
            let origin = NSPoint(x: min(owner.frame.maxX - 330, visible.maxX - 380), y: owner.frame.maxY - 38)
            let offset = CGFloat(openPanels.count % 8) * 19
            window.setFrameTopLeftPoint(NSPoint(x: origin.x - offset, y: origin.y - offset))
        } else {
            window.center()
        }
        openPanels[ObjectIdentifier(window)] = controller
        controller.showWindow(nil)
    }
    func windowWillClose(_ notification: Notification) {
        if let window { Self.openPanels[ObjectIdentifier(window)] = nil }
    }
}

private struct ItemFacts: Sendable {
    let fields: [(String, String)]
    let folders: [URL]
    let direct: Int64
    let skipped: Int
    static func inspect(_ urls: [URL]) throws -> ItemFacts {
        var fields = [(String, String)]()
        var folders = [URL]()
        var direct: Int64 = 0
        var skipped = 0
        for url in urls {
            try Task.checkCancellation()
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                let type = attributes[.type] as? FileAttributeType
                if type == .typeDirectory {
                    folders.append(url)
                } else {
                    direct += (attributes[.size] as? NSNumber)?.int64Value ?? 0
                }
                guard urls.count == 1 else { continue }
                let values = try url.resourceValues(forKeys: [
                    .localizedTypeDescriptionKey, .tagNamesKey, .addedToDirectoryDateKey,
                    .contentAccessDateKey, .fileAllocatedSizeKey, .isHiddenKey,
                    .isUserImmutableKey, .isAliasFileKey,
                ])
                fields.append(("Kind", values.localizedTypeDescription ?? (folders.isEmpty ? "File" : "Folder")))
                if type == .typeSymbolicLink {
                    fields.append(("Original", url.resolvingSymlinksInPath().path))
                } else if values.isAliasFile == true,
                    let original = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])
                {
                    fields.append(("Original", original.path))
                }
                if let allocated = values.fileAllocatedSize, folders.isEmpty {
                    fields.append(("On disk", "\(allocated.formatted()) bytes"))
                }
                let dates: [(String, Date?)] = [
                    ("Created", attributes[.creationDate] as? Date),
                    ("Modified", attributes[.modificationDate] as? Date),
                    ("Added", values.addedToDirectoryDate), ("Last opened", values.contentAccessDate),
                ]
                for (title, date) in dates {
                    if let date { fields.append((title, date.formatted(date: .abbreviated, time: .standard))) }
                }
                if let tags = values.tagNames, !tags.isEmpty { fields.append(("Tags", tags.joined(separator: ", "))) }
                if values.isHidden == true { fields.append(("Hidden", "Yes")) }
                if values.isUserImmutable == true { fields.append(("Locked", "Yes")) }
                if let owner = attributes[.ownerAccountName] as? String { fields.append(("Owner", owner)) }
                if let group = attributes[.groupOwnerAccountName] as? String { fields.append(("Group", group)) }
                if let permissions = attributes[.posixPermissions] as? NSNumber {
                    fields.append(("Permissions", String(format: "%04o", permissions.intValue)))
                }
            } catch {
                if urls.count == 1 { throw error }
                skipped += 1
            }
        }
        return ItemFacts(fields: fields, folders: folders, direct: direct, skipped: skipped)
    }
}

private struct ItemInformation: View {
    let w: Workspace
    let urls: [URL]
    let title: String
    @State private var facts: ItemFacts?
    @State private var failure: String?
    @State private var revision = 0
    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(nsImage: Icons.icon(urls[0], folder: facts?.folders.first == urls[0]))
                        .resizable().scaledToFit().frame(width: 46, height: 46)
                    Text(title).font(.title3.bold()).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                    Spacer()
                    Button {
                        w.copyPaths(urls)
                    } label: {
                        Image(systemName: "link")
                    }.help("Copy Path")
                    Button {
                        revision &+= 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }.help("Refresh")
                }
                if urls.count == 1 {
                    Text(urls[0].path).font(.callout).textSelection(.enabled).foregroundStyle(.secondary)
                }
            }
            if let facts {
                Section("General") {
                    if facts.folders.isEmpty || urls.count > 1 {
                        LabeledContent(facts.folders.isEmpty ? "Size" : "In files") {
                            Text("\(fileSize(facts.direct)) · \(facts.direct.formatted()) bytes").textSelection(
                                .enabled)
                        }
                    }
                    if urls.count > 1 {
                        LabeledContent("Folders", value: String(facts.folders.count))
                        if facts.skipped > 0 {
                            Text("\(facts.skipped) items couldn’t be read.").foregroundStyle(.secondary)
                        }
                    }
                    if urls.count == 1, let directory = facts.folders.first {
                        FolderSizeField(url: directory, directBytes: 0, cache: w.sizes)
                    }
                    ForEach(facts.fields.indices, id: \.self) { i in
                        LabeledContent(facts.fields[i].0) { Text(facts.fields[i].1).textSelection(.enabled) }
                    }
                }
                if !facts.folders.isEmpty && urls.count > 1 {
                    Section("Folder sizes") {
                        ForEach(facts.folders.prefix(30), id: \.path) { url in
                            VStack(alignment: .leading) {
                                Text(url.displayName).lineLimit(1)
                                FolderSizeField(url: url, directBytes: 0, cache: w.sizes)
                            }
                        }
                        if facts.folders.count > 30 { Text("Showing the first 30 folders").foregroundStyle(.secondary) }
                    }
                }
            } else if let failure {
                Text(failure).foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }.formStyle(.grouped)
            .task(id: revision) {
                let work = Task.detached(priority: .userInitiated) { [urls] in try ItemFacts.inspect(urls) }
                do {
                    let value = try await withTaskCancellationHandler(
                        operation: { try await work.value },
                        onCancel: { work.cancel() })
                    if !Task.isCancelled { facts = value }
                } catch { failure = error.localizedDescription }
            }
    }
}
