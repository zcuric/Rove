import Observation
import RoveCore
import SwiftUI

/// The index set and row buffer are copy-on-write. Selecting 50,000 rows
/// therefore needs no main-thread copy or additional directory enumerations.
struct SelectionInventory: Sendable {
    private(set) var folders = 0
    private(set) var bytes: Int64 = 0
    private(set) var paths = [String]()
    private(set) var manual = 0
    private(set) var covered = 0
    let inventory: FolderInventory

    init(rows: [Entry], selection: IndexSet, nested: Bool, includeBroad: Bool) throws {
        var roots = Set<String>()
        if nested {
            for i in selection where rows.indices.contains(i) && rows[i].needsTotal { roots.insert(rows[i].id) }
        }
        for (index, i) in selection.enumerated() where rows.indices.contains(i) {
            if index & 0x3ff == 0 { try Task.checkCancellation() }
            let item = rows[i]
            if item.isDirectory { folders += 1 }
            if !roots.isEmpty, Self.hasSelectedParent(item.id, roots) {
                covered += 1
                continue
            }
            if item.needsTotal {
                if includeBroad || SizePolicy.automatic(item.id) { paths.append(item.id) } else { manual += 1 }
            } else if !item.isLink, item.size > 0 {
                bytes += min(item.size, Int64.max - bytes)
            }
        }
        inventory = FolderInventory(paths: paths)
    }

    private static func hasSelectedParent(_ path: String, _ selected: Set<String>) -> Bool {
        var prefix = path[...]
        while let slash = prefix.lastIndex(of: "/"), slash > prefix.startIndex {
            prefix = prefix[..<slash]
            if selected.contains(String(prefix)) { return true }
        }
        return false
    }
}

@Observable @MainActor final class SelectionSizes {
    struct Result: Equatable {
        var bytes: Int64 = 0
        var finished = 0
        var partial = 0
    }

    let items: SelectionInventory
    let automatic: Bool
    private(set) var result = Result()
    @ObservationIgnored private var next = Result()
    @ObservationIgnored private var contributions = [String: Result]()
    @ObservationIgnored private let client = UUID()
    @ObservationIgnored private var update: Task<Void, Never>?
    @ObservationIgnored private weak var cache: FolderSizeCache?

    init(_ items: SelectionInventory, root: URL, cache: FolderSizeCache, automatic: Bool) {
        self.items = items
        self.automatic = automatic
        self.cache = cache
        next.bytes = items.bytes
        for path in items.paths { account(path, cache) }
        result = next
        // Let the main table continue to prioritize its viewport for large selections.
        let visible = automatic && items.paths.count <= 12 ? items.paths : []
        cache.track(client, root: root, inventory: items.inventory, visible: visible, background: automatic) {
            [weak self, weak cache] path in
            guard let self, let cache else { return }
            self.account(path, cache)
            if self.next.finished == self.items.paths.count {
                self.publish()
            } else if self.update == nil {
                self.update = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(90))
                    if !Task.isCancelled { self?.publish() }
                }
            }
        }
    }

    func stop() {
        update?.cancel()
        cache?.untrack(client)
        cache = nil
    }

    private func publish() {
        update?.cancel()
        update = nil
        if result != next { result = next }
    }

    private func account(_ path: String, _ cache: FolderSizeCache) {
        if let prior = contributions.removeValue(forKey: path) {
            next.bytes -= min(next.bytes, prior.bytes)
            next.finished -= prior.finished
            next.partial -= prior.partial
        }
        let value: Result
        if let count = cache.totals[path] {
            value = Result(bytes: count.bytes, finished: 1, partial: count.skipped > 0 ? 1 : 0)
        } else if cache.error(for: path) != nil {
            value = Result(finished: 1, partial: 1)
        } else if let progress = cache.progress(for: path) {
            value = Result(bytes: progress.bytes)
        } else {
            return
        }
        contributions[path] = value
        next.bytes += min(value.bytes, Int64.max - next.bytes)
        next.finished += value.finished
        next.partial += value.partial
    }
}

struct SelectionSizeField: View {
    let pane: Pane
    let cache: FolderSizeCache
    @State private var meter: SelectionSizes?
    @State private var requested: Selection?
    private struct Selection: Equatable {
        var pane: UUID
        var revision: Int
        var indexes: IndexSet
    }
    private struct Request: Equatable {
        var selection: Selection
        var includeBroad: Bool
        var automatic: Bool
    }

    var body: some View {
        let selection = Selection(pane: pane.id, revision: pane.revision, indexes: pane.selection)
        let includeBroad = requested == selection
        let key = Request(selection: selection, includeBroad: includeBroad, automatic: includeBroad || pane.autoSize)
        VStack(spacing: 8) {
            if let meter {
                let items = meter.items
                let value = meter.result
                let pending = items.paths.count - value.finished
                let incomplete = items.manual + pending + value.partial > 0
                Text("\(items.folders) folders, \(max(0, selection.indexes.count - items.folders)) files")
                    .foregroundStyle(Color.muted)
                HStack(spacing: 6) {
                    if pending > 0 && meter.automatic { ProgressView().controlSize(.mini) }
                    Text((incomplete ? "≥ " : "") + fileSize(value.bytes)).monospacedDigit()
                        .textSelection(.enabled).fontWeight(.medium)
                        .help(
                            incomplete
                                ? "Some folders are pending or inaccessible" : "Combined size of the selected items")
                }
                if items.manual > 0 || (!meter.automatic && pending > 0) {
                    Button("Calculate All") { requested = selection }.buttonStyle(.plain).foregroundStyle(Color.tint)
                }
                if items.covered > 0 {
                    Text("Items inside selected folders count once.").foregroundStyle(Color.muted)
                        .multilineTextAlignment(.center).font(.caption)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }.task(id: key) {
            meter?.stop()
            meter = nil
            let rows = pane.rows
            let nested = pane.recursive || pane.visibleOutline != nil
            let task = Task.detached(priority: .userInitiated) {
                try SelectionInventory(
                    rows: rows, selection: selection.indexes, nested: nested, includeBroad: includeBroad)
            }
            let items = await withTaskCancellationHandler {
                try? await task.value
            } onCancel: {
                task.cancel()
            }
            guard !Task.isCancelled, let items else { return }
            meter = SelectionSizes(items, root: pane.root, cache: cache, automatic: key.automatic)
        }.onDisappear { meter?.stop() }
    }
}
