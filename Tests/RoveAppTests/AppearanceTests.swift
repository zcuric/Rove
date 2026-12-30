import AppKit
import XCTest

@testable import Rove

final class AppearanceTests: XCTestCase {
    @MainActor private func luminance(_ color: NSColor) -> CGFloat {
        guard let c = color.usingColorSpace(.sRGB) else {
            XCTFail("Expected an sRGB color")
            return 0
        }
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
    }

    @MainActor private func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let x = luminance(a)
        let y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @MainActor func testContrastOnAllFourPalettesAndTheStandardSystemAccents() {
        for dark in [false, true] {
            for increased in [false, true] {
                let p = FileColors(dark: dark, increased: increased)
                XCTAssertGreaterThan(contrast(p.ink, p.canvas), increased ? 12 : 7)
                XCTAssertGreaterThan(contrast(p.muted, p.canvas), increased ? 7 : 4.5)
                if increased { XCTAssertGreaterThan(contrast(p.separator, p.canvas), 3) }
                for rgb in [
                    0x007aff, 0x0a84ff, 0xd73039, 0xff3b30, 0xff9f0a, 0xffcc00, 0x30d158, 0x32ade6, 0xbf5af2, 0xff375f,
                    0x8e8e93, 0x1d1c1e, 0x2222dd,
                ] {
                    let color = NSColor(rgb: rgb)
                    let selected = p.selection(color)
                    let accent = p.accent(color)
                    let info = String(
                        format: "#%06x in dark %@, increased contrast %@", rgb, String(dark), String(increased))
                    XCTAssertGreaterThan(contrast(p.ink, selected), increased ? 7 : 4.5, info)
                    XCTAssertGreaterThan(contrast(p.muted, selected), increased ? 7 : 4.5, info)
                    XCTAssertGreaterThan(contrast(accent, selected), increased ? 7 : 4.5, info)
                    XCTAssertGreaterThan(contrast(accent, p.canvas), increased ? 7 : 4.5, info)
                    XCTAssertGreaterThan(contrast(selected, p.canvas), 1.10, info)
                }
            }
        }
    }

    @MainActor func testColorsResolveForTheActualDrawingAppearanceAndChosenAccent() throws {
        for style in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try XCTUnwrap(NSAppearance(named: style))
            appearance.performAsCurrentDrawingAppearance {
                let palette = FileColors.palette(appearance)
                let tint = NSColor.controlAccentColor
                XCTAssertEqual(luminance(.canvas), luminance(palette.canvas), accuracy: 0.001)
                XCTAssertEqual(luminance(.accent), luminance(palette.accent(tint)), accuracy: 0.001)
                XCTAssertEqual(luminance(.selection), luminance(palette.selection(tint)), accuracy: 0.001)
                XCTAssertGreaterThan(contrast(.ink, .secondarySelection), 4.5)
                XCTAssertGreaterThan(contrast(.muted, .secondarySelection), 4.5)
                XCTAssertGreaterThan(contrast(.canvas, .secondarySelection), 1.1)
            }
        }
    }
}
