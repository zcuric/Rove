import AppKit
import RoveCore

/// Two shared vector documents. Keep the silhouettes distinct at 18 pt
/// without putting text or a miniature file extension on the page.
@MainActor
enum AudioIcons {
    private static let music = make(.music)
    private static let recording = make(.recording)

    static func image(for format: AudioFormat) -> NSImage {
        format == .music ? music : recording
    }

    private static func make(_ format: AudioFormat) -> NSImage {
        let music = format == .music
        let image = NSImage(size: NSSize(width: 128, height: 128), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: rect.minX, y: rect.minY)
            context.scaleBy(x: rect.width / 32, y: rect.height / 32)
            let page = NSBezierPath()
            page.move(to: NSPoint(x: 4, y: 5))
            page.curve(to: NSPoint(x: 8, y: 1), controlPoint1: NSPoint(x: 4, y: 2), controlPoint2: NSPoint(x: 5, y: 1))
            page.line(to: NSPoint(x: 24, y: 1))
            page.curve(
                to: NSPoint(x: 28, y: 5), controlPoint1: NSPoint(x: 27, y: 1), controlPoint2: NSPoint(x: 28, y: 2))
            page.line(to: NSPoint(x: 28, y: 23))
            page.line(to: NSPoint(x: 20, y: 31))
            page.line(to: NSPoint(x: 8, y: 31))
            page.curve(
                to: NSPoint(x: 4, y: 27), controlPoint1: NSPoint(x: 5, y: 31), controlPoint2: NSPoint(x: 4, y: 30))
            page.close()
            let top = NSColor(rgb: music ? 0xff745e : 0x9d74ff)
            let bottom = NSColor(rgb: music ? 0xe51360 : 0x5338d6)
            NSGradient(starting: top, ending: bottom)?.draw(in: page, angle: -72)
            let fold = NSBezierPath()
            fold.move(to: NSPoint(x: 20, y: 31))
            fold.line(to: NSPoint(x: 20, y: 26))
            fold.curve(
                to: NSPoint(x: 23, y: 23), controlPoint1: NSPoint(x: 20, y: 24), controlPoint2: NSPoint(x: 21, y: 23))
            fold.line(to: NSPoint(x: 28, y: 23))
            fold.close()
            NSColor.white.withAlphaComponent(0.52).setFill()
            fold.fill()

            NSColor.white.setFill()
            if music {
                context.translateBy(x: 0, y: -1)
                let notes = NSBezierPath()
                notes.move(to: NSPoint(x: 12.5, y: 9))
                notes.line(to: NSPoint(x: 12.5, y: 19))
                notes.curve(
                    to: NSPoint(x: 14, y: 20.8), controlPoint1: NSPoint(x: 12.5, y: 20),
                    controlPoint2: NSPoint(x: 13, y: 20.6))
                notes.line(to: NSPoint(x: 21.7, y: 22.4))
                notes.curve(
                    to: NSPoint(x: 23, y: 21.3), controlPoint1: NSPoint(x: 22.5, y: 22.6),
                    controlPoint2: NSPoint(x: 23, y: 22.2))
                notes.line(to: NSPoint(x: 23, y: 11))
                notes.line(to: NSPoint(x: 20.9, y: 11))
                notes.line(to: NSPoint(x: 20.9, y: 18.4))
                notes.line(to: NSPoint(x: 14.6, y: 17.1))
                notes.line(to: NSPoint(x: 14.6, y: 9))
                notes.close()
                notes.fill()
                for (x, y) in [(8.3, 5.9), (16.7, 7.9)] {
                    NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 6.3, height: 5.4)).fill()
                }
            } else {
                for (i, height) in [5, 11, 17, 8, 13, 6].enumerated() {
                    let h = CGFloat(height)
                    let bar = NSRect(x: 6.9 + CGFloat(i) * 3.2, y: 14 - h / 2, width: 2.2, height: h)
                    NSBezierPath(roundedRect: bar, xRadius: 1.1, yRadius: 1.1).fill()
                }
            }
            return true
        }
        image.accessibilityDescription = music ? "Music file" : "Audio recording"
        return image
    }
}
