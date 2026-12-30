// From the repo root, run swift script/render_icon.swift to rebuild the
// static ICNS for older systems and the volume. The drawing and colors are
// shared with Icon Composer. No third-party image processor is required.
import AppKit

let root = URL(fileURLWithPath: "Resources/Rove.icon", isDirectory: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let manager = FileManager.default
let source = try Data(contentsOf: root.appendingPathComponent("icon.json"))

struct Variant: Decodable {
    let appearance: String?
    let value: Paint
}

struct Paint: Decodable {
    struct Axis: Decodable {
        struct Stop: Decodable {
            let x, y: CGFloat
            var point: CGPoint { CGPoint(x: x, y: y) }
        }
        let start, stop: Stop
    }
    let solid: String?
    let linear: [String]?
    let orientation: Axis?
    enum CodingKeys: String, CodingKey {
        case solid, orientation
        case linear = "linear-gradient"
    }

    private func color(_ string: String) -> CGColor {
        precondition(string.hasPrefix("srgb:"))
        let rgba = string.dropFirst(5).split(separator: ",").map { CGFloat(Double($0)!) }
        precondition(rgba.count == 4)
        return CGColor(colorSpace: space, components: rgba)!
    }

    func draw(_ c: CGContext) {
        if let solid {
            c.setFillColor(color(solid))
            c.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        } else if let linear, let orientation {
            let gradient = CGGradient(colorsSpace: space, colors: linear.map(color) as CFArray, locations: nil)!
            c.drawLinearGradient(
                gradient, start: orientation.start.point, end: orientation.stop.point,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        } else {
            preconditionFailure("Unsupported fill in Rove.icon")
        }
    }
}

struct Layer: Decodable {
    let name: String
    let glass: Bool
    let colors: [Variant]
    enum CodingKeys: String, CodingKey {
        case name = "image-name"
        case glass
        case colors = "fill-specializations"
    }
}

struct Artwork: Decodable {
    struct Group: Decodable {
        struct Shadow: Decodable { let opacity: CGFloat }
        let layers: [Layer]
        let shadow: Shadow
    }
    let colors: [Variant]
    let groups: [Group]
    enum CodingKeys: String, CodingKey {
        case colors = "fill-specializations"
        case groups
    }
}
let artwork = try JSONDecoder().decode(Artwork.self, from: source)

func bitmap(_ width: Int) -> CGContext {
    CGContext(
        data: nil, width: width, height: width, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

let masks: [String: CGImage] = Dictionary(
    uniqueKeysWithValues: artwork.groups.flatMap(\.layers).map { layer in
        let svg = root.appendingPathComponent("Assets/" + layer.name)
        let image = NSImage(contentsOf: svg)!
        var rect = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        return (layer.name, image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!)
    })

func draw(_ c: CGContext, _ image: CGImage, _ rect: CGRect, mask: Bool = false) {
    // All the artwork is specified in a downward-pointing unit coordinate space.
    c.translateBy(x: 0, y: 1)
    c.scaleBy(x: 1, y: -1)
    if mask { c.clip(to: rect, mask: image) } else { c.draw(image, in: rect) }
    c.scaleBy(x: 1, y: -1)
    c.translateBy(x: 0, y: -1)
}

func glyph(_ appearance: String?, on c: CGContext, size: CGFloat, includeSky: Bool = true) {
    func paint(_ variants: [Variant]) -> Paint {
        (variants.first { $0.appearance == appearance } ?? variants[0]).value
    }
    let rect = CGRect(x: 0, y: 0, width: 1, height: 1)
    if includeSky { paint(artwork.colors).draw(c) }
    let shadowColor = NSColor(srgbRed: 0.06, green: 0.13, blue: 0.43, alpha: 0.36).cgColor
    for group in artwork.groups.reversed() where includeSky || group.shadow.opacity > 0 {
        c.saveGState()
        if group.shadow.opacity > 0 {
            c.setShadow(
                offset: CGSize(width: 0, height: -size * 0.016), blur: size * 0.042,
                color: shadowColor.copy(alpha: group.shadow.opacity * 0.56))
        }
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        for layer in group.layers.reversed() {
            let image = masks[layer.name]!
            c.saveGState()
            draw(c, image, rect, mask: true)
            paint(layer.colors).draw(c)
            if layer.glass && size > 60 {
                c.setShadow(
                    offset: CGSize(width: size * 0.002, height: -size * 0.005), blur: size * 0.007,
                    color: NSColor.white.withAlphaComponent(0.94).cgColor)
                c.beginTransparencyLayer(auxiliaryInfo: nil)
                c.setFillColor(NSColor.white.cgColor)
                c.fill(rect)
                c.setBlendMode(.destinationOut)
                draw(c, image, rect)
                c.endTransparencyLayer()
            }
            c.restoreGState()
        }
        c.endTransparencyLayer()
        c.restoreGState()
    }
}

func render(_ pixels: Int, appearance: String? = nil, mark: Bool = false) throws -> Data {
    let c = bitmap(pixels)
    let size = CGFloat(pixels)
    c.translateBy(x: 0, y: size)
    c.scaleBy(x: size, y: -size)
    if !mark {
        let path = CGMutablePath()
        let unit: CGFloat = 1 / 1024
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * unit, y: y * unit) }
        path.move(to: p(398, 100))
        for k in 0..<4 {
            let rotation = CGAffineTransform(translationX: 0.5, y: 0.5)
                .rotated(by: CGFloat(k) * .pi / 2)
                .translatedBy(x: -0.5, y: -0.5)
            path.addLine(to: p(626, 100).applying(rotation))
            path.addCurve(
                to: p(870, 154).applying(rotation), control1: p(784, 100).applying(rotation),
                control2: p(819, 106).applying(rotation))
            path.addCurve(
                to: p(924, 398).applying(rotation), control1: p(918, 205).applying(rotation),
                control2: p(924, 240).applying(rotation))
        }
        path.closeSubpath()
        c.saveGState()
        c.setShadow(
            offset: CGSize(width: 0, height: -size * 0.016), blur: size * 0.029,
            color: NSColor.black.withAlphaComponent(0.21).cgColor)
        c.addPath(path)
        c.fillPath()
        c.restoreGState()
        c.addPath(path)
        c.clip()
        c.translateBy(x: 100 * unit, y: 100 * unit)
        c.scaleBy(x: 824 * unit, y: 824 * unit)
    }
    glyph(appearance, on: c, size: size, includeSky: !mark)
    let result = NSBitmapImageRep(cgImage: c.makeImage()!)
    return result.representation(using: .png, properties: [:])!
}

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--previews", args.count == 2 {
    let out = URL(fileURLWithPath: args[1], isDirectory: true)
    try manager.createDirectory(at: out, withIntermediateDirectories: true)
    for mode in [nil, "dark", "tinted"] as [String?] {
        try render(512, appearance: mode).write(to: out.appendingPathComponent((mode ?? "default") + ".png"))
    }
    for size in [128, 256, 512, 1024] {
        try render(size).write(to: out.appendingPathComponent("rove-\(size).png"))
    }
    try render(1024, mark: true).write(to: out.appendingPathComponent("bird.png"))
} else if args.isEmpty {
    try render(512, mark: true).write(to: root.deletingLastPathComponent().appendingPathComponent("RoveFlight.png"))
    let iconset = URL(fileURLWithPath: ".build/Rove.iconset", isDirectory: true)
    try manager.createDirectory(at: iconset, withIntermediateDirectories: true)
    for size in [16, 32, 128, 256, 512] {
        for multiplier in [1, 2] {
            let suffix = multiplier == 1 ? "" : "@2x"
            try render(size * multiplier).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
        }
    }
    let job = Process()
    job.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    job.arguments = ["-c", "icns", iconset.path, "-o", "Resources/Rove.icns"]
    try job.run()
    job.waitUntilExit()
    exit(job.terminationStatus)
} else {
    print("Usage: swift script/render_icon.swift [--previews DIRECTORY]")
    exit(2)
}
