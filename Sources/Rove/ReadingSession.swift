import AppKit
import Observation
import RoveCore

/// A document preview follows one browser. The browser continues to own
/// selection and ordering, including when a search narrows the visible set.
@Observable @MainActor
final class ReadingSession {
    let source: Pane
    var item: Entry? { source.firstSelected }
    private(set) var page = 1
    private(set) var pages = 1
    private(set) var textSize: CGFloat = 14
    @ObservationIgnored weak var textView: NSTextView?
    @ObservationIgnored private var pendingFind = false
    @ObservationIgnored private var currentID: String?

    init(_ pane: Pane) {
        source = pane
        currentID = pane.firstSelected?.id
    }

    func close() {
        guard let w = source.owner, w.reader === self else { return }
        w.reader = nil
        source.focus()
    }

    func systemPreview() {
        guard let w = source.owner, w.reader === self, w.pane === source else { return }
        close()
        // A late selection update must not open the shared panel for a
        // browser that was closed or parked in the meantime.
        if w.window?.isVisible == true { w.preview.showSelection(in: source) }
    }

    func step(_ delta: Int) {
        guard let item, let next = Preview.step(delta, in: source, from: item.url), next.path != item.id else { return }
        syncSelection()
    }

    // The keystroke and SwiftUI's subsequent selection observation can
    // describe the same transition. Keep a pending Find on the new file.
    func syncSelection() {
        guard currentID != item?.id else { return }
        currentID = item?.id
        page = 1
        pages = 1
        pendingFind = false
        textView = nil
        // Keep images and cloud status inline. Hand other formats to their
        // native preview when an arrow crosses the reader's format boundary.
        if let item, !item.dataless, !item.isLink, !Icons.isImage(item), DocumentFormat(item) == nil {
            systemPreview()
        }
    }

    func showPage(_ number: Int, of count: Int) {
        pages = max(1, count)
        page = min(pages, max(1, number))
    }

    func changeSize(_ delta: CGFloat) { textSize = min(28, max(10, textSize + delta)) }

    func connect(_ view: NSTextView) {
        textView = view
        if pendingFind { find() }
    }

    func find() {
        guard let textView else {
            pendingFind = true
            return
        }
        pendingFind = false
        textView.window?.makeFirstResponder(textView)
        let item = NSMenuItem()
        item.tag = NSTextFinder.Action.showFindInterface.rawValue
        textView.performFindPanelAction(item)
    }

    func key(_ event: NSEvent, flags: NSEvent.ModifierFlags, editor: NSTextView?) -> Bool {
        if flags == [.command, .shift], event.charactersIgnoringModifiers == "+" {
            changeSize(1)
            return true
        }
        if flags == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "w": close()
            case "y": systemPreview()
            case "f": find()
            case "=", "+": changeSize(1)
            case "-": changeSize(-1)
            case "0": textSize = 14
            default: return false
            }
            return true
        }
        if editor?.isEditable == true { return false }
        guard flags.isEmpty else { return false }
        switch event.keyCode {
        case 53: close()
        case 126: step(-1)
        case 125: step(1)
        case 123: if pages > 1 { showPage(page - 1, of: pages) } else { step(-1) }
        case 124: if pages > 1 { showPage(page + 1, of: pages) } else { step(1) }
        case 116: textView?.pageUp(nil)
        case 121: textView?.pageDown(nil)
        case 115: textView?.scrollToBeginningOfDocument(nil)
        case 119: textView?.scrollToEndOfDocument(nil)
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "j": step(1)
            case "k": step(-1)
            case "/": find()
            default: return false
            }
        }
        return true
    }
}
