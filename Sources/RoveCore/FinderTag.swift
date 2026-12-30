import Foundation

/// Keep display spelling separate from the key used for matching and search.
public enum FinderTag {
    public static func key(_ name: String) -> String {
        name.folding(options: .caseInsensitive, locale: nil)
    }

    public static func matches(_ lhs: String, _ rhs: String) -> Bool {
        key(lhs) == key(rhs)
    }

    /// Existing names can still be searched and removed, including a literal *.
    public static func isValid(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed != "*" && name.utf8.count <= 255
            && !name.utf8.contains(0) && !name.contains(where: \.isNewline)
    }

    /// Quote the entire value. Only the unquoted tag:* means “any tag”.
    public static func query(_ name: String) -> String {
        "tag:" + SearchSyntax.quoted(name)
    }
}
