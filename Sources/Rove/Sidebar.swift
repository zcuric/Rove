import SwiftUI

struct Place: Identifiable {
    var id: String { url.path }
    let url: URL
    let name: String
    let symbol: String
}

let favorites: [Place] = [
    Place(url: home, name: "Home", symbol: "house"),
    Place(url: home.appendingPathComponent("Desktop", isDirectory: true), name: "Desktop", symbol: "desktopcomputer"),
    Place(url: home.appendingPathComponent("Documents", isDirectory: true), name: "Documents", symbol: "doc.text"),
    Place(
        url: home.appendingPathComponent("Downloads", isDirectory: true), name: "Downloads", symbol: "arrow.down.circle"
    ),
    Place(url: .folder("/Applications"), name: "Applications", symbol: "square.grid.2x2"),
    Place(url: home.appendingPathComponent("Pictures", isDirectory: true), name: "Pictures", symbol: "photo"),
    Place(url: home.appendingPathComponent("Music", isDirectory: true), name: "Music", symbol: "music.quarternote.3"),
    Place(url: home.appendingPathComponent("Movies", isDirectory: true), name: "Movies", symbol: "film"),
    Place(url: home.appendingPathComponent("Library", isDirectory: true), name: "Library", symbol: "books.vertical"),
    Place(url: .folder("/System/Applications/Utilities"), name: "Utilities", symbol: "wrench.and.screwdriver"),
    Place(url: .folder("/Users"), name: "Users", symbol: "person.2"),
    Place(url: .folder("/Volumes"), name: "Volumes", symbol: "externaldrive"),
]

struct Sidebar: View {
    let w: Workspace
    @State private var volumes = [Place]()
    @State private var space: (total: Int64, free: Int64)?
    private var pane: Pane { w.pane }
    @Environment(\.roveGlass) private var glass
    private var prefs: Preferences { w.preferences }
    private var history: [String] {
        Array(w.recent.lazy.filter { $0 != pane.root.path }.prefix(prefs.recentCount))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Tool("sidebar.left", "Hide sidebar   " + Action.sidebar.hint, size: 15) { w.sidebar = false }
            }.padding(.horizontal, 12).frame(height: glass ? 44 : 50)
            if prefs.showTabBar && w.verticalTabs && prefs.verticalPosition == .top { tabDock }
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        if favorites.contains(where: { !prefs.hiddenPlaces.contains($0.name) }) {
                            heading("Favorites")
                            if expanded("Favorites") {
                                ForEach(favorites.filter { !prefs.hiddenPlaces.contains($0.name) }) { place in
                                    location(place, favorite: true)
                                }
                            }
                        }
                        pinned.padding(.top, 10)
                        if !tabsInLocations { recentSection }
                        heading("Locations").padding(.top, 10)
                        if tabsInLocations { tabs.padding(.leading, 7).padding(.bottom, 3) }
                        if expanded("Locations") {
                            location(Place(url: rootDisk, name: driveName, symbol: "internaldrive"))
                            ForEach(volumes) { location($0) }
                            location(
                                Place(
                                    url: home.appendingPathComponent(".Trash", isDirectory: true),
                                    name: "Trash", symbol: "trash"))
                        }
                        if tabsInLocations { recentSection }
                        if prefs.showTags {
                            VStack(alignment: .leading, spacing: 1) {
                                TagSection(w: w, title: heading("Tags"), expanded: expanded("Tags"))
                            }.padding(.top, 10)
                        }
                    }.padding(.horizontal, glass ? 8 : 10).padding(.bottom, 12)
                }.scrollIndicators(.automatic).task(id: tabsInLocations ? w.currentID : nil) {
                    if tabsInLocations {
                        await Task.yield()
                        if !Task.isCancelled { reader.scrollTo(w.page.id) }
                    }
                }
            }
            if prefs.showTabBar && w.verticalTabs && prefs.verticalPosition == .bottom { tabDock }
            if prefs.showStorage, let space, space.total > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "internaldrive").font(.system(size: 13))
                        Text(driveName).font(.system(size: 12, weight: .medium))
                        Spacer()
                    }
                    GeometryReader { geo in
                        Capsule().fill(.primary.opacity(0.1))
                            .overlay(alignment: .leading) {
                                Capsule().fill(Color.tint).frame(
                                    width: geo.size.width
                                        * min(1, max(0, 1 - CGFloat(space.free) / CGFloat(space.total))))
                            }
                    }.frame(height: 4)
                    Text("\(fileSize(space.free)) free of \(fileSize(space.total))")
                        .font(.system(size: 11.5)).foregroundStyle(Color.muted).lineLimit(1)
                }.padding(.horizontal, 20).padding(.vertical, 17)
            }
            Rule()
            HStack(spacing: 2) {
                Button {
                    w.present(.command)
                } label: {
                    HStack(spacing: 6) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 5) {
                                Image(systemName: "command")
                                Text("Commands")
                            }
                            Text("Commands")
                        }.font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Spacer(minLength: 0)
                        KeyCap("⌘K")
                    }.padding(.horizontal, 7).frame(height: 32)
                }.buttonStyle(Press())
                Tool("gearshape", "Settings   ⌘,", size: 14, width: 26) { w.showSettings() }
            }.padding(.horizontal, 8).frame(height: 45)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            w.volumeRevision &+= 1
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
            w.volumeRevision &+= 1
        }
        .task(id: w.volumeRevision) {
            let result = await Task.detached(priority: .utility) { Self.mountedPlaces() }.value
            guard !Task.isCancelled else { return }
            space = result.0
            volumes = result.1
        }
    }

    nonisolated static func mountedPlaces() -> ((Int64, Int64)?, [Place]) {
        let resource = try? home.resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ])
        var capacity: (Int64, Int64)?
        if let n = resource?.volumeTotalCapacity, let f = resource?.volumeAvailableCapacityForImportantUsage {
            capacity = (Int64(n), f)
        }
        let mounted =
            FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes)
            ?? []
        var places = mounted.filter { $0.path.hasPrefix("/Volumes/") }.map {
            Place(url: $0, name: $0.displayName, symbol: "externaldrive")
        }
        let cloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        if cloud.directory { places.insert(Place(url: cloud, name: "iCloud Drive", symbol: "icloud"), at: 0) }
        return (capacity, places)
    }

    private func expanded(_ section: String) -> Bool { !prefs.collapsed.contains(section) }
    private func heading(_ name: String) -> some View {
        Button {
            if expanded(name) { prefs.collapsed.insert(name) } else { prefs.collapsed.remove(name) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: expanded(name) ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .bold)).frame(width: 11)
                Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }.foregroundStyle(Color.muted).padding(.leading, 6).frame(height: 27)
        }.buttonStyle(Press())
            .contextMenu {
                Button(expanded(name) ? "Collapse" : "Expand") {
                    if expanded(name) { prefs.collapsed.insert(name) } else { prefs.collapsed.remove(name) }
                }
                if name == "Tags" { Button("Hide Tags") { prefs.showTags = false } }
                if name == "Recent Folders" { Button("Clear Recent Folders") { w.recent = [] } }
                Menu("Vertical Tabs") {
                    Button(w.label(.verticalTabs)) { w.perform(.verticalTabs) }
                    Divider()
                    ForEach(VerticalPosition.allCases, id: \.self) { position in
                        Button(position.rawValue) {
                            w.verticalTabs = true
                            prefs.verticalPosition = position
                        }
                    }
                }
                Button("Sidebar Settings…") { w.showSettings(.sidebar) }
            }
    }

    private var tabsInLocations: Bool { prefs.showTabBar && w.verticalTabs && prefs.verticalPosition == .locations }
    @ViewBuilder private var recentSection: some View {
        if prefs.rememberRecent && prefs.showRecent && !history.isEmpty { recent.padding(.top, 10) }
    }
    private var tabDock: some View {
        VStack(spacing: 0) {
            if prefs.verticalPosition == .bottom { Rule() }
            ScrollViewReader { reader in
                ScrollView {
                    tabs.padding(.horizontal, 8)
                }.scrollIndicators(.automatic)
                    .frame(height: 29 + (expanded("Tabs") ? min(CGFloat(w.tabs.count) * 33, 146) : 0))
                    .onChange(of: w.currentID, initial: true) { _, id in if let id { reader.scrollTo(id) } }
            }
            if prefs.verticalPosition == .top { Rule().padding(.horizontal, 12).padding(.vertical, 6) }
        }
    }

    private var tabs: some View {
        VStack(spacing: 1) {
            HStack(spacing: 4) {
                heading("Tabs")
                Tool("rectangle.topthird.inset.filled", "Use horizontal tabs", size: 12, width: 23) {
                    w.verticalTabs = false
                }
                Tool("plus", "New tab   ⌘T", size: 12, width: 23) {
                    prefs.collapsed.remove("Tabs")
                    w.newTab()
                }
            }.padding(.trailing, 4)
            if expanded("Tabs") {
                ForEach(w.tabs) { tab in TabChip(w: w, tab: tab).id(tab.id) }
            }
        }
    }

    private var pinned: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 0) {
                heading("Pinned")
                Tool("plus", "Pin current folder", size: 12, width: 24) {
                    if !w.pinned(pane.root) { w.togglePin(pane.root) } else { w.flash("Already pinned") }
                    prefs.collapsed.remove("Pinned")
                }
            }.padding(.trailing, 4)
            if expanded("Pinned") {
                if w.pins.isEmpty {
                    Text("Pin a folder with " + Action.pin.hint).font(.system(size: 12))
                        .foregroundStyle(Color.muted).padding(.leading, 11).frame(height: 28)
                }
                ForEach(w.pins) { pin in
                    let searching = pin.flat || !pin.query.isEmpty
                    let active =
                        pane.root.path == pin.path && pane.query == pin.query && pane.flat == pin.flat
                        && (!searching || pane.recursive == pin.recursive)
                    row(pin.title, searching ? "magnifyingglass" : "folder", active: active, url: pin.url) {
                        if NSEvent.modifierFlags.contains(.command) { w.newTab(pin.url) }
                        w.pane.go(pin.url, query: pin.query, recursive: pin.recursive, flat: pin.flat)
                    }.contextMenu {
                        Button("Open in New Tab") {
                            w.newTab(pin.url)
                            if searching {
                                w.pane.go(pin.url, query: pin.query, recursive: pin.recursive, flat: pin.flat)
                            }
                        }
                        Button("Open in Other Pane") {
                            w.split(pin.url)
                            if searching {
                                w.pane.go(pin.url, query: pin.query, recursive: pin.recursive, flat: pin.flat)
                            }
                        }
                        if !searching { FolderTransfers(w: w, folder: pin.url) }
                        Button("Copy Path") { w.copyPaths([pin.url]) }
                        Button("Remove from Sidebar") { w.pins.removeAll { $0.id == pin.id } }
                    }
                }
            }
        }.dropDestination(for: URL.self) { urls, _ in
            let folders = urls.filter { $0.isFileURL && $0.directory }
            for url in folders where !w.pinned(url) { w.togglePin(url) }
            if !folders.isEmpty { prefs.collapsed.remove("Pinned") }
            return !folders.isEmpty
        }
    }
    private var recent: some View {
        VStack(alignment: .leading, spacing: 1) {
            heading("Recent Folders")
            if expanded("Recent Folders") {
                let entries = history.map(URL.folder)
                let groups = Dictionary(grouping: entries, by: { $0.displayName.lowercased() })
                ForEach(entries, id: \.path) { url in
                    let ambiguous = (groups[url.displayName.lowercased()]?.count ?? 0) > 1
                    location(
                        Place(url: url, name: url.displayName, symbol: "clock"), recent: true,
                        detail: ambiguous ? url.deletingLastPathComponent().compactPath : nil)
                }
            }
        }
    }
    private func location(_ place: Place, favorite: Bool = false, recent: Bool = false, detail: String? = nil)
        -> some View
    {
        row(
            place.name, place.symbol, active: pane.root.path == place.url.path && !pane.searching, url: place.url,
            detail: detail
        ) {
            if NSEvent.modifierFlags.contains(.command) {
                w.newTab(place.url)
            } else if NSEvent.modifierFlags.contains(.option) {
                w.split(place.url)
            } else {
                pane.go(place.url)
            }
        }.contextMenu {
            Button("Open in New Tab") { w.newTab(place.url) }
            Button("Open in New Window") { w.newWindow(place.url) }
            Button("Open in Other Pane") { w.split(place.url) }
            if place.symbol != "trash" { FolderTransfers(w: w, folder: place.url) }
            Button("Copy Path") { w.copyPaths([place.url]) }
            Button(w.pinned(place.url) ? "Unpin Folder" : "Pin Folder") { w.togglePin(place.url) }
            if place.symbol == "externaldrive" { Button("Eject…") { w.eject(place.url) } }
            if favorite { Button("Hide in Sidebar") { prefs.hiddenPlaces.insert(place.name) } }
            if recent {
                Divider()
                Button("Remove from Recent Folders") { w.recent.removeAll { $0 == place.url.path } }
                Button("Clear Recent Folders") { w.recent = [] }
            }
        }
    }
    private func row(
        _ name: String, _ symbol: String, active: Bool, url: URL, detail: String? = nil, action: @escaping () -> Void
    )
        -> some View
    {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(active ? Color.tint : Color.ink.opacity(0.76)).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.system(size: 13.5, weight: active ? .semibold : .regular)).lineLimit(1)
                        .foregroundStyle(active ? Color.tint : Color.ink)
                    if let detail {
                        Text(detail).font(.system(size: 11)).lineLimit(1).truncationMode(.head)
                            .foregroundStyle(Color.muted)
                    }
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 10).frame(height: detail == nil ? 31 : 42)
        }.buttonStyle(Press(active: active, radius: 7)).help(url.compactPath)
    }
}
