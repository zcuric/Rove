// Build deterministic local data for the opt-in Rove window tests.
// Usage: swift script/make_ui_fixture.swift [new-folder]
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let workspace = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
let root = URL(
    fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".build/QA",
    isDirectory: true, relativeTo: workspace
).standardizedFileURL
let manager = FileManager.default
guard !manager.fileExists(atPath: root.path) else {
    fputs("Choose a new folder. The requested location already exists.\n", stderr)
    exit(2)
}
try manager.createDirectory(at: root.deletingLastPathComponent(), withIntermediateDirectories: true)
try manager.createDirectory(at: root, withIntermediateDirectories: false)
for path in ["Photos", "Archive", "Projects", "src"] {
    try manager.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: false)
}
for (path, body) in [
    "Report-A.md": "# Weekly report\n", "Report-B.md": "# Monthly report\n", ".Hidden.md": "Hidden file\n",
    "Projects/Harbor-notes.txt": "Sort through the trip photos and pick a cover image for the album.\n",
    "src/README.md": "# Rove demo\n", "src/package.json": "{\"private\":true}\n",
    "src/Entry.swift": "struct Entry {}\n", "src/script.ts": "export const x = 1\n",
] {
    try Data(body.utf8).write(to: root.appendingPathComponent(path), options: .withoutOverwriting)
}

// No network or photo permissions needed. Grain makes these 4K samples
// exercise real JPEG decoding instead of compressing to a few kilobytes.
let names = [
    "Afterglow", "Alpine light", "Blue peaks", "Cedar ridge", "Coastal range", "Ember valley",
    "First snow", "Forest hush", "Golden hour", "Lake summit", "Last light", "Nightfall",
]
let skies: [(Int, Int)] = [
    (0x4d4066, 0xff956b), (0x273c68, 0x9fe5fa), (0x22284b, 0x95afff), (0x0d5556, 0xd9be83),
    (0x145479, 0x9be1bd), (0x772a34, 0xffac55), (0x4e637b, 0xe9f9ff), (0x164449, 0x7dd3ad),
    (0x945a44, 0xffdf84), (0x13435e, 0x94bbd2), (0x732f63, 0xf2a4a8), (0x12142d, 0x846ec6),
]
func color(_ hex: Int, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func generate(_ n: Int) throws {
    let width = 3840
    let height = 2160
    let space = CGColorSpaceCreateDeviceRGB()
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let sky = skies[n]
    let gradient = CGGradient(colorsSpace: space, colors: [color(sky.0), color(sky.1)] as CFArray, locations: nil)!
    context.drawLinearGradient(
        gradient, start: CGPoint(x: 0, y: height), end: CGPoint(x: 0, y: 920),
        options: .drawsAfterEndLocation)
    let sun = CGRect(x: 570 + ((n * 2131) % 2440), y: 1300 + ((n * 137) % 410), width: 235, height: 235)
    context.setFillColor(color(0xffefc6, alpha: 0.94))
    context.fillEllipse(in: sun)
    for ridge in 0..<7 {
        let phase = Double(n * 7 + ridge * 13)
        context.beginPath()
        context.move(to: .zero)
        for x in stride(from: 0, through: width, by: 5) {
            let t = Double(x)
            let base = 1250 - Double(ridge) * 158
            let wave = 148 * sin(phase + t * 0.002) + 61 * cos(phase + t * 0.007)
            let detail = 15 * sin(phase * 2 + t * 0.013) + 3 * cos(phase + t * 0.1)
            context.addLine(to: CGPoint(x: t, y: base + wave + detail))
        }
        context.addLine(to: CGPoint(x: width, y: 0))
        context.closePath()
        context.setFillColor(color(0x071325, alpha: 0.16 + 0.055 * Double(ridge)))
        context.fillPath()
    }
    let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
    var state = UInt32(n + 11)
    for i in stride(from: 0, to: width * height * 4, by: 4) {
        state = state &* 1_664_525 &+ 1_013_904_223
        let grain = Int(state >> 27) - 16
        for c in 0..<3 { pixels[i + c] = UInt8(clamping: Int(pixels[i + c]) + grain) }
    }
    let output = root.appendingPathComponent("Photos/" + names[n] + ".jpg")
    let target = CGImageDestinationCreateWithURL(output as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(
        target, context.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
}
for index in names.indices { try autoreleasepool { try generate(index) } }
print(root.path)
