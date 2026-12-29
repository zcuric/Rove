import AppKit
import QuickLookUI
import RoveCore

extension NSEvent {
    var isPreviewSpace: Bool {
        type == .keyDown && keyCode == 49 && modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
    }
}

extension RoveWindow {
    /// A view change may have replaced the table before the next responder
    /// is installed. Restrict Space to browser focus and read-only previews.
    func handlePreviewSpace(_ event: NSEvent) -> Bool {
        guard event.isPreviewSpace, let w = workspace, attachedSheet == nil, w.dialog == nil,
            !w.paletteVisible, w.assistant == nil, !w.terminalFocused
        else { return false }

        if let editor = firstResponder as? NSTextView, editor.isEditable {
            guard let field = w.searchField, field.currentEditor() === editor, field.navigatingResults,
                !editor.hasMarkedText(), w.pane.searching, w.pane.loading || w.pane.firstSelected != nil
            else { return false }
            if !event.isARepeat {
                let pane = w.pane
                pane.whenSearchReady { [weak self, weak pane, weak field] in
                    guard let self, let pane, let field, let w = self.workspace, w.pane === pane,
                        field.navigatingResults, field.currentEditor() === self.firstResponder,
                        self.attachedSheet == nil, !w.paletteVisible, w.assistant == nil, w.dialog == nil,
                        pane.firstSelected != nil
                    else { return }
                    self.makeFirstResponder(pane.listView)
                    w.quickLook()
                }
            }
            return true
        }

        guard
            firstResponder == nil || firstResponder === self || firstResponder === contentView
                || firstResponder is NSTextView || w.page.panes.contains(where: { $0.listView === firstResponder })
        else { return false }
        if !event.isARepeat, w.gallery != nil || w.reader != nil || w.preview.isVisible || w.pane.firstSelected != nil {
            w.quickLook()
        }
        return true
    }
}

/// Quick Look has one panel per app. Only the window selected by AppKit
/// installs its data source and delegate, and relinquishes both together.
@MainActor
final class Preview: NSObject, @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    private var urls = [URL]()
    private weak var browser: Pane?
    private weak var panel: QLPreviewPanel?
    var hasItems: Bool { !urls.isEmpty }
    var isVisible: Bool { panel?.isVisible == true }

    func begin(_ panel: QLPreviewPanel) {
        self.panel = panel
        panel.delegate = self
        panel.dataSource = self
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
    }

    func end(_ panel: QLPreviewPanel) {
        guard self.panel === panel else { return }
        panel.dataSource = nil
        panel.delegate = nil
        self.panel = nil
        browser = nil
        urls = []
    }

    func dismiss() {
        let controlled = panel
        browser = nil
        urls = []
        controlled?.orderOut(nil)
        controlled?.updateController()
    }

    static func files(in pane: Pane, localOnly: Bool) -> [URL] {
        guard !pane.selection.isEmpty else { return [pane.root] }
        let rows = pane.rows
        return pane.selection.compactMap { index in
            guard rows.indices.contains(index), !localOnly || !rows[index].dataless else { return nil }
            return rows[index].url
        }
    }

    func showSelection(in pane: Pane, localOnly: Bool = false) {
        let files = Self.files(in: pane, localOnly: localOnly)
        if files.count < pane.selection.count { pane.owner?.flash("Skipped items stored in the cloud") }
        show(files, browsing: pane.selection.count == 1 ? pane : nil)
    }

    func show(_ files: [URL], browsing pane: Pane? = nil) {
        guard !files.isEmpty, let shared = QLPreviewPanel.shared() else { return }
        if isVisible && files == urls {
            dismiss()
            return
        }
        browser = pane
        urls = files
        if panel === shared {
            shared.reloadData()
            shared.currentPreviewItemIndex = 0
        } else {
            shared.updateController()
        }
        shared.makeKeyAndOrderFront(nil)
    }

    func followSelection() {
        guard let pane = browser, isVisible else { return }
        guard pane.owner?.pane === pane, pane.selection.count == 1, let item = pane.firstSelected else {
            dismiss()
            return
        }
        guard item.url != urls.first else { return }
        // Never start a download while stepping or following a mouse click.
        guard !item.dataless else {
            dismiss()
            pane.owner?.flash("This item is stored in the cloud")
            return
        }
        urls = [item.url]
        panel?.reloadData()
    }

    /// Only single-item previews follow a browser. Shelves and multi-item
    /// previews own an explicit list which Quick Look can navigate itself.
    static func step(_ delta: Int, in pane: Pane, from item: URL) -> URL? {
        guard pane.owner?.pane === pane, pane.selection.count == 1, pane.firstSelected?.id == item.path else {
            return nil
        }
        pane.moveResult(delta)
        return pane.firstSelected?.url
    }

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown, event.keyCode == 125 || event.keyCode == 126,
            event.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty,
            let pane = browser, urls.count == 1, let current = urls.first,
            let next = Self.step(event.keyCode == 125 ? 1 : -1, in: pane, from: current)
        else { return false }
        if next != current {
            followSelection()
        }
        return true
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        urls.indices.contains(index) ? urls[index] as NSURL : nil
    }
}
