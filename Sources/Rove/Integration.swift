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

    @MainActor static func installed(_ id: String?) -> Self? {
        guard let id, let found = Self(NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)),
            found.id == id
        else { return nil }
        return found
    }
}

/// All macOS changes are initiated here, after confirmation. A user can
/// choose just the shortcuts or the Services without changing any default.
struct FolderHandlerSettings: View {
    @Bindable var prefs: Preferences
    @State private var app: FolderApplication?
    @State private var previous: FolderApplication?
    @State private var finder: FolderApplication?
    @State private var pending: FolderApplication?
    @State private var busy = false
    @State private var error: String?
    @State private var showServices = false
    private let rove = FolderApplication(Bundle.main.bundleURL)
    private let movable = FolderApplication.canAssociate(Bundle.main.bundleURL)
    private var current: String { app?.name ?? "System default" }
    private var isRove: Bool { app != nil && app?.id == rove?.id }
    private var otherCopy: Bool { isRove && app?.url != rove?.url }

    var body: some View {
        Section {
            HStack {
                Text("Default folder app")
                Spacer()
                Text(current).foregroundStyle(.secondary)
                if busy { ProgressView().controlSize(.small) }
                if isRove {
                    if let previous, previous.id != FolderApplication.finder {
                        Button("Restore \(previous.name)…") { pending = previous }
                    }
                    Button("Restore Finder…") { pending = finder }.disabled(finder == nil)
                } else {
                    Button("Use Rove…") { pending = rove }.disabled(!movable || rove == nil)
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
                    Button("Use This Copy…") { pending = rove }.disabled(busy)
                }
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            Toggle("Use Finder keyboard shortcuts", isOn: $prefs.finderKeys)
            DisclosureGroup("Finder Services", isExpanded: $showServices) {
                Text("Select files in Finder, then choose Finder → Services → Reveal in Rove or Add to Rove Shelf.")
                Text("Assign keys in System Settings → Keyboard → Keyboard Shortcuts → Services.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("macOS integration")
        } footer: {
            Text(
                "Apps that respect the folder default open folders here. Finder still manages the desktop and Reveal in Finder."
            )
        }
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !busy { refresh() }
        }
        .alert(item: $pending) { handler in
            Alert(
                title: Text("Use \(handler.name) to open folders?"),
                message: Text(
                    "This changes your Mac’s folder app from \(current) to \(handler.name). You can change it back in Rove → Settings → General."
                ),
                primaryButton: .default(Text("Use " + handler.name)) { apply(handler) }, secondaryButton: .cancel())
        }
    }

    private func refresh() {
        app = FolderApplication(NSWorkspace.shared.urlForApplication(toOpen: UTType.folder))
        finder = FolderApplication.installed(FolderApplication.finder)
        let saved = defaults.string(forKey: FolderApplication.previousKey)
        previous = saved != rove?.id ? FolderApplication.installed(saved) : nil
    }

    private func apply(_ handler: FolderApplication) {
        guard !busy, let rove else { return }
        let old = app
        refresh()
        guard old == app else {
            error = "Your default folder app changed. Review it and try again."
            return
        }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await NSWorkspace.shared.setDefaultApplication(at: handler.url, toOpen: .folder)
                refresh()
                guard app?.url == handler.url else {
                    error = "macOS kept a different folder app. Check your selection and try again."
                    return
                }
                let previousID = FolderApplication.previousID(
                    current: old?.id, replacingWith: handler.id, rove: rove.id,
                    saved: defaults.string(forKey: FolderApplication.previousKey))
                defaults.set(previousID, forKey: FolderApplication.previousKey)
                refresh()
            } catch {
                refresh()
                self.error = error.localizedDescription
            }
        }
    }
}
