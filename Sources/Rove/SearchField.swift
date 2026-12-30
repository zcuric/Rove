import SwiftUI
import os

/// A fast indexed search can finish while AppKit is still handling the key.
/// Offer that result once at the end of the event, before window layout
/// or on the main queue. Pane checks the request and selection in all cases.
final class SearchDelivery: Sendable {
    typealias Update = @MainActor @Sendable () -> Void
    private let ready = OSAllocatedUnfairLock<Update?>(initialState: nil)

    func post(_ update: @escaping Update) {
        ready.withLock { $0 = update }
        // Also covers paste, dictation and edits outside a keyboard event.
        DispatchQueue.main.async { self.deliverIfReady() }
    }

    @MainActor func deliverIfReady() {
        // Don't wait for the worker. Take the closure out before calling it
        // since drawing a table can itself cause another window event.
        let update =
            ready.withLockIfAvailable { value -> Update? in
                defer { value = nil }
                return value
            } ?? nil
        update?()
    }
}

/// A non-delayed native field. Hand the original key event to the field editor
/// so keyboard layouts, composed characters and input methods work normally.
final class SearchInput: NSSearchField {
    override init(frame: NSRect) {
        super.init(frame: frame)
        isBezeled = false
        searchMenuTemplate = nil
        recentsAutosaveName = nil
        maximumRecents = 0
        sendsSearchStringImmediately = true
        sendsWholeSearchString = false
        removeStandardButtons()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // AppKit can restore both buttons as a field enters an NSToolbar.
        // The surrounding controls already provide search and clear actions.
        if window != nil { removeStandardButtons() }
    }

    private func removeStandardButtons() {
        guard let cell = cell as? NSSearchFieldCell else { return }
        cell.searchButtonCell = nil
        cell.cancelButtonCell = nil
    }

    var onFocus: ((Bool) -> Void)?
    private var lastEdit: ContinuousClock.Instant?
    private(set) var previewAfter: ContinuousClock.Instant?
    private(set) var navigatingResults = false
    private static let typingInterval = Duration.milliseconds(150)

    /// AppKit already hid the pointer on the first key. Asking the window
    /// server again on each letter can stall input for a display frame.
    /// Keep using the real field editor and system text input manager.
    static func interpretTyping(_ event: NSEvent, in responder: NSResponder?) -> Bool {
        guard let editor = responder as? NSTextView, editor.isFieldEditor else { return false }
        // NSTextField acts as its field editor's delegate without publicly
        // declaring NSTextViewDelegate conformance.
        let host: AnyObject? = editor.delegate
        guard let input = host as? SearchInput, let lastEdit = input.lastEdit,
            ContinuousClock.now - lastEdit < typingInterval,
            !event.isARepeat, event.modifierFlags.intersection([.command, .control, .option, .function]).isEmpty,
            editor === input.currentEditor(), editor.isEditable, !editor.hasMarkedText(),
            let text = event.characters, let scalar = text.unicodeScalars.first, text.unicodeScalars.count == 1,
            !CharacterSet.controlCharacters.contains(scalar), !(0xF700...0xF8FF).contains(scalar.value)
        else { return false }
        editor.interpretKeyEvents([event])
        return true
    }

    override func textDidChange(_ notification: Notification) {
        resumeEditing()
        let now = ContinuousClock.now
        let typing = lastEdit.map { now - $0 < Self.typingInterval } ?? false
        previewAfter = typing ? now.advanced(by: .milliseconds(85)) : nil
        lastEdit = now
        super.textDidChange(notification)
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onFocus?(true) }
        return accepted
    }

    override func textDidEndEditing(_ notification: Notification) {
        resumeEditing()
        lastEdit = nil
        previewAfter = nil
        super.textDidEndEditing(notification)
        onFocus?(false)
    }

    func begin(_ event: NSEvent? = nil) {
        resumeEditing()
        guard let window, window.makeFirstResponder(self), let editor = currentEditor() as? NSTextView else { return }
        editor.selectAll(nil)
        if let event { editor.keyDown(with: event) }
    }

    // Keep the editor alive for further refinements. Only Space directly
    // after a result arrow targets the list instead of inserting a space.
    func navigateResults() {
        previewAfter = nil
        if let editor = currentEditor() as? NSTextView {
            guard !editor.hasMarkedText() else { return resumeEditing() }
            let range = editor.selectedRange()
            if range.length != 0 { editor.setSelectedRange(NSRange(location: NSMaxRange(range), length: 0)) }
        }
        navigatingResults = true
    }

    func canPreview(in responder: NSResponder?) -> Bool {
        guard navigatingResults, let editor = responder as? NSTextView, currentEditor() === editor,
            editor.selectedRange().length == 0, !editor.hasMarkedText()
        else { return false }
        return true
    }

    func resumeEditing() { navigatingResults = false }
}

struct SearchField: NSViewRepresentable {
    let w: Workspace
    @Binding var focused: Bool

    // The toolbar sets the available width. Keep text width changes inside
    // the field so SwiftUI can reuse the toolbar layout while typing.
    final class Host: NSView {
        let field = SearchInput()
        weak var workspace: Workspace?

        // Toolbar and appearance changes can construct temporary SwiftUI
        // measuring views. Only the field on screen should receive ⌘F.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { workspace?.searchField = field }
        }
        override init(frame: NSRect) {
            super.init(frame: frame)
            field.frame = bounds
            field.autoresizingMask = [.width, .height]
            addSubview(field)
        }
        required init?(coder: NSCoder) { fatalError() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(w, $focused) }
    func makeNSView(context: Context) -> Host {
        let host = Host(frame: .zero)
        let field = host.field
        field.delegate = context.coordinator
        field.onFocus = { [weak coordinator = context.coordinator] active in
            // AppKit can transfer the field editor during a SwiftUI pane swap.
            DispatchQueue.main.async { [weak coordinator] in
                if coordinator?.focused != active { coordinator?.focused = active }
            }
        }
        field.isBordered = false
        field.isBezeled = false
        field.focusRingType = .none
        field.drawsBackground = false
        field.font = .systemFont(ofSize: 13)
        field.textColor = .ink
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingHead
        field.setAccessibilityLabel("Search current folder")
        field.toolTip = "Search Current Folder (⌘F)"
        host.workspace = w
        return host
    }
    func updateNSView(_ host: Host, context: Context) {
        let field = host.field
        if host.window != nil && w.searchField !== field { w.searchField = field }
        let p = w.pane
        if field.stringValue != p.query { field.stringValue = p.query }
        let title = "Search " + p.root.displayName
        if field.placeholderAttributedString?.string != title {
            field.placeholderAttributedString = NSAttributedString(
                string: title, attributes: [.foregroundColor: NSColor.muted, .font: NSFont.systemFont(ofSize: 13)])
        }
    }

    @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
        let w: Workspace
        @Binding var focused: Bool
        init(_ w: Workspace, _ binding: Binding<Bool>) {
            self.w = w
            _focused = binding
        }
        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else { return }
            let delivery = w.pane.editedQuery(field.stringValue)
            (field.window as? RoveWindow)?.pendingSearch = delivery
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard !textView.hasMarkedText() else {
                w.searchField?.resumeEditing()
                return false
            }
            let p = w.pane
            switch command {
            case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
                guard !p.rows.isEmpty || p.loading else {
                    w.searchField?.resumeEditing()
                    return true
                }
                w.searchField?.navigateResults()
                p.moveResult(command == #selector(NSResponder.moveDown(_:)) ? 1 : -1)
            case #selector(NSResponder.insertNewline(_:)):
                p.whenSearchReady { [weak w, weak p, weak textView] in
                    guard let w, let p, let textView, w.pane === p, w.window?.firstResponder === textView,
                        w.searchField?.currentEditor() === textView, !w.paletteVisible
                    else { return }
                    if !p.selection.isEmpty {
                        w.openSelection()
                    } else if !p.searching {
                        p.focus()
                    } else {
                        NSSound.beep()
                    }
                }
            case #selector(NSResponder.cancelOperation(_:)): p.clearSearch()
            case #selector(NSResponder.insertTab(_:)): p.focus()
            default:
                w.searchField?.resumeEditing()
                return false
            }
            return true
        }
    }
}
