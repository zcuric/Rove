import RoveCore
import SwiftUI

/// Created only when the Quick Open preview button is enabled.
struct PickerPreview: View {
    let pane: Pane
    let entry: Entry?

    var body: some View {
        HStack(spacing: 0) {
            Rule(vertical: true)
            if let entry {
                VStack(spacing: 0) {
                    if entry.isDirectory, !entry.isLink, !entry.dataless {
                        FolderContents(pane: pane, entry: entry).id(entry.id)
                    } else {
                        DocumentCanvas(file: entry, revision: pane.itemPreviewVersion)
                    }
                    Rule()
                    HStack(spacing: 10) {
                        Text(entry.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        if !entry.needsTotal {
                            Text(fileSize(entry.size)).foregroundStyle(Color.muted).fixedSize()
                        }
                    }
                    .font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 32)
                }
            } else {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.title2).foregroundStyle(Color.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("No preview")
            }
        }
        .background(Color.canvas)
        .foregroundStyle(Color.ink)
    }

    private struct FolderContents: View {
        let pane: Pane
        let entry: Entry
        @State private var content: FolderPreview?
        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                if let content {
                    Text("\(content.count.formatted()) \(content.count == 1 ? "item" : "items")")
                        .foregroundStyle(Color.muted)
                    ForEach(content.sample.prefix(8)) { child in
                        HStack(spacing: 9) {
                            Image(nsImage: Icons.icon(child.url, folder: child.isDirectory))
                                .resizable().frame(width: 19, height: 19)
                            Text(child.name).lineLimit(1).truncationMode(.middle)
                        }
                    }
                }
            }
            .font(.system(size: 13)).padding(16).frame(
                maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading
            )
            .task(id: pane.hidden) {
                content = nil
                try? await Task.sleep(for: .milliseconds(38))
                guard !Task.isCancelled, let history = pane.owner?.library.history else { return }
                let loaded = await history.preview(entry, pane: pane)
                if !Task.isCancelled { content = loaded }
            }
        }
    }
}
