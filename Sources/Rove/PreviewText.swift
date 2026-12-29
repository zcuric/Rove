import AppKit
import SwiftUI

/// The same read-only text system is used in Quick Open and the full reader.
struct PreviewText: NSViewRepresentable {
    let snapshot: DocumentSnapshot
    let reader: ReadingSession?
    @Environment(\.colorScheme) private var scheme

    final class Coordinator {
        weak var snapshot: DocumentSnapshot?
        var pointSize: CGFloat = 0
        var scheme: ColorScheme?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.isSelectable = reader != nil
        view.isAutomaticLinkDetectionEnabled = false
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: reader == nil ? 9 : 18, height: reader == nil ? 13 : 18)
        view.usesFindBar = reader != nil
        view.isHorizontallyResizable = false
        view.textContainer?.widthTracksTextView = true
        view.setAccessibilityLabel("Document preview")
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard case .text(let copy) = snapshot.content, let text = scroll.documentView as? NSTextView else { return }
        let current = context.coordinator
        let size = reader?.textSize ?? 12
        let changed = current.snapshot !== snapshot
        guard changed || current.pointSize != size || current.scheme != scheme else { return }
        current.snapshot = snapshot
        current.pointSize = size
        current.scheme = scheme
        let font = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        paragraph.tabStops = []
        paragraph.defaultTabInterval = font.maximumAdvancement.width * 4
        let content = NSMutableAttributedString(
            string: copy.text,
            attributes: [.font: font, .foregroundColor: NSColor.ink, .paragraphStyle: paragraph])
        content.beginEditing()
        for token in copy.tokens {
            let color: NSColor
            switch token.kind {
            case .comment: color = .muted
            case .string: color = Self.string
            case .number: color = Self.number
            case .keyword: color = Self.keyword
            case .heading:
                content.addAttribute(
                    .font, value: NSFont.systemFont(ofSize: size + 2, weight: .semibold), range: token.range)
                color = .accent
            }
            content.addAttribute(.foregroundColor, value: color, range: token.range)
        }
        content.endEditing()
        let range = text.selectedRange()
        text.textStorage?.setAttributedString(content)
        if changed {
            text.setSelectedRange(NSRange(location: 0, length: 0))
            text.scrollToBeginningOfDocument(nil)
        } else if NSMaxRange(range) <= content.length {
            text.setSelectedRange(range)
        }
        reader?.connect(text)
    }

    private static let keyword = NSColor.pair(0x812598, 0xd7a4ff)
    private static let string = NSColor.pair(0x146641, 0x92d9b4)
    private static let number = NSColor.pair(0x9b4424, 0xffbe8a)
}
