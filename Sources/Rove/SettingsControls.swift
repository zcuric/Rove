import SwiftUI

enum SettingsColors {
    static let canvas = Color(nsColor: .pair(0xf3f4f7, 0x101217))
    static let surface = Color(nsColor: .pair(0xffffff, 0x191c22))
    static let sidebar = Color(nsColor: .pair(0xe9ebf1, 0x15181e))
    static let divider = Color(nsColor: .pair(0xe5e6ea, 0x30333a))
}

struct SettingsRule: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var scale

    var body: some View {
        (contrast == .increased ? Color.line : SettingsColors.divider)
            .frame(height: contrast == .increased ? 1 : 1 / max(1, scale))
            .accessibilityHidden(true)
    }
}

/// Keep native controls and keyboard behavior. The same margins align labels,
/// help text and separators on every page, even when a label wraps.
struct SettingsGroup<Content: View>: View {
    let title: String
    let highlighted: Bool
    let content: Content
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    init(_ title: String, highlighted: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.highlighted = highlighted
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !title.isEmpty {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 10)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SettingsColors.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            highlighted
                                ? Color.tint
                                : contrast == .increased
                                    ? Color.line : Color.black.opacity(scheme == .light ? 0.06 : 0),
                            lineWidth: highlighted ? 1.5 : contrast == .increased ? 1 : 0.5
                        )
                        .allowsHitTesting(false)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SettingsCaption: View {
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.body)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(Color.muted)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingsRow<Accessory: View>: View {
    let title: String
    let detail: String?
    let accessory: Accessory

    init(_ field: SettingsField, _ detail: String? = nil, @ViewBuilder accessory: () -> Accessory) {
        self.title = field.rawValue
        self.detail = detail
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 12) {
            SettingsCaption(title: title, detail: detail)
            Spacer(minLength: 0)
            accessory.labelsHidden()
        }
        .padding(.vertical, detail == nil ? 7 : 9)
        .frame(minHeight: 38)
    }
}

struct SettingsSwitch: View {
    let title: String
    let detail: String?
    @Binding var value: Bool

    init(_ field: SettingsField, _ detail: String? = nil, isOn: Binding<Bool>) {
        self.title = field.rawValue
        self.detail = detail
        _value = isOn
    }

    var body: some View {
        Toggle(isOn: $value) {
            SettingsCaption(title: title, detail: detail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch).controlSize(.small)
        .padding(.vertical, detail == nil ? 7 : 9)
        .frame(minHeight: 38)
        .accessibilityLabel(title)
        .accessibilityHint(detail ?? "")
    }
}

struct SettingsFooter: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Color.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
private struct TargetKey: EnvironmentKey {
    static let defaultValue: SettingsSection? = nil
}

extension EnvironmentValues {
    var settingsTarget: SettingsSection? {
        get { self[TargetKey.self] }
        set { self[TargetKey.self] = newValue }
    }
}

struct SettingsBlock<Content: View>: View {
    let section: SettingsSection
    let content: Content
    @Environment(\.settingsTarget) private var target

    init(_ section: SettingsSection, @ViewBuilder content: () -> Content) {
        self.section = section
        self.content = content()
    }

    var body: some View {
        SettingsGroup(section.title, highlighted: target == section) { content }
            .padding(.top, 10)
            .id(section)
            .accessibilityIdentifier("settings." + section.id)
    }
}
