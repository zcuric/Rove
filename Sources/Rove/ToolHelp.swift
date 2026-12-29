import AppKit
import SwiftUI

/// A help tag should follow its own button, including inside a draggable
/// toolbar group. Keep the system help tag available as a preference.
struct ToolHelp: ViewModifier {
    let title: String
    let detail: String
    let shortcut: String
    @State private var ticket: UInt?
    private var hint: String { shortcut.isEmpty ? detail : "\(detail) (\(shortcut))" }

    func body(content: Content) -> some View {
        let control = content.accessibilityLabel(Text(verbatim: title))
        if Preferences.shared.quickTooltips {
            control
                .accessibilityHint(Text(verbatim: hint))
                .onHover { inside in
                    if inside {
                        ticket = HelpTag.shared.enter(detail, shortcut: shortcut)
                    } else {
                        leave()
                    }
                }
                .onDisappear(perform: leave)
                .onChange(of: hint) { leave() }
        } else {
            control.help(Text(verbatim: hint))
        }
    }

    private func leave() {
        guard let ticket else { return }
        HelpTag.shared.leave(ticket)
        self.ticket = nil
    }
}

/// One nonactivating AppKit panel for the whole app. Build it on the first
/// sustained hover. No per-button windows, layout observers or idle timers.
@MainActor final class HelpTag {
    static let shared = HelpTag()
    private var request: UInt = 0
    private var waiting: Task<Void, Never>?
    private var monitor: Any?
    private var lastDismissal = -Double.infinity
    private var bubble: Bubble?

    func enter(_ detail: String, shortcut: String) -> UInt {
        dismiss()
        let current = request
        guard let window = NSApp.keyWindow, NSApp.isActive, NSEvent.pressedMouseButtons == 0 else { return current }
        let switching = ProcessInfo.processInfo.systemUptime - lastDismissal < 0.4
        waiting = Task { [weak self, weak window] in
            do { try await Task.sleep(for: .milliseconds(switching ? 70 : 360)) } catch { return }
            guard let self, self.request == current, let window, window.isKeyWindow,
                !window.inLiveResize, NSApp.isActive, NSEvent.pressedMouseButtons == 0
            else { return }
            let point = NSEvent.mouseLocation
            guard window.frame.contains(point), let screen = NSScreen.screens.first(where: { $0.frame.contains(point) })
            else { return }
            let panel = self.bubble ?? Bubble()
            self.bubble = panel
            panel.present(detail, shortcut: shortcut, near: point, on: screen, appearance: window.effectiveAppearance)
        }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .scrollWheel]
        ) { [weak self] event in
            self?.dismiss()
            return event
        }
        return current
    }

    func leave(_ ticket: UInt) {
        // SwiftUI can deliver the previous button's exit after the next entry.
        if ticket == request { dismiss() }
    }

    func dismiss() {
        request &+= 1
        waiting?.cancel()
        waiting = nil
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if let bubble, bubble.isVisible {
            lastDismissal = ProcessInfo.processInfo.systemUptime
            bubble.orderOut(nil)
        }
    }

    private final class Bubble: NSPanel {
        let text = NSTextField(labelWithString: "")
        let keys = NSTextField(labelWithString: "")

        init() {
            super.init(
                contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: true)
            isReleasedWhenClosed = false
            isOpaque = false
            hasShadow = true
            ignoresMouseEvents = true
            backgroundColor = .clear
            animationBehavior = .none
            level = .popUpMenu
            hidesOnDeactivate = true
            isExcludedFromWindowsMenu = true
            collectionBehavior = [.transient, .fullScreenAuxiliary, .moveToActiveSpace]
            let material = NSVisualEffectView()
            material.material = .toolTip
            material.state = .active
            material.wantsLayer = true
            material.layer?.cornerRadius = 6
            material.layer?.masksToBounds = true
            text.font = NSFont.toolTipsFont(ofSize: 12)
            text.lineBreakMode = .byTruncatingMiddle
            keys.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
            keys.textColor = .secondaryLabelColor
            for label in [text, keys] {
                label.usesSingleLineMode = true
                material.addSubview(label)
            }
            contentView = material
            setAccessibilityElement(false)
        }

        func present(
            _ title: String, shortcut: String, near point: CGPoint, on screen: NSScreen, appearance: NSAppearance
        ) {
            self.appearance = appearance
            text.stringValue = title
            keys.stringValue = shortcut
            text.sizeToFit()
            keys.sizeToFit()
            let safe = screen.visibleFrame.insetBy(dx: 6, dy: 6)
            let gap: CGFloat = shortcut.isEmpty ? 0 : 10
            let keyWidth = shortcut.isEmpty ? 0 : ceil(keys.frame.width)
            let labelWidth = min(ceil(text.frame.width), min(420, safe.width) - 16 - gap - keyWidth)
            let width = labelWidth + gap + keyWidth + 16
            let height = max(24, ceil(text.frame.height) + 8)
            let x = min(max(safe.minX, point.x - 12), safe.maxX - width)
            let below = point.y - height - 19
            let y = below >= safe.minY ? below : point.y + 13
            setFrame(NSRect(x: x, y: y, width: width, height: height).integral, display: false)
            text.frame = NSRect(
                x: 8, y: round((height - text.frame.height) / 2), width: labelWidth, height: text.frame.height)
            keys.setFrameOrigin(NSPoint(x: 8 + labelWidth + gap, y: round((height - keys.frame.height) / 2)))
            orderFront(nil)
        }
    }
}
