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
    // Continue the welcome illustration at the edge, leaving space for the
    // real icon labels, selected names and longer localized folder names.
    func ink(_ rgb: Int, alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255,
            alpha: alpha)
    }
    let rect = NSRect(origin: .zero, size: canvas)
    NSGradient(colors: [ink(0xE2F0FF), ink(0xFCFBFA), ink(0xFFEDDD)])!.draw(in: rect, angle: -90)
    NSGradient(starting: ink(0xFFC789, alpha: 0.6), ending: ink(0xFFEACC, alpha: 0))!.draw(
        fromCenter: NSPoint(x: 532, y: 58), radius: 5, toCenter: NSPoint(x: 532, y: 58), radius: 230, options: [])
    ink(0xFFFCD9).setFill()
    NSBezierPath(ovalIn: NSRect(x: 511, y: 27, width: 42, height: 42)).fill()
    func shore(_ rgb: Int, _ points: [(Int, Int)]) {
        let path = NSBezierPath()
        guard let start = points.first else { return }
        path.move(to: NSPoint(x: start.0, y: 0))
        for (x, y) in points { path.line(to: NSPoint(x: x, y: y)) }
        path.line(to: NSPoint(x: points.last!.0, y: 0))
        path.close()
        ink(rgb).setFill()
        path.fill()
    }
    shore(0xCDC2D2, [(0, 65), (45, 54), (74, 58), (96, 52), (145, 44), (184, 28), (210, 26)])
    shore(
        0xCCB7C7, [(395, 28), (428, 32), (462, 39), (484, 42), (500, 35), (530, 31), (568, 47), (604, 53), (620, 62)])
    let water = NSRect(x: 0, y: 0, width: 620, height: 29)
    NSGradient(starting: ink(0xB7E6E9), ending: ink(0x659ACB))!.draw(in: water, angle: -90)
    ink(0xFFF0C4).setFill()
    for (x, y, width) in [
        (508, 27, 47), (516, 25, 30), (528, 22, 21), (510, 19, 26), (531, 16, 10), (525, 10, 9), (532, 6, 8),
    ] {
        NSRect(x: x, y: y, width: width, height: 1).fill()
    }
    shore(0x859BC7, [(0, 55), (106, 36), (135, 26), (178, 23), (194, 19), (162, 18), (196, 9), (106, 4)])
    shore(0x607EAC, [(620, 56), (588, 34), (543, 20), (584, 20), (561, 12), (620, 8)])
    shore(0x315379, [(0, 57), (34, 37), (90, 28), (138, 12), (151, 9), (163, 0)])
    shore(0x21395F, [(0, 41), (19, 39), (66, 14), (92, 12), (109, 0)])
    shore(0x29466F, [(620, 40), (612, 28), (588, 16), (569, 15), (538, 0)])
    for (x, y, w) in [(427, 61, 8), (443, 55, 14), (468, 64, 10)] {
        let bird = NSBezierPath()
        bird.lineCapStyle = .round
        bird.lineWidth = 1.25
        bird.move(to: NSPoint(x: x, y: y))
        bird.curve(
            to: NSPoint(x: x + w / 2, y: y - 2), controlPoint1: NSPoint(x: x + 1, y: y),
            controlPoint2: NSPoint(x: x + w / 2 - 2, y: y))
        bird.curve(
            to: NSPoint(x: x + w, y: y + 1), controlPoint1: NSPoint(x: x + w / 2 + 1, y: y),
            controlPoint2: NSPoint(x: x + w - 2, y: y + 1))
        ink(0x385478).setStroke()
        bird.stroke()
    }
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
            CommandLine.arguments[2], fromTop: 288, font: .systemFont(ofSize: 12, weight: .medium),
            ink: ink(0x3D526E))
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
