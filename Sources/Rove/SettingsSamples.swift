import SwiftUI

struct AppearanceChoices: View {
    @Bindable var prefs: Preferences
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.layoutDirection) private var direction
    @FocusState private var focus: AppearanceMode?

    var body: some View {
        HStack(spacing: 5) {
            ForEach(AppearanceMode.allCases, id: \.self) { mode in
                choice(mode)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Appearance")
    }

    private func choice(_ mode: AppearanceMode) -> some View {
        let selected = prefs.appearance == mode
        let increased = contrast == .increased
        let edge = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let sample = BrowserSample(density: prefs.density, glass: prefs.glass, solid: solid, increased: increased)
        return Button {
            prefs.appearance = mode
        } label: {
            VStack(spacing: 7) {
                Canvas { context, size in
                    sample.draw(in: context, size: size, dark: mode == .dark)
                    if mode == .system {
                        let middle = (size.width / 2).rounded()
                        context.clip(to: Path(CGRect(x: middle, y: 0, width: size.width - middle, height: size.height)))
                        sample.draw(in: context, size: size, dark: true)
                    }
                }
                .frame(height: 78)
                .clipShape(edge)
                .overlay {
                    edge.strokeBorder(
                        Color.ink.opacity(increased ? 0.85 : 0.24), lineWidth: increased ? 1.5 : 0.75)
                    if selected {
                        edge.inset(by: -2).strokeBorder(Color.tint, lineWidth: increased ? 3 : 2)
                    }
                }
                HStack(spacing: 5) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(selected ? Color.tint : Color.muted)
                    Text(mode.rawValue).font(.body.weight(selected ? .semibold : .regular))
                }
                .frame(height: 17)
            }
            .padding(5)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .focused($focus, equals: mode)
        .overlay {
            if focus == mode {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.ink, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
            let forward = (key.key == .rightArrow) == (direction == .leftToRight)
            let choices = AppearanceMode.allCases
            guard let index = choices.firstIndex(of: mode) else { return .ignored }
            let next = index + (forward ? 1 : -1)
            if choices.indices.contains(next) {
                focus = choices[next]
                prefs.appearance = choices[next]
            }
            return .handled
        }
        .accessibilityLabel(mode.rawValue + " appearance")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(mode == .system ? "Follow the macOS appearance" : "Use the " + mode.rawValue + " appearance")
    }
}

/// A miniature of the folder list. Both halves of System use identical geometry.
private struct BrowserSample {
    let density: Density
    let glass: Bool
    let solid: Bool
    let increased: Bool

    func draw(in context: GraphicsContext, size: CGSize, dark: Bool) {
        let palette = FileColors(dark: dark, increased: increased)
        let canvas = Color(nsColor: palette.canvas)
        let ink = Color(nsColor: palette.ink)
        let muted = Color(nsColor: palette.muted)
        let separator = Color(nsColor: palette.separator)
        let selection = Color(nsColor: palette.selection(.controlAccentColor))
        let accent = Color(nsColor: palette.accent(.controlAccentColor))
        let chrome = Color(nsColor: NSColor(rgb: dark ? 0x26282e : 0xebeef3))
        let rail = Color(nsColor: NSColor(rgb: dark ? 0x16171b : 0xf1f3f7))
        let w = size.width
        let h = size.height
        let split = (w * 0.27).rounded()
        let content = w - split
        func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color, _ radius: CGFloat = 1)
        {
            let rect = CGRect(x: x, y: y, width: width, height: height)
            context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(color))
        }

        bar(0, 0, w, h, chrome, 0)
        if glass {
            bar(2, 2, split - 4, h - 4, separator, 6)
            bar(2.5, 2.5, split - 5, h - 5, solid || increased ? rail : canvas.opacity(0.78), 5.5)
        } else {
            bar(0, 0, split, h, rail, 0)
            bar(split - 1, 0, 1, h, separator, 0)
        }
        for (i, color) in [Color.red, .yellow, .green].enumerated() {
            bar(6 + CGFloat(i) * 5, 6, 3.5, 3.5, color, 2)
        }
        bar(7, 16, split * 0.35, 1.5, muted)
        for i in 0..<5 {
            let y = 23 + CGFloat(i) * 9
            if i == 1 { bar(4, y - 4, split - 8, 8, selection, 3) }
            bar(7, y - 1.5, 3, 3, i == 1 ? accent : muted)
            bar(13, y - 1, split - (i.isMultiple(of: 2) ? 21 : 24), 2, i == 1 ? accent : muted)
        }

        // Active tab, search field and the list's column header.
        bar(split + 3, 3, content * 0.43, 9, canvas, glass ? 4 : 2)
        bar(split + 7, 6.5, content * 0.23, 2, ink)
        bar(w - content * 0.33, 4, content * 0.28, 7, canvas, glass ? 3.5 : 1)
        bar(split, 15, content, h - 15, canvas, 0)
        bar(split + 6, 18, content * 0.2, 1.5, muted)
        bar(w - 18, 18, 11, 1.5, muted)
        bar(split, 22, content, 0.75, separator, 0)

        let pitch = density.height * 0.28 + 1
        let lengths: [CGFloat] = [0.35, 0.24, 0.42, 0.31, 0.37, 0.28]
        for (i, length) in lengths.enumerated() {
            let y = 24 + (CGFloat(i) + 0.5) * pitch
            guard y + 3 < h else { break }
            if i == 1 {
                bar(split + 3, y - pitch / 2, content - 6, pitch, selection, 3)
                if increased { bar(split + 3, y - 3, 2, 6, accent) }
            }
            let x = split + 7
            if i < 3 {
                bar(x, y - 3, 3.5, 3, .blue)
                bar(x, y - 2, 7, 4.5, increased ? accent : .cyan)
            } else {
                bar(x + 1, y - 3, 5, 6, muted)
                bar(x + 2, y - 1, 3, 0.75, canvas)
                bar(x + 2, y + 0.75, 2, 0.75, canvas)
            }
            bar(x + 11, y - 1, content * length, 2, ink)
            bar(w - 18, y - 0.75, 11, 1.5, muted)
        }
    }
}
