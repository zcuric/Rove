import SwiftUI

/// A lightweight layout preview over the browser. The real folders stay
/// mounted until a drop is committed, even when both tabs are in the background.
struct TabDropPreview: View {
    let w: Workspace

    var body: some View {
        if let hint = w.tabDropHint {
            TabDropGuide(hint: hint)
                .transition(.identity)
                .transaction { $0.animation = nil }
        }
    }
}

struct TabDropGuide: View {
    let hint: TabDropHint
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                if case .split(let edge) = hint.action {
                    let layout =
                        edge.stacked
                        ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 5))
                    layout {
                        half(incoming: edge.leading, edge: edge)
                        half(incoming: !edge.leading, edge: edge)
                    }
                    .padding(6)
                    .background(Color.canvas.opacity(reduceTransparency ? 1 : 0.62))
                }
                if showsGuide(in: geo.size) {
                    HStack(spacing: 7) {
                        switch hint.action {
                        case .split:
                            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                            Text("Choose a side")
                            Divider().frame(height: 13).padding(.horizontal, 3)
                            KeyCap("⇧")
                            Text("Reorder")
                        case .reorder:
                            Label("Reorder Tabs", systemImage: "arrow.left.arrow.right")
                        case .separateFirst:
                            Text("Separate tabs before joining")
                            Divider().frame(height: 13).padding(.horizontal, 3)
                            KeyCap("⇧")
                            Text("Reorder")
                        case .pinnedBoundary:
                            Text("Keep pinned tabs together")
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 13).frame(height: 32)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.10)))
                    .padding(.bottom, 15)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
    }

    private func showsGuide(in size: CGSize) -> Bool {
        guard case .split(let edge) = hint.action else { return true }
        return size.height > (edge.stacked ? 304 : 164) && size.width > 278
    }

    private func half(incoming: Bool, edge: PaneEdge) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return shape.fill(incoming ? Color.tint.opacity(0.15) : Color.canvas.opacity(0.38))
            .overlay {
                shape.strokeBorder(incoming ? Color.tint : Color.ink.opacity(0.16), lineWidth: incoming ? 2 : 1)
            }
            .overlay {
                VStack(spacing: 5) {
                    if incoming {
                        Label(edge.label, systemImage: edge.symbol)
                            .foregroundStyle(Color.tint).font(.system(size: 12, weight: .semibold))
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "folder.fill").foregroundStyle(incoming ? Color.tint : Color.muted)
                        Text(verbatim: incoming ? hint.source : hint.target)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.ink)
                }
                .padding(.horizontal, 15).padding(.vertical, 10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.10)))
                .padding(.horizontal, 8)
            }
    }
}
