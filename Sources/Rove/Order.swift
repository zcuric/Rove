import Foundation
import RoveCore

enum Order: String, CaseIterable, Codable {
    case relevance = "Relevance"
    case name = "Name"
    case modified = "Date modified"
    case kind = "Kind"
    case size = "Size"
    case created = "Date created"
    case added = "Date added"
    case accessed = "Last accessed"
    case ext = "Extension"
    case parent = "Where"
    case files = "Files inside"
    case owner = "Owner ID"
    case permissions = "Permissions"

    var usesTotals: Bool { self == .size || self == .files }
    var number: Bool { usesTotals || self == .owner || self == .permissions }
    var newestFirst: Bool {
        usesTotals || self == .modified || self == .created || self == .added || self == .accessed
    }

    /// Build expensive keys once per row. Unknown dates and unmeasured folders
    /// belong below known values in both directions. Preserve folder grouping.
    func sorted(_ rows: [Entry], ascending: Bool, foldersFirst: Bool, totals: [String: FolderSize] = [:]) -> [Entry] {
        guard self != .relevance, rows.count > 1 else { return rows }
        func compare<Key: Comparable>(_ key: (Entry) -> Key?) -> [Entry] {
            // Sort compact keys in place. The file records can contain several
            // strings and dates, so only fetch them for ties or final output.
            var keys: [(index: Int, folder: Bool, value: Key?)] = []
            keys.reserveCapacity(rows.count)
            for i in rows.indices {
                if i & 0x7ff == 0, Task.isCancelled { return rows }
                keys.append((i, foldersFirst && rows[i].isDirectory, key(rows[i])))
            }
            keys.sort { lhs, rhs in
                if lhs.folder != rhs.folder { return lhs.folder }
                switch (lhs.value, rhs.value) {
                case (let x?, let y?) where x != y: return ascending ? x < y : x > y
                case (nil, .some): return false
                case (.some, nil): return true
                default:
                    let a = rows[lhs.index]
                    let b = rows[rhs.index]
                    return a.name == b.name ? a.id < b.id : a.name < b.name
                }
            }
            if Task.isCancelled { return rows }
            return keys.map { rows[$0.index] }
        }
        switch self {
        case .relevance: return rows
        case .name: return NameSort.sorted(rows, ascending: ascending, foldersFirst: foldersFirst)
        case .size: return compare { $0.needsTotal ? totals[$0.id]?.bytes : $0.size }
        case .files: return compare { totals[$0.id]?.files }
        case .modified: return compare { $0.modified.timeIntervalSinceReferenceDate }
        case .created: return compare { $0.created?.timeIntervalSinceReferenceDate }
        case .accessed: return compare { $0.accessed?.timeIntervalSinceReferenceDate }
        case .added: return compare { $0.added?.timeIntervalSinceReferenceDate }
        case .owner: return compare { $0.owner }
        case .permissions: return compare { $0.permissions }
        case .kind: return compare { $0.kind }
        case .ext: return compare { $0.isDirectory ? nil : $0.fileExtension.lowercased() }
        case .parent:
            return compare { item -> Substring? in
                guard let separator = item.id.lastIndex(of: "/") else { return nil }
                return item.id[..<separator]
            }
        }
    }

    static let standard: [Order] = [.name, .modified, .kind, .size]
    static let columns = allCases.filter { $0 != .relevance }

    var suggestedWidth: CGFloat {
        switch self {
        case .name: 245
        case .parent: 240
        case .modified, .created, .added, .accessed: 176
        case .size: 102
        case .owner, .ext: 86
        default: 114
        }
    }
}

/// A broad or protected root needs an explicit request. Match the root
/// itself so ordinary subfolders remain automatic once the user opens it.
enum SizePolicy {
    private static let manual: Set<String> = [
        home.path, home.path + "/Library", home.path + "/Desktop", home.path + "/Documents",
        home.path + "/Downloads", home.path + "/.Trash", "/", "/Users", "/Volumes", "/System", "/Library",
        "/private", "/dev", "/Network", "/cores", "/System/Volumes",
    ]
    static func automatic(_ path: String) -> Bool {
        if manual.contains(path) { return false }
        if path.hasPrefix("/Volumes/") {
            return path.dropFirst(9).contains("/")
        }
        if path.hasPrefix("/System/Volumes/") {
            // APFS also exposes writable locations through the Data volume.
            // Apply the same rules there as at their usual paths.
            let volume = path.dropFirst("/System/Volumes/".count)
            guard let slash = volume.firstIndex(of: "/") else { return false }
            if volume[..<slash] == "Data" {
                return automatic(String(volume[slash...]))
            }
        }
        return true
    }
}
