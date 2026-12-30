import AppKit
import RoveCore

extension Pane {
    func toggleColumn(_ column: Order) {
        guard column != .name, column != .relevance else { return }
        adaptiveColumns = false
        if columns.contains(column) { columns.removeAll { $0 == column } } else { columns.append(column) }
    }

    func resetColumns() {
        for column in Order.columns { defaults.removeObject(forKey: "column." + column.rawValue) }
        columns = Order.standard
        adaptiveColumns = true
    }

    func prepareSizing(_ next: FolderInventory) {
        inventory = next
        inventoryVersion &+= 1
        viewport = []
        configureSizes()
    }

    func updateViewport(_ paths: [String]) {
        guard paths != viewport else { return }
        viewport = paths
        owner?.sizes.setVisible(paths, for: id)
    }

    func configureSizes() {
        guard let cache = owner?.sizes else { return }
        guard displayed, !inventory.isEmpty,
            sort.usesTotals || (autoSize && displayMode == .list && columns.contains(where: \.usesTotals))
        else {
            cache.untrack(id)
            return
        }
        // In a recursive result, nested matches can overlap. Don't start speculative
        // walks over every descendant unless explicitly sorting by a total.
        cache.track(
            id, root: root, inventory: inventory, visible: viewport,
            background: !recursive || sort.usesTotals
        ) { [weak self, weak cache] path in
            // Invalidation clears the cells immediately. Sorting now would
            // move an edited folder to the end and back on every write.
            guard let self, self.sort.usesTotals, let cache,
                cache.totals[path] != nil || cache.error(for: path) != nil
            else { return }
            self.scheduleSizeSort()
        }
        if sort.usesTotals { scheduleSizeSort() }
    }

    func scheduleSizeSort() {
        guard sizeTimer == nil else { return }
        sizeTimer = Task { [weak self] in
            let delay = (self?.rows.count ?? 0) > 5000 ? 260 : 90
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.sizeTimer = nil
            guard self.displayed, self.sort.usesTotals, !self.loading else { return }
            if self.reordering != nil || self.recheckingSearch {
                self.sortAgain = true
            } else {
                self.resort(automatic: true)
            }
        }
    }

    func resort(automatic: Bool = false) {
        if loading || recheckingSearch {
            reload(backgroundCheck: recheckingSearch)
            return
        }
        // This sort already takes the latest totals. Only changes arriving
        // after the snapshot need another pass.
        sizeTimer?.cancel()
        sizeTimer = nil
        sortAgain = false
        reordering?.cancel()
        let key = UUID()
        sortID = key
        let mode = sort
        let asc = asc
        let first = foldersFirst
        let input = mode == .relevance ? ranked ?? rows : rows
        let totals = mode.usesTotals ? owner?.sizes.totals ?? [:] : [:]
        let previous = selection
        let tree = visibleOutline
        let selectedIDs = Set(selected.map(\.id))
        reordering = Task.detached(priority: .userInitiated) { [weak self] in
            func sort(_ items: [Entry]) -> [Entry] {
                mode.sorted(items, ascending: asc, foldersFirst: first, totals: totals)
            }
            let reordered: FolderOutline?
            do { reordered = try tree?.sorted(by: sort) } catch { return }
            let sorted = reordered?.visible ?? sort(input)
            guard !Task.isCancelled else { return }
            let moved = !automatic || !zip(input, sorted).allSatisfy { $0.id == $1.id }
            let newSelection =
                selectedIDs.isEmpty
                ? IndexSet() : IndexSet(sorted.indices.filter { selectedIDs.contains(sorted[$0].id) })
            await MainActor.run { [weak self] in
                guard let self, self.sortID == key, !Task.isCancelled else { return }
                self.reordering = nil
                if moved {
                    let keep: IndexSet
                    if previous == self.selection {
                        keep = newSelection
                    } else {
                        let keys = Set(self.selected.map(\.id))
                        keep = IndexSet(sorted.indices.filter { keys.contains(sorted[$0].id) })
                    }
                    self.rows = sorted
                    self.selection = keep
                    if !self.searching {
                        self.unfiltered = sorted
                        self.outline = reordered
                    }
                    self.revision &+= 1
                    if !automatic { self.scrollReset &+= 1 }
                    if !keep.isEmpty && !automatic { self.reveal &+= 1 }
                }
                if self.sortAgain {
                    self.sortAgain = false
                    self.scheduleSizeSort()
                }
            }
        }
    }
}
