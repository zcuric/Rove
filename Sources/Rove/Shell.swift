import RoveCore
import SwiftUI

/// Keep dragging, keyboard resizing and VoiceOver within the same limits.
/// Shares exclude the one-point separator. In a very narrow area, the two
/// panes divide the available space equally.
struct PaneDivider {
    let span: CGFloat
    let range: ClosedRange<CGFloat>
    let first: CGFloat
    let second: CGFloat

    init(length: CGFloat, stacked: Bool, ratio: CGFloat) {
        span = max(0, length - 1)
        let minimum = min(span / 2, stacked ? 145 : 237)
        let lower = span == 0 ? 0.5 : max(0.2, minimum / span)
        range = lower...(1 - lower)
        let target = min(range.upperBound, max(lower, ratio))
        first = min(span - minimum, max(minimum, (span * target).rounded()))
        second = span - first
    }

    var share: CGFloat { span > 0 ? first / span : 0.5 }
    var step: CGFloat {
        // Keep 50% and both ends reachable when the minimum clamps the span.
        let half = 0.5 - range.lowerBound
        return half / max(1, (half / 0.05).rounded())
    }

    func fraction(at offset: CGFloat) -> CGFloat {
        guard span > 0 else { return 0.5 }
        return max(range.lowerBound, min(range.upperBound, offset / span))
    }
}

struct Shell: View {
    @Bindable var w: Workspace
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var sidebarWidth = CGFloat(defaults.double(forKey: "sidebarWidth"))
    @State private var inspectorWidth = CGFloat(defaults.double(forKey: "inspectorWidth"))
    private var glass: Bool { w.preferences.glass && !reduceTransparency }
    static let toolbarHeight: CGFloat = 52
    static let glassInset: CGFloat = 6

    static func sideWidth(_ saved: CGFloat, width: CGFloat) -> CGFloat {
        min(max(188, min(360, width - 674)), saved == 0 ? (width < 1050 ? 190 : 214) : saved)
    }
    static func inspectorFits(browserWidth: CGFloat, sideBySide: Bool) -> Bool {
        !sideBySide || browserWidth > 810
    }
    var body: some View {
        GeometryReader { geo in
            let sideLimit = max(188, min(360, geo.size.width - 674))
            let side = Self.sideWidth(sidebarWidth, width: geo.size.width)
            let browserWidth = geo.size.width - (w.sidebar ? side : 0)
            let split = w.page.visibleOther != nil && !w.page.stacked
            let inspectorFits = Self.inspectorFits(browserWidth: browserWidth, sideBySide: split)
            let inspectorLimit = min(556, max(225, browserWidth - (split ? 568 : 429)))
            let info = min(inspectorLimit, inspectorWidth == 0 ? (geo.size.width < 1100 ? 236 : 265) : inspectorWidth)
            HStack(spacing: 0) {
                if w.sidebar {
                    Sidebar(w: w)
                        .navigationSurface(.rail, radius: glass ? 18 : 0)
                        .padding(glass ? Self.glassInset : 0)
                        .frame(width: side)
                        .overlay(alignment: .trailing) {
                            WidthHandle(value: $sidebarWidth, current: side, limits: 188...sideLimit, leading: false)
                        }.zIndex(1)
                    if !glass { Rule(vertical: true) }
                }
                VStack(spacing: 0) {
                    (glass ? Color.clear : Color.rail).frame(height: Self.toolbarHeight)
                    Rule()
                    if w.page.comparing, !w.page.zoomed, let right = w.page.right { ComparisonBar(w: w, right: right) }
                    HStack(spacing: 0) {
                        panes
                        if inspectorFits && w.inspector {
                            Rule(vertical: true)
                            Inspector(w: w).frame(width: info)
                                .overlay(alignment: .leading) {
                                    WidthHandle(
                                        value: $inspectorWidth, current: info, limits: 225...inspectorLimit,
                                        leading: true)
                                }
                        }
                    }
                    Console(
                        w: w, page: w.page,
                        maxHeight: max(
                            130,
                            geo.size.height - (w.page.stacked && w.page.visibleOther != nil ? 390 : 235)
                                - (w.shelfVisible ? 62 : 0)))
                    if w.shelfVisible { TransferShelf(w: w) }
                    if w.preferences.statusBar || w.activity != nil || w.notice != nil {
                        Rule()
                        Footer(w: w)
                    }
                }
            }
            .accessibilityHidden(w.browserCovered)
            .onChange(of: inspectorFits, initial: true) { _, fits in
                if w.inspectorFits != fits { w.inspectorFits = fits }
            }
            .onChange(of: BrowserToolbar.Layout(w, sidebar: w.sidebar ? side : 0, glass: glass), initial: true) {
                _, layout in
                (w.window as? RoveWindow)?.browserToolbar?.update(layout)
            }
        }
        .foregroundStyle(Color.ink).tint(Color.tint).background {
            if glass { WindowBackdrop() } else { Color.canvas }
        }
        .overlay {
            if w.paneGuide { PaneGuide(w: w) }
            if let reader = w.reader { ReaderView(reader: reader) }
            if let gallery = w.gallery { GalleryView(gallery: gallery) }
            if let request = w.assistant { AssistantView(w: w, request: request).id(request.id) }
        }
        .overlay(alignment: .bottom) {
            if let hint = w.fileDropHint {
                Label(hint.message, systemImage: hint.symbol)
                    .font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 9)
                    .background(Color.accentColor, in: Capsule())
                    .shadow(color: .black.opacity(0.16), radius: 7, y: 3)
                    .padding(.horizontal, 28).padding(.bottom, 50).allowsHitTesting(false)
            }
        }
        .environment(\.roveGlass, glass)
        .ignoresSafeArea()
        .sheet(item: $w.dialog, onDismiss: { w.pane.focus() }) { mode in
            DialogView(w: w, mode: mode)
        }
        .sheet(item: $w.groupEditor, onDismiss: { w.pane.focus() }) { edit in
            TabGroupEditor(w: w, edit: edit)
        }
        .alert(
            "Rove couldn’t complete the action",
            isPresented: Binding(get: { w.error != nil }, set: { if !$0 { w.error = nil } })
        ) {
            Button("OK") { w.error = nil }
        } message: {
            Text(w.error ?? "")
        }
        .onChange(of: w.pane.root, initial: true) { _, root in
            w.window?.title = root.displayName + " — Rove"
        }
        .onChange(of: w.page.id, initial: true) { w.pane.focus() }
    }

    private func splitDescription(_ first: CGFloat, length: CGFloat, stacked: Bool) -> Text {
        let percent = Int((100 * first / max(1, length)).rounded())
        return stacked ? Text("Top pane \(percent)%") : Text("Left pane \(percent)%")
    }

    private var panes: some View {
        let tab = w.page
        let stacked = tab.stacked && tab.right != nil
        let split = stacked ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 1))
        // Keep the same native scroll views mounted. The covered pane retains
        // its split geometry while the active one fills the space above it.
        let layout = tab.zoomed ? AnyLayout(ZStackLayout(alignment: .topLeading)) : split
        return GeometryReader { geo in
            let length = stacked ? geo.size.height : geo.size.width
            let divider = PaneDivider(length: length, stacked: stacked, ratio: tab.ratio)
            let first = tab.right == nil ? length : divider.first
            let second = divider.second
            layout {
                // A swap moves the same two live browsers. Separate view
                // slots can deliver leave() after the new slot's start().
                ForEach(tab.panes) { pane in
                    let covered = tab.zoomed && pane !== tab.active
                    let extent = tab.zoomed && !covered ? length : (pane === tab.left ? first : second)
                    Browser(w: w, p: pane)
                        .frame(width: stacked ? nil : extent, height: stacked ? extent : nil)
                        .opacity(covered ? 0 : 1)
                        .allowsHitTesting(!covered)
                        .accessibilityHidden(covered)
                        .zIndex(covered ? -1 : 0)
                }
            }
            .modifier(TabDropSurface(w: w, size: geo.size))
            if tab.visibleOther != nil {
                Color.clear.frame(width: stacked ? nil : 7, height: stacked ? 7 : nil)
                    .overlay { Rule(vertical: !stacked) }
                    .contentShape(Rectangle()).offset(x: stacked ? 0 : first - 3, y: stacked ? first - 3 : 0)
                    .id(tab.id)
                    .onChange(of: length, initial: true) { _, size in tab.splitLength = size }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .named("panes")).onChanged { value in
                            let at = stacked ? value.location.y : value.location.x
                            tab.ratio = divider.fraction(at: at)
                        }
                    ).onTapGesture(count: 2) { tab.ratio = 0.5 }
                    .onHover {
                        if $0 {
                            (stacked ? NSCursor.resizeUpDown : NSCursor.resizeLeftRight).push()
                        } else {
                            NSCursor.pop()
                        }
                    }
                    .accessibilityRepresentation {
                        // Express the displayed size, not the saved ratio,
                        // which may be clamped in a narrow window.
                        ResizeSlider(
                            label: "Resize split",
                            detail: splitDescription(first, length: divider.span, stacked: stacked),
                            position: divider.share, range: divider.range, step: divider.step
                        ) { tab.ratio = $0 }
                        .accessibilityAction(named: "Make panes equal") { tab.ratio = 0.5 }
                    }
            }
        }.coordinateSpace(name: "panes")
    }
}

struct Browser: View {
    let w: Workspace
    let p: Pane
    var body: some View {
        VStack(spacing: 0) {
            PathBar(w: w, pane: p)
            ZStack {
                switch p.displayMode {
                case .grid: FileGrid(pane: p)
                case .list: FileList(pane: p)
                case .columns: ColumnBrowser(pane: p)
                case .gallery: GalleryBrowser(pane: p)
                }
                if p.hasNoRows && !p.loading {
                    VStack(spacing: 10) {
                        Image(
                            systemName: p.error != nil
                                ? "folder.badge.questionmark" : p.searching ? "magnifyingglass" : "folder"
                        )
                        .font(.system(size: 36, weight: .light)).foregroundStyle(Color.muted)
                        Text(p.error != nil ? "Can’t read this folder" : p.searching ? "No matches" : "Empty folder")
                            .font(.title3.bold())
                        if let error = p.error {
                            Text(error).multilineTextAlignment(.center).foregroundStyle(Color.muted)
                            Button("Try Again") { p.reload(invalidate: true) }
                        } else if p.searching {
                            Button("Clear Search") { p.clearSearch() }
                        } else {
                            Button("New Folder") {
                                p.activate()
                                w.present(.newFolder)
                            }
                        }
                    }.frame(maxWidth: 270).padding()
                }
                if p.hasNoRows && p.progressVisible {
                    ProgressView().controlSize(.small)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
        }.background(Color.canvas, ignoresSafeAreaEdges: [])
            .onAppear { if p.owner === w { p.start() } }
            .onDisappear { if p.owner === w { p.leave() } }
    }
}

struct Footer: View {
    let w: Workspace
    private var p: Pane { w.pane }
    var body: some View {
        HStack(spacing: 10) {
            if let activity = w.activity {
                ProgressView().controlSize(.small)
                Text(w.transfer?.checkingCopy == true ? "Checking copy…" : activity)
                if let progress = w.transfer {
                    if progress.total > 1 { Text("\(progress.position) of \(progress.total)").monospacedDigit() }
                    Text(progress.name).truncationMode(.middle).help(progress.name)
                    if progress.nestedFiles > 0 {
                        Text("\(progress.nestedFiles.formatted()) files").monospacedDigit()
                    } else if progress.bytes > 0 {
                        Text(fileSize(progress.bytes)).monospacedDigit()
                    }
                }
                if w.canCancel {
                    Button("Cancel") { w.cancelTransfer() }.buttonStyle(.plain)
                        .foregroundStyle(Color.tint).fixedSize().help("Stop the transfer and roll back completed items")
                }
            } else if let notice = w.notice {
                Image(systemName: w.noticeIcon).foregroundStyle(Color.tint)
                Text(notice).truncationMode(.middle).help(notice)
                if let title = w.redoTitle, notice == "Undo complete" {
                    Button("Redo " + title) { w.perform(.redo) }.buttonStyle(.plain).foregroundStyle(Color.tint)
                } else if let title = w.undoTitle, w.noticeOffersUndo {
                    Button("Undo " + title) { w.perform(.undo) }.buttonStyle(.plain).foregroundStyle(Color.tint)
                }
            } else {
                if !p.hasNoRows && p.progressVisible { ProgressView().controlSize(.small) }
                if !p.selectedRows.isEmpty {
                    Text("\(p.selectedRows.count) selected").foregroundStyle(Color.tint)
                    dot
                }
                if p.searching {
                    Text(
                        p.matched > p.rows.count && !p.loading
                            ? "Showing \(p.rows.count) of \(p.matched)"
                            : "\(p.matched) " + (p.matched == 1 ? "match" : "matches"))
                    dot
                    Text("\(p.scanned) scanned")
                    if p.loading { Button("Stop") { p.stop() }.buttonStyle(.plain).foregroundStyle(Color.tint) }
                    if p.skipped > 0 {
                        Text("·  \(p.skipped) skipped").help(
                            "Some locations are inaccessible or excluded. Content filters also skip binary, cloud-only and oversized files."
                        )
                    }
                } else {
                    Text("\(p.rows.count) " + (p.rows.count == 1 ? "item" : "items"))
                }
            }
            Spacer(minLength: 0)
            if let files = w.library.files, w.activity == nil {
                Button {
                    w.paste(expecting: files.version)
                } label: {
                    HStack(spacing: 5) {
                        KeyCap("⌘V")
                        Text(files.cut ? "Move Here" : "Paste Here")
                    }
                }
                .buttonStyle(.plain).foregroundStyle(Color.tint).fixedSize()
                .help("\(files.prompt) into \(p.root.compactPath)")
            }
            if w.page.zoomed && w.activity == nil {
                Button {
                    w.perform(.zoomPane)
                } label: {
                    HStack(spacing: 5) {
                        KeyCap(Action.zoomPane.hint)
                        Text(w.label(.zoomPane))
                    }
                }.buttonStyle(.plain)
            } else if w.page.visibleOther != nil && w.activity == nil {
                ForEach([Action.copyAcross, .moveAcross, .compare], id: \.self) { action in
                    Button {
                        w.perform(action)
                    } label: {
                        HStack(spacing: 5) {
                            if action == .compare { Image(systemName: action.symbol) } else { KeyCap(action.hint) }
                            Text(action == .copyAcross ? "Copy" : action == .moveAcross ? "Move" : "Compare")
                        }
                    }.buttonStyle(.plain).disabled(!w.enabled(action)).help(w.label(action))
                        .foregroundStyle(action == .compare && w.page.comparing ? Color.tint : Color.muted)
                }
            } else if p.selection.count > 0 && !p.searching && w.activity == nil {
                Button {
                    w.perform(.preview)
                } label: {
                    HStack {
                        KeyCap("Space")
                        Text("Quick Look")
                    }
                }.buttonStyle(.plain)
            }
            if p.searching && !p.selection.isEmpty && w.activity == nil {
                Button {
                    w.perform(.open)
                } label: {
                    HStack {
                        KeyCap("↩")
                        Text("Open")
                    }
                }.buttonStyle(.plain)
                Button {
                    w.perform(.palette)
                } label: {
                    HStack {
                        KeyCap("⌘K")
                        Text("Actions")
                    }
                }.buttonStyle(.plain)
            }
            if p.grid && !p.searching {
                Image(systemName: "square.grid.3x3").font(.system(size: 10))
                Slider(value: Binding(get: { p.iconSize }, set: { p.iconSize = $0 }), in: 56...176, step: 8)
                    .controlSize(.small).frame(width: 100).help("Thumbnail size").accessibilityLabel("Thumbnail size")
                Image(systemName: "square.grid.2x2").font(.system(size: 13))
            }
            HStack(spacing: 3) {
                Tool(
                    w.shelf.isEmpty ? "tray" : "tray.full", w.label(.shelf), shortcut: Action.shelf.hint,
                    active: w.shelfVisible, size: 13, width: 25
                ) { w.shelfVisible.toggle() }
                if !w.shelfVisible && !w.shelf.isEmpty {
                    Text(w.shelf.count.formatted()).foregroundStyle(Color.tint)
                }
            }.dropDestination(for: URL.self) { urls, _ in
                guard urls.contains(where: \.isFileURL) else { return false }
                w.collect(urls)
                return true
            }
            Tool("arrow.clockwise", "Refresh", shortcut: Action.reload.hint, size: 12, width: 24) { w.perform(.reload) }
        }.font(.system(size: 12)).lineLimit(1).foregroundStyle(Color.muted)
            .padding(.leading, 18).padding(.trailing, 12).frame(height: 34).windowSurface(Color.chrome)
    }
    private var dot: some View { Circle().fill(Color.muted.opacity(0.55)).frame(width: 3, height: 3) }
}

/// A clear gesture target otherwise appears as AXUnknown. Expose a
/// real adjustable control only in the accessibility tree.
private struct ResizeSlider: View {
    let label: LocalizedStringKey
    let detail: Text
    let position: CGFloat
    let range: ClosedRange<CGFloat>
    let step: CGFloat
    let update: (CGFloat) -> Void

    var body: some View {
        if range.upperBound > range.lowerBound {
            Slider(
                value: Binding(get: { min(range.upperBound, max(range.lowerBound, position)) }, set: update),
                in: range, step: min(step, range.upperBound - range.lowerBound)
            ) { Text(label) }
            .accessibilityValue(detail)
        } else {
            Text(label).accessibilityValue(detail).disabled(true)
        }
    }
}

private struct WidthHandle: View {
    @Binding var value: CGFloat
    let current: CGFloat
    let limits: ClosedRange<CGFloat>
    let leading: Bool
    @State private var start: CGFloat?
    @State private var hovered = false
    private var key: String { leading ? "inspectorWidth" : "sidebarWidth" }
    var body: some View {
        Color.clear.frame(width: 7).contentShape(Rectangle())
            .overlay(Rectangle().fill(Color.tint.opacity(hovered ? 0.6 : 0)).frame(width: 2))
            .offset(x: leading ? -3 : 3)
            .onHover { inside in
                hovered = inside
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { change in
                    if start == nil { start = current }
                    let candidate = (start ?? current) + change.translation.width * (leading ? -1 : 1)
                    value = max(limits.lowerBound, min(limits.upperBound, candidate.rounded()))
                }.onEnded { _ in
                    start = nil
                    defaults.set(Double(value), forKey: key)
                }
            ).onTapGesture(count: 2) {
                value = 0
                defaults.removeObject(forKey: key)
            }
            .accessibilityRepresentation {
                ResizeSlider(
                    label: leading ? "Resize inspector" : "Resize sidebar",
                    detail: Text("\(Int(current.rounded())) points"),
                    position: current, range: limits, step: 12
                ) { width in
                    value = width
                    defaults.set(Double(width), forKey: key)
                }
            }
    }
}
