import Foundation

/// One category regex pattern as the Patterns tab's Rules table shows it.
/// `symbol` and `color` come from the root category, as in the Transactions list.
struct CategoryRuleRow: Identifiable, Equatable {
    /// Position in `CategoryLookup.rules` output (catalog order, no priority).
    /// Unique even if two leaves share a pattern.
    let id: Int
    let categoryName: String
    let subcategoryName: String
    /// The leaf (subcategory) whose `patterns` hold this pattern.
    let leafID: String
    let symbol: String
    let color: String
    /// The root's type — the only rows the pipeline tries this pattern on.
    let transactionType: TransactionType
    let pattern: String
}

/// Builds and filters the Rules table. Rows come straight from
/// `CategoryLookup.rules`, so they are exactly the rules `ImportPipeline` runs,
/// in catalog order (orphan leaves and pattern-less leaves excluded).
enum CategoryRuleList {

    static func rows(from categories: [Category]) -> [CategoryRuleRow] {
        let byID = Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return CategoryLookup.rules(from: categories).enumerated().map { index, rule in
            let root = byID[rule.category.rawValue]
            return CategoryRuleRow(
                id: index,
                categoryName: root?.displayName ?? rule.category.rawValue,
                subcategoryName: byID[rule.subcategory.rawValue]?.displayName ?? rule.subcategory.rawValue,
                leafID: rule.subcategory.rawValue,
                symbol: root?.symbol ?? "questionmark.circle.fill",
                color: root?.color ?? "",
                transactionType: rule.txType,
                pattern: rule.pattern
            )
        }
    }

    /// Plain-text search (never regex): whitespace-split terms, each of which must
    /// appear, ignoring case, in the category name, subcategory name, pattern, or
    /// transaction type ("Expense", "Income", "Transfer In", "Transfer Out").
    /// Same rule as the Transactions search. An empty search keeps every row.
    /// `onlyRuleIDs` (the conflicts-only filter) first narrows to those rule ids.
    static func filter(_ rows: [CategoryRuleRow], searchText: String, onlyRuleIDs: Set<Int>? = nil) -> [CategoryRuleRow] {
        let rows = onlyRuleIDs.map { ids in rows.filter { ids.contains($0.id) } } ?? rows
        let terms = searchText.split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return rows }
        return rows.filter { row in
            let fields = [row.categoryName, row.subcategoryName, row.pattern, row.transactionType.displayName]
            return terms.allSatisfy { term in fields.contains { $0.localizedCaseInsensitiveContains(term) } }
        }
    }
}
