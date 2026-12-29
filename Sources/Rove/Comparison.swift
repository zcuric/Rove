import RoveCore
import SwiftUI

/// A fast, non-recursive comparison of the two listings. Same-named folders
/// are peers, not assertions about their contents. Files use size and mtime.
struct PaneComparison: Sendable {
    enum Difference: String, CaseIterable {
        case unique = "Only here"
        case newer = "Newer"
        case changed = "Different"
    }

    struct Side: Sendable {
        var unique = IndexSet()
        var newer = IndexSet()
        var changed = IndexSet()
        func rows(_ type: Difference) -> IndexSet {
            switch type {
            case .unique: return unique
            case .newer: return newer
            case .changed: return changed
            }
        }
    }
    var left = Side()
    var right = Side()
    init(_ a: [Entry], _ b: [Entry], leftDepths: [UInt16] = [], rightDepths: [UInt16] = []) {
        var lookup = [String: Int](minimumCapacity: b.count)
        for i in b.indices where rightDepths.isEmpty || rightDepths[i] == 0 { lookup[b[i].name] = i }
        var matched = IndexSet()
        for i in a.indices where leftDepths.isEmpty || leftDepths[i] == 0 {
            if i & 0x1fff == 0, Task.isCancelled { return }
            let f = a[i]
            guard let j = lookup[f.name] else {
                left.unique.insert(i)
                continue
            }
            matched.insert(j)
            let g = b[j]
            if f.isDirectory && g.isDirectory { continue }
            if f.isDirectory != g.isDirectory || f.isLink != g.isLink || f.size != g.size || f.modified != g.modified {
                left.changed.insert(i)
                right.changed.insert(j)
                if !f.isDirectory && !g.isDirectory {
                    if f.modified > g.modified { left.newer.insert(i) }
                    if g.modified > f.modified { right.newer.insert(j) }
                }
            }
        }
        right.unique = IndexSet(integersIn: b.indices).subtracting(matched)
        if !rightDepths.isEmpty {
            for j in rightDepths.indices where rightDepths[j] > 0 { right.unique.remove(j) }
        }
    }
}

struct ComparisonBar: View {
    let w: Workspace
    let right: Pane
    private var page: Page { w.page }
    @State private var comparison: PaneComparison?
    @State private var ready = ""
    var body: some View {
        let left = page.left
        let key = "\(left.id)-\(left.revision)-\(right.id)-\(right.revision)"
        let active = w.pane
        let isFirst = active === left
        let side = isFirst ? comparison?.left : comparison?.right
        let searching = left.searching || right.searching
        HStack(spacing: 11) {
            Image(systemName: "arrow.left.arrow.right.square").foregroundStyle(Color.tint)
            if searching || left.error != nil || right.error != nil {
                Text("Open two folders and clear searches to compare.")
                    .foregroundStyle(Color.muted)
            } else if let side, ready == key, !left.loading && !right.loading {
                Text(active.root.displayName).fontWeight(.medium).truncationMode(.middle).lineLimit(1)
                ForEach(PaneComparison.Difference.allCases, id: \.self) { kind in
                    let indexes = side.rows(kind)
                    Button {
                        active.selection = indexes
                        active.reveal &+= 1
                        active.focus()
                    } label: {
                        Text(kind.rawValue + "  " + indexes.count.formatted())
                            .monospacedDigit().foregroundStyle(indexes.isEmpty ? Color.muted : Color.tint)
                            .padding(.horizontal, 6).frame(height: 24)
                    }.buttonStyle(Press(active: !indexes.isEmpty && indexes == active.selection))
                        .disabled(indexes.isEmpty)
                        .help("Select these items in the active pane")
                }
            } else {
                ProgressView().controlSize(.mini)
                Text("Comparing…")
            }
            Spacer(minLength: 0)
            Tool("arrow.left.arrow.right", "Switch Pane", shortcut: Action.switchPane.hint, size: 12, width: 23) {
                w.perform(.switchPane)
            }
            Tool("xmark", "End comparison", size: 11, width: 23) { page.comparing = false }
        }
        .font(.system(size: 12)).lineLimit(1)
        .padding(.horizontal, 14).frame(height: 35).background(Color.chrome)
        .help(
            "Matches by name at this level. Different means type, file size or modification time. Subfolders aren't compared recursively."
        )
        .task(id: key) {
            guard !searching else { return }
            let a = left.rows
            let b = right.rows
            let x = left.visibleOutline?.depths ?? []
            let y = right.visibleOutline?.depths ?? []
            let job = Task.detached(priority: .userInitiated) { PaneComparison(a, b, leftDepths: x, rightDepths: y) }
            let result = await withTaskCancellationHandler {
                await job.value
            } onCancel: {
                job.cancel()
            }
            if !Task.isCancelled {
                comparison = result
                ready = key
            }
        }
        Rule()
    }
}
