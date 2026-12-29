import RoveCore
import SwiftUI

@Observable @MainActor
final class Gallery {
    let source: Pane
    private(set) var entries: [Entry]
    private var natural: [Entry]
    private(set) var index: Int
    var item: Entry { entries[index] }
    private(set) var playing = false
    private(set) var shuffled = false
    var loop = true
    var interval = max(1, defaults.object(forKey: "interval") as? Int ?? 4) {
        didSet {
            defaults.set(interval, forKey: "interval")
            schedule()
        }
    }
    var filmstrip = defaults.bool(forKey: "filmstrip") {
        didSet { defaults.set(filmstrip, forKey: "filmstrip") }
    }
    var zoom: CGFloat = 1
    var offset = CGSize.zero
    var controls = true
    var rotation = 0
    var dimensions: CGSize?
    private var enteredFullScreen = false
    private let preserveSelection: Bool
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var lastMouse = Date.distantPast
    @ObservationIgnored private var waitingForSlide = false

    init(_ pane: Pane, entries: [Entry], index: Int, preserveSelection: Bool) {
        source = pane
        self.entries = entries
        natural = entries
        self.index = index
        self.preserveSelection = preserveSelection
        dimensions = Icons.originalSize(entries[index])
    }

    deinit {
        timer?.cancel()
        hideTask?.cancel()
    }

    nonisolated static func images(in rows: [Entry], selection: IndexSet) -> [Entry] {
        var output = [Entry]()
        if selection.count > 1 {
            output.reserveCapacity(min(selection.count, rows.count))
            for i in selection where rows.indices.contains(i) {
                if Task.isCancelled { return [] }
                if Icons.isImage(rows[i]) { output.append(rows[i]) }
            }
        } else {
            for i in rows.indices {
                if i & 0x7ff == 0 && Task.isCancelled { return [] }
                if Icons.isImage(rows[i]) { output.append(rows[i]) }
            }
        }
        return output
    }

    func finishIndex(_ items: [Entry]) {
        guard !items.isEmpty else { return }
        let currentID = item.id
        index = items.firstIndex { $0.id == currentID } ?? 0
        natural = items
        entries = items
    }

    func show(_ position: Int) {
        guard entries.indices.contains(position), position != index else { return }
        index = position
        zoom = 1
        offset = .zero
        rotation = 0
        dimensions = Icons.originalSize(item)
        waitingForSlide = true
        timer?.cancel()
        if !playing { revealControls() }
    }
    func step(_ delta: Int) {
        let position = index + delta
        if entries.indices.contains(position) {
            show(position)
        } else if loop && entries.count > 1 {
            show(delta < 0 ? entries.count - 1 : 0)
        } else if playing {
            togglePlayback()
        }
    }
    func neighbors() -> [Entry] {
        guard entries.count > 1 else { return [] }
        var seen = Set([index])
        return [1, -1, 2].compactMap { delta -> Entry? in
            let i = loop ? (index + delta + entries.count) % entries.count : index + delta
            if !entries.indices.contains(i) || !seen.insert(i).inserted { return nil }
            return entries[i]
        }
    }

    func toggleShuffle() {
        let selected = item
        shuffled.toggle()
        if shuffled {
            var next = entries
            next.remove(at: index)
            next.shuffle()
            entries = [selected] + next
            index = 0
        } else {
            index = natural.firstIndex { $0.id == selected.id } ?? 0
            entries = natural
        }
        schedule()
    }

    func togglePlayback() {
        guard entries.count > 1 else { return }
        playing.toggle()
        if playing {
            zoom = 1
            offset = .zero
        }
        revealControls()
        schedule()
    }

    func imageReady() {
        waitingForSlide = false
        schedule()
    }

    private func schedule() {
        timer?.cancel()
        guard playing, !waitingForSlide, entries.count > 1 else { return }
        let seconds = interval
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, self?.playing == true else { return }
            self?.step(1)
        }
    }

    func revealControls(mouse: Bool = false) {
        if mouse && controls && Date().timeIntervalSince(lastMouse) < 0.3 { return }
        if mouse { lastMouse = Date() }
        controls = true
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2600))
            guard !Task.isCancelled else { return }
            self?.controls = false
        }
    }
    func toggleControls() {
        if controls {
            hideTask?.cancel()
            controls = false
        } else {
            revealControls()
        }
    }
    func adjust(to amount: CGFloat) {
        if playing { togglePlayback() }
        zoom = min(8, max(1, amount))
        if zoom == 1 { offset = .zero }
        revealControls()
    }
    func fullScreen() {
        guard let window = source.owner?.window else { return }
        enteredFullScreen = !window.styleMask.contains(.fullScreen)
        window.toggleFullScreen(nil)
    }
    func close() {
        timer?.cancel()
        hideTask?.cancel()
        if enteredFullScreen && source.owner?.window?.styleMask.contains(.fullScreen) == true {
            source.owner?.window?.toggleFullScreen(nil)
        }
        if !preserveSelection, let row = source.rows.firstIndex(where: { $0.id == item.id }) {
            source.selection = IndexSet(integer: row)
            source.reveal &+= 1
        }
        source.owner?.galleryWork?.cancel()
        source.owner?.gallery = nil
        source.focus()
    }

    func key(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) || event.keyCode == 49 { return false }
        switch event.keyCode {
        case 53: close()
        case 123, 126: step(-1)
        case 124, 125: step(1)
        case 115: show(0)
        case 119: show(entries.count - 1)
        case 48: toggleControls()
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "p": togglePlayback()
            case "f": fullScreen()
            case "t":
                filmstrip.toggle()
                revealControls()
            case "s":
                toggleShuffle()
                revealControls()
            case "r":
                rotation = (rotation + 90) % 360
                adjust(to: 1)
            case "0": adjust(to: 1)
            case "+", "=": adjust(to: zoom * 1.4)
            case "-", "_": adjust(to: zoom / 1.4)
            default: break
            }
        }
        return true
    }
}

@MainActor extension Workspace {
    func showPhotos(autoplay: Bool = false) {
        let source = pane
        let rows = pane.rows
        let selection = pane.selection
        let first = selection.first.flatMap { rows.indices.contains($0) ? rows[$0] : nil }
        galleryWork?.cancel()
        // Paint a selected image before enumerating even a very large folder.
        if let first, Icons.isImage(first) {
            window?.makeFirstResponder(nil)
            gallery = Gallery(source, entries: [first], index: 0, preserveSelection: selection.count > 1)
        }
        galleryWork = Task.detached(priority: .userInitiated) { [weak self, weak source] in
            let images = Gallery.images(in: rows, selection: selection)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self, weak source] in
                guard let self, let source, self.pane === source, !Task.isCancelled else { return }
                self.galleryWork = nil
                guard !images.isEmpty else {
                    self.flash("No images to show")
                    return
                }
                if let gallery = self.gallery {
                    gallery.finishIndex(images)
                } else {
                    self.window?.makeFirstResponder(nil)
                    self.gallery = Gallery(source, entries: images, index: 0, preserveSelection: selection.count > 1)
                }
                if autoplay { self.gallery?.togglePlayback() }
            }
        }
    }
}
