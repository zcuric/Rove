import QuickLookThumbnailing
import RoveCore
import SwiftUI
import UniformTypeIdentifiers

extension NSColor {
    convenience init(rgb: Int) {
        self.init(
            srgbRed: CGFloat(rgb >> 16 & 255) / 255,
            green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
    static func pair(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) {
            $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(rgb: dark) : NSColor(rgb: light)
        }
    }
}

/// AppKit supplies the effective appearance, including Increase Contrast.
/// Build the four solid palettes once, then resolve only the user's accent.
struct FileColors {
    let dark: Bool
    let increased: Bool
    let canvas: NSColor
    let ink: NSColor
    let muted: NSColor
    let separator: NSColor

    init(dark: Bool, increased: Bool) {
        self.dark = dark
        self.increased = increased
        canvas = NSColor(rgb: dark ? (increased ? 0x0d0e10 : 0x1b1c20) : 0xffffff)
        if increased {
            ink = dark ? .white : .black
            muted = NSColor(rgb: dark ? 0xd7dbe0 : 0x353942)
            separator = NSColor(rgb: dark ? 0x898c92 : 0x777a81)
        } else {
            ink = NSColor(rgb: dark ? 0xf0f1f5 : 0x1e222b)
            muted = NSColor(rgb: dark ? 0xacb0ba : 0x5c626e)
            separator = NSColor(rgb: dark ? 0x303136 : 0xe4e6eb)
        }
    }

    private static let light = FileColors(dark: false, increased: false)
    private static let night = FileColors(dark: true, increased: false)
    private static let strongLight = FileColors(dark: false, increased: true)
    private static let strongNight = FileColors(dark: true, increased: true)

    static func palette(_ appearance: NSAppearance) -> FileColors {
        switch appearance.name {
        case .accessibilityHighContrastAqua, .accessibilityHighContrastVibrantLight: .strongLight
        case .accessibilityHighContrastDarkAqua, .accessibilityHighContrastVibrantDark: .strongNight
        default: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .night : .light
        }
    }

    func selection(_ tint: NSColor) -> NSColor {
        // A near-black accent on a dark list and a light yellow on a light
        // list need a little separation from the row behind them.
        let source = tint.usingColorSpace(.sRGB) ?? ink
        let luma = source.luma
        let weak = dark ? luma < 0.33 : luma > 0.69
        let color = weak ? (source.blended(withFraction: 0.36, of: ink) ?? source) : source
        return canvas.blended(withFraction: dark ? (luma > 0.65 ? 0.15 : 0.24) : 0.15, of: color) ?? canvas
    }

    /// Keep a bright accent readable on light shapes and a dark accent on dark ones.
    func accent(_ tint: NSColor) -> NSColor {
        let target: NSColor = dark ? .white : .black
        guard !increased, let c = tint.usingColorSpace(.sRGB) else { return target }
        let luma = c.luma
        let mix = dark ? (0.66 - luma) / max(0.01, 1 - luma) : (luma - 0.29) / max(0.01, luma)
        return c.blended(withFraction: max(0, mix), of: target) ?? target
    }
}

extension NSColor {
    fileprivate var luma: CGFloat { 0.213 * redComponent + 0.715 * greenComponent + 0.072 * blueComponent }

    static let canvas = NSColor(name: nil) { FileColors.palette($0).canvas }
    static let rail = pair(0xf1f3f7, 0x16171b)
    static let chrome = pair(0xf8f9fb, 0x212226)
    static let ink = NSColor(name: nil) { FileColors.palette($0).ink }
    static let muted = NSColor(name: nil) { FileColors.palette($0).muted }
    static let separator = NSColor(name: nil) { FileColors.palette($0).separator }
    static let accent = NSColor(name: nil) { FileColors.palette($0).accent(.controlAccentColor) }
    static let selection = NSColor(name: nil) { FileColors.palette($0).selection(.controlAccentColor) }
    static let secondarySelection = NSColor(name: nil) {
        FileColors.palette($0).selection(.unemphasizedSelectedContentBackgroundColor)
    }
}

extension Color {
    static let canvas = Color(nsColor: .canvas)
    static let rail = Color(nsColor: .rail)
    static let chrome = Color(nsColor: .chrome)
    static let tint = Color(nsColor: .accent)
    static let ink = Color(nsColor: .ink)
    static let muted = Color(nsColor: .muted)
    static let line = Color(nsColor: .separator)
    static let hover = Color.primary.opacity(0.068)
    static let chosen = Color(nsColor: .selection)
}

struct Rule: View {
    var vertical = false
    var body: some View {
        Color.line.frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

struct Press: ButtonStyle {
    var active = false
    var radius: CGFloat = 6
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        LabelView(content: configuration.label, active: active, pressed: configuration.isPressed, radius: radius)
            .opacity(enabled ? 1 : 0.32)
    }
    private struct LabelView<Content: View>: View {
        let content: Content
        let active: Bool
        let pressed: Bool
        let radius: CGFloat
        @Environment(\.isEnabled) private var enabled
        @State private var hovered = false
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            content.contentShape(Rectangle())
                .background(
                    enabled && pressed ? Color.primary.opacity(0.13) : enabled && hovered ? Color.hover : .clear,
                    in: shape
                )
                .background(active ? Color.chosen : .clear, in: shape)
                .onHover { hovered = $0 }
        }
    }
}

extension View {
    /// VoiceOver announces the action. The pointer hint also includes the
    /// live shortcut, which may change when Finder shortcuts are enabled.
    func toolHelp(_ title: String, detail: String? = nil, shortcut: String = "") -> some View {
        modifier(ToolHelp(title: title, detail: detail ?? title, shortcut: shortcut))
    }
}

struct Tool: View {
    let symbol: String
    let label: String
    let shortcut: String
    let detail: String?
    var active: Bool
    var size: CGFloat
    var width: CGFloat
    let perform: () -> Void
    init(
        _ symbol: String, _ label: String, detail: String? = nil, shortcut: String = "", active: Bool = false,
        size: CGFloat = 14, width: CGFloat = 30,
        action: @escaping () -> Void
    ) {
        self.symbol = symbol
        self.label = label
        self.detail = detail
        self.shortcut = shortcut
        self.active = active
        self.size = size
        self.width = width
        self.perform = action
    }
    var body: some View {
        Button(action: perform) {
            Image(systemName: symbol).font(.system(size: size, weight: .medium))
                .foregroundStyle(active ? Color.tint : Color.ink.opacity(0.88)).frame(
                    width: width, height: 28)
        }.buttonStyle(Press(active: active, radius: 7))
            .toolHelp(label, detail: detail, shortcut: shortcut)
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}
struct KeyCap: View {
    let key: String
    init(_ key: String) { self.key = key }
    var body: some View {
        Text(key).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.muted).padding(.horizontal, 5)
            .frame(height: 18).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.primary.opacity(0.09)))
    }
}

@MainActor enum Icons {
    private static let applicationDirectories: Set<String> = [
        "/Applications", "/System/Applications", "/Applications/Utilities",
        "/System/Applications/Utilities", home.path + "/Applications",
    ]
    private static let small: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 384
        return cache
    }()
    static func icon(_ url: URL, folder: Bool, detailed: Bool = false, modified: Date? = nil) -> NSImage {
        availableIcon(url, folder: folder, detailed: detailed, modified: modified)
            ?? ApplicationIcons.icon(url.path, modified: modified)
    }

    /// Reused list and grid cells cancel the returned request on reuse.
    /// Always supply the best immediately available icon first.
    static func display(_ entry: Entry, update: @escaping (NSImage?) -> Void) -> Task<Void, Never>? {
        if entry.isApplication { return ApplicationIcons.display(entry, update: update) }
        if let image = availableIcon(entry.url, folder: entry.isDirectory, detailed: false, modified: entry.modified) {
            update(image)
            return nil
        }
        update(typeIcon(entry.fileExtension.lowercased(), folder: entry.isDirectory))
        guard !entry.dataless else { return nil }
        return Task {
            guard !Task.isCancelled,
                let image = await ApplicationIcons.load(entry.id, modified: entry.modified), !Task.isCancelled
            else { return }
            update(image)
        }
    }

    /// Return theme artwork, a type icon, or a cached native icon. A miss
    /// means the precise artwork needs an Icon Services lookup by path.
    static func availableIcon(_ url: URL, folder: Bool, detailed: Bool, modified: Date?) -> NSImage? {
        let ext = url.pathExtension.lowercased()
        if ext == "app" { return ApplicationIcons.cached(url.path, modified: modified) }
        let applications = folder && applicationDirectories.contains(url.path)
        if !applications && Preferences.shared.themedIcons {
            if !folder, let format = AudioFormat.identify(ext) { return AudioIcons.image(for: format) }
            if let styled = CodeIcons.icon(url, folder: folder) { return styled }
        }
        if applications || detailed || folder && url.deletingLastPathComponent().path == home.path {
            return ApplicationIcons.cached(url.path, modified: modified)
        }
        return typeIcon(ext, folder: folder)
    }

    static func typeIcon(_ ext: String, folder: Bool) -> NSImage {
        let key = (folder ? "<folder>" : ext) as NSString
        if let icon = small.object(forKey: key) { return icon }
        let icon = NSWorkspace.shared.icon(for: folder ? .folder : (UTType(filenameExtension: ext) ?? .data))
        small.setObject(icon, forKey: key)
        return icon
    }
}

@MainActor private let countFormatter = ByteCountFormatter()
@MainActor func fileSize(_ bytes: Int64) -> String {
    bytes == 0 ? "0 bytes" : countFormatter.string(fromByteCount: bytes)
}

@MainActor enum Dates {
    static let date: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        f.doesRelativeDateFormatting = true
        return f
    }()
    static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()
    static func string(_ value: Date) -> String {
        date.string(from: value) + ", " + time.string(from: value)
    }
}
