import SwiftUI

private struct GlassKey: EnvironmentKey {
    static let defaultValue = false
}
extension EnvironmentValues {
    var roveGlass: Bool {
        get { self[GlassKey.self] }
        set { self[GlassKey.self] = newValue }
    }
}

struct WindowBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct GlassGroup<Content: View>: View {
    @Environment(\.roveGlass) private var enabled
    @ViewBuilder let content: () -> Content
    var body: some View {
        if #available(macOS 26, *), enabled {
            GlassEffectContainer(spacing: 3) { content() }
        } else {
            content()
        }
    }
}

/// Glass stays on the navigation and control surfaces. Reused file cells,
/// large previews and terminal frames are opaque, even while scrolling.
private struct NavigationSurface: ViewModifier {
    @Environment(\.roveGlass) private var enabled
    let fallback: Color
    let radius: CGFloat
    let interactive: Bool
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26, *) {
            // Preserve the live field editor when style or transparency changes.
            let effect: Glass = interactive ? .regular.interactive() : .regular
            content.background(enabled ? .clear : fallback, in: shape)
                .glassEffect(enabled ? effect : .identity, in: shape)
        } else {
            content.background(fallback, in: shape)
        }
    }
}

/// Put the material on the finished tab so the container always draws
/// the icon, label and close button above the blur. The sidebar itself is
/// already glass, so vertical tabs use a plain selection there.
struct TabSurface: ViewModifier {
    @Environment(\.roveGlass) private var glass
    let selected: Bool
    let inSidebar: Bool
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        if #available(macOS 26, *), glass, !inSidebar {
            content.glassEffect(selected ? .regular.interactive() : .identity, in: shape)
        } else {
            let fill = glass ? Color.chosen : Color(nsColor: .pair(0xffffff, 0x303238))
            content.background(selected ? fill : .clear, in: shape)
        }
    }
}

private struct WindowSurface: ViewModifier {
    @Environment(\.roveGlass) private var enabled
    let fallback: Color
    func body(content: Content) -> some View {
        content.background {
            if enabled { Rectangle().fill(.regularMaterial) } else { fallback }
        }
    }
}

extension View {
    func navigationSurface(_ fallback: Color = .clear, radius: CGFloat = 12, interactive: Bool = false) -> some View {
        modifier(NavigationSurface(fallback: fallback, radius: radius, interactive: interactive))
    }
    func windowSurface(_ fallback: Color) -> some View { modifier(WindowSurface(fallback: fallback)) }
}
