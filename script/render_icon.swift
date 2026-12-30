// Run from Rove with "swift script/render_icon.swift" to rebuild Resources/Rove.icns.
import AppKit

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func ink(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: space,
        components: [
            CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255,
            CGFloat(hex & 255) / 255, alpha,
        ])!
}

typealias Point = CGPoint

func paint(_ c: CGContext, _ scale: CGFloat) {
    // All drawing commands use the same top-left 1024-point grid.
    c.translateBy(x: 0, y: 1024 * scale)
    c.scaleBy(x: scale, y: -scale)

    func layer(_ draw: () -> Void) {
        c.saveGState()
        draw()
        c.restoreGState()
    }
    func shadow(_ path: CGPath, _ color: CGColor, y: CGFloat, blur: CGFloat) {
        layer {
            c.setShadow(offset: CGSize(width: 0, height: -y * scale), blur: blur * scale, color: color)
            c.addPath(path)
            c.setFillColor(ink(0x1344BB))
            c.fillPath()
        }
    }
    func fill(_ shape: CGPath, _ colors: [CGColor], from: Point, to: Point) {
        let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
        layer {
            c.addPath(shape)
            c.clip()
            c.drawLinearGradient(
                gradient, start: from, end: to, options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
        }
    }
    func stroke(_ path: CGPath, _ color: CGColor, width: CGFloat) {
        c.setStrokeColor(color)
        c.setLineWidth(width)
        c.addPath(path)
        c.strokePath()
    }

    // Continuous corner radii, with the folder occupying the full silhouette.
    let tile = CGMutablePath()
    tile.move(to: Point(x: 398, y: 100))
    tile.addLine(to: Point(x: 626, y: 100))
    for k in 0..<4 {
        let rotation = CGAffineTransform(translationX: 512, y: 512)
            .rotated(by: CGFloat(k) * .pi / 2)
            .translatedBy(x: -512, y: -512)
        func p(_ x: CGFloat, _ y: CGFloat) -> Point { Point(x: x, y: y).applying(rotation) }
        tile.addLine(to: p(626, 100))
        tile.addCurve(to: p(870, 154), control1: p(784, 100), control2: p(819, 106))
        tile.addCurve(to: p(924, 398), control1: p(918, 205), control2: p(924, 240))
    }
    tile.closeSubpath()
    shadow(tile, ink(0x06183C, 0.21), y: 17, blur: 29)
    c.addPath(tile)
    c.clip()
    fill(tile, [ink(0x20B7FF), ink(0x1767E2), ink(0x052178)], from: .init(x: 520, y: 102), to: .init(x: 520, y: 490))

    // Two paper edges peek over the lip of the front pocket.
    for i in [0, 1] {
        let paper = CGPath(
            roundedRect: CGRect(x: 169 - i * 19, y: 169 + i * 46, width: 686 + i * 38, height: 465),
            cornerWidth: 105, cornerHeight: 105, transform: nil)
        shadow(paper, ink(0x002D81, 0.28), y: -6, blur: 14)
        let paperColors =
            i == 0
            ? [ink(0xDAF6FF), ink(0x3B96EE)]
            : [ink(0xF9FEFF), ink(scale <= 0.0625 ? 0x3198F0 : 0x80C3FF)]
        fill(paper, paperColors, from: Point(x: 466, y: 215), to: Point(x: 466, y: 408))
        stroke(paper, ink(0xFFFFFF, 0.55), width: 3)
    }
    let lip = CGMutablePath()
    lip.move(to: Point(x: 50, y: 307))
    lip.addLine(to: Point(x: 290, y: 307))
    lip.addCurve(to: Point(x: 383, y: 345), control1: Point(x: 336, y: 307), control2: Point(x: 350, y: 312))
    lip.addLine(to: Point(x: 398, y: 360))
    lip.addCurve(to: Point(x: 485, y: 398), control1: Point(x: 430, y: 392), control2: Point(x: 452, y: 398))
    lip.addLine(to: Point(x: 975, y: 398))
    lip.addLine(to: Point(x: 975, y: 970))
    lip.addLine(to: Point(x: 50, y: 970))
    lip.closeSubpath()
    shadow(lip, ink(0x0052A5, 0.28), y: -8, blur: 24)
    fill(
        lip, [ink(0x41D2FF), ink(0x1199FC), ink(0x1363FE), ink(0x2545DF)],
        from: Point(x: 369, y: 303), to: Point(x: 591, y: 928))
    stroke(lip, ink(0x00A7FA, 0.85), width: 10)
    stroke(lip, ink(0xDCF9FF, 0.83), width: 4)
    stroke(tile, ink(0xB2F5FF, 0.4), width: 7)

    // The fold follows the bearing of the arrow.
    let arrow = CGMutablePath()
    arrow.move(to: Point(x: 708, y: 341))
    arrow.addCurve(to: Point(x: 749, y: 382), control1: Point(x: 737, y: 329), control2: Point(x: 761, y: 353))
    arrow.addLine(to: Point(x: 572, y: 792))
    arrow.addCurve(to: Point(x: 511, y: 788), control1: Point(x: 560, y: 820), control2: Point(x: 521, y: 818))
    arrow.addLine(to: Point(x: 464, y: 648))
    arrow.addQuadCurve(to: Point(x: 442, y: 626), control: Point(x: 459, y: 631))
    arrow.addLine(to: Point(x: 302, y: 579))
    arrow.addCurve(to: Point(x: 298, y: 518), control1: Point(x: 272, y: 569), control2: Point(x: 270, y: 530))
    arrow.closeSubpath()
    shadow(arrow, ink(0x00188D, 0.42), y: 23, blur: 35)
    shadow(arrow, ink(0x001683, 0.24), y: 6, blur: 9)
    fill(
        arrow, [ink(0xFCFFFF), ink(0xF5FCFF), ink(0xBEEBFF)],
        from: Point(x: 545, y: 394), to: Point(x: 545, y: 681))
    c.addPath(arrow)
    c.clip()
    let fold = CGMutablePath()
    fold.move(to: Point(x: 775, y: 315))
    fold.addLine(to: Point(x: 453, y: 637))
    fold.addLine(to: Point(x: 477, y: 867))
    fold.addLine(to: Point(x: 800, y: 815))
    fold.closeSubpath()
    fill(
        fold, [ink(0xC0DFFF), ink(0xF4FCFF), ink(0xFFFFFF)],
        from: Point(x: 490, y: 493), to: Point(x: 650, y: 653))
    stroke(arrow, ink(0xFFFFFF, 0.7), width: 5)
}

let iconset = URL(fileURLWithPath: ".build/Rove.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for multiplier in [1, 2] {
        let pixels = size * multiplier
        let bitmap = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
            bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        paint(bitmap, CGFloat(pixels) / 1024)
        let result = NSBitmapImageRep(cgImage: bitmap.makeImage()!)
        let suffix = multiplier == 1 ? "" : "@2x"
        try result.representation(using: .png, properties: [:])!.write(
            to:
                iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
let job = Process()
job.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
job.arguments = ["-c", "icns", iconset.path, "-o", "Resources/Rove.icns"]
try job.run()
job.waitUntilExit()
exit(job.terminationStatus)
