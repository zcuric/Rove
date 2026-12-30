// Run from the repository root after building. Needs existing Accessibility access.
// Use --previews for Space and Markdown, --selection for Escape and Space
// after searching, --columns for focus in adjacent columns, --hidden for
// both split orders or --reopen for retained windows and folder sizes.
// Leave keyboard and mouse idle.
// Launch Services targets a temporary app explicitly. Never set the default handler.
import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

enum CheckError: Error {
    case usage, accessibilityRequired, badBundle, invalidSignature, isolationFailed
    case timeout(String)
    case differentProcess, defaultChanged, quitFailed, unexpectedArchitecture
    case screenRecordingRequired, hiddenFlagUnavailable
    case blankCells([String])
    case badFixture
    case interrupted(String)
}

func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value
}

func codesign(_ arguments: [String]) throws {
    let signer = Process()
    signer.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    signer.arguments = arguments
    try signer.run()
    signer.waitUntilExit()
    guard signer.terminationStatus == 0 else { throw CheckError.invalidSignature }
}

/// Launch two synthetic folders. None of the user's saved tabs or files participate.
@MainActor func prepareSplit(_ folders: [URL], domain: String) throws {
    func pane(_ folder: URL) throws -> [String: Any] {
        for name in [".DS_Store", ".localized", ".unicode-ž.md", "Invisible.txt", folder.lastPathComponent + ".txt"] {
            let file = folder.appendingPathComponent(name)
            try Data("Hidden row fixture".utf8).write(to: file)
            if name == "Invisible.txt", chflags(file.path, UInt32(UF_HIDDEN)) != 0 {
                throw CheckError.hiddenFlagUnavailable
            }
        }
        return [
            "path": folder.path, "grid": false, "mode": "list", "order": "Name", "ascending": true,
            "columns": ["Name", "Date modified", "Kind", "Size"], "adaptive": false, "iconSize": 96,
        ]
    }
    let layout: [String: Any] = [
        "left": try pane(folders[0]), "right": try pane(folders[1]), "ratio": 0.5, "stacked": true, "activeRight": true,
    ]
    UserDefaults.standard.setPersistentDomain(
        [
            "hidden": false, "layouts": try JSONSerialization.data(withJSONObject: [layout]), "tab": 0,
            "sidebar": false, "inspector": false, "rememberFolderViews": false, "hideExtensions": false,
        ], forName: domain)
    UserDefaults.standard.synchronize()
}

@MainActor func postKey(
    to app: NSRunningApplication, _ code: CGKeyCode, _ flags: CGEventFlags = [], character: String? = nil
) async throws {
    guard !app.isTerminated else { throw CheckError.differentProcess }
    for down in [true, false] {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
            throw CheckError.timeout("key event")
        }
        event.flags = flags
        if let character {
            let bytes = Array(character.utf16)
            event.keyboardSetUnicodeString(stringLength: bytes.count, unicodeString: bytes)
        }
        event.postToPid(app.processIdentifier)
    }
    try await Task.sleep(for: .milliseconds(150))
}

private enum SelectionFixture {
    static let count = 150
    static let chosen = 141
    static let query = "qzx"

    static func name(_ index: Int) -> String {
        index == count ? "Qzx.md" : String(format: "Note %03d.md", index)
    }

    static func marker(_ index: Int) -> String { "Search fixture \(index) end" }
}

/// Use a fresh domain so Rove can save and restore its Markdown setting
/// normally. Command-line overrides would prevent the picker from changing it.
@MainActor func preparePreviews(_ folder: URL, domain: String, selectionCheck: Bool) throws {
    UserDefaults.standard.setPersistentDomain(
        [
            "browserMode": "list", "previewDocuments": true, "formatMarkdown": true, "systemQuickLook": false,
            "hideExtensions": false, "hidden": false, "inspector": false, "rememberFolderViews": false,
        ], forName: domain)
    UserDefaults.standard.synchronize()
    if selectionCheck {
        for index in 1...SelectionFixture.count {
            let item = folder.appendingPathComponent(SelectionFixture.name(index))
            try Data(SelectionFixture.marker(index).utf8).write(to: item, options: .withoutOverwriting)
        }
        return
    }
    let note = "# Field notes\n\nA **quick look** at the coast.\n"
    try Data(note.utf8).write(to: folder.appendingPathComponent("01 Field notes.md"))
    try Data([0, 2, 12, 75, 33, 45, 38]).write(to: folder.appendingPathComponent("02 Dataset.roveunknown"))
    try Data(#"{\rtf1\ansi A small {\b RTF} note.}"#.utf8).write(to: folder.appendingPathComponent("03 Traveler.rtf"))

    guard
        let bitmap = CGContext(
            data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CheckError.badFixture }
    bitmap.setFillColor(red: 0.1, green: 0.4, blue: 0.7, alpha: 1)
    bitmap.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
    guard let image = bitmap.makeImage(),
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw CheckError.badFixture }
    try png.write(to: folder.appendingPathComponent("04 Blue.png"))

    var box = CGRect(x: 0, y: 0, width: 240, height: 320)
    guard let pdf = CGContext(folder.appendingPathComponent("05 Pages.pdf") as CFURL, mediaBox: &box, nil)
    else { throw CheckError.badFixture }
    for shade: CGFloat in [0.25, 0.75] {
        pdf.beginPDFPage(nil)
        pdf.setFillColor(gray: shade, alpha: 1)
        pdf.fill(box.insetBy(dx: 20, dy: 20))
        pdf.endPDFPage()
    }
    pdf.closePDF()
}

struct AdjacentCheck {
    let child: Bool
    let useAX: Bool
}

@MainActor func prepareColumns(_ parent: URL, domain: String) throws -> URL {
    let current = parent.appendingPathComponent("00 Current", isDirectory: true)
    let nested = current.appendingPathComponent("00 Child", isDirectory: true)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    for (folder, filename) in [(parent, "Parent.md"), (current, "Current.md"), (nested, "Child.md")] {
        try Data("marker \(filename)\n".utf8).write(to: folder.appendingPathComponent(filename))
    }
    UserDefaults.standard.setPersistentDomain(
        [
            "browserMode": "columns", "previewDocuments": true, "formatMarkdown": true, "systemQuickLook": false,
            "hideExtensions": false, "hidden": false, "inspector": false, "sidebar": false, "foldersFirst": true,
            "rememberFolderViews": false, "rememberRecent": false, "rememberShelf": false,
        ], forName: domain)
    UserDefaults.standard.synchronize()
    return current
}

@MainActor func checkPreviews(
    _ app: NSRunningApplication, browser: AXUIElement, in window: AXUIElement, adjacent: AdjacentCheck? = nil,
    selectionCheck: Bool = false
) async throws {
    func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    func matches(_ element: AXUIElement, _ role: String) -> Bool {
        attribute(element, kAXRoleAttribute) as? String == role
    }
    func find(_ roles: [String], _ label: String, in element: AXUIElement, depth: Int = 0) -> AXUIElement? {
        guard depth < 24 else { return nil }
        if let role = attribute(element, kAXRoleAttribute) as? String, roles.contains(role) {
            for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
                if let value = attribute(element, key) as? String, value.contains(label) { return element }
            }
        }
        for child in children(element) {
            if let match = find(roles, label, in: child, depth: depth + 1) { return match }
        }
        return nil
    }
    func reading() -> Bool { find([kAXButtonRole], "Close preview", in: window) != nil }
    func text(_ value: String) -> Bool { find([kAXTextAreaRole], value, in: window) != nil }
    // Test a row other than the file being read. Its name must not
    // be available to VoiceOver while a full-window preview covers it.
    func browserAccessible() -> Bool {
        find([kAXCellRole], "03 Traveler.rtf", in: window) != nil
    }
    func panel() -> AXUIElement? {
        let windows = attribute(browser, kAXWindowsAttribute) as? [AXUIElement] ?? []
        return windows.first {
            !CFEqual($0, window) && attribute($0, kAXTitleAttribute) as? String == "Quick Look"
        }
    }

    // Never redirect input or bring the app back to the front. Detect
    // physical input by event counts without recording the keys themselves.
    func inputCounts() -> [UInt32] {
        [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel].map {
            CGEventSource.counterForEventType(.hidSystemState, eventType: $0)
        }
    }
    let initial = inputCounts()
    func ensureActive() throws {
        guard !app.isTerminated, app.isActive,
            NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
        else { throw CheckError.interrupted("Test app lost focus") }
        guard inputCounts() == initial, NSEvent.pressedMouseButtons == 0 else {
            throw CheckError.interrupted("Keyboard or mouse input")
        }
    }
    func verifyTarget(_ expected: AXUIElement) throws {
        try ensureActive()
        guard let focused = attribute(browser, kAXFocusedWindowAttribute), CFEqual(focused, expected),
            matches(expected, kAXWindowRole), attribute(expected, kAXModalAttribute) as? Bool != true,
            attribute(expected, kAXSubroleAttribute) as? String != kAXSystemDialogSubrole,
            !children(expected).contains(where: { matches($0, kAXSheetRole) })
        else { throw CheckError.interrupted("Unexpected window or modal dialog") }
    }
    func key(_ code: CGKeyCode, _ flags: CGEventFlags = [], character: String? = nil, in target: AXUIElement? = nil)
        async throws
    {
        try verifyTarget(target ?? window)
        try await postKey(to: app, code, flags, character: character)
    }
    func wait(_ title: String, for condition: () -> Bool) async throws {
        for _ in 0..<40 {
            try ensureActive()
            if condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw CheckError.timeout(title)
    }
    func press(_ title: String) throws {
        guard let control = find([kAXRadioButtonRole, kAXButtonRole, kAXCheckBoxRole], title, in: window) else {
            throw CheckError.timeout("Missing Markdown control " + title)
        }
        try verifyTarget(window)
        guard AXUIElementPerformAction(control, kAXPressAction as CFString) == .success else {
            throw CheckError.timeout("Cannot press " + title)
        }
    }
    func closePanel(_ name: String) async throws {
        try await wait("Quick Look for " + name) {
            guard let quickLook = panel(), let focused = attribute(browser, kAXFocusedWindowAttribute) else {
                return false
            }
            return CFEqual(focused, quickLook) && !reading()
        }
        guard let quickLook = panel() else { throw CheckError.interrupted("Quick Look already closed") }
        try await key(49, in: quickLook)
        try await wait("Close Quick Look for " + name) {
            guard let focused = attribute(browser, kAXFocusedWindowAttribute) else { return false }
            return CFEqual(focused, window) && panel() == nil
        }
    }

    func elements(_ view: AXUIElement, _ attributeName: String) -> [AXUIElement] {
        attribute(view, attributeName) as? [AXUIElement] ?? []
    }
    func editing(_ value: String) -> Bool {
        guard let raw = attribute(browser, kAXFocusedUIElementAttribute),
            CFGetTypeID(raw) == AXUIElementGetTypeID()
        else { return false }
        let field = raw as! AXUIElement
        return matches(field, kAXTextFieldRole) && (attribute(field, kAXValueAttribute) as? String ?? "") == value
    }

    if selectionCheck {
        // The visible selection and the file actually opened by Space are
        // independent checks. Neither the status bar nor the row number alone
        // is sufficient after replacing the search results with the full list.
        let index = SelectionFixture.chosen
        let count = SelectionFixture.count
        func tables(_ view: AXUIElement, depth: Int = 0) -> [AXUIElement] {
            guard depth < 22, let role = attribute(view, kAXRoleAttribute) as? String else { return [] }
            if role == kAXTableRole || role == kAXOutlineRole { return [view] }
            if [kAXToolbarRole, kAXListRole, "AXGrid"].contains(role) { return [] }
            return children(view).flatMap { tables($0, depth: depth + 1) }
        }
        func status(_ value: String) -> Bool { find([kAXStaticTextRole], value, in: window) != nil }
        func selected(_ table: AXUIElement, _ item: Int) -> AXUIElement? {
            let rows = elements(table, kAXSelectedRowsAttribute)
            guard rows.count == 1, let row = rows.first,
                find([kAXCellRole, kAXStaticTextRole, kAXRowRole], SelectionFixture.name(item), in: row) != nil
            else { return nil }
            return row
        }
        func restored(_ mode: String) -> Bool {
            guard !reading(), !editing(""), status("\(count) items"), status("1 selected") else { return false }
            if mode == "Icons" { return find([kAXSliderRole], "Thumbnail size", in: window) != nil }
            if mode == "Gallery" { return tables(window).count < 2 && text(SelectionFixture.marker(index)) }
            let lists = tables(window)
            guard lists.count == (mode == "Columns" ? 2 : 1),
                let table = lists.first(where: { elements($0, kAXRowsAttribute).count == count }),
                let row = selected(table, index)
            else { return false }
            return elements(table, kAXVisibleRowsAttribute).contains { CFEqual($0, row) }
        }
        func preview(_ stage: String) async throws {
            try await key(49)
            try await wait(stage + " — file contents") { reading() && text(SelectionFixture.marker(index)) }
            try await key(49)
            try await wait(stage + " — close preview") { !reading() }
        }

        try await wait("Unfiltered list") { status("\(count) items") && tables(window).count == 1 }
        guard let list = tables(window).first else { throw CheckError.badFixture }
        let rows = elements(list, kAXRowsAttribute)
        let visible = elements(list, kAXVisibleRowsAttribute)
        guard rows.count == count, !visible.isEmpty, !visible.contains(where: { CFEqual($0, rows[index - 1]) })
        else { throw CheckError.badFixture }
        // Select the preceding file and let Down scroll the chosen one into view.
        try verifyTarget(window)
        let result = AXUIElementSetAttributeValue(
            list, kAXSelectedRowsAttribute as CFString, [rows[index - 2]] as CFArray)
        guard result == .success else { throw CheckError.interrupted("AXSelectedRows \(result.rawValue)") }
        try await key(125)
        for (mode, code) in [("List", 19), ("Icons", 18), ("Columns", 20), ("Gallery", 21)] {
            if mode != "List" { try await key(CGKeyCode(code), .maskCommand) }
            try await wait(mode + " — original selection") { restored(mode) }
            try await preview(mode)
            for filtered in [true, false] {
                let stage = mode + (filtered ? " filtered search" : " empty search")
                try await key(3, .maskCommand)
                try await wait(stage + " — focus search") { editing("") }
                if filtered {
                    for (code, letter) in [(12, "q"), (6, "z"), (7, "x")] {
                        try await key(CGKeyCode(code), character: letter)
                    }
                    try await wait(stage + " — single different result") {
                        guard editing(SelectionFixture.query), status("1 match"), status("1 selected") else {
                            return false
                        }
                        return mode == "Icons" || mode == "Gallery"
                            || tables(window).contains { selected($0, count) != nil }
                    }
                }
                try await key(53)
                try await wait(stage + " — restore selection and focus") { restored(mode) }
                try await preview(stage)
                print("Verified", stage, "→ Escape → Space on", SelectionFixture.name(index))
            }
        }
        return
    }

    if let adjacent {
        let child = adjacent.child
        let useAX = adjacent.useAX
        func table(containing name: String, in view: AXUIElement, depth: Int = 0) -> AXUIElement? {
            guard depth < 20 else { return nil }
            if matches(view, kAXTableRole) || matches(view, kAXOutlineRole) {
                return elements(view, kAXRowsAttribute).contains(where: { named($0, name) }) ? view : nil
            }
            guard !matches(view, kAXToolbarRole) else { return nil }
            for item in children(view) {
                if let result = table(containing: name, in: item, depth: depth + 1) { return result }
            }
            return nil
        }
        func named(_ row: AXUIElement, _ name: String) -> Bool {
            find([kAXCellRole, kAXStaticTextRole, kAXRowRole], name, in: row) != nil
        }
        func selected(_ view: AXUIElement, _ name: String) -> Bool {
            let selection = elements(view, kAXSelectedRowsAttribute)
            return selection.count == 1 && named(selection[0], name)
        }
        func focused(_ target: AXUIElement) -> Bool {
            guard let raw = attribute(browser, kAXFocusedUIElementAttribute),
                CFGetTypeID(raw) == AXUIElementGetTypeID()
            else { return false }
            var item = raw as! AXUIElement
            for _ in 0..<8 {
                if CFEqual(item, target) { return true }
                guard let parent = attribute(item, kAXParentAttribute),
                    CFGetTypeID(parent) == AXUIElementGetTypeID()
                else { break }
                item = parent as! AXUIElement
            }
            return false
        }
        func focus(_ target: AXUIElement) async throws {
            if focused(target) { return }
            try verifyTarget(window)
            let result = AXUIElementSetAttributeValue(target, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            guard result == .success else { throw CheckError.interrupted("AXFocused \(result.rawValue)") }
            try await wait("AX focus on table") { focused(target) }
        }
        func lookup(_ name: String) async throws -> AXUIElement {
            try await wait("Column with \(name)") { table(containing: name, in: window) != nil }
            guard let found = table(containing: name, in: window) else { throw CheckError.timeout(name) }
            return found
        }

        try verifyTarget(window)
        let current = try await lookup("Current.md")
        try await focus(current)
        if child && !selected(current, "00 Child") {
            guard elements(current, kAXSelectedRowsAttribute).isEmpty else {
                throw CheckError.interrupted("Unexpected starting selection")
            }
            try await key(125)
            try await wait("First row of current folder selected") { selected(current, "00 Child") }
        }
        let folder = child ? "00 Child" : "Adjacent Parent"
        let filename = child ? "Child.md" : "Parent.md"
        let target = try await lookup(filename)
        guard !CFEqual(target, current) else { throw CheckError.interrupted("Expected an adjacent column") }
        try await focus(target)
        guard child ? elements(target, kAXSelectedRowsAttribute).isEmpty : selected(target, "00 Current") else {
            throw CheckError.interrupted("Unexpected adjacent starting selection")
        }
        if useAX {
            guard let row = elements(target, kAXRowsAttribute).first(where: { named($0, filename) }) else {
                throw CheckError.timeout(filename)
            }
            try verifyTarget(window)
            let status = AXUIElementSetAttributeValue(target, kAXSelectedRowsAttribute as CFString, [row] as CFArray)
            guard status == .success else { throw CheckError.interrupted("AXSelectedRows \(status.rawValue)") }
        } else {
            try await key(125)
        }

        // Promoting a column replaces the table. Re-resolve by filename.
        try await wait("Focused column with selected row \(filename)") {
            guard let view = table(containing: filename, in: window) else { return false }
            return selected(view, filename) && focused(view)
        }
        try await wait("Promoted \(folder) before preview") {
            attribute(window, kAXTitleAttribute) as? String == folder + " — Rove"
        }
        try await key(49)
        try await wait("Space must open reader for \(filename)") { reading() && text("marker " + filename) }
        try await key(49)
        try await wait("Dismiss reader and restore \(filename)") {
            guard !reading(), let view = table(containing: filename, in: window) else { return false }
            return selected(view, filename)
        }
        print("Verified Space on \(filename) via \(useAX ? "AXSelectedRows" : "Down") and restored the selection.")
        return
    }

    try await wait("Preview fixtures") {
        find([kAXStaticTextRole, kAXCellRole], "01 Field notes.md", in: window) != nil
    }
    for picker in ["Quick Open", "Command palette", "Files only"] {
        let command = picker != "Quick Open"
        let files = picker == "Files only"
        let label = picker == "Command palette" ? "Suggestions" : "Matching files"
        if command {
            try await key(40, .maskCommand)
            if files { try await key(19, character: "@") }
        } else {
            try await key(35, .maskControl)
        }
        try await wait(picker) { find([kAXTableRole], label, in: window) != nil }
        if !command {
            // Confirm the default scope without submitting a system-wide query.
            try await wait("Quick Open on This Mac") {
                guard editing(""), let list = find([kAXTableRole], label, in: window),
                    elements(list, kAXRowsAttribute).isEmpty
                else { return false }
                return find([kAXTextFieldRole], "Search indexed filenames", in: window) != nil
                    || find([kAXStaticTextRole], "Type a filename to search this Mac.", in: window) != nil
            }
            try await key(48)  // Tab cycles from This Mac to Here.
            try await wait("Quick Open on Here with preview fixtures") {
                guard editing(""), let list = find([kAXTableRole], label, in: window) else { return false }
                return find([kAXCellRole], "01 Field notes.md", in: list) != nil
            }
        }
        for (code, letter) in [(3, "f"), (34, "i"), (14, "e"), (37, "l"), (2, "d"), (49, " "), (45, "n")] {
            try await key(CGKeyCode(code), character: letter)
        }
        try await wait(picker + " result and editable Space") {
            guard let list = find([kAXTableRole], label, in: window) else { return false }
            return find([kAXCellRole], "01 Field notes.md", in: list) != nil
                && find([kAXTextFieldRole], files ? "@field n" : "field n", in: window) != nil
        }
        // The ordinary palette can interleave actions with filenames.
        // Move to the first file by its row index, even if it is already selected.
        var steps = 1
        if picker == "Command palette", let list = find([kAXTableRole], label, in: window),
            let rows = attribute(list, kAXRowsAttribute) as? [AXUIElement],
            let index = rows.firstIndex(where: { find([kAXCellRole], "01 Field notes.md", in: $0) != nil })
        {
            steps = index
        }
        if steps == 0 {
            try await key(126)
        } else {
            for _ in 0..<steps { try await key(125) }
        }
        try await key(49)
        try await wait(picker + " embedded preview") { !reading() && text("quick look") && !text("**quick look**") }
        try await key(49)
        try await wait(picker + " hide preview") {
            find([kAXTableRole], label, in: window) != nil && !text("quick look")
        }
        try await key(125)
        try await key(0, .maskCommand)
        try await key(49, character: " ")
        try await key(45, character: "n")
        try await wait(picker + " replace selected text") {
            find([kAXTextFieldRole], " n", in: window) != nil && !text("quick look")
        }
        let lastLabel = command ? "Suggestions" : label
        try await wait(picker + " switched to text entry") { find([kAXTableRole], lastLabel, in: window) != nil }
        try await key(53)
        try await wait(picker + " closed") { find([kAXTableRole], lastLabel, in: window) == nil }
        print("Verified typing spaces, navigating, preview, dismissal and Select All in " + picker)
    }
    try await key(125)
    for (mode, code) in [("List", 19), ("Icons", 18), ("Columns", 20), ("Gallery", 21)] {
        let horizontal = mode == "Icons" || mode == "Gallery"
        try await key(CGKeyCode(code), .maskCommand)
        try await key(49)
        try await wait(mode + " formatted preview") { reading() && text("quick look") && !text("**quick look**") }
        try press("Source")
        try await wait(mode + " Markdown source") { reading() && text("**quick look**") }
        try await key(49)
        try await wait(mode + " close source") { !reading() }
        try await key(49)
        try await wait(mode + " remembered source") { reading() && text("**quick look**") }
        try press("Formatted")
        try await wait(mode + " restore formatted") { reading() && text("quick look") && !text("**quick look**") }
        try await key(49)
        try await wait(mode + " close reader") { !reading() }
        try await key(horizontal ? 124 : 125)
        try await key(49)
        try await closePanel(mode + " unknown file")
        try await key(horizontal ? 123 : 126)
        print("Verified Markdown, Space and native Quick Look in " + mode)
    }

    try await key(19, .maskCommand)
    try await wait("Accessible browser before preview") { browserAccessible() }
    try await key(49)
    try await wait("Open reader for handoff") { reading() && !browserAccessible() }
    try await key(125)
    try await closePanel("reader handoff")
    try await key(125)
    try await key(49)
    try await closePanel("RTF")
    try await key(125)
    try await key(49)
    try await wait("Photo viewer") {
        find([kAXButtonRole], "filmstrip", in: window) != nil && !browserAccessible()
    }
    try await key(49)
    try await wait("Close photo viewer") {
        find([kAXButtonRole], "filmstrip", in: window) == nil && browserAccessible()
    }
    try await key(125)
    try await key(49)
    try await wait("PDF page 1") { reading() && find([kAXStaticTextRole], "Page 1 of 2", in: window) != nil }
    try await key(124)
    try await wait("PDF page 2") { find([kAXStaticTextRole], "Page 2 of 2", in: window) != nil }
    try await key(49)
    try await wait("Close PDF") { !reading() && browserAccessible() }
    // Open only the chooser and dismiss it. Never start an assistant.
    try await key(38, [.maskCommand, .maskShift])
    try await wait("Inspect Folder chooser") {
        find([kAXButtonRole], "Add CLI", in: window) != nil && !browserAccessible()
    }
    try await key(53)
    try await wait("Close chooser") {
        find([kAXButtonRole], "Add CLI", in: window) == nil && browserAccessible()
    }
    print("Verified accessibility of the browser after the reader, photo viewer and assistant chooser.")
    try await key(3, .maskCommand)
    for (code, letter) in [(3, "f"), (34, "i"), (14, "e"), (37, "l"), (2, "d"), (49, " "), (45, "n")] {
        try await key(CGKeyCode(code), character: letter)
    }
    try await wait("Space inside a query") { find([kAXTextFieldRole], "field n", in: window) != nil }
    try await key(125)
    try await key(49)
    try await wait("Space on a search result") { reading() && text("quick look") }
    try await key(49)
    try await wait("Close search result") { !reading() }
    print("Verified reader handoff, RTF, photo viewer, PDF paging and search.")
}

@available(macOS 14, *)
@MainActor func checkHidden(_ app: NSRunningApplication, in window: AXUIElement) async throws {
    func elements(_ view: AXUIElement, _ key: String = kAXChildrenAttribute) -> [AXUIElement] {
        attribute(view, key) as? [AXUIElement] ?? []
    }
    func tables(_ view: AXUIElement) -> [AXUIElement] {
        if attribute(view, kAXRoleAttribute) as? String == kAXTableRole { return [view] }
        return elements(view).flatMap(tables)
    }
    func frame(_ view: AXUIElement) throws -> CGRect {
        var rect = CGRect.zero
        guard let point = attribute(view, kAXPositionAttribute), let size = attribute(view, kAXSizeAttribute),
            CFGetTypeID(point) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
            AXValueGetValue(point as! AXValue, .cgPoint, &rect.origin),
            AXValueGetValue(size as! AXValue, .cgSize, &rect.size), !rect.isEmpty
        else { throw CheckError.timeout("missing cell geometry") }
        return rect
    }
    func key(_ code: CGKeyCode, _ flags: CGEventFlags = [], character: String? = nil) async throws {
        try await postKey(to: app, code, flags, character: character)
    }
    func lists(_ count: Int) async throws -> [AXUIElement] {
        for _ in 0..<50 {
            try await Task.sleep(for: .milliseconds(80))
            let views = tables(window)
            if views.count == 2, views.allSatisfy({ elements($0, kAXRowsAttribute).count == count }) {
                return try views.sorted { try frame($0).minY < frame($1).minY }
            }
        }
        throw CheckError.timeout("expected \(count) rows in each pane")
    }

    // Missing layers can leave correct accessibility values and a blue
    // selection covering completely empty cells. Inspect only this window,
    // at one pixel per point, in memory. Ignore the icon in the name column.
    func checkPixels(_ views: [AXUIElement], order: [String]) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let bounds = try frame(window)
        guard
            let target = content.windows.first(where: {
                $0.owningApplication?.processID == app.processIdentifier && $0.windowLayer == 0
                    && abs($0.frame.width - bounds.width) < 2 && abs($0.frame.height - bounds.height) < 2
            })
        else { throw CheckError.isolationFailed }
        let config = SCStreamConfiguration()
        config.width = Int(bounds.width)
        config.height = Int(bounds.height)
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: target), configuration: config)
        let bitmap = NSBitmapImageRep(cgImage: image)
        func legible(_ cell: CGRect, name: Bool) -> Bool {
            let rect = cell.offsetBy(dx: -bounds.minX, dy: -bounds.minY).insetBy(dx: 4, dy: 3)
            guard rect.width > 35, rect.height > 4, rect.minY >= 0, rect.maxY <= CGFloat(bitmap.pixelsHigh),
                rect.minX >= 0, rect.maxX <= CGFloat(bitmap.pixelsWide)
            else { return false }
            var count = 0
            for y in Int(rect.minY)..<Int(rect.maxY) {
                for x in (Int(rect.minX) + (name ? 30 : 0))..<Int(rect.maxX) {
                    if let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                        min(pixel.redComponent, pixel.greenComponent, pixel.blueComponent) > 0.38
                    {
                        count += 1
                        if count >= 7 { return true }
                    }
                }
            }
            return false
        }
        var missing = [String]()
        var selectedHidden = false
        for (pane, list) in views.enumerated() {
            let selected = elements(list, kAXSelectedRowsAttribute)
            let expected: Set = [".DS_Store", ".localized", ".unicode-ž.md", "Invisible.txt", order[pane] + ".txt"]
            var names = Set<String>()
            func filename(_ cell: AXUIElement) -> String? {
                for key in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
                    if let name = attribute(cell, key) as? String, expected.contains(name) { return name }
                }
                for child in elements(cell) {
                    if let name = filename(child) { return name }
                }
                return nil
            }
            for row in elements(list, kAXRowsAttribute) {
                let cells = elements(row).filter { attribute($0, kAXRoleAttribute) as? String == kAXCellRole }
                guard cells.count == 4 else { throw CheckError.timeout("expected four columns, got \(cells.count)") }
                guard let name = filename(cells[0]) else { throw CheckError.timeout("missing filename") }
                names.insert(name)
                if name.hasPrefix(".") || name == "Invisible.txt" {
                    if selected.contains(where: { CFEqual($0, row) }) { selectedHidden = true }
                }
                for (column, cell) in cells.enumerated() where try !legible(frame(cell), name: column == 0) {
                    missing.append("pane \(pane + 1) \(name) column \(column + 1)")
                }
            }
            guard names == expected else {
                throw CheckError.timeout("unexpected files in " + order[pane])
            }
        }
        guard missing.isEmpty else { throw CheckError.blankCells(missing) }
        guard selectedHidden else { throw CheckError.timeout("no hidden row selected") }
        print("Verified 40 painted cells across two panes, including a selected hidden row.")
    }

    func divider(_ view: AXUIElement) -> AXUIElement? {
        for key in [kAXDescriptionAttribute, kAXTitleAttribute] {
            if attribute(view, key) as? String == "Resize split" { return view }
        }
        for child in elements(view) {
            if let result = divider(child) { return result }
        }
        return nil
    }
    let initial = try await lists(1)
    let height = try frame(initial[0]).height
    for action in [kAXIncrementAction, kAXDecrementAction] {
        guard let handle = divider(window),
            attribute(handle, kAXRoleAttribute) as? String == kAXSliderRole,
            [kAXValueAttribute, kAXValueDescriptionAttribute].contains(where: {
                (attribute(handle, $0) as? String)?.contains("%") == true
            }),
            AXUIElementPerformAction(handle, action as CFString) == .success
        else { throw CheckError.timeout("split adjustment or percentage unavailable") }
        try await Task.sleep(for: .milliseconds(210))
        let adjusted = try await lists(1)
        let change = try frame(adjusted[0]).height - height
        guard action == kAXIncrementAction ? change > 5 : abs(change) < 3 else {
            throw CheckError.timeout("split did not respond to adjustment")
        }
    }
    print("Verified accessible split sizing and percentage.")
    func chord(_ code: CGKeyCode, _ keycap: String, _ flags: CGEventFlags = []) async throws {
        try await key(13, .maskControl)
        try await key(code, flags, character: keycap)
    }
    func topHeight() async throws -> CGFloat {
        try await Task.sleep(for: .milliseconds(150))
        let views = try await lists(1)
        return try frame(views[0]).height
    }
    try await chord(24, "+", .maskShift)
    guard try await topHeight() < height - 5 else { throw CheckError.timeout("grow bottom pane") }
    try await chord(27, "-")
    guard abs(try await topHeight() - height) < 3 else { throw CheckError.timeout("shrink bottom pane") }
    try await chord(40, "k")
    try await chord(47, ">", .maskShift)
    guard try await topHeight() > height + 5 else { throw CheckError.timeout("grow top pane") }
    try await chord(24, "=")
    guard abs(try await topHeight() - height) < 3 else { throw CheckError.timeout("equalize split") }
    try await chord(38, "j")
    print("Verified keyboard sizing of the active bottom and top panes and reset to equal sizes.")
    for pass in 0..<2 {
        if pass == 1 {
            try await key(13, .maskControl)
            try await key(7, character: "x")
        }
        try await key(47, [.maskCommand, .maskShift])
        let panes = try await lists(5)
        try await key(125)
        try await key(125)
        try await checkPixels(panes, order: pass == 0 ? ["Documents", "Desktop"] : ["Desktop", "Documents"])
        try await key(47, [.maskCommand, .maskShift])
        _ = try await lists(1)
    }
}

private func fixtureLength(_ name: String) -> Int {
    if name.hasPrefix("Left") { return 64 * 1024 }
    if name.hasPrefix("Right") { return 42 }
    return 1024 * 1024
}
private let reopenRows = [
    ["Left 1.txt", "Left 2.txt", "Left 3.txt"],
    ["Right 1.txt", "Right 2.txt", "Right 3.txt"],
    ["01 First.txt", "02 Original.txt", "03 Last.txt"],
]

@MainActor func prepareReopening(_ folders: [URL], domain: String) throws {
    for (folder, names) in zip(folders, reopenRows) {
        for name in names {
            try Data(repeating: 97, count: fixtureLength(name)).write(
                to: folder.appendingPathComponent(name), options: .withoutOverwriting)
        }
    }
    func side(_ folder: URL) -> [String: Any] {
        [
            "path": folder.path, "grid": false, "mode": "list", "order": "Name", "ascending": true,
            "columns": ["Name", "Date modified", "Kind", "Size"], "adaptive": false, "iconSize": 96,
        ]
    }
    let layout: [String: Any] = [
        "left": side(folders[0]), "right": side(folders[1]), "ratio": 0.5, "stacked": true, "activeRight": true,
    ]
    UserDefaults.standard.setPersistentDomain(
        [
            "layouts": try JSONSerialization.data(withJSONObject: [layout]), "tab": 0,
            "startup": "Previous tabs", "keepReady": true, "browserMode": "list",
            "sidebar": false, "inspector": true, "hidden": false, "hideExtensions": false,
            "rememberFolderViews": false, "rememberRecent": false, "rememberShelf": false,
        ], forName: domain)
    UserDefaults.standard.synchronize()
}

@MainActor func checkReopening(
    _ app: NSRunningApplication, browser: AXUIElement, bundle: URL, folders: [URL]
) async throws {
    let workspace = NSWorkspace.shared
    func checkProcess(_ handle: NSRunningApplication) throws {
        guard !app.isTerminated, !handle.isTerminated, handle.processIdentifier == app.processIdentifier,
            handle.bundleIdentifier == app.bundleIdentifier,
            handle.bundleURL?.resolvingSymlinksInPath().path == bundle.resolvingSymlinksInPath().path
        else { throw CheckError.differentProcess }
    }
    func children(_ element: AXUIElement, _ key: String = kAXChildrenAttribute) -> [AXUIElement] {
        attribute(element, key) as? [AXUIElement] ?? []
    }
    func tables(_ element: AXUIElement, depth: Int = 0) -> [AXUIElement] {
        guard depth < 24 else { return [] }
        let role = attribute(element, kAXRoleAttribute) as? String
        if role == kAXTableRole || role == kAXOutlineRole { return [element] }
        return children(element).flatMap { tables($0, depth: depth + 1) }
    }
    func filename(_ element: AXUIElement, depth: Int = 0) -> String? {
        guard depth < 8 else { return nil }
        for key in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
            if let text = attribute(element, key) as? String, text.hasSuffix(".txt") { return text }
        }
        for child in children(element) {
            if let name = filename(child, depth: depth + 1) { return name }
        }
        return nil
    }
    func expect(_ folder: URL, rows expected: [[String]]) async throws -> AXUIElement {
        let title = folder.lastPathComponent + " — Rove"
        var observed = "no matching window"
        var matched = false
        for _ in 0..<75 {
            try await Task.sleep(nanoseconds: 80_000_000)
            guard !app.isTerminated else { throw CheckError.differentProcess }
            let windows = children(browser, kAXWindowsAttribute)
            guard windows.count == 1, let window = windows.first,
                attribute(window, kAXTitleAttribute) as? String == title
            else {
                matched = false
                continue
            }
            let actual = tables(window).map { table in
                children(table, kAXRowsAttribute).map { filename($0) ?? "<missing filename>" }
            }
            observed = String(describing: actual)
            // Compare every row in order. The split's AX traversal order may
            // vary, but each pane has its own distinct set of names.
            let correct = actual.count == expected.count && expected.allSatisfy { actual.contains($0) }
            if correct && matched {
                print("Verified \(title) with exact AX rows \(observed)")
                return window
            }
            matched = correct
        }
        throw CheckError.timeout("Expected \(title) with \(expected), observed \(observed)")
    }
    func summary(_ element: AXUIElement, depth: Int = 0) -> [String] {
        let role = attribute(element, kAXRoleAttribute) as? String
        guard depth < 25, role != kAXTableRole, role != kAXOutlineRole, role != kAXToolbarRole else { return [] }
        var labels = [String]()
        if role == kAXStaticTextRole || role == kAXTextAreaRole || role == kAXTextFieldRole {
            for key in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
                if let text = attribute(element, key) as? String, !text.isEmpty {
                    labels.append(text)
                    break
                }
            }
        }
        for child in children(element) { labels += summary(child, depth: depth + 1) }
        return labels
    }
    func expectSize(_ index: Int, _ window: AXUIElement, extra: Int = 0) async throws {
        let bytes = Int64(reopenRows[index].map(fixtureLength).reduce(0, +) + extra)
        let expected = ByteCountFormatter().string(fromByteCount: bytes)
        let match = folders[index].lastPathComponent
        var texts = [String]()
        var stable = false
        for _ in 0..<38 {
            try await Task.sleep(nanoseconds: 80_000_000)
            texts = summary(window)
            if let i = texts.firstIndex(of: "Size"), i + 1 < texts.count, texts[i + 1] == expected,
                texts.contains(match)
            {
                if stable {
                    print("Verified", match, "size", expected)
                    return
                }
                stable = true
            } else {
                stable = false
            }
        }
        print("Expected", match, "bytes", bytes, expected, "actual", texts.map { String($0.prefix(42)) }.prefix(26))
        throw CheckError.timeout("Incorrect inspector size")
    }
    func close(_ window: AXUIElement) async throws {
        guard let button = attribute(window, kAXCloseButtonAttribute),
            CFGetTypeID(button) == AXUIElementGetTypeID(),
            AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success
        else { throw CheckError.timeout("Could not press the browser's AX close button") }
        for _ in 0..<75 {
            try await Task.sleep(nanoseconds: 40_000_000)
            guard !app.isTerminated else { throw CheckError.differentProcess }
            // A failed AX read is not proof that the window closed.
            var value: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(browser, kAXWindowsAttribute as CFString, &value)
            if status == .noValue || (status == .success && (value as? [AXUIElement])?.isEmpty == true) {
                return
            }
        }
        throw CheckError.timeout("The browser did not close")
    }

    try checkProcess(app)
    let split = try await expect(folders[1], rows: [reopenRows[0], reopenRows[1]])
    try await expectSize(1, split)
    try await postKey(to: app, 48)
    try await expectSize(0, split)
    try await postKey(to: app, 48)
    try await expectSize(1, split)
    // Enter the other table without a click. Its counterpart keeps a
    // different selection throughout each transfer.
    func transfer(_ index: Int, code: CGKeyCode, source: Int, before: [[String]]) async throws -> [[String]] {
        try checkProcess(app)
        let destination = 1 - source
        let paths = before[source]
        guard paths.indices.contains(index), app.isActive, CGPreflightPostEventAccess() else {
            throw CheckError.badFixture
        }
        let name = paths[index]
        guard !before[destination].contains(name) else { throw CheckError.badFixture }
        var focused: AXUIElement?
        let candidates = tables(split)
        for side in [destination, source] {
            guard
                let table = candidates.first(where: { table in
                    children(table, kAXRowsAttribute).compactMap { filename($0) } == before[side]
                })
            else { throw CheckError.timeout("could not identify the transfer table") }
            let rows = children(table, kAXRowsAttribute)
            let row = rows[side == source ? index : 0]
            guard
                AXUIElementSetAttributeValue(table, kAXSelectedRowsAttribute as CFString, [row] as CFArray) == .success,
                let chosen = children(table, kAXSelectedRowsAttribute).first, CFEqual(row, chosen)
            else { throw CheckError.timeout("could not set the fixture selection") }
            if side == source { focused = table }
        }
        guard let focused,
            AXUIElementSetAttributeValue(focused, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
        else { throw CheckError.timeout("could not focus the transfer table") }
        try await Task.sleep(nanoseconds: 80_000_000)
        guard let actualFocus = attribute(browser, kAXFocusedUIElementAttribute), CFEqual(actualFocus, focused),
            app.isActive
        else { throw CheckError.interrupted("transfer focus changed") }
        try await postKey(to: app, code, .maskSecondaryFn)
        var after = before
        if code == 97 { after[source].remove(at: index) }
        after[destination].append(name)
        after[destination].sort()
        _ = try await expect(folders[source], rows: after)
        for (i, names) in after.enumerated() {
            let entries = try FileManager.default.contentsOfDirectory(atPath: folders[i].path)
            guard entries.sorted() == names else { throw CheckError.timeout("unexpected contents after the transfer") }
            for item in names {
                guard
                    try Data(contentsOf: folders[i].appendingPathComponent(item))
                        == Data(repeating: 97, count: fixtureLength(item))
                else { throw CheckError.badFixture }
            }
        }
        return after
    }
    let copied = try await transfer(0, code: 96, source: 0, before: Array(reopenRows.prefix(2)))
    _ = try await transfer(1, code: 97, source: 1, before: copied)
    print("Verified F5 and F6 used the focused table and preserved the opposite selection's file.")
    try await close(split)
    let target = folders[2]
    let opened = try await workspace.open([target], withApplicationAt: bundle, configuration: .init())
    try checkProcess(opened)
    let single = try await expect(target, rows: [reopenRows[2]])
    try await expectSize(2, single)
    try await close(single)

    // The old first name, last name and row count are all still correct.
    // A check of only the first row would accept a stale retained table.
    var renamed = reopenRows[2]
    let original = target.appendingPathComponent(renamed[1])
    renamed[1] = "02 Renamed.txt"
    try FileManager.default.moveItem(at: original, to: target.appendingPathComponent(renamed[1]))
    try await Task.sleep(nanoseconds: 430_000_000)
    let reopened = try await workspace.openApplication(at: bundle, configuration: .init())
    try checkProcess(reopened)
    let restored = try await expect(target, rows: [renamed])
    try await expectSize(2, restored)
    let extra = 2 * 1024 * 1024
    try Data(repeating: 97, count: fixtureLength(renamed[1]) + extra).write(
        to: target.appendingPathComponent(renamed[1]), options: .atomic)
    try await expectSize(2, restored, extra: extra)
    print("Verified inspector sizes while switching panes and after a size-only edit.")
    print("Verified both reopens in the original process, including the same-count rename.")
}

@MainActor func verify(_ adjacent: AdjacentCheck? = nil) async throws {
    let args = CommandLine.arguments.dropFirst()
    let intel = args.contains("--intel")
    let hidden = args.contains("--hidden")
    let selectionCheck = args.contains("--selection")
    let previews = args.contains("--previews")
    let reopen = args.contains("--reopen")
    guard [previews, selectionCheck, hidden, reopen, adjacent != nil].filter({ $0 }).count <= 1 else {
        throw CheckError.usage
    }
    let paths = args.filter {
        !["--intel", "--hidden", "--previews", "--selection", "--reopen", "--columns"].contains($0)
    }
    guard paths.count <= 1, paths.first?.hasPrefix("--") != true else { throw CheckError.usage }
    guard AXIsProcessTrusted() else { throw CheckError.accessibilityRequired }
    guard !hidden || CGPreflightScreenCaptureAccess() else { throw CheckError.screenRecordingRequired }
    let sourcePath = paths.first ?? "dist/Rove.app"
    let source = URL(fileURLWithPath: sourcePath, isDirectory: true).resolvingSymlinksInPath()
    guard Bundle(url: source)?.bundleIdentifier == "local.rove.desktop" else { throw CheckError.badBundle }
    try codesign(["--verify", "--deep", "--strict", "--all-architectures", source.path])

    let fm = FileManager.default
    let workspace = NSWorkspace.shared
    let prior = workspace.urlForApplication(toOpen: UTType.folder)
    let id = "local.rove.foldertest." + UUID().uuidString.lowercased()
    let temp = fm.temporaryDirectory.appendingPathComponent(id, isDirectory: true)
    try fm.createDirectory(at: temp, withIntermediateDirectories: false)
    defer {
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            try? fm.removeItem(at: temp)
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
    }

    let bundle = temp.appendingPathComponent("RoveTest.app", isDirectory: true)
    try fm.copyItem(at: source, to: bundle)
    let plist = bundle.appendingPathComponent("Contents/Info.plist")
    guard
        var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
            as? [String: Any], info["CFBundleExecutable"] as? String == "Rove",
        let types = info["CFBundleDocumentTypes"] as? [[String: Any]],
        types.contains(where: {
            ($0["LSItemContentTypes"] as? [String])?.contains(UTType.folder.identifier) == true
                && $0["LSHandlerRank"] as? String == "Alternate"
        })
    else { throw CheckError.badBundle }
    info["CFBundleIdentifier"] = id
    info.removeValue(forKey: "NSServices")
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
    try codesign(["--force", "--sign", "-", "--timestamp=none", bundle.path])

    let names: [String]
    if adjacent != nil {
        names = ["Adjacent Parent"]
    } else if reopen {
        names = ["Left fixture", "Right fixture", "Requested fixture"]
    } else if previews || selectionCheck {
        names = ["Preview fixtures"]
    } else {
        names = hidden ? ["Documents", "Desktop"] : ["First folder", "One & Two", "Photos 2026"]
    }
    let destinations = try names.map { name in
        let url = temp.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }
    let config = NSWorkspace.OpenConfiguration()
    if intel { config.architecture = CPU_TYPE_X86_64 }
    config.arguments = [
        "-startup", "Choose folder…", "-startPath", previews || selectionCheck ? destinations[0].path : temp.path,
        "-showStorage", "NO",
        "-bookmarks", "<>", "-rememberRecent", "NO", "-rememberShelf", "NO",
    ]
    if previews || selectionCheck {
        try preparePreviews(destinations[0], domain: id, selectionCheck: selectionCheck)
        config.arguments += ["-AppleLanguages", "(en)"]
        if selectionCheck {
            config.arguments += ["-sidebar", "NO", "-statusBar", "YES", "-iconPreviews", "NO"]
        }
    }
    let instance: NSRunningApplication
    let columnRoot = adjacent == nil ? nil : try prepareColumns(destinations[0], domain: id)
    if let columnRoot {
        config.arguments = [
            "-startup", "Choose folder…", "-startPath", columnRoot.path, "-showStorage", "NO",
            "-bookmarks", "<>", "-AppleLanguages", "(en)",
        ]
        instance = try await workspace.openApplication(at: bundle, configuration: config)
    } else if reopen {
        try prepareReopening(destinations, domain: id)
        config.arguments = ["-startup", "Previous tabs", "-showStorage", "NO", "-bookmarks", "<>"]
        instance = try await workspace.openApplication(at: bundle, configuration: config)
    } else if hidden {
        try prepareSplit(destinations, domain: id)
        config.arguments = [
            "-startup", "Previous tabs", "-appearance", "Dark", "-showStorage", "NO", "-bookmarks", "<>",
        ]
        instance = try await workspace.openApplication(at: bundle, configuration: config)
    } else {
        instance = try await workspace.open([destinations[0]], withApplicationAt: bundle, configuration: config)
    }
    guard instance.bundleIdentifier == id,
        instance.bundleURL?.resolvingSymlinksInPath().path == bundle.resolvingSymlinksInPath().path
    else { throw CheckError.isolationFailed }
    defer { if !instance.isTerminated { instance.terminate() } }
    if intel {
        guard instance.executableArchitecture == NSBundleExecutableArchitectureX86_64 else {
            throw CheckError.unexpectedArchitecture
        }
        print("Verified that the x86_64 executable is running.")
    }
    let browser = AXUIElementCreateApplication(instance.processIdentifier)
    AXUIElementSetMessagingTimeout(browser, 0.5)

    @discardableResult func expect(_ folder: URL) async throws -> AXUIElement {
        for _ in 0..<80 {
            try await Task.sleep(nanoseconds: 80_000_000)
            let windows = attribute(browser, kAXWindowsAttribute) as? [AXUIElement] ?? []
            if windows.count == 1, let window = windows.first,
                let title = attribute(window, kAXTitleAttribute) as? String,
                title == folder.lastPathComponent + " — Rove"
            {
                print("Verified \(folder.lastPathComponent) in one test window")
                return window
            }
        }
        throw CheckError.timeout(folder.lastPathComponent)
    }
    var failure: Error?
    do {
        if let columnRoot, let adjacent {
            try await checkPreviews(instance, browser: browser, in: expect(columnRoot), adjacent: adjacent)
        } else if reopen {
            try await checkReopening(instance, browser: browser, bundle: bundle, folders: destinations)
        } else if previews || selectionCheck {
            try await checkPreviews(
                instance, browser: browser, in: expect(destinations[0]), selectionCheck: selectionCheck)
        } else if hidden {
            guard #available(macOS 14, *) else { throw CheckError.usage }
            try await checkHidden(instance, in: expect(destinations[1]))
        } else {
            try await expect(destinations[0])
            for next in [1, 2, 0, 0] {
                let handle = try await workspace.open(
                    [destinations[next]], withApplicationAt: bundle, configuration: .init())
                guard handle.processIdentifier == instance.processIdentifier else { throw CheckError.differentProcess }
                try await expect(destinations[next])
            }
            print("Five folder opens verified.")
        }
    } catch {
        // Wait for this isolated copy to close before deleting its fixture,
        // including when verifying an older release that still has the bug.
        failure = error
    }
    instance.terminate()
    for _ in 0..<75 {
        if instance.isTerminated { break }
        try await Task.sleep(nanoseconds: 80_000_000)
    }
    guard instance.isTerminated else { throw CheckError.quitFailed }
    guard workspace.urlForApplication(toOpen: UTType.folder) == prior else { throw CheckError.defaultChanged }
    if let failure { throw failure }
    print("The default folder app is unchanged.")
}

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
Task { @MainActor in
    do {
        if CommandLine.arguments.dropFirst().contains("--columns") {
            // Each interaction starts from a fresh window and folder selection.
            for child in [false, true] {
                for useAX in [false, true] {
                    try await verify(AdjacentCheck(child: child, useAX: useAX))
                }
            }
        } else {
            try await verify()
        }
        exit(0)
    } catch {
        print("Folder opening check failed", error)
        exit(1)
    }
}
RunLoop.main.run()
