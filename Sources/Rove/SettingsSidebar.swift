import AppKit
import SwiftUI

@MainActor @Observable final class SettingsPanel {
    private(set) var navigation: SettingsNavigation
    private(set) var revision: UInt = 0
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            if let commands = ShortcutGroup.keyMatches(query) {
                shortcut = commands.count == 1 ? commands[0].title : "\(commands.count) matching shortcuts"
                matches = commands.isEmpty ? [] : [.shortcuts]
            } else {
                shortcut = nil
                matches = SettingsSection.matches(query)
            }
            cursor = 0
        }
    }
    private(set) var matches: [SettingsSection] = []
    private(set) var cursor = 0
    private(set) var shortcut: String?
    @ObservationIgnored var onNavigate: (() -> Void)?

    init(page: SettingsPage) { navigation = SettingsNavigation(page: page) }

    var filtering: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func show(_ page: SettingsPage, section: SettingsSection? = nil) {
        navigation.show(page, section: section, shortcutFilter: shortcut == nil ? "" : query)
        finish()
    }

    func back() {
        guard navigation.canGoBack else { return }
        navigation.back()
        finish()
    }

    func forward() {
        guard navigation.canGoForward else { return }
        navigation.forward()
        finish()
    }

    func move(_ step: Int) {
        guard !matches.isEmpty else { return }
        cursor = min(matches.count - 1, max(0, cursor + step))
    }

    func commit() {
        guard matches.indices.contains(cursor) else { return }
        let target = matches[cursor]
        show(target.page, section: target)
    }

    private func finish() {
        if !query.isEmpty { query = "" }
        revision &+= 1
        onNavigate?()
    }
}

extension SettingsPage {
    var tint: Color {
        switch self {
        case .general: Color(nsColor: .systemGray)
        case .browsing: Color(nsColor: .systemBlue)
        case .appearance: Color(nsColor: .systemIndigo)
        case .sidebar: Color(nsColor: .systemTeal)
        case .toolbar: Color(nsColor: .systemOrange)
        case .terminal: Color(nsColor: .pair(0x252c32, 0x232e2e))
        case .shortcuts: Color(nsColor: .systemPurple)
        case .advanced: Color(nsColor: .pair(0x546579, 0x5b728a))
        }
    }

    var badge: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(self == .terminal ? Color(nsColor: .systemGreen) : Color.white)
            .frame(width: 20, height: 20)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(0.13), lineWidth: 0.5)
            }
            .accessibilityHidden(true)
    }
}

/// Keep native search editing and IME handling. Navigation applies to just the
/// suggestions, so an arrow key never toggles the setting under the cursor.
private struct SettingsSearch: NSViewRepresentable {
    let panel: SettingsPanel

    final class Field: NSSearchField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            (window as? SettingsWindow)?.search = self
        }
    }

    @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
        let panel: SettingsPanel
        init(_ panel: SettingsPanel) { self.panel = panel }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? Field else { return }
            panel.query = field.stringValue
        }

        func searchFieldDidEndSearching(_ sender: NSSearchField) {
            if sender.stringValue.isEmpty { panel.query = "" }
        }

        private func announceSelection(in control: NSControl) {
            guard NSWorkspace.shared.isVoiceOverEnabled, let window = control.window else { return }
            let message: String
            if panel.matches.indices.contains(panel.cursor) {
                let item = panel.matches[panel.cursor]
                message =
                    "\(panel.shortcut ?? item.title), \(item.page.rawValue), \(panel.cursor + 1) of \(panel.matches.count)"
            } else {
                message = "No matching settings"
            }
            NSAccessibility.post(
                element: window, notification: .announcementRequested,
                userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch command {
            case #selector(NSResponder.moveDown(_:)) where panel.filtering:
                panel.move(1)
                announceSelection(in: control)
            case #selector(NSResponder.moveUp(_:)) where panel.filtering:
                panel.move(-1)
                announceSelection(in: control)
            case #selector(NSResponder.insertNewline(_:)):
                panel.commit()
            case #selector(NSResponder.cancelOperation(_:)):
                if !panel.query.isEmpty { panel.query = "" } else { control.window?.makeFirstResponder(nil) }
            default: return false
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(panel) }
    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.placeholderString = "Search settings"
        field.setAccessibilityLabel("Search settings")
        field.toolTip = "Search settings (⌘F)"
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }
    func updateNSView(_ field: Field, context: Context) {
        if field.stringValue != panel.query { field.stringValue = panel.query }
    }
}

struct SettingsSidebar: View {
    let panel: SettingsPanel
    let prefs: Preferences
    @Environment(\.accessibilityReduceTransparency) private var solid
    @FocusState private var focused: SettingsPage?
    private static let groups: [[SettingsPage]] = [
        [.general, .browsing], [.appearance, .sidebar, .toolbar], [.terminal, .shortcuts], [.advanced],
    ]
    private static let about = RoveApp.aboutOptions(Bundle.main.infoDictionary ?? [:])

    var body: some View {
        VStack(spacing: 0) {
            SettingsSearch(panel: panel)
                .frame(height: 28)
                .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 10)
            if panel.filtering { suggestions } else { categories }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            SettingsColors.sidebar.opacity(solid || !prefs.glass ? 1 : 0.76).ignoresSafeArea()
        }
    }

    private var categories: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                NSApp.orderFrontStandardAboutPanel(options: Self.about)
            } label: {
                HStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage).resizable()
                        .frame(width: 34, height: 34).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Rove").font(.body.weight(.medium))
                        if let version = Self.about[.applicationVersion] as? String,
                            let build = Self.about[.version] as? String
                        {
                            Text("\(version) · \(build)").font(.caption).foregroundStyle(Color.muted)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
                .frame(height: 44)
            }
            .buttonStyle(Press(radius: 8))
            .accessibilityLabel("About Rove")
            .help("About Rove")
            .padding(.horizontal, 10)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(Self.groups.indices, id: \.self) { i in
                            VStack(spacing: 2) {
                                ForEach(Self.groups[i], id: \.self) { page in
                                    let chosen = panel.navigation.page == page
                                    Button {
                                        panel.show(page)
                                    } label: {
                                        HStack(spacing: 8) {
                                            page.badge
                                            Text(page.rawValue)
                                                .font(.system(size: 13, weight: chosen ? .medium : .regular))
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 10)
                                        .frame(minHeight: 30)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(Press(active: chosen, radius: 8))
                                    .help(page.help)
                                    .accessibilityLabel(page.rawValue)
                                    .accessibilityAddTraits(chosen ? .isSelected : [])
                                    .focused($focused, equals: page)
                                    .id(page)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onMoveCommand { direction in
                    guard direction == .up || direction == .down else { return }
                    let pages = Self.groups.flatMap { $0 }
                    guard let index = pages.firstIndex(of: focused ?? panel.navigation.page) else { return }
                    let next = index + (direction == .down ? 1 : -1)
                    guard pages.indices.contains(next) else { return }
                    focused = pages[next]
                    panel.show(pages[next])
                }
                .onChange(of: panel.navigation.page) { reader.scrollTo(panel.navigation.page) }
            }
        }
    }

    @ViewBuilder private var suggestions: some View {
        if panel.matches.isEmpty {
            Text("No matching settings")
                .foregroundStyle(.secondary).padding(.top, 18)
        } else {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(panel.matches.enumerated()), id: \.element.id) { index, section in
                            Button {
                                panel.show(section.page, section: section)
                            } label: {
                                HStack(spacing: 9) {
                                    section.page.badge
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(panel.shortcut ?? section.title).font(.body)
                                        Text(section.page.rawValue).font(.caption).foregroundStyle(Color.muted)
                                    }
                                    .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                    if panel.cursor == index {
                                        Image(systemName: "return")
                                            .font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .multilineTextAlignment(.leading)
                                .padding(.horizontal, 9).padding(.vertical, 6)
                            }
                            .buttonStyle(Press(radius: 8))
                            .background(
                                panel.cursor == index ? Color.primary.opacity(0.09) : .clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .accessibilityHint("Show this setting")
                            .accessibilityAddTraits(panel.cursor == index ? .isSelected : [])
                            .id(section.id)
                        }
                    }
                    .padding(.horizontal, 10).padding(.bottom, 12)
                }
                .onChange(of: panel.cursor) {
                    if panel.matches.indices.contains(panel.cursor) { reader.scrollTo(panel.matches[panel.cursor].id) }
                }
                .onChange(of: panel.matches) {
                    if let first = panel.matches.first { reader.scrollTo(first.id, anchor: .top) }
                }
            }
        }
    }
}
