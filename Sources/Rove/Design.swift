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
    static let canvas = pair(0xffffff, 0x1b1c20)
    static let rail = pair(0xf1f3f7, 0x16171b)
    static let chrome = pair(0xf8f9fb, 0x212226)
    static let accent = pair(0x0866d8, 0x64b2ff)
    static let ink = pair(0x1e222b, 0xf0f1f5)
    static let muted = pair(0x606673, 0xa2a6b0)
    static let selection = pair(0xdbebff, 0x233d61)
    static let separator = pair(0xe4e6eb, 0x303136)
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
        @State var hovered = false
        var body: some View {
            content.contentShape(Rectangle())
                .background(
                    active ? Color.chosen : pressed ? Color.primary.opacity(0.13) : hovered ? Color.hover : .clear,
                    in: RoundedRectangle(cornerRadius: radius, style: .continuous)
                )
                .onHover { hovered = $0 }
        }
    }
}

struct Tool: View {
    let symbol: String
    let label: String
    var active: Bool
    var size: CGFloat
    var width: CGFloat
    let perform: () -> Void
    init(
        _ symbol: String, _ label: String, active: Bool = false, size: CGFloat = 14, width: CGFloat = 30,
        action: @escaping () -> Void
    ) {
        self.symbol = symbol
        self.label = label
        self.active = active
        self.size = size
        self.width = width
        self.perform = action
    }
    var body: some View {
        Button(action: perform) {
            Image(systemName: symbol).font(.system(size: size, weight: .medium))
                .foregroundStyle(active ? Color.tint : Color.ink.opacity(0.88)).frame(width: width, height: 28)
        }.buttonStyle(Press(active: active)).help(label).accessibilityLabel(label)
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
        let ext = url.pathExtension.lowercased()
        // The bundled file theme maps .app to a generic binary. Ask macOS
        // for the icon of this exact bundle, even outside /Applications.
        if ext == "app" { return ApplicationIcons.icon(url.path, modified: modified) }
        let applications = folder && applicationDirectories.contains(url.path)
        if !applications && Preferences.shared.themedIcons {
            if !folder, let format = AudioFormat.identify(ext) { return AudioIcons.image(for: format) }
            if let styled = CodeIcons.icon(url, folder: folder) { return styled }
        }
        let unique = applications || detailed || folder && url.deletingLastPathComponent().path == home.path
        let key = (unique ? url.path : folder ? "<folder>" : ext) as NSString
        if let icon = small.object(forKey: key) { return icon }
        let icon: NSImage
        if unique {
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            icon = NSWorkspace.shared.icon(for: folder ? .folder : (UTType(filenameExtension: ext) ?? .data))
        }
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
