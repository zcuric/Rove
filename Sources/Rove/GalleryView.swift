import RoveCore
import SwiftUI

struct GalleryView: View {
    let gallery: Gallery
    @Environment(\.displayScale) private var scale
    @State private var displayed: (id: String, image: NSImage)?
    @State private var failure: String?
    @GestureState private var drag = CGSize.zero
    @GestureState private var magnification = CGFloat(1)
    private var item: Entry { gallery.item }
    private var sideways: Bool { gallery.rotation % 180 != 0 }
    private var zoom: CGFloat { max(1, min(8, gallery.zoom * magnification)) }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let side = min(2048, max(512, ceil(max(size.width, size.height) * scale / 256) * 128))
            let target = gallery.zoom > 1.15 ? CGFloat(2048) : side
            ZStack {
                Color.black
                if let image = displayed?.id == item.id ? displayed?.image : Icons.cachedThumbnail(item, size: target) {
                    photo(image, area: size)
                } else if failure == item.id {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.badge.exclamationmark").font(.title)
                        Text(item.dataless ? "This photo is stored in the cloud" : "Preview unavailable")
                        Button("Open in Default App") { NSWorkspace.shared.open(item.url) }
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
                if gallery.controls {
                    VStack(spacing: 0) {
                        toolbar(size)
                        Spacer(minLength: 0)
                        if gallery.filmstrip { strip }
                        transport
                    }
                }
            }
            .frame(width: size.width, height: size.height).clipped()
            .onContinuousHover { phase in
                if case .active = phase { gallery.revealControls(mouse: true) }
            }
            .task(id: LoadKey(id: item.id, side: target)) { await load(target) }
            .task(id: NeighborsKey(id: item.id, side: side, count: gallery.entries.count, shuffled: gallery.shuffled)) {
                let current = item
                guard Preferences.shared.preloadPhotos, gallery.entries.count > 1 else { return }
                // Join the foreground request before speculative work. A
                // cached filmstrip icon is not a finished slideshow frame.
                _ = await Icons.thumbnail(current, size: side)
                guard !Task.isCancelled else { return }
                let nearby = gallery.neighbors()
                // Three 4K BGRA frames fit in the large image cache.
                await Icons.preheat(side >= 960 ? Array(nearby.prefix(2)) : nearby, size: side)
            }
            .onAppear { gallery.revealControls() }
        }
        .background(.black).foregroundStyle(.white).environment(\.colorScheme, .dark)
    }

    private struct LoadKey: Equatable {
        let id: String
        let side: CGFloat
    }
    private struct NeighborsKey: Equatable {
        let id: String
        let side: CGFloat
        let count: Int
        let shuffled: Bool
    }

    private func load(_ target: CGFloat) async {
        let current = item
        let image = await Icons.thumbnail(current, size: target)
        guard !Task.isCancelled, gallery.item.id == current.id else { return }
        if let image {
            displayed = (current.id, image)
            gallery.dimensions = Icons.originalSize(current)
        } else {
            failure = current.id
        }
        gallery.imageReady()
    }

    private func fit(_ dimensions: CGSize, in area: CGSize) -> CGSize {
        let ratio = min(area.width / dimensions.width, area.height / dimensions.height)
        return CGSize(width: dimensions.width * ratio, height: dimensions.height * ratio)
    }

    private func photo(_ image: NSImage, area: CGSize) -> some View {
        let original = sideways ? CGSize(width: image.size.height, height: image.size.width) : image.size
        let fitted = fit(original, in: area)
        let x = max(0, (fitted.width * zoom - area.width) / 2)
        let y = max(0, (fitted.height * zoom - area.height) / 2)
        let offset = gallery.offset
        return Image(nsImage: image).resizable().interpolation(.high)
            .frame(width: sideways ? fitted.height : fitted.width, height: sideways ? fitted.width : fitted.height)
            .rotationEffect(.degrees(Double(gallery.rotation))).scaleEffect(zoom)
            .offset(x: max(-x, min(x, offset.width + drag.width)), y: max(-y, min(y, offset.height + drag.height)))
            .frame(width: area.width, height: area.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6).updating($drag) { value, state, _ in
                    if zoom > 1 { state = value.translation }
                }.onEnded { value in
                    if zoom > 1 {
                        gallery.offset = CGSize(
                            width: max(-x, min(x, offset.width + value.translation.width)),
                            height: max(-y, min(y, offset.height + value.translation.height)))
                    } else if abs(value.translation.width) > 65 {
                        gallery.step(value.translation.width < 0 ? 1 : -1)
                    }
                }
            )
            .simultaneousGesture(
                MagnifyGesture().updating($magnification) { value, state, _ in
                    state = value.magnification
                }.onEnded { value in gallery.adjust(to: gallery.zoom * value.magnification) }
            )
            .onTapGesture(count: 2) { gallery.adjust(to: gallery.zoom == 1 ? 2 : 1) }
            .onTapGesture { gallery.toggleControls() }
    }

    private func toolbar(_ area: CGSize) -> some View {
        HStack(spacing: 9) {
            Spacer().frame(width: 69)
            Text(item.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            if let original = gallery.dimensions {
                Text("\(Int(original.width)) × \(Int(original.height))").foregroundStyle(.secondary)
                    .font(.system(size: 12)).monospacedDigit()
            }
            Text(fileSize(item.size)).font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Tool("rotate.right", "Rotate view", shortcut: "R") {
                gallery.rotation = (gallery.rotation + 90) % 360
                gallery.adjust(to: 1)
            }
            Tool("minus.magnifyingglass", "Zoom out", shortcut: "−") { gallery.adjust(to: gallery.zoom / 1.4) }
                .disabled(gallery.zoom <= 1)
            Button(gallery.zoom == 1 ? "Fit" : String(format: "%.1f×", gallery.zoom)) {
                gallery.adjust(to: 1)
            }.buttonStyle(.plain).frame(width: 38).toolHelp("Fit to window", shortcut: "0")
            Tool("plus.magnifyingglass", "Zoom in", shortcut: "+") { gallery.adjust(to: gallery.zoom * 1.4) }
                .disabled(gallery.zoom >= 8)
            Tool("arrow.up.left.and.arrow.down.right", "Full screen", shortcut: "F") { gallery.fullScreen() }
            Tool("xmark.circle.fill", "Close image viewer", shortcut: "Space", size: 18) { gallery.close() }
        }.padding(.horizontal, 15).frame(height: 50)
            .background(
                LinearGradient(
                    colors: [.black.opacity(0.75), .black.opacity(0.01)],
                    startPoint: .top, endPoint: .bottom))
    }

    private var transport: some View {
        HStack(spacing: 6) {
            Tool(
                "rectangle.grid.1x2", gallery.filmstrip ? "Hide filmstrip" : "Show filmstrip", shortcut: "T",
                active: gallery.filmstrip
            ) {
                gallery.filmstrip.toggle()
                gallery.revealControls()
            }
            Tool(
                "shuffle", gallery.shuffled ? "Stop shuffling" : "Shuffle images", shortcut: "S",
                active: gallery.shuffled
            ) {
                gallery.toggleShuffle()
                gallery.revealControls()
            }.disabled(gallery.entries.count < 2)
            Divider().frame(height: 16).padding(.horizontal, 4)
            Tool("chevron.left", "Previous image", shortcut: "←") { gallery.step(-1) }
            Tool(
                gallery.playing ? "pause.fill" : "play.fill", gallery.playing ? "Pause slideshow" : "Play slideshow",
                shortcut: "P",
                size: 16, width: 35
            ) { gallery.togglePlayback() }.disabled(gallery.entries.count < 2)
            Tool("chevron.right", "Next image", shortcut: "→") { gallery.step(1) }
            Text("\(gallery.index + 1) / \(gallery.entries.count)").font(.system(size: 12.5))
                .monospacedDigit().padding(.horizontal, 6)
            Divider().frame(height: 16).padding(.horizontal, 4)
            Menu {
                ForEach([1, 2, 3, 4, 5, 8, 10, 15, 30], id: \.self) { seconds in
                    Button {
                        gallery.interval = seconds
                    } label: {
                        let label = "\(seconds) " + (seconds == 1 ? "second" : "seconds")
                        if gallery.interval == seconds { Label(label, systemImage: "checkmark") } else { Text(label) }
                    }
                }
                Divider()
                Toggle("Loop", isOn: Binding(get: { gallery.loop }, set: { gallery.loop = $0 }))
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "timer")
                    Text("\(gallery.interval)s")
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }.frame(height: 26).font(.system(size: 13))
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().toolHelp(
                "Slideshow timing", detail: "Set the slide duration and looping")
        }
        .padding(.horizontal, 15).frame(height: 46)
        .navigationSurface(.black.opacity(0.77), radius: 30)
        .overlay(Capsule().stroke(.white.opacity(0.16))).padding(.bottom, 20)
        .onHover { if $0 { gallery.revealControls() } }
    }

    private var strip: some View {
        let start = max(0, min(gallery.entries.count - 9, gallery.index - 4))
        let end = min(start + 9, gallery.entries.count)
        return HStack(spacing: 6) {
            ForEach(start..<end, id: \.self) { i in
                let entry = gallery.entries[i]
                Button {
                    gallery.show(i)
                } label: {
                    FilmFrame(item: entry, active: i == gallery.index).id(entry.id)
                }.buttonStyle(.plain).help(entry.name)
            }
        }.padding(7).navigationSurface(.black.opacity(0.72), radius: 10)
            .padding(.bottom, 12)
    }
}

private struct FilmFrame: View {
    let item: Entry
    let active: Bool
    @State private var thumbnail: NSImage?
    var body: some View {
        ZStack {
            Color.white.opacity(0.08)
            if let image = thumbnail ?? Icons.cachedThumbnail(item, size: 74) {
                Image(nsImage: image).resizable().scaledToFill()
            }
        }.frame(width: 65, height: 44).clipShape(RoundedRectangle(cornerRadius: 5))
            .opacity(active ? 1 : 0.70)
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(.white, lineWidth: active ? 2 : 0))
            .task(id: item.id) { thumbnail = await Icons.thumbnail(item, size: 74) }
    }
}
