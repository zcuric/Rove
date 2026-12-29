import AppKit
import RoveCore
import SwiftUI

private struct RenameRule: Equatable, Sendable {
    var setName = false
    var find = ""
    var replacement = ""
    var prefix = ""
    var suffix = ""
    var numbered = false
    var first = "1"
    var digits = 2

    func proposed(_ item: Entry, index: Int) -> String {
        let ext = item.isDirectory ? "" : item.url.pathExtension
        let stem = ext.isEmpty ? item.name : item.url.deletingPathExtension().lastPathComponent
        var name = stem
        if setName {
            name = replacement
        } else if !find.isEmpty {
            name = stem.replacingOccurrences(of: find, with: replacement)
        }
        var result = prefix + name + suffix
        if numbered, let start = Int(first), (0...999_999_999).contains(start) {
            if !result.isEmpty { result += " " }
            let number = String(start + index)
            result += String(repeating: "0", count: max(0, digits - number.count)) + number
        }
        return result + (ext.isEmpty ? "" : "." + ext)
    }
}

@MainActor
struct DialogView: View {
    let w: Workspace
    let mode: Dialog
    @State private var draft: String
    @State private var rule = RenameRule()
    @State private var problem: String?
    @State private var preparing: Task<Void, Never>?
    @FocusState private var focused: Bool

    init(w: Workspace, mode: Dialog) {
        self.w = w
        self.mode = mode
        let initial: String
        switch mode {
        case .rename: initial = w.dialogSelection.first?.name ?? ""
        case .newFolder, .group: initial = "Untitled Folder"
        case .newFile: initial = "Untitled.txt"
        case .copyTo, .moveTo:
            let other = w.target.path == w.pane.root.path ? w.page.other?.root : nil
            initial = (other ?? w.target).compactPath
        default: initial = ""
        }
        _draft = State(initialValue: initial)
    }

    private var items: [Entry] { w.dialogSelection }
    private var batch: Bool { mode == .rename && items.count > 1 }
    private var transfer: Bool { mode == .moveTo || mode == .copyTo }
    private var countLabel: String { items.count == 1 ? "1 item" : "\(items.count) items" }
    private var title: String {
        if batch { return "Rename \(countLabel)" }
        if mode == .trash { return "Move \(countLabel) to Trash?" }
        return mode.title
    }

    private var heading: (symbol: String, subtitle: String, button: String) {
        switch mode {
        case .newFile: return ("doc.badge.plus", w.target.compactPath, "Create")
        case .newFolder: return ("folder.badge.plus", w.target.compactPath, "Create")
        case .group: return ("folder.badge.plus", "\(countLabel) in \(w.target.compactPath)", "Create Folder")
        case .rename:
            let folder = items.first?.url.deletingLastPathComponent().compactPath ?? ""
            return ("pencil", batch ? "File extensions stay the same." : folder, "Rename")
        case .trash:
            let subject = items.count == 1 ? "this item" : "these items"
            return ("trash", "You can restore \(subject) from Trash.", "Move to Trash")
        case .moveTo, .copyTo:
            let summary = items.count == 1 ? items[0].name : "\(countLabel) selected"
            return (mode == .moveTo ? "folder" : "doc.on.doc", summary, mode == .moveTo ? "Move" : "Copy")
        default: return ("", "", "")
        }
    }

    var body: some View {
        if mode == .tags {
            TagEditor(w: w, items: w.dialogSelection)
        } else if mode == .connect {
            ConnectDialog(w: w)
        } else if mode == .jump || mode == .command {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 13) {
                    Image(systemName: heading.symbol)
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(mode == .trash ? Color.red : Color.tint)
                        .frame(width: 32)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink)
                        Text(heading.subtitle).font(.callout).foregroundStyle(Color.muted)
                            .lineLimit(1).truncationMode(.middle).help(heading.subtitle)
                    }
                }
                Group {
                    if mode == .trash {
                        trashSummary
                    } else if transfer {
                        destinationInput
                    } else if batch {
                        batchInput
                    } else {
                        TextField("Name", text: $draft)
                            .controlSize(.large).focused($focused)
                            .accessibilityLabel("Name")
                    }
                }
                .disabled(preparing != nil)
                .onSubmit { perform() }
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    if preparing != nil { ProgressView().controlSize(.small) }
                    Spacer()
                    Button("Cancel") { w.dialog = nil }.keyboardShortcut(.cancelAction)
                    Button(heading.button, role: mode == .trash ? .destructive : nil) { perform() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canSubmit)
                }
                .controlSize(.large)
            }
            .padding(24)
            .frame(width: batch ? 476 : 444)
            .onChange(of: draft) { problem = nil }
            .onChange(of: rule) { problem = nil }
            .onDisappear { preparing?.cancel() }
            .task { await focusName() }
        }
    }

    private func focusName() async {
        guard mode != .trash else { return }
        focused = true
        await Task.yield()
        guard !batch, !transfer, !Task.isCancelled,
            let editor = w.window?.attachedSheet?.firstResponder as? NSTextView,
            editor.isFieldEditor, editor.string == draft
        else { return }
        let preserve = mode == .newFile || (mode == .rename && items.first?.isDirectory == false)
        let stem = preserve ? (draft as NSString).deletingPathExtension : draft
        editor.setSelectedRange(NSRange(location: 0, length: stem.utf16.count))
    }

    private var trashSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items.prefix(4)) { item in
                HStack(spacing: 8) {
                    Image(nsImage: Icons.icon(item.url, folder: item.isDirectory))
                        .resizable().frame(width: 18, height: 18)
                    Text(item.name).lineLimit(1).truncationMode(.middle).help(item.url.path)
                }
            }
            if items.count > 4 {
                Text("and \(items.count - 4) more").foregroundStyle(Color.muted).font(.callout)
            }
        }
    }

    private var destination: URL {
        let expanded = (draft as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return URL.folder(expanded) }
        return w.target.appendingPathComponent(expanded, isDirectory: true).standardizedFileURL
    }

    private var destinationInput: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Destination folder", text: $draft)
                    .focused($focused).accessibilityLabel("Destination folder")
                Button("Choose…", action: chooseFolder)
            }
            .controlSize(.large)
            if let other = w.page.other?.root {
                Button {
                    draft = other.compactPath
                } label: {
                    HStack(spacing: 7) {
                        Label("Other pane", systemImage: "rectangle.split.2x1")
                            .foregroundStyle(Color.tint)
                        Text(other.compactPath).foregroundStyle(Color.muted)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .font(.callout).padding(.vertical, 4)
                }
                .buttonStyle(Press())
                .help(other.path)
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.directoryURL = destination
        guard let sheet = w.window?.attachedSheet ?? NSApp.keyWindow else { return }
        panel.beginSheetModal(for: sheet) { response in
            if response == .OK, let folder = panel.url { draft = folder.compactPath }
        }
    }

    private var batchInput: some View {
        let selection = items
        return VStack(alignment: .leading, spacing: 12) {
            Picker("Rename method", selection: $rule.setName) {
                Text("Find and replace").tag(false)
                Text("Set name").tag(true)
            }
            .labelsHidden().pickerStyle(.segmented)
            .onChange(of: rule.setName) { _, setName in
                if setName { rule.numbered = true }
                focused = true
            }
            if rule.setName {
                TextField("New name", text: $rule.replacement).focused($focused)
            } else {
                HStack {
                    TextField("Find", text: $rule.find).focused($focused)
                    TextField("Replace with", text: $rule.replacement)
                }
            }
            HStack {
                TextField("Prefix", text: $rule.prefix)
                TextField("Suffix", text: $rule.suffix)
            }
            HStack(spacing: 10) {
                Toggle("Numbering", isOn: $rule.numbered).toggleStyle(.checkbox)
                Spacer()
                Group {
                    Text("Start at").foregroundStyle(Color.muted)
                    TextField("1", text: $rule.first).frame(width: 60).accessibilityLabel("Start at")
                    Picker("Number format", selection: $rule.digits) {
                        Text("1").tag(1)
                        Text("01").tag(2)
                        Text("001").tag(3)
                        Text("0001").tag(4)
                    }.labelsHidden().frame(width: 86)
                }.disabled(!rule.numbered)
            }
            Rule()
            Text("Preview").font(.callout.weight(.semibold)).foregroundStyle(Color.muted)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(selection.indices, id: \.self) { i in
                        let original = selection[i]
                        let proposed = rule.proposed(original, index: i)
                        HStack(spacing: 8) {
                            Text(original.name).foregroundStyle(Color.muted).help(original.url.path)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "arrow.right").font(.caption).foregroundStyle(Color.muted)
                            Text(proposed).foregroundStyle(proposed == original.name ? Color.muted : Color.ink)
                                .help(proposed).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .lineLimit(1).truncationMode(.middle)
                        .frame(height: 27)
                    }
                }.padding(.trailing, 10)
            }
            .frame(height: CGFloat(min(6, selection.count)) * 27)
        }
    }

    private var canSubmit: Bool {
        guard w.activity == nil, preparing == nil else { return false }
        if mode == .trash { return !items.isEmpty }
        if batch {
            return rule.setName || !rule.find.isEmpty || !rule.prefix.isEmpty || !rule.suffix.isEmpty || rule.numbered
        }
        if mode == .rename && draft == items.first?.name { return false }
        return !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func perform() {
        guard canSubmit, w.dialog == mode else { return }
        let name = draft
        let selection = items
        let options = rule
        let target = w.target
        let folder = transfer ? destination : nil
        let mode = mode
        preparing = Task {
            let work = Task.detached(priority: .userInitiated) { () throws -> (FileAction, String) in
                func validate(_ value: String) throws {
                    guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        value != ".", value != "..", !value.contains("/"), !value.contains("\0")
                    else {
                        throw InputIssue("Enter a name without “/”. “.” and “..” are reserved.")
                    }
                }

                switch mode {
                case .newFile, .newFolder, .group:
                    try validate(name)
                    if mode == .newFile { return (.newFile(target, name), "Creating file") }
                    if mode == .group { return (.group(selection.map(\.url), target, name), "Grouping") }
                    return (.newFolder(target, name), "Creating folder")
                case .trash: return (.trash(selection.map(\.url)), "Moving to Trash")
                case .copyTo, .moveTo:
                    guard let folder, folder.directory else { throw InputIssue("Choose an existing folder.") }
                    if mode == .copyTo { return (.copy(selection.map(\.url), folder), "Copying") }
                    if selection.allSatisfy({ $0.url.deletingLastPathComponent().path == folder.path }) {
                        throw InputIssue("Choose a different destination folder.")
                    }
                    return (.move(selection.map(\.url), folder), "Moving")
                case .rename:
                    if selection.count > 1 && options.numbered {
                        guard let start = Int(options.first), (0...999_999_999).contains(start) else {
                            throw InputIssue("Start numbering between 0 and 999999999.")
                        }
                    }
                    var results: [(URL, String)] = []
                    var paths: Set<String> = []
                    var changed = false
                    for (i, item) in selection.enumerated() {
                        try Task.checkCancellation()
                        let proposed = selection.count == 1 ? name : options.proposed(item, index: i)
                        try validate(proposed)
                        let path = item.url.deletingLastPathComponent().appendingPathComponent(
                            proposed, isDirectory: false)
                        guard paths.insert(path.path).inserted else {
                            throw InputIssue(
                                "Two items would be named “\(proposed)”. Add numbering or adjust the names.")
                        }
                        if proposed != item.name { changed = true }
                        results.append((item.url, proposed))
                    }
                    guard changed else { throw InputIssue("No names would change.") }
                    return (.rename(results), "Renaming")
                default: throw CancellationError()
                }
            }
            defer { preparing = nil }
            do {
                let (action, verb) = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                guard !Task.isCancelled, w.dialog == mode else { return }
                w.dialog = nil
                w.run(action, verb)
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }
}

private struct InputIssue: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
