import AppKit
import QuickLookUI
import SwiftUI

/// Route the frequent palette shortcut straight to the resident view, including
/// when the shared text editor or a terminal is first responder.
final class RoveWindow: NSWindow, NSServicesMenuRequestor {
    weak var workspace: Workspace?
    var browserToolbar: BrowserToolbar?
    weak var pendingSearch: SearchDelivery?
    private var controlledPreview: Preview?

    func attach(_ browser: Workspace) {
        workspace = browser
        browser.window = self
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        browserToolbar = BrowserToolbar(browser, in: self)
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        workspace?.preview.hasItems == true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        controlledPreview = workspace?.preview
        controlledPreview?.begin(panel)
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        controlledPreview?.end(panel)
        controlledPreview = nil
    }

    override func close() {
        workspace?.preview.dismiss()
        super.close()
    }

    @discardableResult
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let accepted = super.makeFirstResponder(responder)
        // SwiftUI tab hints need to follow the actual responder, including
        // focus changes made by accessibility or by the terminal itself.
        if let w = workspace, w.terminalOwnsCloseShortcut != w.terminalFocused {
            w.terminalOwnsCloseShortcut = w.terminalFocused
        }
        return accepted
    }

    override func resignKey() {
        HelpTag.shared.dismiss()
        workspace?.paneGuide = false
        resumeEditing()
        super.resignKey()
    }

    private func resumeEditing() {
        workspace?.searchField?.resumeEditing()
        if let workspace, workspace.paletteVisible { workspace.palette.resumeEditing() }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown, let w = workspace, w.paletteVisible,
            event.locationInWindow.y > contentLayoutRect.maxY
        {
            w.palette.dismiss()
            return
        }
        if event.type == .leftMouseDown { resumeEditing() }
        guard event.type == .keyDown else { return super.sendEvent(event) }
        if handlePreviewSpace(event) { return }
        workspace?.searchField?.resumeEditing()
        if !isKeyWindow || attachedSheet != nil || !SearchInput.interpretTyping(event, in: firstResponder) {
            super.sendEvent(event)
        }
        pendingSearch?.deliverIfReady()
    }

    override func update() {
        // A first query often finishes between key handling and the next
        // window update. Install it before AppKit lays out the old rows.
        pendingSearch?.deliverIfReady()
        controlledPreview?.followSelection()
        super.update()
    }

    override func validRequestor(
        forSendType sendType: NSPasteboard.PasteboardType?,
        returnType: NSPasteboard.PasteboardType?
    ) -> Any? {
        if sendType == .fileURL, returnType == nil, let w = workspace, !w.pane.selection.isEmpty,
            firstResponder === w.pane.listView, attachedSheet == nil
        {
            return self
        }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }
    func writeSelection(to board: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard types.contains(.fileURL), let w = workspace, !w.pane.selection.isEmpty else { return false }
        board.clearContents()
        return board.writeObjects(w.pane.selected.map { $0.url as NSURL })
    }

    func handlePaletteKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, let w = workspace, attachedSheet == nil, w.dialog == nil, w.gallery == nil
        else { return false }
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if w.assistant != nil {
            // TextEditor consumes Escape before SwiftUI's cancel shortcut.
            // Let the input method finish composing before closing the chooser.
            guard event.keyCode == 53, flags.isEmpty, (firstResponder as? NSTextView)?.hasMarkedText() != true
            else { return false }
            if !event.isARepeat { w.dismissAssistant() }
            return true
        }
        if let reader = w.reader {
            return reader.key(event, flags: flags, editor: firstResponder as? NSTextView)
        }
        // The window handles Space and menu shortcuts before keyDown reaches
        // a file view. Keep them on the same side as the focused table.
        if !w.paletteVisible, let focus = firstResponder, let other = w.page.other, other.listView === focus {
            w.activate(other)
        }
        if w.paneGuide {
            if firstResponder is NSTextView || w.terminalFocused {
                w.paneGuide = false
            } else if w.handlePaneKey(event, flags: flags) {
                return true
            }
        }
        let key = event.charactersIgnoringModifiers?.lowercased()
        if (flags == .command && key == "k")
            || (flags == [.command, .shift] && key == "p" && !w.preferences.finderKeys && !w.terminalFocused)
        {
            if !event.isARepeat { w.palette.toggleFromKeyboard(event) }
            return true
        }
        if flags == .command, key == "p", !w.terminalFocused,
            !(firstResponder is NSTextView) || w.paletteVisible || w.searchField?.currentEditor() === firstResponder
        {
            if !event.isARepeat { w.perform(.quickOpen) }
            return true
        }
        if w.paletteVisible { return w.palette.handleKey(event, flags: flags) }
        // AppKit and SwiftUI can both claim standard editing shortcuts.
        // File controls use the focused pane, including the first key after
        // a tab switch. Text, terminal and preview editing stay with AppKit.
        if flags == .command || flags == [.command, .option] || flags == [.command, .shift], !w.terminalFocused,
            firstResponder == nil || firstResponder === self || firstResponder === contentView
                || w.page.panes.contains(where: { $0.listView === firstResponder })
        {
            let action: Action
            switch key {
            case "z" where flags == .command: action = .undo
            case "z" where flags == [.command, .shift]: action = .redo
            case "v" where !flags.contains(.shift): action = flags.contains(.option) ? .moveHere : .paste
            case "x" where flags == .command: action = .cut
            case "c" where flags == .command: action = .copy
            default: return false
            }
            guard w.enabled(action) else { return false }
            if !event.isARepeat { w.perform(action) }
            return true
        }
        // Preserve the shell and text editor's own Control shortcuts.
        if flags == .control, !(firstResponder is NSTextView), !w.terminalFocused {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "p": if !event.isARepeat { w.perform(.quickOpen) }
            case "w": if !event.isARepeat { w.paneGuide = true }
            default:
                guard let list = w.pane.listView, firstResponder === list, let key, key.utf8.count == 1,
                    let digit = Int(key),
                    (0...7).contains(digit)
                else { return false }
                return event.isARepeat || w.keyboardTag(digit)
            }
            return true
        }
        return false
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handlePaletteKey(event) || super.performKeyEquivalent(with: event)
    }
}

@main @MainActor
final class RoveApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation, NSMenuDelegate {
    private lazy var w = Workspace()
    private var browsers = [NSWindow: Workspace]()
    private var window: NSWindow? { w.window }
    private var readyWindow: RoveWindow?
    private var memoryPressure: DispatchSourceMemoryPressure?
    private var launched = false
    private var welcome: WelcomeController?
    private var requests: FolderRequests?
    private enum AfterRequests { case reopen, quit }
    private var afterRequests: AfterRequests?
    private var monitor: Any?

    static func main() {
        let app = NSApplication.shared
        let delegate = RoveApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A normal launch takes the original synchronous path. When Finder
        // supplies a folder, select it before starting any saved panes.
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.servicesProvider = self
        if let requests { requests.start() } else { beginLaunch(opening: []) }
    }

    // Only a validated destination supersedes a clean direct launch.
    private func beginLaunch(opening folders: [URL]) {
        guard !launched else { return }
        if WelcomePolicy.offer(in: defaults, incoming: !folders.isEmpty, tourOpen: welcome != nil) {
            guard welcome == nil else { return }
            NSApp.appearance = Preferences.shared.appearance.appearance
            makeMenu()
            showWelcome()
        } else {
            finishLaunch(opening: folders)
        }
    }

    private func finishLaunch(opening folders: [URL]) {
        guard !launched else { return }
        if let welcome, !welcome.isBusy {
            self.welcome = nil
            welcome.dismissForRequest()
        }
        if !folders.isEmpty { w = Workspace(opening: folders) }
        NSApp.appearance = w.preferences.appearance.appearance
        NotificationCenter.default.addObserver(
            self, selector: #selector(makeMenu), name: .roveKeymapChanged, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(readyPolicyChanged), name: .roveReadyPolicyChanged, object: nil)
        showBrowser(w)
        makeMenu()
        launched = true
        NSApp.activate(ignoringOtherApps: true)
        requests?.start()
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler { [weak self] in
            guard let self else { return }
            self.discardReadyWindow()
            for browser in self.browsers.values { browser.trimInactiveTabs() }
        }
        pressure.activate()
        memoryPressure = pressure
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let panel = event.window as? QLPreviewPanel, event.isPreviewSpace,
                let preview = panel.dataSource as? Preview, !(panel.firstResponder is NSControl),
                (panel.firstResponder as? NSTextView)?.isEditable != true
            {
                if !event.isARepeat { preview.dismiss() }
                return nil
            }
            guard let browser = event.window as? RoveWindow else { return event }
            if browser.handlePaletteKey(event) { return nil }
            guard let w = browser.workspace, browser.attachedSheet == nil,
                !(browser.firstResponder is NSTextView)
            else { return event }
            if w.terminalFocused || w.assistant != nil || w.reader != nil { return event }
            if let gallery = w.gallery { return gallery.key(event) ? nil : event }
            let keys = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if event.keyCode == 48, keys == .control || keys == [.control, .shift] {
                w.cycle(keys.contains(.shift) ? -1 : 1)
                return nil
            }
            if keys == .command, w.dialog == nil, !w.paletteVisible {
                // Both directions use the same path through the active window.
                if event.keyCode == 126, w.enabled(.up) {
                    w.pane.up()
                    return nil
                }
                if event.keyCode == 125 {
                    w.openSelection()
                    return nil
                }
                if event.keyCode == 51, w.enabled(.trash) {
                    w.present(.trash)
                    return nil
                }
            }
            return event
        }
    }

    func showBrowser(_ w: Workspace) {
        let listings = w.startVisiblePanes()
        let visible = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1360, height: 840)
        let size = NSSize(width: min(1290, visible.width - 65), height: min(820, visible.height - 62))
        let window = RoveWindow(
            contentRect: .init(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: true)
        window.animationBehavior = .none
        browsers[window] = w
        self.w = w
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.backgroundColor = .canvas
        window.title = "Rove"
        window.minSize = NSSize(width: 880, height: 540)
        window.center()
        if browsers.count == 1 {
            window.setFrameAutosaveName("RoveMainWindow")
        } else if let other = NSApp.mainWindow {
            _ = window.cascadeTopLeft(from: NSPoint(x: other.frame.minX + 23, y: other.frame.maxY - 23))
        }
        window.attach(w)
        // If a listing is already complete, let the first layout include it.
        // The normal asynchronous delivery handles all later completions.
        for listing in listings { listing.deliverIfReady() }
        window.contentView = w.makeContent(window.frame.size)
        // Let AppKit complete the first frame before constructing command
        // rows or asking Launch Services for the installed terminals.
        let catalog = launched ? nil : w.catalog
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak w] in
            Task { @MainActor in
                catalog?.refresh()
                // The first browser event and accessibility queries run
                // immediately after the frame. Prime the palette once that
                // burst settles. Opening it sooner always takes precedence.
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120)) { [weak w] in
                    guard let w, w.window?.isVisible == true else { return }
                    w.palette.prepare()
                }
            }
        }
        window.makeKeyAndOrderFront(nil)
        CATransaction.commit()
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        if let files = w.library.files, files.version != ClipboardVersion(Workspace.filePasteboard) {
            w.library.files = nil
        }
    }

    func windowDidBecomeMain(_ notification: Notification) {
        if let key = notification.object as? NSWindow, let active = browsers[key] { w = active }
    }
    func windowWillClose(_ notification: Notification) {
        guard let key = notification.object as? NSWindow, let retiring = browsers.removeValue(forKey: key) else {
            return
        }
        if browsers.isEmpty {
            retiring.save()
            if retiring.preferences.keepReady, let browser = key as? RoveWindow {
                retiring.suspendForReopen()
                retiring.window = nil
                readyWindow = browser
                if retiring.preferences.startup != .restore { discardReadyWindow() }
                return
            }
        }
        // A non-key browser may still own Settings. Move its editing surface
        // to an open browser before detaching the retiring pane.
        if let next = w === retiring ? browsers.values.first : w {
            SettingsController.replaceBrowser(retiring, with: next)
            w = next
        }
        retiring.window = nil
        key.contentView = nil
        key.delegate = nil
    }
    @objc private func readyPolicyChanged() {
        guard readyWindow != nil else { return }
        // Finish the settings edit before replacing the workspace it owns.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.readyWindow != nil else { return }
            if !self.w.preferences.keepReady || self.w.preferences.startup != .restore { self.discardReadyWindow() }
        }
    }

    private func discardReadyWindow() {
        guard let browser = readyWindow else { return }
        readyWindow = nil
        browser.delegate = nil
        browser.contentView = nil
        browser.workspace = nil
        // Settings can outlive the browser. Give it a lightweight owner
        // without opening a different folder or overwriting saved tabs.
        replaceWorkspace(with: Workspace(root: w.pane.root, sharing: w.library))
    }

    private func replaceWorkspace(with next: Workspace) {
        SettingsController.replaceBrowser(w, with: next)
        w = next
    }

    /// A normal close still ends shell sessions. Keep at most one prepared
    /// browser and its watched rows, never a hidden set of open windows.
    private func reopenBrowser(opening folders: [URL] = []) {
        guard browsers.isEmpty else { return }
        if !w.preferences.keepReady || w.preferences.startup != .restore { discardReadyWindow() }
        guard let window = readyWindow else {
            // Startup policy can change more than once with Settings open.
            // Resolve it now, including a return to Previous Tabs.
            replaceWorkspace(with: Workspace(sharing: w.library, opening: folders))
            showBrowser(w)
            return
        }
        readyWindow = nil
        browsers[window] = w
        w.window = window
        let listings = w.startVisiblePanes(opening: folders)
        window.browserToolbar?.resume()
        for listing in listings { listing.deliverIfReady() }
        window.makeKeyAndOrderFront(nil)
        w.pane.focus()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        enqueue(urls)
    }

    private func enqueue(_ urls: [URL], reveal: Bool = false) {
        guard !urls.isEmpty else { return }
        if requests == nil {
            requests = FolderRequests { [weak self] in self?.receive($0) }
        }
        requests?.append(urls, reveal: reveal)
        if launched || welcome != nil { requests?.start() }
    }

    private func receive(_ destination: FolderRequests.Destination) {
        switch destination {
        case .folders(let folders):
            if !launched { beginLaunch(opening: folders) } else { openFolders(folders) }
        case .files(let urls) where urls.isEmpty:
            if !launched { beginLaunch(opening: []) }
        case .files(let urls):
            // Services register during launch. Choose the window now, since
            // the previously active browser can close during validation.
            if !launched {
                finishLaunch(opening: [urls[0].deletingLastPathComponent()])
            } else if browsers.isEmpty {
                reopenBrowser()
            }
            if w.dialog != nil || w.gallery != nil || w.reader != nil || w.assistant != nil
                || w.window?.attachedSheet != nil
            {
                w.newWindow()
            }
            if w.paletteVisible { w.palette.dismiss() }
            w.revealFiles(urls)
            window?.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
        guard let afterRequests, requests?.checking != true else { return }
        self.afterRequests = nil
        guard browsers.isEmpty else { return }
        if afterRequests == .reopen {
            reopenBrowser()
        } else if !w.preferences.keepReady, !NSApp.windows.contains(where: \.isVisible) {
            NSApp.terminate(nil)
        }
    }

    private func openFolders(_ folders: [URL]) {
        guard let first = folders.first else { return }
        if browsers.isEmpty {
            reopenBrowser(opening: folders)
            NSApp.activate()
            return
        }
        func available(_ browser: Workspace) -> Bool {
            browser.dialog == nil && browser.gallery == nil && browser.reader == nil && browser.assistant == nil
                && browser.window?.attachedSheet == nil
        }
        let existing = NSApp.orderedWindows.compactMap { browsers[$0] }.filter(available)
        if let match = existing.first(where: { $0.existingFolder(first) != nil }) {
            w = match
        } else if !available(w) {
            if let other = existing.first { w = other } else { w.newWindow(first) }
        }
        if w.paletteVisible { w.palette.dismiss() }
        for folder in folders { w.showFolder(folder) }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
    @objc(roveFiles:userData:error:)
    func roveFiles(_ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = ServiceRequest.urls(from: board)
        guard !urls.isEmpty, userData == "shelf" || userData == "reveal" else {
            error.pointee = "Select files or folders in Finder."
            return
        }
        if userData == "reveal" {
            enqueue(urls, reveal: true)
            return
        }
        if !launched {
            finishLaunch(opening: [urls[0].deletingLastPathComponent()])
        } else if browsers.isEmpty {
            reopenBrowser()
        }
        w.collect(urls)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let welcome {
            welcome.present()
            return true
        }
        guard launched else { return true }
        if browsers.isEmpty, requests?.checking == true {
            afterRequests = .reopen
            return true
        }
        if browsers.isEmpty { reopenBrowser() } else { window?.makeKeyAndOrderFront(nil) }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        guard launched, !w.preferences.keepReady else { return false }
        // A pending folder request can still reopen the last browser.
        guard requests?.checking == true else { return true }
        afterRequests = .quit
        return false
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let welcome, welcome.isBusy {
            welcome.present()
            return .terminateCancel
        }
        guard launched else { return .terminateNow }
        if let busy = browsers.values.first(where: { $0.activity != nil }) {
            busy.window?.makeKeyAndOrderFront(nil)
            busy.flash("Wait for the file operation to finish")
            NSSound.beep()
            return .terminateCancel
        }
        let sessions = browsers.values.flatMap(\.tabs).flatMap(\.sessions)
        guard w.confirmEnd(sessions) else { return .terminateCancel }
        for session in sessions { session.terminate() }
        return .terminateNow
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let owner = browsers[sender] else { return true }
        guard owner.activity == nil else {
            owner.flash("Wait for the file operation to finish")
            return false
        }
        let sessions = owner.tabs.flatMap(\.sessions)
        guard owner.confirmEnd(sessions) else { return false }
        for session in sessions { session.terminate() }
        for tab in owner.tabs { tab.sessions.removeAll() }
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        // Closing the final browser already saved its layout. A workspace
        // retained solely for Settings must never replace it.
        if !browsers.isEmpty { w.save() }
    }

    @objc private func folderSetup() { presentWelcome(.folders) }
    @objc private func showWelcome() { presentWelcome(.start) }

    private func presentWelcome(_ page: WelcomePage) {
        if let welcome {
            welcome.present(page)
            return
        }
        let controller = WelcomeController(page: page, firstRun: !launched) { [weak self] chosen in
            guard let self else { return }
            self.welcome = nil
            defaults.set(true, forKey: WelcomePolicy.completed)
            if !self.launched {
                self.finishLaunch(opening: chosen.map { [$0] } ?? [])
            } else if let chosen {
                self.openFolders([chosen])
            }
        }
        welcome = controller
        controller.present()
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu(title: "Rove")
        menu.addItem(
            BlockItem("New Window", symbol: "macwindow.badge.plus") { [weak self] in
                guard let self else { return }
                if !self.launched {
                    self.finishLaunch(opening: [home])
                } else if self.browsers.isEmpty {
                    self.reopenBrowser()
                } else {
                    self.w.newWindow()
                }
                NSApp.activate()
            })
        func add(_ title: String, _ symbol: String, _ url: URL) {
            menu.addItem(BlockItem(title, symbol: symbol) { [weak self] in self?.enqueue([url]) })
        }
        menu.addItem(.separator())
        add("Home", "house", home)
        add("Desktop", "desktopcomputer", home.appendingPathComponent("Desktop", isDirectory: true))
        add("Documents", "doc", home.appendingPathComponent("Documents", isDirectory: true))
        add("Downloads", "arrow.down.circle", home.appendingPathComponent("Downloads", isDirectory: true))
        // Preserve the saved order and avoid any disk access when the Dock opens.
        if launched {
            let folders = w.pins.filter { $0.query.isEmpty && !$0.flat }.prefix(10)
            if !folders.isEmpty {
                menu.addItem(.separator())
                for pin in folders { add(pin.title, "pin", pin.url) }
            }
        }
        menu.addItem(.separator())
        menu.addItem(
            BlockItem("Set Up Folder Opening…", symbol: "folder.badge.gearshape") { [weak self] in
                self?.folderSetup()
            })
        return menu
    }

    static func aboutOptions(_ info: [String: Any]) -> [NSApplication.AboutPanelOptionKey: Any] {
        guard let version = info["CFBundleShortVersionString"] as? String,
            let build = info["CFBundleVersion"] as? String
        else { return [:] }
        let channel = info["RovePrerelease"] as? String ?? ""
        return [.applicationVersion: channel.isEmpty ? version : "\(version) \(channel)", .version: build]
    }

    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: Self.aboutOptions(Bundle.main.infoDictionary ?? [:]))
    }

    @objc private func makeMenu() {
        let main = NSMenu()
        func submenu(_ title: String, _ sections: [[Action]] = []) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            item.submenu = menu
            main.addItem(item)
            for section in sections {
                if !menu.items.isEmpty { menu.addItem(.separator()) }
                for action in section {
                    let shortcut = action.shortcut
                    let row = NSMenuItem(
                        title: action.rawValue, action: #selector(invoke(_:)), keyEquivalent: shortcut.0)
                    row.keyEquivalentModifierMask = shortcut.1
                    row.target = self
                    row.representedObject = action.rawValue
                    menu.addItem(row)
                }
            }
            return menu
        }
        let app = submenu("Rove")
        app.addItem(withTitle: "About Rove", action: #selector(showAbout), keyEquivalent: "").target = self
        app.addItem(.separator())
        let settings = app.addItem(withTitle: "Settings…", action: #selector(invoke(_:)), keyEquivalent: ",")
        settings.representedObject = Action.settings.rawValue
        settings.target = self
        app.addItem(withTitle: "Set Up Folder Opening…", action: #selector(folderSetup), keyEquivalent: "").target =
            self
        app.addItem(.separator())
        let services = app.addItem(withTitle: "Services", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: "Services")
        services.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Rove", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(
            withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h"
        ).keyEquivalentModifierMask = [.option, .command]
        app.addItem(
            withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Rove", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        _ = submenu(
            "File",
            [
                [.newWindow, .tab, .file, .folder, .group, .smart],
                [.open, .openTab, .openWindow, .openSide, .openBelow, .package],
                [.info, .tags, .share, .preview, .systemPreview], [.alias, .original, .compress, .reveal, .eject],
                [.rename, .duplicate, .moveTo, .copyTo, .trash], [.copyAcross, .moveAcross],
                [.collect, .copyShelf, .moveShelf, .shelfAlias, .shelfPaths, .shelfPreview, .clearShelf],
                [.close, .closeOtherTabs],
            ])
        _ = submenu("Terminal", [[.console, .newConsole, .ai], [.terminal]])
        _ = submenu(
            "Edit",
            [
                [.undo, .redo],
                [
                    .cut, .copy, .copyPath, .copyRelativePaths, .copyQuotedPaths, .paste, .moveHere, .select,
                    .selectInverse,
                ], [.search, .searchMac, .save],
            ])
        _ = submenu(
            "View",
            [
                [.grid, .list, .columnsView, .galleryView], [.flat, .hidden, .collapseFolders], [.photos, .slideshow],
                [.foldersFirst, .calculate, .resetColumns, .viewOptions],
                [.sidebar, .inspector, .verticalTabs, .shelf], [.tabBar, .toolBar, .pathbar, .status, .customize],
                [.split, .stack, .paneCommands, .zoomPane, .switchPane, .swap, .compare], [.reload],
            ])
        let go = submenu(
            "Go",
            [
                [.palette, .quickOpen, .jump, .pin], [.back, .forward, .up, .parentWindow],
                [.computer, .homeFolder, .desktop, .documents, .downloads, .apps, .utilities, .libraryFolder],
                [.recentFiles, .icloudDrive, .network, .airdrop, .connect],
            ])
        let history = go.addItem(withTitle: "Recent Folders", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: history.title)
        menu.delegate = self
        history.submenu = menu
        let wm = submenu(
            "Window", [[.previous, .next], [.duplicateTab, .reopen], [.newTabGroup, .pinTab, .separateTabs]])
        wm.addItem(.separator())
        wm.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        wm.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        let help = submenu("Help", [[.shortcuts]])
        help.addItem(withTitle: "Welcome to Rove…", action: #selector(showWelcome), keyEquivalent: "").target = self
        NSApp.helpMenu = help
        NSApp.windowsMenu = wm
        NSApp.mainMenu = main
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !launched || w.recent.isEmpty {
            menu.addItem(withTitle: "No Recent Folders", action: nil, keyEquivalent: "")
        } else {
            for path in w.recent {
                let url = URL.folder(path)
                menu.addItem(
                    BlockItem(url.compactPath, symbol: "folder") { [weak self] in
                        self?.reopenBrowser()
                        self?.w.pane.go(url)
                    })
            }
            menu.addItem(.separator())
            menu.addItem(BlockItem("Clear Recent Folders") { [weak self] in self?.w.recent = [] })
        }
    }
    private var editor: NSTextView? { NSApp.keyWindow?.firstResponder as? NSTextView }
    private func editing(_ action: Action) -> Selector? {
        switch action {
        case .cut: return #selector(NSText.cut(_:))
        case .copy: return #selector(NSText.copy(_:))
        case .paste: return #selector(NSText.paste(_:))
        case .select: return #selector(NSResponder.selectAll(_:))
        case .undo: return Selector(("undo:"))
        case .redo: return Selector(("redo:"))
        default: return nil
        }
    }
    @objc func invoke(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let action = Action(rawValue: raw) else { return }
        if browsers.isEmpty, action == .newWindow || action == .tab {
            reopenBrowser()
        } else if action == .close, let key = NSApp.keyWindow, browsers[key] == nil {
            key.performClose(nil)
        } else if editor != nil || w.terminalFocused, let selector = editing(action) {
            NSApp.sendAction(selector, to: nil, from: item)
        } else if w.enabled(action) {
            w.perform(action)
        }
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let raw = item.representedObject as? String, let action = Action(rawValue: raw) else { return true }
        if !launched { return action == .close || (editor != nil && editing(action) != nil) }
        if browsers.isEmpty, NSApp.keyWindow == nil {
            return [.newWindow, .tab, .settings, .shortcuts, .customize].contains(action)
        }
        // Settings and its search editor own their menu commands even when
        // a browser in the background has a document or photo open.
        if let key = NSApp.keyWindow as? SettingsWindow {
            if let editor, editing(action) != nil {
                item.title = action.rawValue
                return editor.isEditable || [.copy, .select].contains(action)
            }
            return key.attachedSheet == nil && [.close, .newWindow, .settings, .shortcuts, .customize].contains(action)
        }
        if w.gallery != nil { return false }
        if w.reader != nil {
            if action == .systemPreview { return true }
            return editor != nil && editing(action) != nil
                && (editor?.isEditable == true || [.copy, .select].contains(action))
        }
        if let editor, action == .paneCommands || (action == .quickOpen && w.searchField?.currentEditor() !== editor) {
            return false
        }
        if editor != nil && editing(action) != nil {
            item.title = action.rawValue
            return true
        }
        if let key = NSApp.keyWindow, browsers[key] == nil {
            return [.close, .newWindow, .settings, .shortcuts, .customize].contains(action) && key.sheetParent == nil
        }
        if w.assistant != nil { return false }
        if w.terminalFocused {
            if [.copy, .paste, .select].contains(action) { return true }
            if ![
                .palette, .console, .newConsole, .terminal, .ai, .close, .tab, .next, .previous, .switchPane,
                .newWindow, .settings, .shortcuts,
            ].contains(action) {
                return false
            }
        }
        if w.paletteVisible && !(w.palette.picker != nil && action == .hidden) {
            return action == .palette || action == .jump
        }
        item.title = w.label(action)
        if window?.attachedSheet != nil || w.dialog != nil { return false }
        switch action {
        case .compare: item.state = w.page.comparing ? .on : .off
        case .list, .columnsView, .galleryView, .grid:
            item.state = w.pane.displayMode.action == action ? .on : .off
        case .hidden: item.state = w.pane.hidden ? .on : .off
        case .flat: item.state = w.pane.spot.flat ? .on : .off
        case .trash, .rename, .duplicate, .group, .moveTo, .copyTo:
            if editor != nil { return false }
        default: break
        }
        return w.enabled(action)
    }
}

extension Workspace {
    /// Resolve incoming folder requests before resuming the last window.
    /// Only start the panes we intend to display, even when the previous
    /// tab had a split or was waiting on a disconnected drive.
    func startVisiblePanes(opening folders: [URL] = []) -> [SearchDelivery] {
        for folder in folders { showFolder(folder) }
        return page.panes.map { pane in
            let delivery = SearchDelivery()
            pane.start(delivery: delivery)
            return delivery
        }
    }

    func newWindow(_ url: URL? = nil) {
        (NSApp.delegate as? RoveApp)?.showBrowser(Workspace(root: url ?? pane.root, sharing: library))
    }
    func makeContent(_ size: NSSize) -> NSView {
        let w = self
        let view = NSHostingView(rootView: Shell(w: w))
        view.sizingOptions = []
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
        w.paletteHost = container
        return container
    }
}
