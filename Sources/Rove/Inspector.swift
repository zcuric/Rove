import RoveCore
import SwiftUI

struct Inspector: View {
    let w: Workspace
    var p: Pane { w.pane }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Inspector").font(.system(size: 13, weight: .semibold))
                Spacer()
                Tool("eye", "Quick Look", shortcut: Action.preview.hint, size: 14, width: 25) {
                    w.quickLook()
                }
                Tool("link", "Copy Path", shortcut: Action.copyPath.hint, size: 14, width: 25) { w.perform(.copyPath) }
            }.padding(.horizontal, 17).frame(height: 46)
            Rule()
            ScrollView {
                if p.selectedRows.count > 1 {
                    multiple()
                } else {
                    let one = p.selectedRows.first.flatMap { p.rows.indices.contains($0) ? p.rows[$0] : nil }
                    let url = one?.url ?? p.root
                    Details(w: w, url: url, entry: one)
                }
            }
        }.windowSurface(Color.chrome)
    }
    func multiple() -> some View {
        let sample = p.selectedRows.prefix(3).compactMap { p.rows.indices.contains($0) ? p.rows[$0] : nil }
        return VStack(spacing: 12) {
            ZStack {
                ForEach(Array(sample.enumerated()), id: \.offset) { i, item in
                    FileArtwork(item).scaledToFit().frame(width: 96, height: 96)
                        .rotationEffect(.degrees(Double(i - 1) * 12)).offset(x: CGFloat(i - 1) * 24)
                }
            }.frame(height: 135).padding(.top, 16)
            Text("\(p.selectedRows.count) selected").font(.title3.bold())
            SelectionSizeField(pane: p, cache: w.sizes)
            Rule().padding(.vertical, 9)
            ForEach([Action.group, .rename, .copyTo, .moveTo, .trash], id: \.self) { action in
                Button {
                    w.perform(action)
                } label: {
                    Label(w.label(action), systemImage: action.symbol)
                        .padding(.horizontal, 8).frame(maxWidth: .infinity, alignment: .leading).frame(height: 27)
                }.buttonStyle(Press())
            }
        }.padding(.horizontal, 20)
    }
}

/// Keep the inspector view alive while the selected result changes. A single
/// snapshot prevents any of the previous item's details leaking into a new row.
struct InspectorPreview {
    struct Subject: Equatable {
        let url: URL
        let item: Entry?
        let hidden: Bool
        let stage: Bool
    }

    let subject: Subject
    var thumbnail: NSImage?
    var children: FolderPreview?
    var createdAt: Date?
    var modifiedAt: Date?
    var excerpt: ReadableText?
    var tags = [String]()

    func matching(_ current: Subject) -> Self? {
        subject == current ? self : nil
    }
}

private struct Details: View {
    let w: Workspace
    let url: URL
    let entry: Entry?
    @State private var loaded: InspectorPreview?

    private var subject: InspectorPreview.Subject {
        .init(url: url, item: entry, hidden: w.pane.hidden, stage: hasStage)
    }
    private var preview: InspectorPreview? { loaded?.matching(subject) }
    private var children: FolderPreview? { preview?.children }
    private var hasStage: Bool {
        guard entry != nil, !folder else { return false }
        return w.pane.displayMode == .gallery || w.pane.displayMode == .columns
    }
    private var folder: Bool { entry?.isDirectory ?? true }
    private var photo: Bool { entry.map(Icons.isImage) ?? false }
    private var cached: NSImage? {
        guard let entry, photo else { return nil }
        return Icons.cachedThumbnail(entry, size: 256)
    }
    private var kind: String { entry?.kind ?? "Folder" }
    private var listing: Bool { entry == nil && !w.pane.searching }
    private var shown: [Entry]? { listing ? w.pane.topLevelRows : children?.sample }
    private var itemCount: Int? { listing ? w.pane.topLevelRows.count : children?.count }
    private var directBytes: Int64 { listing ? w.pane.inventory.directBytes : children?.directBytes ?? 0 }
    var body: some View {
        let preview = self.preview
        let thumbnail = preview?.thumbnail
        let tags = preview?.tags ?? []
        VStack(spacing: 0) {
            if !hasStage {
                Button {
                    w.quickLook()
                } label: {
                    if let excerpt = preview?.excerpt {
                        snippet(excerpt).multilineTextAlignment(.leading)
                            .lineLimit(13).padding(10).frame(
                                maxWidth: .infinity, minHeight: 140, maxHeight: 175, alignment: .topLeading
                            )
                            .clipped().background(Color.canvas, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.line)).padding(.top, 20)
                    } else {
                        FileArtwork(
                            url, folder: folder, detailed: !photo, modified: entry?.modified ?? preview?.modifiedAt,
                            local: entry.map { !$0.dataless } ?? (preview?.modifiedAt != nil),
                            thumbnail: thumbnail ?? cached
                        )
                        .scaledToFit()
                        .frame(maxWidth: .infinity).frame(height: photo || thumbnail != nil ? 171 : 144)
                        .padding(.top, 20).shadow(color: .black.opacity(0.12), radius: 5, y: 4)
                    }
                }.buttonStyle(.plain).help("Quick Look")
            }
            Text(url.displayName).font(.system(size: 16, weight: .semibold)).lineLimit(3)
                .multilineTextAlignment(.center).textSelection(.enabled).padding(.top, 13)
            Text(subtitle).font(.system(size: 12.5)).foregroundStyle(Color.muted).padding(.top, 5)
            Rule().padding(.vertical, 22)
            heading("Information")
            VStack(spacing: 12) {
                field("Kind", kind)
                if folder || entry?.isPackage == true {
                    // The meter and explicit Calculate permission belong to
                    // this folder, even when both panes display folders.
                    FolderSizeField(url: url, directBytes: directBytes, cache: w.sizes).id(url)
                }
                if let entry, !entry.needsTotal { field("Size", fileSize(entry.size)) }
                if photo, let entry, let dimensions = Icons.originalSize(entry) {
                    field("Dimensions", "\(Int(dimensions.width)) × \(Int(dimensions.height))")
                }
                if let created = entry?.created ?? preview?.createdAt { field("Created", Dates.string(created)) }
                if let modified = entry?.modified ?? preview?.modifiedAt { field("Modified", Dates.string(modified)) }
                if hasStage, let entry {
                    if let accessed = entry.accessed { field("Last opened", Dates.string(accessed)) }
                    if let added = entry.added { field("Added", Dates.string(added)) }
                    if let mode = entry.permissions { field("Permissions", String(format: "%04o", Int(mode))) }
                }
                if url.path != "/" {
                    HStack(alignment: .top, spacing: 9) {
                        Text("Where").foregroundStyle(Color.muted)
                        Spacer(minLength: 0)
                        let parent = url.deletingLastPathComponent()
                        Button(parent.path == "/" ? driveName : parent.compactPath) { w.pane.go(parent) }
                            .buttonStyle(.plain).foregroundStyle(Color.tint).lineLimit(2)
                            .truncationMode(.middle).multilineTextAlignment(.trailing).help(parent.path)
                    }
                }
            }.font(.system(size: 12.5)).padding(.top, 16)
            if entry != nil {
                HStack(spacing: 5) {
                    Tool("tag", "Edit Finder Tags", shortcut: Action.tags.hint, size: 12, width: 21) {
                        w.present(.tags)
                    }
                    if tags.isEmpty {
                        Button("Add Tags…") { w.present(.tags) }.buttonStyle(.plain).foregroundStyle(Color.muted)
                    } else {
                        ForEach(tags.prefix(2), id: \.self) { tag in
                            Button {
                                w.findTag(tag)
                            } label: {
                                HStack(spacing: 4) {
                                    if let color = SystemTags.shared.colors[FinderTag.key(tag)] {
                                        Circle().fill(Color(nsColor: color)).frame(width: 8, height: 8)
                                    }
                                    Text(tag)
                                }
                            }
                            .buttonStyle(.plain).lineLimit(1).padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Color.hover, in: Capsule())
                            .help("Search here for \(tag)")
                            .contextMenu { FavoriteTagButton(tag: tag, prefs: w.preferences) }
                        }
                        if tags.count > 2 { Text("+\(tags.count - 2)").foregroundStyle(Color.muted) }
                    }
                    Spacer(minLength: 0)
                    Tool("info.circle", "Get Info", shortcut: Action.info.hint, size: 13, width: 20) { w.showInfo() }
                    Tool("square.and.arrow.up", "Share", size: 13, width: 20) { w.shareItems() }
                }.font(.system(size: 12)).padding(.top, 12)
            }
            if folder, let shown, !shown.isEmpty {
                Rule().padding(.vertical, 22)
                HStack {
                    heading("Contents")
                    if entry != nil {
                        Button("Open") { w.pane.go(url) }.buttonStyle(.plain).foregroundStyle(Color.tint).font(.callout)
                    }
                }.padding(.bottom, 9)
                ForEach(shown.prefix(8)) { child in
                    Button {
                        w.open(child)
                    } label: {
                        HStack(spacing: 8) {
                            FileArtwork(child).frame(
                                width: 20, height: 20)
                            Text(child.name).font(.system(size: 12.5)).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                            if child.isDirectory {
                                Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(Color.muted)
                            }
                        }.frame(height: 29).padding(.horizontal, 4)
                    }.buttonStyle(Press())
                }
                if let itemCount, itemCount > 8 {
                    Text("\(itemCount - 8) more").font(.callout).foregroundStyle(Color.muted)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8).padding(.leading, 4)
                }
            } else if !folder {
                Rule().padding(.vertical, 20)
                if photo {
                    Button {
                        w.showPhotos(autoplay: true)
                    } label: {
                        Label("Slideshow", systemImage: "play.rectangle").frame(maxWidth: .infinity)
                    }.controlSize(.large).padding(.bottom, 8)
                }
                Button {
                    if let entry { w.open(entry) }
                } label: {
                    Label("Open", systemImage: "arrow.up.forward.square").frame(maxWidth: .infinity)
                }.controlSize(.large)
            }
        }.padding(.horizontal, 19).padding(.bottom, 20)
            .task(
                id: LoadKey(subject: subject, pane: w.pane.id, revision: entry == nil ? 0 : w.pane.itemPreviewVersion)
            ) {
                await load()
            }
    }

    private struct LoadKey: Equatable {
        let subject: InspectorPreview.Subject
        let pane: UUID
        let revision: Int
    }
    private var subtitle: String {
        if let n = itemCount, folder { return "Folder  ·  \(n) " + (n == 1 ? "item" : "items") }
        if let entry, !entry.needsTotal { return kind + "  ·  " + fileSize(entry.size) }
        return kind
    }
    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func field(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Text(title).foregroundStyle(Color.muted)
            Spacer(minLength: 0)
            Text(value).lineLimit(2).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }

    private func snippet(_ excerpt: ReadableText) -> Text {
        if w.preferences.formatMarkdown, let markdown = excerpt.markdown {
            return Text(AttributedString(markdown.attributedString(size: 10.5)))
        }
        return Text(verbatim: excerpt.text).font(.system(size: 10, design: .monospaced))
    }

    private func load() async {
        guard !Task.isCancelled, entry?.dataless != true else { return }
        var next = preview ?? InspectorPreview(subject: subject)
        let showChildren = folder && entry != nil
        let pane = w.pane
        let url = url
        // A fast burst changes the automatic selection several times. Leave
        // the name and metadata live, and avoid reading a succession of
        // transient documents. Photos and explicit navigation stay immediate.
        if entry != nil, !folder, !photo, !hasStage, pane.searching,
            let deadline = w.searchField?.previewAfter, deadline > .now
        {
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled else { return }
        }
        if let entry, photo && !hasStage {
            let image = await Icons.thumbnail(entry, size: 256)
            guard !Task.isCancelled else { return }
            next.thumbnail = image
            loaded = next
        }
        let staged = hasStage
        let loadTags = entry != nil
        let entry = entry
        let work = Task.detached(priority: .utility) {
            if showChildren { try? await Task.sleep(for: .milliseconds(18)) }
            try Task.checkCancellation()
            var keys: Set<URLResourceKey> = [.creationDateKey, .contentModificationDateKey]
            if loadTags { keys.insert(.tagNamesKey) }
            let resource = try? url.resourceValues(forKeys: keys)
            var excerpt: ReadableText?
            if let entry, !showChildren, !staged {
                excerpt = await DocumentReader.excerpt(entry)
            }
            return (resource?.creationDate, resource?.contentModificationDate, excerpt, resource?.tagNames ?? [])
        }
        let result = await withTaskCancellationHandler {
            try? await work.value
        } onCancel: {
            work.cancel()
        }
        guard !Task.isCancelled, let result else { return }
        (next.createdAt, next.modifiedAt, next.excerpt, next.tags) = result
        loaded = next
        if showChildren, let entry {
            let preview = await w.library.history.preview(entry, pane: pane)
            guard !Task.isCancelled else { return }
            next.children = preview
            loaded = next
        }
        if hasStage { return }
        // If a bounded text read declined a Markdown file, keep its icon.
        // Asking a thumbnail provider could fetch the whole document.
        if let entry, !folder, !photo, next.excerpt == nil, DocumentFormat(entry) != .markdown {
            next.thumbnail = await Icons.thumbnail(entry, size: 256)
            guard !Task.isCancelled else { return }
            loaded = next
        }
        if photo, let i = w.pane.selection.first {
            let rows = w.pane.rows
            let adjacent = [1, -1, 2, -2].compactMap { rows.indices.contains(i + $0) ? rows[i + $0] : nil }
            await Icons.preheat(adjacent, size: 256)
        }
    }
}
