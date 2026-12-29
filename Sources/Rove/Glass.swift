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
        if #available(macOS 26, *), enabled {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            content.background(fallback, in: shape)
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
