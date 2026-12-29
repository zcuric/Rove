import CRove
import Foundation

public struct Entry: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let isDirectory: Bool
    public let isLink: Bool
    public let isPackage: Bool
    public let dataless: Bool
    public let isHidden: Bool
    public let size: Int64
    public let modified: Date
    public let created: Date?
    public let accessed: Date?
    public let added: Date?
    public let owner: UInt32?
    public let permissions: UInt16?

    // Materialize URLs only for visible or acted-on items. The index hands us
    // decoded file-system strings so search and sort never need URL parsing.
    public var url: URL { URL(fileURLWithPath: id, isDirectory: isDirectory) }
    public var needsTotal: Bool { isDirectory || isPackage }
    public var fileExtension: String {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return "" }
        return String(name[name.index(after: dot)...])
    }

    public init(
        url: URL, isDirectory: Bool, isLink: Bool, size: Int64, modified: Date,
        created: Date? = nil, accessed: Date? = nil, added: Date? = nil, owner: UInt32? = nil,
        permissions: UInt16? = nil, isPackage: Bool = false, dataless: Bool = false, hidden: Bool = false
    ) {
        id = url.path
        name = url.lastPathComponent
        self.isDirectory = isDirectory
        self.isLink = isLink
        self.isPackage = isPackage
        self.dataless = dataless
        isHidden = hidden || name.utf8.first == 46
        self.size = size
        self.modified = modified
        self.created = created
        self.accessed = accessed
        self.added = added
        self.owner = owner
        self.permissions = permissions
    }

    init(path: String, metadata info: RoveMetadata) {
        id = path
        name = String(cString: info.name)
        isDirectory = info.directory
        isLink = info.link
        isPackage = info.package
        dataless = info.dataless
        isHidden = info.hidden
        size = info.size
        modified = Date(timeIntervalSince1970: info.modified)
        created = info.created == 0 ? nil : Date(timeIntervalSince1970: info.created)
        accessed = info.accessed == 0 ? nil : Date(timeIntervalSince1970: info.accessed)
        added = info.added == 0 ? nil : Date(timeIntervalSince1970: info.added)
        owner = info.owner == .max ? nil : info.owner
        permissions = info.permissions == .max ? nil : info.permissions
    }
}

public enum NameSort {
    public static func sorted(_ rows: [Entry], ascending: Bool, foldersFirst: Bool) -> [Entry] {
        guard rows.count > 1 else { return rows }
        var keys = [RoveNameRow]()
        keys.reserveCapacity(rows.count)
        var bytes = [UInt8]()
        bytes.reserveCapacity(rows.count * 24)
        for i in rows.indices {
            if i & 0x7ff == 0, Task.isCancelled { return rows }
            let name = rows[i].name
            guard i < UInt32.max, bytes.count <= UInt32.max else {
                return rows.sorted { a, b in
                    if foldersFirst && a.isDirectory != b.isDirectory { return a.isDirectory }
                    return a.name.localizedStandardCompare(b.name)
                        == (ascending ? .orderedAscending : .orderedDescending)
                }
            }
            var key = RoveNameRow()
            key.index = UInt32(i)
            key.name = UInt32(bytes.count)
            key.directory = rows[i].isDirectory
            keys.append(key)
            if name.utf8.contains(where: { $0 >= 128 }) {
                bytes.append(
                    contentsOf: name.folding(
                        options: [.diacriticInsensitive, .widthInsensitive, .caseInsensitive],
                        locale: nil
                    ).utf8)
            } else {
                bytes.append(contentsOf: name.utf8)
            }
            bytes.append(0)
        }
        rove_name_order(&keys, rows.count, bytes, ascending, foldersFirst)
        return keys.map { rows[Int($0.index)] }
    }
}
