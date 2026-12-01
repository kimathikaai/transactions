import Foundation

/// Name-uniqueness check for creating a category inline. Stricter than `addCategory`'s own
/// exact-match check: it trims whitespace and ignores case, so "rent" collides with "Rent".
enum CategoryNameCheck {
    /// The existing category or subcategory (any transaction type) already using `name`,
    /// or nil if the name is free. A blank name is not a conflict; callers reject it separately.
    static func conflict(for name: String, in categories: [Category]) -> Category? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return categories.first { $0.displayName.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    /// One-line explanation naming the conflict's owner: "Root › Leaf" for a leaf, "Root" for a root.
    static func conflictMessage(for conflict: Category, in categories: [Category]) -> String {
        let owner: String
        if let parentID = conflict.parent,
           let parent = categories.first(where: { $0.id == parentID }) {
            owner = "\(parent.displayName) › \(conflict.displayName)"
        } else {
            owner = conflict.displayName
        }
        return "'\(conflict.displayName)' is already used by \(owner)"
    }
}
