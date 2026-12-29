import AppKit

extension MarkdownPreview {
    @MainActor func attributedString(size: CGFloat) -> NSAttributedString {
        let content = NSMutableAttributedString(string: text)
        var styles = [Style: [NSAttributedString.Key: Any]]()
        content.beginEditing()
        for span in spans {
            if styles[span.style] == nil { styles[span.style] = span.style.attributes(size: size) }
            content.setAttributes(styles[span.style], range: span.range)
        }
        content.endEditing()
        return content
    }
}

extension MarkdownPreview.Style {
    @MainActor fileprivate func attributes(size: CGFloat) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = size * 0.22
        paragraph.paragraphSpacing = size * 0.7
        paragraph.tabStops = []
        paragraph.defaultTabInterval = size * 2.4
        var indent: CGFloat = quoted ? size * 1.25 : 0
        if listDepth > 0 {
            indent += CGFloat(min(6, listDepth)) * size * 1.6
            paragraph.paragraphSpacing = size * 0.3
            paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
        }
        var pointSize = size
        var weight: NSFont.Weight = inline.contains(.stronglyEmphasized) ? .bold : (link ? .medium : .regular)
        var color: NSColor = quoted || image ? .muted : .ink
        switch block {
        case .heading(let level):
            paragraph.headerLevel = level
            pointSize *= [1.85, 1.5, 1.28, 1.15, 1.06, 1][min(6, max(1, level)) - 1]
            weight = level == 1 ? .bold : .semibold
            paragraph.paragraphSpacingBefore = size * 0.65
            paragraph.paragraphSpacing = size * 0.45
        case .code:
            indent += size
            paragraph.paragraphSpacing = 0
            paragraph.lineSpacing = size * 0.3
        case .divider:
            color = .muted
            paragraph.alignment = .center
        case .tableHeader, .tableRow:
            if block == .tableHeader { weight = .semibold }
            paragraph.defaultTabInterval = size * 8
            paragraph.paragraphSpacing = size * 0.3
        case .paragraph: break
        }
        paragraph.headIndent = indent
        paragraph.firstLineHeadIndent = listDepth > 0 && !continuation ? indent - size * 1.6 : indent
        let code = block == .code || inline.contains(.code)
        var font =
            code
            ? NSFont.monospacedSystemFont(ofSize: pointSize * 0.94, weight: weight)
            : NSFont.systemFont(ofSize: pointSize, weight: weight)
        if inline.contains(.emphasized) || (quoted && !code) {
            font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        }
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font, .paragraphStyle: paragraph, .foregroundColor: link ? NSColor.accent : color,
        ]
        if code { attributes[.backgroundColor] = NSColor.rail }
        if inline.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return attributes
    }
}
