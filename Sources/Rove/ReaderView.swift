import RoveCore
import SwiftUI

struct ReaderView: View {
    let reader: ReadingSession
    private var item: Entry? { reader.item }

    var body: some View {
        ZStack {
            Color.black.opacity(0.26).contentShape(Rectangle()).onTapGesture { reader.close() }
            VStack(spacing: 0) {
                if let item {
                    header(item)
                    Rule()
                    DocumentCanvas(file: item, revision: reader.source.itemPreviewVersion, reader: reader)
                        .id(item.id)
                    Rule()
                    HStack(spacing: 10) {
                        if let index = reader.source.selection.first {
                            Text("\(index + 1) of \(reader.source.rows.count)").monospacedDigit()
                        }
                        Tool("chevron.up", "Previous file", shortcut: "K", size: 12, width: 23) { reader.step(-1) }
                            .disabled(reader.source.selection.first == 0)
                        Tool("chevron.down", "Next file", shortcut: "J", size: 12, width: 23) { reader.step(1) }
                            .disabled(reader.source.selection.first == reader.source.rows.count - 1)
                        if reader.pages > 1 {
                            Divider().frame(height: 15)
                            Tool("chevron.left", "Previous page", shortcut: "←", size: 12, width: 23) {
                                reader.showPage(reader.page - 1, of: reader.pages)
                            }.disabled(reader.page == 1)
                            Text("Page \(reader.page) of \(reader.pages)").monospacedDigit()
                            Tool("chevron.right", "Next page", shortcut: "→", size: 12, width: 23) {
                                reader.showPage(reader.page + 1, of: reader.pages)
                            }.disabled(reader.page == reader.pages)
                        }
                        Spacer()
                        Button {
                            reader.systemPreview()
                        } label: {
                            HStack(spacing: 6) {
                                Text("Quick Look")
                                KeyCap("⌘Y")
                            }
                        }.buttonStyle(.plain)
                    }
                    .font(.system(size: 12)).foregroundStyle(Color.muted).padding(.horizontal, 16).frame(height: 38)
                }
            }
            .frame(maxWidth: 1050, maxHeight: 860)
            .background(Color.chrome, in: RoundedRectangle(cornerRadius: 16))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.line))
            .shadow(color: .black.opacity(0.22), radius: 25, y: 7)
            .padding(.horizontal, 52).padding(.vertical, 40)
        }
        .onChange(of: item?.id) { _, next in
            if next == nil { reader.close() } else { reader.syncSelection() }
        }
    }

    private func header(_ item: Entry) -> some View {
        HStack(spacing: 9) {
            Tool("xmark", "Close preview", shortcut: "Space", size: 12, width: 23) { reader.close() }
            FileArtwork(item).frame(width: 19, height: 19)
            Text(item.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            if !item.needsTotal {
                Text(fileSize(item.size)).font(.system(size: 12)).foregroundStyle(Color.muted)
            }
            Spacer()
            if let format = DocumentFormat(item), format != .pdf {
                if format == .markdown {
                    MarkdownPicker(prefs: .shared)
                        .labelsHidden().controlSize(.small).fixedSize()
                        .toolHelp("Markdown previews", detail: "Switch between formatted Markdown and source")
                }
                Tool("textformat.size.smaller", "Smaller text", shortcut: "⌘−", size: 14, width: 24) {
                    reader.changeSize(-1)
                }
                Tool("textformat.size.larger", "Larger text", shortcut: "⌘+", size: 14, width: 24) {
                    reader.changeSize(1)
                }
                Tool("magnifyingglass", "Find in preview", shortcut: "⌘F", size: 14, width: 26) { reader.find() }
            }
            Tool("arrow.up.right.square", "Open file", size: 15, width: 26) {
                reader.close()
                reader.source.owner?.open(item)
            }
        }.padding(.horizontal, 14).frame(height: 46)
    }
}

struct MarkdownPicker: View {
    @Bindable var prefs: Preferences

    var body: some View {
        Picker("Markdown previews", selection: $prefs.formatMarkdown) {
            Text("Formatted").tag(true)
            Text("Source").tag(false)
        }.pickerStyle(.segmented)
    }
}

/// A changed selection invalidates the displayed snapshot before any async
/// work starts. A cancelled request can never replace a newer document.
struct DocumentCanvas: View {
    let file: Entry
    var revision = 0
    var reader: ReadingSession?
    @State private var displayed: (request: Request, result: DocumentSnapshot?)?
    @State private var photo: (item: Entry, image: NSImage)?
    private struct Request: Equatable {
        let file: Entry
        let revision: Int
        let page: Int
    }
    private var request: Request { Request(file: file, revision: revision, page: reader?.page ?? 1) }

    var body: some View {
        let current = request
        let loaded = displayed?.request == current
        return Group {
            if loaded, let result = displayed?.result {
                switch result.content {
                case .text(let copy):
                    if copy.text.isEmpty {
                        Text("Empty file").foregroundStyle(Color.muted)
                    } else {
                        let formatted = DocumentFormat(file) == .markdown && Preferences.shared.formatMarkdown
                        VStack(spacing: 0) {
                            PreviewText(snapshot: result, reader: reader, formatted: formatted)
                            if formatted && copy.markdown == nil {
                                Rule()
                                Text("Formatting unavailable. Showing Markdown source.").font(.callout)
                                    .foregroundStyle(Color.muted).padding(.vertical, 6)
                            }
                            if copy.truncated {
                                Rule()
                                Text("Showing the beginning of this file").font(.callout)
                                    .foregroundStyle(Color.muted).padding(.vertical, 6)
                            }
                        }
                    }
                case .page(let bitmap, _, _):
                    Image(decorative: bitmap, scale: 1).resizable().interpolation(.high).scaledToFit()
                        .shadow(color: .black.opacity(0.14), radius: 5, y: 2).padding(10)
                }
            } else if photo?.item == file, let image = photo?.image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit().padding(12)
            } else if loaded {
                VStack(spacing: 12) {
                    FileArtwork(file).scaledToFit().frame(width: 88, height: 88)
                    Text(file.dataless ? "Stored in the cloud" : file.kind).foregroundStyle(Color.muted)
                    if let reader {
                        Button("Show in Quick Look") { reader.systemPreview() }
                    }
                }
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.canvas)
        .task(id: current) {
            let page = current.page
            if reader == nil { try? await Task.sleep(for: .milliseconds(24)) }
            guard !Task.isCancelled else { return }
            if DocumentFormat(file) != nil {
                let result = await DocumentReader.load(file, page: page, pixels: reader == nil ? 960 : 2048)
                guard !Task.isCancelled else { return }
                if case .page(_, let number, let count) = result?.content {
                    reader?.showPage(number, of: count)
                }
                displayed = (current, result)
            } else {
                if Icons.isImage(file), let image = await Icons.thumbnail(file, size: reader == nil ? 400 : 1024),
                    !Task.isCancelled
                {
                    photo = (file, image)
                }
                guard !Task.isCancelled else { return }
                displayed = (current, nil)
            }
        }
    }
}
