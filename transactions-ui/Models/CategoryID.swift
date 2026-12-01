import Foundation

struct CategoryID: Hashable, Codable, Sendable, RawRepresentable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// Synthetic sentinel for transactions with no category.
    /// Never stored in `categories.json`; used as a chart key and filter value.
    static let uncategorized = CategoryID(rawValue: "__uncategorized__")
}

struct SubcategoryID: Hashable, Codable, Sendable, RawRepresentable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// Synthetic sentinel for rows in a category with no subcategory.
    /// Never stored; used as a breakdown slice key and the page's subcategory filter value.
    /// (Not named `none`: on an optional, `== .none` would silently mean `nil`.)
    static let unassigned = SubcategoryID(rawValue: "__unassigned__")

    /// Whether a row with `subcategory` passes this filter value. `.unassigned` keeps rows
    /// with no subcategory; any other id keeps only that subcategory.
    func matches(_ subcategory: SubcategoryID?) -> Bool {
        self == .unassigned ? subcategory == nil : subcategory == self
    }
}
