import SwiftUI
import UniformTypeIdentifiers

/// Tabs carry only an identity. Separating them from toolbar controls and
/// file URLs keeps ordinary file drops and spring-loaded folders independent.
struct DraggedTab: Transferable, Codable {
    static let type = UTType(exportedAs: "local.rove.tab")
    static let pasteboardType = NSPasteboard.PasteboardType(type.identifier)
    let id: UUID
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: type).visibility(.ownProcess)
    }

    /// The window can also receive real files. A tab is always a single
    /// small, in-process token and is never a file operation.
    @MainActor static func read(from sender: NSDraggingInfo) -> Self? {
        let board = sender.draggingPasteboard
        guard sender.draggingSource != nil,
            board.availableType(from: [.fileURL, .init("NSFilenamesPboardType")]) == nil,
            let data = board.data(forType: pasteboardType), data.count <= 256
        else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}

private struct TabHover: Equatable {
    let edge: PaneEdge?
}

/// AppKit owns the list and grid destinations. Register only for our
/// window's tab type. All clicks, scrolling and file drags pass through.
private struct TabDropTarget: NSViewRepresentable {
    let w: Workspace
    @Binding var hover: TabHover?

    func makeNSView(context: Context) -> Surface {
        let surface = Surface()
        surface.registerForDraggedTypes([DraggedTab.pasteboardType])
        surface.setAccessibilityElement(false)
        return surface
    }

    func updateNSView(_ surface: Surface, context: Context) {
        surface.w = w
        surface.highlight = { next in
            if hover != next { hover = next }
        }
    }

    final class Surface: NSView {
        weak var w: Workspace?
        var highlight: ((TabHover?) -> Void)?
        private var target: UUID?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func edge(_ info: NSDraggingInfo) -> PaneEdge? {
            PaneEdge.target(convert(info.draggingLocation, from: nil), in: bounds.size)
        }

        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            guard sender.draggingSource != nil, w?.page.right == nil else { return [] }
            target = w?.page.id
            return draggingUpdated(sender)
        }

        override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
            guard let target, w?.page.id == target else { return [] }
            let edge = edge(sender)
            highlight?(TabHover(edge: edge))
            return edge == nil ? [] : .copy
        }

        override func draggingExited(_ sender: NSDraggingInfo?) { clear() }
        override func draggingEnded(_ sender: NSDraggingInfo) { clear() }

        private func clear() {
            target = nil
            highlight?(nil)
        }

        override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
            target != nil && edge(sender) != nil
        }

        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            defer { clear() }
            guard let w, let target, let edge = edge(sender), let tab = DraggedTab.read(from: sender)
            else { return false }
            return w.dockTab(tab.id, on: target, at: edge)
        }
    }
}

struct TabDropSurface: ViewModifier {
    let w: Workspace
    let size: CGSize
    @State private var hover: TabHover?

    func body(content: Content) -> some View {
        content
            .overlay { if w.page.right == nil { TabDropTarget(w: w, hover: $hover) } }
            .onChange(of: w.currentID) { hover = nil }
            .overlay {
                TabDropPreview(w: w).allowsHitTesting(false).accessibilityHidden(true)
            }
            .overlay {
                if let hover, w.page.right == nil {
                    indicator(hover.edge)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }

    @ViewBuilder private func indicator(_ edge: PaneEdge?) -> some View {
        if let edge {
            let width = edge.stacked ? size.width : size.width / 2
            let height = edge.stacked ? size.height / 2 : size.height
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.tint.opacity(0.13))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.tint, lineWidth: 2))
                .overlay {
                    Label(edge.label, systemImage: edge.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 15).padding(.vertical, 9)
                        .background(.regularMaterial, in: Capsule())
                }
                .padding(6).frame(width: width, height: height)
                .position(
                    x: edge == .right ? size.width - width / 2 : width / 2,
                    y: edge == .bottom ? size.height - height / 2 : height / 2)
        } else {
            Text("Drop on an edge to split")
                .font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 28)
        }
    }
}

struct PaneGuide: View {
    let w: Workspace
    private var split: Bool { w.page.right != nil }
    private var stacked: Bool { w.page.stacked }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear.contentShape(Rectangle()).onTapGesture { w.paneGuide = false }
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    KeyCap("⌃W")
                    Text("Pane Commands").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button {
                        w.paneGuide = false
                    } label: {
                        KeyCap("esc")
                    }
                    .buttonStyle(.plain).accessibilityLabel("Dismiss pane commands")
                }.padding(.horizontal, 7)
                Rule()
                HStack {
                    action(.vertical, split ? "Side by Side" : "Split Right", "rectangle.split.2x1")
                    action(.horizontal, split ? "Top and Bottom" : "Split Below", "rectangle.split.1x2")
                }
                if split {
                    HStack {
                        if stacked {
                            action(.up, "Focus Above", "arrow.up")
                            action(.down, "Focus Below", "arrow.down")
                        } else {
                            action(.left, "Focus Left", "arrow.left")
                            action(.right, "Focus Right", "arrow.right")
                        }
                    }
                    HStack {
                        action(.next, "Other Pane", "arrow.turn.down.right")
                        action(.swap, "Swap Panes", "arrow.left.arrow.right")
                    }
                    let first = w.page.active === w.page.left
                    let side = stacked ? (first ? "Top" : "Bottom") : (first ? "Left" : "Right")
                    if !w.page.zoomed {
                        HStack {
                            action(.grow, "Grow " + side + " Pane", "plus")
                                .disabled(w.page.resizedRatio(growing: true) == nil)
                            action(.shrink, "Shrink " + side + " Pane", "minus")
                                .disabled(w.page.resizedRatio(growing: false) == nil)
                        }
                        action(.equalize, "Equal Sizes", "equal")
                    }
                    HStack {
                        action(.zoom, w.label(.zoomPane), Action.zoomPane.symbol)
                        action(.only, w.page.splitOrigin == nil ? "Keep This Pane" : "Separate Tabs", "rectangle")
                    }
                } else {
                    let p = w.pane
                    let folder = p.selection.count == 1 && p.firstSelected?.isDirectory == true
                    Text(folder ? "Open “\(p.firstSelected?.name ?? "")” beside this folder" : "Split the current view")
                        .font(.callout).foregroundStyle(Color.muted).truncationMode(.middle).lineLimit(1)
                        .padding(.horizontal, 7)
                }
            }
            .padding(12).frame(width: 414)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Color.line))
            .shadow(color: .black.opacity(0.16), radius: 16, y: 5)
            .padding(.bottom, 48)
        }
    }

    private func action(_ command: PaneCommand, _ title: String, _ symbol: String) -> some View {
        Button {
            w.performPaneCommand(command)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 17).foregroundStyle(Color.tint)
                Text(title)
                Spacer()
                KeyCap(command.rawValue)
            }
            .font(.system(size: 13)).padding(.horizontal, 7).frame(height: 27)
        }.buttonStyle(Press())
    }
}
