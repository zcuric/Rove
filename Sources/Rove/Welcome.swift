import AppKit
import Observation
import SwiftUI

/// A clean, direct launch can offer the tour. Never cover an incoming folder,
/// a saved session, or an explicit startup choice with another window.
enum WelcomePolicy {
    static let completed = "welcomeCompleted"
    static func offer(in store: UserDefaults, incoming: Bool, tourOpen: Bool = false) -> Bool {
        guard !incoming else { return false }
        // A rejected request must not interrupt a tour, even if a shortcut
        // selection has already created a preference in this session.
        if tourOpen { return true }
        guard !store.bool(forKey: completed) else { return false }
        let existing = ["layouts", "tabs", "startup", "startPath", "bookmarks", "browserMode", "finderKeys"]
        return !existing.contains { store.object(forKey: $0) != nil }
    }
}

enum WelcomePage: Int, CaseIterable {
    case start, preview, keys, folders
    var next: Self? { Self(rawValue: rawValue + 1) }
    var previous: Self? { Self(rawValue: rawValue - 1) }
    var title: String {
        switch self {
        case .start: "Welcome to Rove"
        case .preview: "Find a file. Press Space."
        case .keys: "Pick your shortcuts"
        case .folders: "Open folders your way"
        }
    }
    var action: String {
        switch self {
        case .start: "Try Rove"
        case .preview, .keys: "Continue"
        case .folders: "Start browsing"
        }
    }
}

/// A dedicated window keeps the tutorial out of the browser and its keyboard
/// dispatch. No pane, directory index, file watcher or shell is started here.
@MainActor final class WelcomeController: NSObject, NSWindowDelegate {
    let window: NSWindow
    let state: WelcomeState
    private var completion: ((URL?) -> Void)?

    init(page: WelcomePage, firstRun: Bool, completion: @escaping (URL?) -> Void) {
        self.completion = completion
        let state = WelcomeState(page: page, firstRun: firstRun)
        self.state = state
        let screen = (NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 800))
        let frame = NSRect(x: 0, y: 0, width: min(816, screen.width - 30), height: min(608, screen.height - 24))
        window = NSWindow(
            contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        super.init()
        window.title = "Welcome to Rove"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.collectionBehavior = [.fullScreenNone]
        window.delegate = self
        state.host = window
        let content = NSHostingView(rootView: WelcomeView(state: state))
        content.sizingOptions = []
        content.frame = frame
        window.contentView = content
        window.center()
    }

    var isBusy: Bool { state.busy || window.attachedSheet != nil }

    func present(_ page: WelcomePage? = nil) {
        if let page, !isBusy { state.page = page }
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func dismissForRequest() {
        completion = nil
        window.close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !isBusy }

    func windowWillClose(_ notification: Notification) {
        let finish = completion
        completion = nil
        finish?(state.confirmedFolder)
    }
}

@Observable @MainActor final class WelcomeState {
    var page: WelcomePage
    let firstRun: Bool
    var busy = false
    var chosen: URL?
    private(set) var confirmedFolder: URL?
    weak var host: NSWindow?

    init(page: WelcomePage, firstRun: Bool) {
        self.page = page
        self.firstRun = firstRun
    }

    func finish() {
        guard page == .folders, let host, !busy, host.attachedSheet == nil else { return }
        confirmedFolder = chosen
        host.close()
    }

    func chooseFolder() {
        guard let host, !busy, host.attachedSheet == nil else { return }
        let dialog = NSOpenPanel()
        dialog.canChooseFiles = false
        dialog.canChooseDirectories = true
        dialog.allowsMultipleSelection = false
        dialog.canCreateDirectories = false
        dialog.prompt = "Choose Folder"
        dialog.message = "Choose a folder to open when you finish setup."
        dialog.beginSheetModal(for: host) { [weak self] result in
            if result == .OK { self?.chosen = dialog.url }
        }
    }
}

private struct WelcomeView: View {
    @Bindable var state: WelcomeState
    @Bindable private var prefs = Preferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { area in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if state.page == .start || state.page == .preview {
                            WelcomeScene(demo: state.page == .preview)
                                .frame(height: min(300, max(268, area.size.height - 155)))
                                .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                                .padding(.horizontal, 18)
                        }
                        VStack(alignment: .leading, spacing: 9) {
                            Text(state.page.title)
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                                .tracking(-0.65)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityFocused($headingFocused)
                            Text(subtitle)
                                .font(.system(size: 16)).foregroundStyle(.secondary)
                                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 40)
                        .padding(.top, state.page.rawValue >= WelcomePage.keys.rawValue ? 8 : 0)
                        if state.page == .keys { keys }
                        if state.page == .folders { folders }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 8)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(state.page)
            }
            footer
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand { goBack() }
        .onChange(of: state.page) { _, step in
            if step != .preview { headingFocused = true }
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    private var header: some View {
        ZStack {
            HStack(spacing: 6) {
                ForEach(WelcomePage.allCases, id: \.self) { page in
                    Capsule()
                        .fill(page == state.page ? Color.accentColor : Color.secondary.opacity(0.35))
                        .frame(width: page == state.page ? 23 : 7, height: 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(state.page.rawValue + 1) of \(WelcomePage.allCases.count)")
            HStack {
                Spacer()
                if state.page != .folders {
                    Button(state.firstRun ? "Skip setup" : "Close") { state.host?.performClose(nil) }
                        .buttonStyle(.link)
                        .disabled(state.busy)
                }
            }.padding(.horizontal, 26)
        }.frame(height: 52)
    }

    private var subtitle: String {
        switch state.page {
        case .start:
            "Search the folder you’re in, preview a file and move it between panes. Try it first with sample files."
        case .preview:
            "Type “field” to find Field notes.md. Use the arrow keys to select a result, then Space to preview it. These samples stay in memory."
        case .keys:
            "Keep the keys you know or use Rove’s shortcuts. You can switch anytime in Settings."
        case .folders:
            "You decide which app opens folders and which folders Rove can access."
        }
    }

    private var keys: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 16) {
                keyChoice(finder: false)
                keyChoice(finder: true)
            }
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Window style").font(.headline)
                    Text("Both styles follow your Mac’s appearance.").foregroundStyle(.secondary)
                }
                Spacer()
                if WindowStyle.supported {
                    Picker("Window style", selection: $prefs.style) {
                        ForEach(WindowStyle.allCases, id: \.self) { value in Text(value.rawValue).tag(value) }
                    }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 216)
                } else {
                    Text("Classic").foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 40)
        .padding(.top, 6)
    }

    private func keyChoice(finder: Bool) -> some View {
        let active = prefs.finderKeys == finder
        let title = finder ? "Finder" : "Rove"
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            if !active { prefs.finderKeys = finder }
        } label: {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(title).font(.system(size: 21, weight: .semibold))
                    Spacer()
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(active ? Color.accentColor : .secondary)
                }
                keyLine("Open", finder ? "⌘↓" : "Return")
                keyLine("Rename", finder ? "Return" : "⌘R")
                keyLine("Search", "⌘F")
            }
            .padding(22)
            .background(Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay {
                shape.strokeBorder(
                    active ? Color.accentColor : Color.secondary.opacity(0.28), lineWidth: active ? 2 : 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) shortcuts")
        .accessibilityValue(finder ? "Command Down opens, Return renames" : "Return opens, Command R renames")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func keyLine(_ label: String, _ key: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(key).font(.system(size: 14, weight: .medium, design: .rounded))
                .padding(.horizontal, 9).frame(minWidth: 38, minHeight: 25)
                .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private var folders: some View {
        VStack(alignment: .leading, spacing: 16) {
            FolderHandlerSettings(prefs: prefs, showExtras: false) { state.busy = $0 }
                .font(.body)
            Divider()
            HStack(alignment: .top, spacing: 13) {
                Image(systemName: "folder.badge.person.crop").font(.title2).foregroundStyle(.tint).frame(width: 26)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Folder access").font(.headline)
                    Text(
                        "macOS may ask when you open a protected folder. You can review access in System Settings → Privacy & Security → Files & Folders."
                    )
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let chosen = state.chosen {
                        Text(chosen.compactPath).lineLimit(1).truncationMode(.middle).help(chosen.path)
                    }
                }
                Spacer(minLength: 3)
                Button(state.chosen == nil ? "Choose Folder…" : "Change…") { state.chooseFolder() }
            }
            Divider()
            HStack(alignment: .top, spacing: 13) {
                Image(systemName: "dock.rectangle").font(.title2).foregroundStyle(.tint).frame(width: 26)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Keep Rove in the Dock").font(.headline)
                    Text(
                        "Control-click Rove’s Dock icon and choose Options → Keep in Dock. Drag it beside Finder. Use the same menu to remove it later."
                    )
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .disabled(state.busy)
        .padding(.vertical, 16).padding(.horizontal, 19)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 40)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if state.page == .start {
                Label("No folder access needed for the tour", systemImage: "lock")
                    .foregroundStyle(.secondary)
            } else {
                Button("Back", action: goBack)
                    .controlSize(.large)
                    .keyboardShortcut("[", modifiers: .command)
            }
            Spacer()
            Button(primaryTitle) {
                if let next = state.page.next { move(to: next) } else { state.finish() }
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
        .disabled(state.busy)
        .padding(.horizontal, 40).padding(.top, 10).padding(.bottom, 28)
    }

    private var primaryTitle: String {
        if state.page == .folders {
            if state.chosen != nil { return "Open Folder" }
            if !state.firstRun { return "Done" }
        }
        return state.page.action
    }

    private func goBack() {
        guard !state.busy else { return }
        if let page = state.page.previous { move(to: page) } else { state.host?.performClose(nil) }
    }
    private func move(to page: WelcomePage) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.13)) { state.page = page }
    }
}
