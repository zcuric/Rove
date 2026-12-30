import Accessibility
import AppKit
import SwiftUI

/// A self-contained rehearsal. No file URLs, defaults or browser state.
struct WelcomeScene: View {
    let demo: Bool

    var body: some View {
        Coast(bird: !demo)
            .accessibilityHidden(true)
            .overlay {
                if demo { SampleBrowser() }
            }
    }
}

private enum Sample: String, CaseIterable {
    case afterglow = "Afterglow.jpg"
    case notes = "Field notes.md"
    case itinerary = "Itinerary.csv"
    case packing = "Packing list.txt"

    var symbol: String {
        switch self {
        case .afterglow: "photo.fill"
        case .notes: "doc.richtext.fill"
        case .itinerary: "tablecells.fill"
        case .packing: "checklist"
        }
    }

    @ViewBuilder var content: some View {
        switch self {
        case .afterglow:
            Coast(bird: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Sunset over an Adriatic island, with a white sailboat on the water")
        case .notes:
            VStack(alignment: .leading, spacing: 10) {
                Text("Field notes").font(.title2.bold())
                Text("Island of Vis").font(.headline)
                Text("The last ferry left a ribbon of light across the bay. By dusk the water was still again.")
                    .lineSpacing(3)
            }.padding(16)
        case .itinerary:
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 12) {
                GridRow {
                    Text("Time")
                    Text("Place")
                }.font(.headline)
                Divider()
                GridRow {
                    Text("08:00")
                    Text("Split")
                }
                GridRow {
                    Text("10:30")
                    Text("Vis")
                }
                GridRow {
                    Text("18:15")
                    Text("Komiža")
                }
            }.monospacedDigit().padding(16)
        case .packing:
            VStack(alignment: .leading, spacing: 9) {
                Text("For the ferry").font(.headline)
                Text("Tickets\nCamera\nNotebook\nWindbreaker").lineSpacing(7)
            }.font(.system(.body, design: .monospaced)).padding(16)
        }
    }
}

@MainActor @Observable private final class Samples {
    var query = "" {
        didSet {
            navigating = false
            selected = matches.first
            if selected == nil { preview = false }
        }
    }
    var selected: Sample? = .afterglow
    var preview = false
    var navigating = false
    var matches: [Sample] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return Sample.allCases.filter { term.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(term) }
    }
    // Let people type “Field notes” uninterrupted. Once they choose a row
    // or a space can't continue a matching name, Space controls the preview.
    var spacePreviews: Bool {
        guard selected != nil else { return false }
        return query.isEmpty || navigating
            || !matches.contains { $0.rawValue.localizedCaseInsensitiveContains(query + " ") }
    }

    func move(_ step: Int) {
        let rows = matches
        guard let selected, let current = rows.firstIndex(of: selected) else { return }
        let index = min(rows.count - 1, max(0, current + step))
        self.selected = rows[index]
        navigating = true
        AccessibilityNotification.Announcement("\(rows[index].rawValue), \(index + 1) of \(rows.count)").post()
    }

    func togglePreview() {
        guard let selected else { return }
        navigating = true
        preview.toggle()
        AccessibilityNotification.Announcement(preview ? "Preview of \(selected.rawValue)" : "Preview closed").post()
    }
}

private struct SampleBrowser: View {
    @State private var samples = Samples()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                SampleSearch(samples: samples).frame(height: 28).padding(.bottom, 6)
                if samples.matches.isEmpty {
                    Spacer()
                    Text("No matching files").foregroundStyle(.secondary)
                    Button("Clear search") { samples.query = "" }.buttonStyle(.link).padding(.top, 5)
                    Spacer()
                } else {
                    ForEach(samples.matches, id: \.self) { sample in
                        row(sample)
                    }
                    Spacer(minLength: 0)
                }
                Divider().padding(.vertical, 7)
                HStack {
                    Text("↑ ↓  Select")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Use the up and down arrows to select a sample")
                    Spacer()
                    Button {
                        samples.togglePreview()
                    } label: {
                        HStack(spacing: 6) {
                            Label(samples.preview ? "Close" : "Preview", systemImage: samples.preview ? "xmark" : "eye")
                            if samples.spacePreviews { KeyCap("Space").accessibilityHidden(true) }
                        }
                    }
                    .disabled(samples.selected == nil)
                    .accessibilityLabel(samples.preview ? "Close preview" : "Preview selected file")
                    .help(samples.spacePreviews ? "Toggle preview with Space" : "Preview the selected file")
                }.frame(height: 26).font(.callout)
            }
            .padding(12)
            .frame(maxWidth: 350)
            if samples.preview, let file = samples.selected {
                Divider()
                file.content
                    .frame(maxWidth: 245, maxHeight: .infinity)
                    .clipped()
                    .background(Color.chrome)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Preview of \(file.rawValue)")
                    .transition(.opacity)
            }
        }
        .frame(height: 244)
        .background(Color.canvas)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(contrast == .increased ? Color.primary : Color.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.21), radius: 16, y: 7)
        .padding(.horizontal, 14)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: samples.preview)
    }

    private func row(_ sample: Sample) -> some View {
        let active = samples.selected == sample
        return Button {
            samples.navigating = true
            samples.selected = sample
        } label: {
            HStack(spacing: 10) {
                Image(systemName: sample.symbol).frame(width: 20).foregroundStyle(Color.tint)
                Text(sample.rawValue).fontWeight(active ? .medium : .regular).lineLimit(1)
                Spacer(minLength: 0)
                if active { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Color.tint) }
            }.padding(.horizontal, 10).frame(height: 36)
        }.buttonStyle(Press(active: active, radius: 8))
            .accessibilityLabel(Text(verbatim: sample.rawValue))
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// Only intercept keys sent to this field's own editor. Let AppKit keep
/// text selection, composition, Tab navigation and every modified shortcut.
private struct SampleSearch: NSViewRepresentable {
    let samples: Samples

    func makeCoordinator() -> Coordinator { Coordinator(samples) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField(frame: .zero)
        field.placeholderString = "Search sample files"
        field.setAccessibilityLabel("Search sample files")
        field.setAccessibilityHelp("Use the arrows to select a result, then Space to preview it.")
        field.recentsAutosaveName = nil
        field.maximumRecents = 0
        field.delegate = context.coordinator
        context.coordinator.attach(field)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != samples.query { field.stringValue = samples.query }
    }

    static func dismantleNSView(_ field: NSSearchField, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
        private let samples: Samples
        private var monitor: Any?
        init(_ samples: Samples) { self.samples = samples }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { samples.query = field.stringValue }
        }

        func attach(_ field: NSSearchField) {
            DispatchQueue.main.async { [weak field] in
                guard let field, !field.isHiddenOrHasHiddenAncestor else { return }
                field.window?.makeFirstResponder(field)
            }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) {
                [weak self, weak field] event in
                guard let self, let field, let window = field.window, window === event.window,
                    let editor = field.currentEditor() as? NSTextView, window.firstResponder === editor,
                    !editor.hasMarkedText()
                else { return event }
                if event.type == .leftMouseDown {
                    self.samples.navigating = false
                    return event
                }
                guard event.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty else {
                    return event
                }
                switch event.keyCode {
                case 125, 126:
                    editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
                    self.samples.move(event.keyCode == 125 ? 1 : -1)
                case 49 where self.samples.spacePreviews && editor.selectedRange().length == 0:
                    if !event.isARepeat { self.samples.togglePreview() }
                case 53 where self.samples.preview:
                    if !event.isARepeat { self.samples.togglePreview() }
                case 53 where !self.samples.query.isEmpty:
                    self.samples.query = ""
                default:
                    self.samples.navigating = false
                    return event
                }
                return nil
            }
        }

        func detach() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

/// The same illustration becomes the photograph in the practice folder.
/// Coordinates are points on a 780 × 300 artboard. Crop around the sun
/// and the little lateen sail when the image is shown in a narrow pane.
private struct Coast: View {
    let bird: Bool
    // Keep the illustration off the launch path for returning users.
    private static let mascot: CGImage? = {
        let bundle = Bundle.main
        let imageURL: URL
        if let asset = bundle.url(forResource: "RoveFlight", withExtension: "png") {
            imageURL = asset
        } else if bundle.bundleURL.pathExtension != "app" {
            // SwiftPM tests and the standalone artwork exporter.
            imageURL = URL(fileURLWithPath: "Resources/RoveFlight.png")
        } else {
            return nil
        }
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }()

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let scale = max(size.width / 780, size.height / 300)
            let center: CGFloat = size.width < size.height * 1.35 ? 510 : 390
            context.translateBy(x: size.width / 2 - center * scale, y: size.height / 2 - 150 * scale)
            context.scaleBy(x: scale, y: scale)
            let scene = Coastline(canvas: context)
            scene.sky()
            scene.water()
            scene.shore()
            if bird, let mascot = Self.mascot {
                let box = CGRect(x: 255, y: 12, width: 240, height: 240)
                context.draw(Image(decorative: mascot, scale: 1), in: box)
            }
            if let paper = Self.paper {
                context.blendMode = .softLight
                context.opacity = 0.13
                context.draw(Image(decorative: paper, scale: 1), in: CGRect(x: 0, y: 0, width: 780, height: 300))
            }
        }
        .clipped()
    }

    // One deterministic, 8-bit texture shared by all three uses of the artwork.
    private static let paper: CGImage? = {
        var seed: UInt32 = 74
        var bytes = [UInt8](repeating: 0, count: 780 * 300)
        for i in bytes.indices {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            bytes[i] = UInt8(seed >> 24)
        }
        guard let source = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: 780, height: 300, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 780,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: source,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()
}

private struct Coastline {
    let canvas: GraphicsContext

    private func ink(_ rgb: Int) -> Color {
        Color(.sRGB, red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    private func shape(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }

    private func cutout(_ rgb: Int, _ points: [(CGFloat, CGFloat)]) {
        canvas.fill(shape(points), with: .color(ink(rgb)))
    }

    private func wash(_ path: Path, _ top: Int, _ bottom: Int, from y: CGFloat, to end: CGFloat) {
        canvas.fill(
            path,
            with: .linearGradient(
                Gradient(colors: [ink(top), ink(bottom)]),
                startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: end)))
    }

    func sky() {
        let sky = Path(CGRect(x: 0, y: 0, width: 780, height: 175))
        wash(sky, 0x659DD3, 0xFFCEAD, from: -10, to: 150)
        canvas.fill(
            sky,
            with: .radialGradient(
                Gradient(colors: [ink(0xFFF9C9), ink(0xFFBE83), ink(0xFFB88B).opacity(0)]),
                center: CGPoint(x: 525, y: 119), startRadius: 19, endRadius: 238))
        cutout(0xFFDCBB, [(0, 68), (42, 65), (76, 57), (98, 56), (128, 62), (203, 67), (114, 66), (67, 70)])
        cutout(0xFFDAB3, [(577, 78), (620, 73), (640, 67), (663, 68), (690, 74), (761, 77), (675, 80)])
        canvas.fill(Path(ellipseIn: CGRect(x: 494, y: 88, width: 62, height: 62)), with: .color(ink(0xFFFAD3)))
        wash(
            shape([
                (0, 90), (42, 103), (64, 101), (89, 114), (132, 108), (151, 110), (164, 104),
                (209, 113), (225, 123), (239, 125), (278, 144), (320, 138), (430, 159), (483, 154),
                (517, 161), (556, 153), (604, 138), (615, 140), (660, 122), (679, 118), (714, 103),
                (738, 111), (780, 93), (780, 175), (0, 175),
            ]), 0x9E8EB4, 0xFCC093, from: 87, to: 175)
        cutout(0x847FA9, [(0, 90), (78, 118), (102, 121), (167, 146), (237, 154), (272, 165), (0, 170)])
        cutout(
            0x8983A9,
            [
                (780, 99), (731, 132), (699, 132), (671, 143), (654, 144), (622, 157),
                (592, 160), (565, 168), (780, 170),
            ])
        for (x, y, w): (CGFloat, CGFloat, CGFloat) in [(222, 77, 9), (249, 64, 6), (201, 60, 5)] {
            var bird = Path()
            bird.move(to: CGPoint(x: x - w, y: y - 3))
            bird.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - 3, y: y - 4))
            bird.addQuadCurve(to: CGPoint(x: x + w, y: y - 5), control: CGPoint(x: x + 3, y: y - 6))
            canvas.stroke(bird, with: .color(ink(0x364B74)), lineWidth: 1.3)
        }
    }

    func water() {
        wash(Path(CGRect(x: 0, y: 166, width: 780, height: 134)), 0x9BDBDD, 0x16568D, from: 166, to: 300)
        for i in 0..<62 {
            let x = CGFloat((i * 193) % 780)
            let y = CGFloat(169 + (i * 53) % 128)
            let width = CGFloat(9 + ((i * 47) % 63))
            let glint = CGRect(x: x, y: y, width: width, height: 0.8 + (y - 169) / 146)
            canvas.fill(Path(glint), with: .color(.white.opacity(0.24)))
        }
        for i in 0..<34 {
            let t = CGFloat(i) / 34
            let x = 525 + sin(CGFloat(i) * 2.8) * (4 + 30 * t)
            let y = 166 + t * t * 138
            let w = 34 - 27 * t + cos(CGFloat(i) * 4.1) * 8
            let reflection = shape([(x - w, y), (x + w, y - 0.6), (x + w * 0.55, y + 2.4), (x - w * 0.8, y + 2)])
            canvas.fill(reflection, with: .color(ink(0xFFF0B7).opacity(1 - Double(t) * 0.7)))
        }
        // A white lateen sail, the shaded jib and their broken reflection.
        cutout(0xFFF9DB, [(566, 172), (566, 205), (546, 205)])
        cutout(0xFFD7A5, [(569, 180), (581, 204), (569, 205)])
        cutout(0x273F69, [(542, 207), (587, 206), (580, 211), (549, 211)])
        cutout(0xBAD7D1, [(549, 214), (574, 213), (563, 216), (575, 218), (556, 218)])
    }

    func shore() {
        cutout(
            0x566C9A,
            [
                (780, 114), (710, 149), (679, 151), (664, 159), (648, 162),
                (621, 178), (594, 181), (780, 183),
            ])
        cutout(
            0x466592,
            [
                (0, 102), (48, 119), (65, 120), (109, 144), (140, 153),
                (184, 159), (231, 173), (272, 177), (293, 182), (0, 183),
            ])
        for i in 0..<12 {
            let x = 65 + CGFloat(i * 12)
            let y = 145 + CGFloat(i * 3 + (i * 11) % 8)
            let h: CGFloat = i == 7 ? 35 : 11
            cutout(0xFFE0B2, [(x, y - h), (x + 12, y - h), (x + 12, y + 4), (x, y + 4)])
            cutout(0xD29079, [(x, y - h), (x + 5, y - h), (x + 5, y + 4), (x, y + 4)])
            cutout(0xBE5950, [(x - 1, y - h), (x + 6, y - h - h * 0.42), (x + 13, y - h)])
            cutout(0x45496C, [(x + 7, y - h + 3), (x + 10, y - h + 3), (x + 10, y - h + 7), (x + 7, y - h + 7)])
        }
        cutout(
            0x2A527D,
            [
                (0, 109), (41, 136), (77, 144), (112, 161), (159, 170), (177, 182),
                (210, 184), (245, 196), (199, 201), (101, 202), (75, 213), (0, 210),
            ])
        cutout(
            0x244D77,
            [
                (780, 161), (722, 178), (698, 199), (657, 212), (633, 234),
                (597, 245), (658, 251), (780, 267),
            ])
        for (x, y, h): (CGFloat, CGFloat, CGFloat) in [
            (30, 154, 90), (59, 157, 56), (78, 159, 42), (118, 166, 35), (676, 224, 52),
            (699, 222, 82), (722, 217, 74), (740, 211, 105), (766, 210, 120),
        ] {
            let w = h / 9
            cutout(
                0x153D5F,
                [
                    (x - w, y), (x - w * 0.8, y - h * 0.55), (x, y - h),
                    (x + w * 0.8, y - h * 0.68), (x + w, y),
                ])
        }
        cutout(
            0x173858,
            [
                (780, 166), (730, 200), (680, 216), (647, 246), (627, 259), (599, 270),
                (541, 300), (780, 300),
            ])
        cutout(
            0x143957,
            [
                (0, 137), (46, 151), (77, 177), (109, 188), (147, 226),
                (199, 242), (249, 277), (328, 300), (0, 300),
            ])
    }
}
