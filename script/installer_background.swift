// The disk image uses real Finder icons and selectable labels. Draw only the
// instructions and the guide between them, at standard and Retina densities.
import AppKit

let canvas = NSSize(width: 620, height: 360)
func bitmap(scale: Int) -> NSBitmapImageRep {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(canvas.width) * scale, pixelsHigh: Int(canvas.height) * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = canvas
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    // The logical bitmap size already sets the points-to-pixels transform.
    let white = NSColor(srgbRed: 0.991, green: 0.994, blue: 1, alpha: 1)
    let ice = NSColor(srgbRed: 0.91, green: 0.947, blue: 1, alpha: 1)
    NSGradient(starting: white, ending: ice)!.draw(in: NSRect(origin: .zero, size: canvas), angle: -90)
    func center(_ value: String, fromTop y: CGFloat, font: NSFont, ink: NSColor) {
        let line = NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: ink])
        line.draw(
            at: NSPoint(
                x: round((canvas.width - line.size().width) / 2),
                y: round(canvas.height - y - line.size().height)))
    }
    center(
        "Install Rove", fromTop: 36, font: .systemFont(ofSize: 27, weight: .semibold),
        ink: NSColor(srgbRed: 0.065, green: 0.132, blue: 0.246, alpha: 1))
    center(
        "Drag Rove into Applications.", fromTop: 78, font: .systemFont(ofSize: 15),
        ink: NSColor(srgbRed: 0.23, green: 0.3, blue: 0.42, alpha: 1))
    if CommandLine.arguments.count == 3 {
        center(
            CommandLine.arguments[2], fromTop: 309, font: .systemFont(ofSize: 12, weight: .medium),
            ink: NSColor(srgbRed: 0.28, green: 0.36, blue: 0.49, alpha: 1))
    }
    let arrow = NSBezierPath()
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.lineWidth = 4
    let y: CGFloat = canvas.height - 185
    arrow.move(to: NSPoint(x: 278, y: y))
    arrow.line(to: NSPoint(x: 342, y: y))
    arrow.move(to: NSPoint(x: 326, y: y + 16))
    arrow.line(to: NSPoint(x: 342, y: y))
    arrow.line(to: NSPoint(x: 326, y: y - 16))
    NSColor(srgbRed: 0.133, green: 0.42, blue: 0.933, alpha: 1).setStroke()
    arrow.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap
}

guard (2...3).contains(CommandLine.arguments.count),
    let data = NSBitmapImageRep.representationOfImageReps(
        in: [bitmap(scale: 1), bitmap(scale: 2)],
        using: .tiff, properties: [:])
else { exit(1) }
try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
