import Darwin
import Foundation

public enum FileAction: Sendable {
    case newFolder(URL, String)
    case newFile(URL, String)
    case group([URL], URL, String)
    case rename([(URL, String)])
    case copy([URL], URL)
    case move([URL], URL)
    case duplicate([URL])
    case tags([URL], adding: [String], removing: [String])
    case aliases([URL], into: URL? = nil)
    case compress([URL], URL)
    case trash([URL])

    fileprivate var title: String {
        switch self {
        case .newFolder: "New Folder"
        case .newFile: "New File"
        case .group: "New Folder with Selection"
        case .rename: "Rename"
        case .copy: "Copy"
        case .move: "Move"
        case .duplicate: "Duplicate"
        case .tags: "Edit Tags"
        case .aliases: "Make Alias"
        case .compress: "Compress"
        case .trash: "Move to Trash"
        }
    }
}

/// Logical names before and after a committed transfer. A swap must be
/// applied once to each reference, without exposing intermediate staging files.
public struct FileRelocations: Sendable {
    private var destinations = [String: String]()
    public var isEmpty: Bool { destinations.isEmpty }

    fileprivate init() {}
    fileprivate init(_ pairs: [(URL, URL)]) {
        destinations.reserveCapacity(pairs.count)
        for (old, new) in pairs { destinations[old.path] = new.path }
    }

    fileprivate var reversed: Self {
        var result = Self()
        result.destinations.reserveCapacity(destinations.count)
        for (old, new) in destinations { result.destinations[new] = old }
        return result
    }

    /// Walk the reference's parent components. Work scales with path depth,
    /// independent of how many other files the user renamed in this batch.
    public func replacement(for path: String) -> String? {
        guard !isEmpty else { return nil }
        if let direct = destinations[path] { return direct }
        var prefix = path[...]
        while let end = prefix.lastIndex(of: "/"), end != path.startIndex {
            prefix = prefix[..<end]
            if let folder = destinations[String(prefix)] { return folder + path[end...] }
        }
        return nil
    }

    public func updated(_ url: URL) -> URL {
        guard let path = replacement(for: url.path) else { return url }
        return URL(fileURLWithPath: path, isDirectory: url.hasDirectoryPath)
    }
}

private struct OperationError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }

    static func conflict(_ url: URL) -> Self {
        Self(
            "“\(url.lastPathComponent)” already exists in “\(url.deletingLastPathComponent().lastPathComponent)”. Choose a different name."
        )
    }

    static func changed(_ url: URL) -> Self {
        Self("“\(url.lastPathComponent)” has changed since the operation. It was left in place.")
    }

    static func system(_ code: Int32, _ url: URL) -> Self {
        if code == EEXIST || code == ENOTEMPTY { return .conflict(url) }
        return Self("“\(url.lastPathComponent)” — \(String(cString: strerror(code))).")
    }
}

private func checkedURL(_ url: URL) throws -> URL {
    guard url.isFileURL, !url.path.contains("\0") else {
        throw OperationError("Choose a local file or folder.")
    }
    // Never let a trailing slash cause lstat to follow a symbolic link.
    return URL(fileURLWithPath: url.path, isDirectory: false)
}

private func child(_ parent: URL, _ name: String) throws -> URL {
    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        name != ".", name != "..", !name.contains("/"), !name.contains("\0")
    else {
        throw OperationError("Enter a nonempty name without “/”. “.” and “..” are reserved.")
    }
    return try checkedURL(parent).appendingPathComponent(name, isDirectory: false)
}

private struct Identity: Hashable {
    let device: dev_t
    let inode: ino_t
}

private struct Version: Hashable {
    let id: Identity
    let mode: mode_t
    let size: off_t
    let seconds: Int
    let nanos: Int
    var folder: Bool { mode & S_IFMT == S_IFDIR }

    static func read(_ url: URL, missingOK: Bool = false) throws -> Version? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            let code = errno
            if code == ENOENT && missingOK { return nil }
            throw OperationError.system(code, url)
        }
        return Version(
            id: Identity(device: info.st_dev, inode: info.st_ino), mode: info.st_mode,
            size: info.st_size, seconds: info.st_mtimespec.tv_sec, nanos: info.st_mtimespec.tv_nsec)
    }

    static func required(_ url: URL) throws -> Version {
        guard let version = try read(url) else { throw OperationError.changed(url) }
        return version
    }

    // Only copies need a deep guard. Moving an existing folder never walks its tree.
    static func treeStamp(_ root: URL, cancellable: Bool = false) throws -> Int {
        var hash = Hasher()
        var pending = [root]
        while let current = pending.popLast() {
            if cancellable { try Task.checkCancellation() }
            let version = try required(current)
            // The folder may travel through Trash during undo and redo. Hash
            // relative structure and identity so a root rename is harmless.
            hash.combine(version)
            if version.folder {
                let names = try FileManager.default.contentsOfDirectory(atPath: current.path)
                hash.combine(names.count)
                for name in names.sorted() {
                    hash.combine(name)
                    pending.append(current.appendingPathComponent(name, isDirectory: false))
                }
            }
        }
        return hash.finalize()
    }
}

private struct Selection {
    let items: [URL]
    let folders: Set<Identity>

    init(_ urls: [URL]) throws {
        guard !urls.isEmpty else { throw OperationError("Select at least one item.") }
        items = try urls.map(checkedURL)
        var directories: Set<Identity> = []
        var paths: Set<String> = []
        for url in items {
            guard url.path != "/", ![".", ".."].contains(url.lastPathComponent),
                paths.insert(url.path).inserted
            else {
                throw OperationError("Choose distinct files or folders below the volume root.")
            }
            let version = try Version.required(url)
            if version.folder { directories.insert(version.id) }
        }
        folders = directories
        if !folders.isEmpty {
            for parent in Set(items.map({ $0.deletingLastPathComponent() })) {
                try excludeDescendant(parent)
            }
        }
    }

    func excludeDescendant(_ directory: URL) throws {
        guard !folders.isEmpty else { return }
        var ancestor = directory.resolvingSymlinksInPath()
        while true {
            if folders.contains(try Version.required(ancestor).id) {
                throw OperationError(
                    "A folder can’t be transferred into itself or selected together with its contents.")
            }
            if ancestor.path == "/" { return }
            ancestor.deleteLastPathComponent()
        }
    }
}

private enum Inverse {
    case tags(URL, Identity, expected: [String], restore: [String])
    case move(URL, URL, Identity)
    case discard(URL, Identity, emptyOnly: Bool, tree: Int? = nil)
    case restore(URL, URL, Identity, emptyOnly: Bool, tree: Int?)
}

private struct GuardedItem {
    let version: Version
    let tree: Int?
    let emptyOnly: Bool

    func verify(_ url: URL) throws {
        let current = try Version.required(url)
        // New folders can acquire a different timestamp when their last child is undone.
        // Confirm emptiness at the moment of removal, after any grouped files move out.
        guard current.id == version.id,
            emptyOnly || current == version
        else { throw OperationError.changed(url) }
        if let tree, try Version.treeStamp(url) != tree { throw OperationError.changed(url) }
    }
}

private typealias TrashHandler = @Sendable (URL) throws -> URL

private struct Change {
    let trash: TrashHandler
    var relocations = FileRelocations()
    var inverse: [Inverse] = []
    var expected: [URL: GuardedItem] = [:]
    var original: [URL] = []
    private(set) var sizeChanges = FolderSizeChanges()

    // Keep only the inverse journal in Undo history. The size cache consumes
    // this batch once, and replay records the paths it actually modifies.
    mutating func finish(selecting items: [URL]) -> FileOperations.Outcome {
        defer { sizeChanges = FolderSizeChanges() }
        return .init(selection: items, relocations: relocations, sizeChanges: sizeChanges)
    }

    mutating func create(_ url: URL, directory: Bool) throws {
        if directory {
            guard mkdir(url.path, 0o777) == 0 else { throw OperationError.system(errno, url) }
        } else {
            let fd = Darwin.open(url.path, O_CREAT | O_EXCL | O_WRONLY, 0o666)
            guard fd >= 0 else { throw OperationError.system(errno, url) }
            Darwin.close(fd)
        }
        let version = try Version.required(url)
        inverse.append(.discard(url, version.id, emptyOnly: directory))
        expected[url] = GuardedItem(version: version, tree: nil, emptyOnly: directory)
        sizeChanges.record(url, directory: directory)
    }

    mutating func sendToTrash(_ url: URL, emptyOnly: Bool = false, tree: Int? = nil) throws {
        let before = try Version.required(url)
        let destination = try checkedURL(trash(url))
        let after = (try? Version.required(destination)) ?? before
        inverse.append(.restore(destination, url, after.id, emptyOnly: emptyOnly, tree: tree))
        expected[destination] = GuardedItem(version: after, tree: tree, emptyOnly: false)
        sizeChanges.record(url, directory: before.folder)
        sizeChanges.record(destination, directory: after.folder)
    }

    mutating func relocate(_ source: URL, _ destination: URL, transfer: TransferMeter? = nil) throws {
        let before = try Version.required(source)
        // RENAME_EXCL closes the race between checking a name and publishing the file.
        guard renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            guard code == EXDEV, let transfer else { throw OperationError.system(code, destination) }
            let stamp = try Version.treeStamp(source, cancellable: true)
            try copy(source, destination, transfer)
            guard try Version.treeStamp(source, cancellable: true) == stamp else {
                throw OperationError.changed(source)
            }
            try Task.checkCancellation()
            try sendToTrash(source)
            return
        }
        inverse.append(.move(destination, source, before.id))
        expected[source] = nil
        expected[destination] = GuardedItem(version: before, tree: nil, emptyOnly: false)
        sizeChanges.record(source, directory: before.folder)
        sizeChanges.record(destination, directory: before.folder)
    }

    mutating func copy(_ source: URL, _ destination: URL, _ transfer: TransferMeter) throws {
        let version = try Version.required(source)
        try publish(destination) { stage in
            try transfer.copy(source, to: stage, directory: version.folder)
        }
    }

    /// Keep incomplete files out of the visible destination. The final exclusive
    /// rename prevents a concurrent operation from clobbering an existing file.
    private mutating func publish(_ destination: URL, write: (URL) throws -> Void) throws {
        let staging = Self.temporarySibling(of: destination)
        let version: Version
        let tree: Int?
        do {
            try write(staging)
            version = try Version.required(staging)
            tree = version.folder ? try Version.treeStamp(staging, cancellable: true) : nil
            try Task.checkCancellation()
            guard renamex_np(staging.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
                throw OperationError.system(errno, destination)
            }
        } catch {
            if let partial = try? Version.required(staging) {
                inverse.append(.discard(staging, partial.id, emptyOnly: false))
            }
            throw error
        }
        inverse.append(.discard(destination, version.id, emptyOnly: false, tree: tree))
        expected[destination] = GuardedItem(version: version, tree: tree, emptyOnly: false)
        sizeChanges.record(destination, directory: version.folder)
    }

    private static func temporarySibling(of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(".rove-\(UUID().uuidString)", isDirectory: false)
    }

    private static func copyTarget(_ item: URL, in directory: URL, duplicate: Bool) throws -> URL {
        let base = try child(directory, item.lastPathComponent)
        if !duplicate, try Version.read(base, missingOK: true) == nil { return base }
        let ext = try Version.required(item).folder ? "" : item.pathExtension
        let stem = ext.isEmpty ? item.lastPathComponent : item.deletingPathExtension().lastPathComponent
        var count = 1
        while true {
            let suffix = count == 1 ? " copy" : " copy \(count)"
            let candidate = try child(directory, stem + suffix + (ext.isEmpty ? "" : "." + ext))
            if try Version.read(candidate, missingOK: true) == nil { return candidate }
            count += 1
        }
    }

    private static func readTags(_ url: URL) throws -> [String] {
        let fresh = URL(fileURLWithPath: url.path, isDirectory: false)
        return try fresh.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
    }

    private mutating func writeTags(_ tags: [String], to url: URL, version: Version, replacing old: [String]) throws {
        guard old != tags else { return }
        guard version.mode & S_IFMT != S_IFLNK else {
            throw OperationError("Select the original item before changing its tags.")
        }
        // The Swift URLResourceValues setter requires macOS 26. The original
        // NSURL resource API can also set Finder tags on Sonoma and Sequoia.
        try (url as NSURL).setResourceValue(tags, forKey: .tagNamesKey)
        inverse.append(.tags(url, version.id, expected: tags, restore: old))
        expected[url] = GuardedItem(version: try Version.required(url), tree: nil, emptyOnly: false)
        guard Set(try Self.readTags(url)) == Set(tags) else {
            throw OperationError("This volume couldn’t save those Finder tags.")
        }
    }

    private static func available(_ directory: URL, stem: String, suffix: String = "") throws -> URL {
        var index = 1
        while true {
            let name = stem + (index == 1 ? "" : " \(index)") + suffix
            let url = try child(directory, name)
            if try Version.read(url, missingOK: true) == nil { return url }
            index += 1
        }
    }

    /// BSD tar ships with macOS and supports ZIP. The NUL-delimited input list
    /// handles newlines, leading dashes and selections too large for argv.
    private static func archive(_ sources: [URL], relativeTo root: URL, staging: URL) throws {
        var list = Data()
        let prefix = root.path == "/" ? "/" : root.path + "/"
        for item in sources {
            guard item.path.hasPrefix(prefix) else { throw OperationError("Choose items in the current folder.") }
            let relative = item.path.dropFirst(prefix.count)
            guard !relative.isEmpty, !relative.split(separator: "/").contains("..") else {
                throw OperationError("Choose items in the current folder.")
            }
            list.append(contentsOf: ("./" + relative).utf8)
            list.append(0)
        }
        let manifest = FileManager.default.temporaryDirectory.appendingPathComponent("Rove-ZIP-\(UUID().uuidString)")
        try list.write(to: manifest, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: manifest) }
        let fd = Darwin.open(staging.path, O_CREAT | O_EXCL | O_WRONLY, 0o666)
        guard fd >= 0 else { throw OperationError.system(errno, staging) }
        let destination = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-c", "--format", "zip", "-f", "-", "--null", "-T", manifest.path]
        process.environment = ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"]
        process.currentDirectoryURL = root
        process.standardOutput = destination
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try destination.close()
        guard process.terminationStatus == 0 else {
            throw OperationError(
                "Couldn’t create the ZIP archive. Check available space and read access to all selected items.")
        }
    }

    mutating func apply(_ action: FileAction, transfer: TransferMeter) throws -> [URL] {
        switch action {
        case .newFile(let parent, let name), .newFolder(let parent, let name):
            let target = try child(parent, name)
            if case .newFolder = action {
                try create(target, directory: true)
            } else {
                try create(target, directory: false)
            }
            return [target]

        case .rename(let pairs):
            original = try Selection(pairs.map(\.0)).items
            let targets = try zip(original, pairs).map { try child($0.deletingLastPathComponent(), $1.1) }
            let changed = zip(original, targets).filter { !$0.path.utf8.elementsEqual($1.path.utf8) }
            guard Set(targets.map(\.path)).count == targets.count else {
                throw OperationError("Two selected items would have the same name.")
            }
            let sourceIDs = Set(try changed.map { try Version.required($0.0).id })
            var stage = false
            for (_, target) in changed {
                if let exists = try Version.read(target, missingOK: true) {
                    guard sourceIDs.contains(exists.id) else { throw OperationError.conflict(target) }
                    stage = true
                }
            }
            // Staging permits swaps, longer cycles and case-only renames on APFS.
            var pending: [(URL, URL)] = []
            for (source, target) in changed {
                let from = stage ? Self.temporarySibling(of: source) : source
                if stage { try relocate(source, from) }
                pending.append((from, target))
            }
            for (source, target) in pending { try relocate(source, target) }
            relocations = FileRelocations(changed)
            return targets

        case .move(let urls, let parent), .group(let urls, let parent, _):
            let selection = try Selection(urls)
            original = selection.items
            let parent = try checkedURL(parent)
            try selection.excludeDescendant(parent)
            let directory: URL
            if case .group(_, _, let name) = action {
                directory = try child(parent, name)
            } else {
                directory = parent
            }
            let targets = try original.map { try child(directory, $0.lastPathComponent) }
            guard Set(targets.map(\.path)).count == targets.count else {
                throw OperationError("Two selected items have the same name.")
            }
            let transfers = zip(original, targets).filter { $0.path != $1.path }
            if case .group = action {
                try create(directory, directory: true)
            } else {
                for (_, target) in transfers {
                    if try Version.read(target, missingOK: true) != nil { throw OperationError.conflict(target) }
                }
            }
            for (index, pair) in transfers.enumerated() {
                try transfer.begin(pair.0, index: index, count: transfers.count)
                try relocate(pair.0, pair.1, transfer: transfer)
            }
            relocations = FileRelocations(transfers)
            if case .group = action { return [directory] }
            return targets

        case .copy(let urls, _), .duplicate(let urls):
            let selection = try Selection(urls)
            original = selection.items
            let destination: URL?
            if case .copy(_, let parent) = action {
                let parent = try checkedURL(parent)
                try selection.excludeDescendant(parent)
                destination = parent
            } else {
                destination = nil
            }
            var results: [URL] = []
            for (index, source) in original.enumerated() {
                try transfer.begin(source, index: index, count: original.count)
                let target = try Self.copyTarget(
                    source, in: destination ?? source.deletingLastPathComponent(),
                    duplicate: destination == nil)
                try copy(source, target, transfer)
                results.append(target)
            }
            return results

        case .tags(let urls, let adding, let removing):
            original = try Selection(urls).items
            guard adding.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 255 && !$0.contains(where: \.isNewline) }) else {
                throw OperationError("Choose a shorter, single-line tag.")
            }
            for url in original {
                let before = try Version.required(url)
                let old = try Self.readTags(url)
                var next = old.filter { !removing.contains($0) }
                for name in adding where !next.contains(name) { next.append(name) }
                try writeTags(next, to: url, version: before, replacing: old)
            }
            return original

        case .aliases(let urls, let parent):
            let folder = try parent.map(checkedURL)
            original = try Selection(urls).items
            var targets = [URL]()
            for url in original {
                let target = try Self.available(
                    folder ?? url.deletingLastPathComponent(), stem: url.lastPathComponent + " alias")
                let data = try url.bookmarkData(
                    options: [.suitableForBookmarkFile], includingResourceValuesForKeys: nil,
                    relativeTo: nil)
                try publish(target) { try URL.writeBookmarkData(data, to: $0) }
                targets.append(target)
            }
            return targets

        case .compress(let urls, let parent):
            let selection = try Selection(urls)
            original = selection.items
            let directory = try checkedURL(parent)
            try selection.excludeDescendant(directory)
            let stem = original.count == 1 ? original[0].lastPathComponent : "Archive"
            let target = try Self.available(directory, stem: stem, suffix: ".zip")
            try publish(target) { try Self.archive(selection.items, relativeTo: directory, staging: $0) }
            return [target]

        case .trash(let urls):
            original = try Selection(urls).items
            for url in original { try sendToTrash(url) }
            return []
        }
    }

    mutating func replay(_ step: Inverse) throws {
        switch step {
        case .tags(let url, let id, let current, let previous):
            let version = try Version.required(url)
            guard version.id == id, Set(try Self.readTags(url)) == Set(current) else {
                throw OperationError.changed(url)
            }
            try writeTags(previous, to: url, version: version, replacing: current)
        case .move(let source, let destination, let id):
            guard try Version.required(source).id == id else { throw OperationError.changed(source) }
            try relocate(source, destination)
        case .restore(let source, let destination, let id, let emptyOnly, let tree):
            let version = try Version.required(source)
            guard version.id == id else { throw OperationError.changed(source) }
            try relocate(source, destination)
            // Redo must use the user's Trash API again, and must keep the
            // original protection for groups, empty folders and copied trees.
            inverse[inverse.count - 1] = .discard(destination, id, emptyOnly: emptyOnly, tree: tree)
            expected[destination] = GuardedItem(version: version, tree: tree, emptyOnly: emptyOnly)
        case .discard(let source, let id, let emptyOnly, let tree):
            guard try Version.required(source).id == id else { throw OperationError.changed(source) }
            if emptyOnly, try !FileManager.default.contentsOfDirectory(atPath: source.path).isEmpty {
                throw OperationError(
                    "“\(source.lastPathComponent)” contains additional items. Move them out before undoing.")
            }
            try sendToTrash(source, emptyOnly: emptyOnly, tree: tree)
        }
    }

    func rollback(after cause: Error) -> Error {
        var recovery = Change(trash: trash)
        var failures: [String] = []
        for step in inverse.reversed() {
            do {
                if case .discard(let source, _, _, _) = step { try expected[source]?.verify(source) }
                try recovery.replay(step)
            } catch { failures.append(error.localizedDescription) }
        }
        if failures.isEmpty { return cause }
        return OperationError(
            "\(cause.localizedDescription) Some changes could not be reversed. \(failures.joined(separator: " "))")
    }
}

/// Isolates blocking filesystem work from the UI and serializes changes across panes.
public actor FileOperations {
    public enum Command: Sendable {
        case apply(FileAction)
        case undo, redo
    }

    public struct Outcome: Sendable {
        public let selection: [URL]
        public let relocations: FileRelocations
        let sizeChanges: FolderSizeChanges
    }

    private let trash: TrashHandler
    private struct Step {
        let title: String
        let change: Change
        let selection: [URL]
    }
    private var history: [Step] = []
    private var future: [Step] = []
    public var undoTitle: String? { history.last?.title }
    public var redoTitle: String? { future.last?.title }

    public init() {
        trash = { url in
            var moved: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &moved)
            guard let moved else {
                throw OperationError(
                    "“\(url.lastPathComponent)” moved to Trash, but macOS did not report its location. Restore it from Trash."
                )
            }
            return moved as URL
        }
    }

    init(trash: @escaping @Sendable (URL) throws -> URL) { self.trash = trash }

    public func run(
        _ action: FileAction,
        progress: (@Sendable (TransferProgress) -> Void)? = nil
    ) throws -> [URL] {
        try execute(.apply(action), progress: progress).selection
    }

    public func undo() throws -> [URL] { try execute(.undo).selection }
    public func redo() throws -> [URL] { try execute(.redo).selection }

    public func execute(
        _ command: Command,
        progress: (@Sendable (TransferProgress) -> Void)? = nil
    ) throws -> Outcome {
        let action: FileAction
        switch command {
        case .apply(let requested): action = requested
        case .undo:
            guard let step = history.last else { throw OperationError("Nothing to undo.") }
            let (undone, result) = try reverse(step)
            future.append(undone)
            history.removeLast()
            return result
        case .redo:
            guard let step = future.last else { throw OperationError("Nothing to redo.") }
            let (redone, result) = try reverse(step)
            history.append(redone)
            future.removeLast()
            return result
        }
        var change = Change(trash: trash)
        do {
            try Task.checkCancellation()
            let selected = try change.apply(action, transfer: TransferMeter(progress))
            if action.isTransfer { try Task.checkCancellation() }
            let result = change.finish(selecting: selected)
            if !change.inverse.isEmpty {
                history.append(Step(title: action.title, change: change, selection: selected))
                future.removeAll()
                if history.count > 30 { history.removeFirst() }
            }
            return result
        } catch { throw change.rollback(after: error) }
    }

    /// Replay the guarded inverse, not the original command. If the copied
    /// source has changed, Redo still restores exactly what was copied.
    private func reverse(_ step: Step) throws -> (Step, Outcome) {
        let change = step.change
        for (url, guardItem) in change.expected { try guardItem.verify(url) }
        var reversal = Change(trash: trash)
        reversal.original = step.selection
        do {
            for item in change.inverse.reversed() { try reversal.replay(item) }
            reversal.relocations = change.relocations.reversed
            let result = reversal.finish(selecting: change.original)
            return (Step(title: step.title, change: reversal, selection: change.original), result)
        } catch { throw reversal.rollback(after: error) }
    }
}
