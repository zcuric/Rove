import AppKit
import RoveCore
import SwiftUI

/// The URL objects we just put on the board stay valid only for this exact
/// pasteboard generation. No file data is read, duplicated or persisted here.
struct FileClipboard {
    let version: ClipboardVersion
    let urls: [URL]
    let cut: Bool

    init(_ board: NSPasteboard, urls: [URL], cut: Bool) {
        self.version = ClipboardVersion(board)
        self.urls = urls
        self.cut = cut
    }

    var prompt: String {
        let count = urls.count == 1 ? "1 item" : "\(urls.count.formatted()) items"
        return "\(count) ready to \(cut ? "move" : "copy")"
    }
}

extension FileAction {
    func receipt(for result: FileOperations.Outcome) -> String {
        if !result.didChange {
            if case .move = self { return "Already in this folder" }
            return "No changes made"
        }
        switch self {
        case .copy(_, let folder), .move(_, let folder):
            let verb = if case .copy = self { "Copied" } else { "Moved" }
            let count = if case .move = self { result.relocations.count } else { result.selection.count }
            let name = count == 1 ? "1 item" : "\(count.formatted()) items"
            return "\(verb) \(name) to \(folder.displayName)"
        case .tags, .toggleTag, .clearTags:
            let count = result.selection.count
            let items = count == 1 ? "1 item" : "\(count.formatted()) items"
            if case .clearTags = self { return "Removed tags from " + items }
            return "Updated tags on " + items
        case .aliases(let files, let folder):
            let result = files.count == 1 ? "Created alias" : "Created \(files.count.formatted()) aliases"
            return folder.map { result + " in " + $0.displayName } ?? result
        default:
            return "Done"
        }
    }
}

struct FileDropHint: Equatable {
    let owner: ObjectIdentifier
    let folder: URL
    let operation: NSDragOperation
    let count: Int

    var symbol: String {
        switch operation {
        case .copy: "plus.circle.fill"
        case .move: "arrow.right.circle.fill"
        case .link: "arrowshape.turn.up.right.circle.fill"
        default: "exclamationmark.triangle"
        }
    }

    var message: String {
        let items = count == 1 ? "1 item" : "\(count.formatted()) items"
        switch operation {
        case .copy: return "Copy \(items) to \(folder.compactPath)"
        case .move: return "Move \(items) to \(folder.compactPath)"
        case .link: return "Create aliases in \(folder.compactPath)"
        default: return "Can’t drop here"
        }
    }
}

extension NSView {
    // All file views share the same operation and path indicator. Retire only
    // this view's hint, since a sibling may already be handling the drag.
    func clearFileDropHint() {
        guard let workspace = (window as? RoveWindow)?.workspace,
            workspace.fileDropHint?.owner == ObjectIdentifier(self)
        else { return }
        workspace.fileDropHint = nil
    }
}

/// A tab targets its active pane. Capture the pane and directory together so
/// changing the active side, closing a tab or navigating mid-drag cannot send
/// a drop to a different directory.
struct FileDropDestination: Equatable {
    let folder: URL
    fileprivate let tabID: UUID?
    private let paneID: UUID?

    init(folder: URL) {
        self.folder = folder
        self.tabID = nil
        self.paneID = nil
    }

    @MainActor init(tab: Page) {
        self.folder = tab.active.root
        self.tabID = tab.id
        self.paneID = tab.active.id
    }

    @MainActor func accepts(in w: Workspace) -> Bool {
        guard w.activity == nil, w.dialog == nil, w.reader == nil, w.gallery == nil,
            w.assistant == nil, !w.paletteVisible, w.window?.attachedSheet == nil,
            folder.isLocalFileReference, folder.lastPathComponent != ".Trash"
        else { return false }
        guard let tabID else { return true }
        guard let page = w.tabs.first(where: { $0.id == tabID }) else { return false }
        return paneID == page.active.id && page.active.root.path == folder.path
    }

    @MainActor func accept(_ urls: [URL], in w: Workspace, operation: NSDragOperation) -> Bool {
        guard accepts(in: w), !urls.isEmpty, urls.allSatisfy(\.isLocalFileReference) else { return false }
        return w.acceptDrop(urls, into: folder, operation: operation)
    }
}

/// The tab button has one AppKit destination. File URLs and Rove's
/// private tab type are disjoint. Clicks and scrolling pass through.
struct FolderDropTarget: NSViewRepresentable {
    let w: Workspace
    let destination: FileDropDestination

    func makeNSView(context: Context) -> FolderDropView { FolderDropView(frame: .zero) }
    func updateNSView(_ view: FolderDropView, context: Context) {
        view.configure(w, destination)
    }
}

@MainActor final class FolderDropView: NSView {
    private weak var workspace: Workspace?
    private var destination: FileDropDestination?
    private var entered: FileDropDestination?
    private var sequence: Int?
    private var count = 0
    private var current: NSDragOperation = []
    private var tabDrag: TabDropSession?
    private static let files: [NSPasteboard.PasteboardType] = [.fileURL, .init("NSFilenamesPboardType")]

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // On newer macOS, visibleRect can extend to the entire unclipped hosting view.
        clipsToBounds = true
        registerForDraggedTypes(Self.files)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ w: Workspace, _ next: FileDropDestination) {
        if destination != next || workspace !== w {
            clear()
            if (destination?.tabID != nil) != (next.tabID != nil) {
                unregisterDraggedTypes()
                registerForDraggedTypes(next.tabID == nil ? Self.files : Self.files + [DraggedTab.pasteboardType])
            }
            workspace = w
            destination = next
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { clear() }
        super.viewWillMove(toWindow: newWindow)
    }

    override func draw(_ dirtyRect: NSRect) {
        if let tabDrag { return tabDrag.draw(in: bounds) }
        guard !current.isEmpty else { return }
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 8, yRadius: 8)
        NSColor.controlAccentColor.withAlphaComponent(0.18).setFill()
        shape.fill()
        NSColor.controlAccentColor.setStroke()
        shape.lineWidth = 2
        shape.stroke()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        clear()
        guard let workspace, let destination else { return [] }
        if sender.draggingPasteboard.availableType(from: [DraggedTab.pasteboardType]) != nil {
            guard let id = destination.tabID,
                let drag = TabDropSession(sender, in: workspace, owner: self, targetID: id)
            else { return [] }
            tabDrag = drag
            return draggingUpdated(sender)
        }
        guard destination.accepts(in: workspace) else { return [] }
        entered = destination
        sequence = sender.draggingSequenceNumber
        count = max(1, sender.draggingPasteboard.pasteboardItems?.count ?? 1)
        return draggingUpdated(sender)
    }

    private func operation(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sequence == sender.draggingSequenceNumber, let workspace, let entered,
            destination == entered, entered.accepts(in: workspace),
            bounds.intersection(visibleRect).contains(convert(sender.draggingLocation, from: nil))
        else { return [] }
        // Direct drops on a tab or drive preserve the original by default.
        return fileDropOperation(
            local: sender.draggingSource != nil, allowed: sender.draggingSourceOperationMask,
            keys: NSEvent.modifierFlags, copyByDefault: true)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if let tabDrag, let workspace {
            return tabDrag.update(sender, in: workspace, view: self, reorder: NSEvent.modifierFlags.contains(.shift))
        }
        let next = operation(sender)
        if current != next, let workspace, let entered {
            current = next
            needsDisplay = true
            workspace.fileDropHint = FileDropHint(
                owner: ObjectIdentifier(self), folder: entered.folder, operation: next, count: count)
        }
        return next
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { clear() }
    override func draggingEnded(_ sender: NSDraggingInfo) { clear() }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let tabDrag, let workspace {
            return tabDrag.prepared(sender, in: workspace, view: self, reorder: NSEvent.modifierFlags.contains(.shift))
        }
        return !current.isEmpty && operation(sender) == current
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { clear() }
        if let tabDrag, let workspace {
            return tabDrag.perform(sender, in: workspace, view: self, reorder: NSEvent.modifierFlags.contains(.shift))
        }
        guard let workspace, let entered, prepareForDragOperation(sender) else { return false }
        guard let urls = fileURLs(sender.draggingPasteboard), !urls.isEmpty else {
            workspace.flash("The drag didn’t contain readable files", icon: "exclamationmark.triangle")
            return false
        }
        return entered.accept(urls, in: workspace, operation: current)
    }

    private func clear() {
        tabDrag?.clear(in: workspace, view: self)
        tabDrag = nil
        entered = nil
        sequence = nil
        if !current.isEmpty {
            current = []
            needsDisplay = true
        }
        if workspace?.fileDropHint?.owner == ObjectIdentifier(self) { workspace?.fileDropHint = nil }
    }
}
