import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Persist only the identifier. When restoring, ask Launch Services for the
/// current location in case the user upgraded or moved the previous app.
struct FolderApplication: Identifiable, Equatable {
    static let finder = "com.apple.finder"
    static let previousKey = "previousFolderApplication"
    let id: String
    let url: URL
    var name: String { url.deletingPathExtension().lastPathComponent }

    init?(_ url: URL?) {
        guard let url, url.isFileURL, let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
            !id.isEmpty
        else { return nil }
        self.id = id
        self.url = url.standardizedFileURL
    }

    static func canAssociate(_ location: URL) -> Bool {
        guard location.isFileURL, location.pathExtension == "app",
            !location.pathComponents.contains("AppTranslocation")
        else { return false }
        let attributes = try? location.resourceValues(forKeys: [.volumeIsReadOnlyKey])
        return attributes?.volumeIsReadOnly != true
    }

    static func previousID(current: String?, replacingWith: String, rove: String, saved: String?) -> String? {
        guard replacingWith == rove else { return nil }
        guard let current, current != rove else { return saved == rove ? nil : saved }
        return current
    }

    // Launch Services can resolve a different installation of the same app.
    // Keep the rollback target whenever the requested bundle became active.
    static func rollbackID(
        current: String?, requested: Self, observed: Self?, rove: String, saved: String?
    ) -> String? {
        guard observed?.id == requested.id else { return saved }
        return previousID(current: current, replacingWith: requested.id, rove: rove, saved: saved)
    }

    @MainActor static func installed(_ id: String?) -> Self? {
        guard let id, let found = Self(NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)),
            found.id == id
        else { return nil }
        return found
    }
}

/// The alert and final check refer to the same pair of apps, even when
/// reactivating Rove refreshes the settings behind the alert.
struct FolderHandlerChange: Identifiable {
    let expected: FolderApplication?
    let requested: FolderApplication
    var id: String { requested.id }
    var originalName: String { expected?.name ?? "System default" }

    func matches(_ current: FolderApplication?) -> Bool { current == expected }
}

/// All macOS changes are initiated here, after confirmation. A user can
/// choose just the shortcuts or the Services without changing any default.
struct FolderHandlerSettings: View {
    @Bindable var prefs: Preferences
    var showExtras: Bool = true
    var onBusyChange: ((Bool) -> Void)? = nil
    @State private var app: FolderApplication?
    @State private var previous: FolderApplication?
    @State private var finder: FolderApplication?
    @State private var pending: FolderHandlerChange?
    @State private var busy = false
    @State private var error: String?
    @State private var showServices = false
    private let rove = FolderApplication(Bundle.main.bundleURL)
    private let movable = FolderApplication.canAssociate(Bundle.main.bundleURL)
    private var current: String { app?.name ?? "System default" }
    private var isRove: Bool { app != nil && app?.id == rove?.id }
    private var otherCopy: Bool { isRove && app?.url != rove?.url }

    @State private var icon: NSImage?
    private let explanation =
        "Apps that respect the folder default open folders here. Finder still manages the desktop and Reveal in Finder."

    @ViewBuilder private var handler: some View {
        HStack {
            Text("Default folder app")
            Spacer()
            if showExtras, let icon {
                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                    .accessibilityHidden(true)
            }
            Text(current).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            if busy { ProgressView().controlSize(.small) }
            if isRove {
                if let previous, previous.id != FolderApplication.finder {
                    Button("Restore \(previous.name)…") { confirm(previous) }
                }
                Button("Restore Finder…") { confirm(finder) }.disabled(finder == nil)
            } else {
                Button("Use Rove…") { confirm(rove) }.disabled(!movable || rove == nil)
            }
        }.disabled(busy)
        if !movable {
            Label(
                "Copy Rove to Applications and open that copy to make it the default.", systemImage: "externaldrive"
            )
            .foregroundStyle(.secondary)
        } else if otherCopy {
            HStack {
                Text("macOS opens a different copy of Rove.").foregroundStyle(.secondary)
                Spacer()
                Button("Use This Copy…") { confirm(rove) }.disabled(busy)
            }
        }
        if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
    }

    var body: some View {
        Group {
            if showExtras {
                VStack(alignment: .leading, spacing: 7) {
                    SettingsBlock(.integration) {
                        handler.padding(.vertical, 8)
                        SettingsRule()
                        SettingsSwitch(.finderKeys, isOn: $prefs.finderKeys)
                        SettingsRule()
                        DisclosureGroup("Finder Services", isExpanded: $showServices) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(
                                    "Select files in Finder, then choose Finder → Services → Reveal in Rove or Add to Rove Shelf."
                                )
                                Text("Assign keys in System Settings → Keyboard → Keyboard Shortcuts → Services.")
                                    .foregroundStyle(Color.muted)
                            }.font(.callout).padding(.vertical, 6)
                        }
                        .padding(.vertical, 9)
                    }
                    SettingsFooter(explanation)
                }
            } else {
                Section {
                    handler
                } header: {
                    Text("macOS integration")
                } footer: {
                    Text(explanation)
                }
            }
        }
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !busy { refresh() }
        }
        .alert(item: $pending) { change in
            let handler = change.requested
            return Alert(
                title: Text("Use \(handler.name) to open folders?"),
                message: Text(
                    "This changes your Mac’s folder app from \(change.originalName) to \(handler.name). You can change it back in Rove → Settings → General."
                ),
                primaryButton: .default(Text("Use " + handler.name)) { apply(change) }, secondaryButton: .cancel())
        }
    }

    private func refresh() {
        let next = FolderApplication(NSWorkspace.shared.urlForApplication(toOpen: UTType.folder))
        if showExtras && next?.url != app?.url {
            icon = next.map { NSWorkspace.shared.icon(forFile: $0.url.path) }
        }
        app = next
        finder = FolderApplication.installed(FolderApplication.finder)
        let saved = defaults.string(forKey: FolderApplication.previousKey)
        previous = saved != rove?.id ? FolderApplication.installed(saved) : nil
    }

    private func confirm(_ handler: FolderApplication?) {
        guard let handler else { return }
        pending = FolderHandlerChange(expected: app, requested: handler)
    }

    private func apply(_ change: FolderHandlerChange) {
        guard !busy, let rove else { return }
        let handler = change.requested
        busy = true
        error = nil
        onBusyChange?(true)
        Task {
            defer {
                busy = false
                onBusyChange?(false)
            }
            refresh()
            guard change.matches(app) else {
                error = "Your default folder app changed. Review it and try again."
                return
            }
            do {
                try await NSWorkspace.shared.setDefaultApplication(at: handler.url, toOpen: .folder)
            } catch {
                self.error = error.localizedDescription
            }
            refresh()
            let key = FolderApplication.previousKey
            let saved = defaults.string(forKey: key)
            let previousID = FolderApplication.rollbackID(
                current: change.expected?.id, requested: handler, observed: app, rove: rove.id, saved: saved)
            if previousID != saved {
                defaults.set(previousID, forKey: key)
                previous = FolderApplication.installed(previousID)
            }
            guard error == nil else { return }
            if app?.id != handler.id {
                error = "macOS kept a different folder app. Check your selection and try again."
            } else if app?.url != handler.url, handler.id != rove.id {
                error = "macOS selected a different copy of \(handler.name)."
            }
        }
    }
}
