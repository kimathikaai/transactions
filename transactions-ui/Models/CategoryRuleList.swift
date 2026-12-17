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

    /// A row part's tooltip: a flagged rule's flag (why it has a red border)
    /// replaces every inner tooltip, since on macOS the innermost one wins.
    static func tooltip(_ text: String, flag: String?) -> String {
        flag ?? text
    }

    /// Plain-text search (never regex): whitespace-split terms, each of which must
    /// appear, ignoring case, in the category name, subcategory name, pattern, or
    /// transaction type ("Expense", "Income", "Transfer In", "Transfer Out").
    /// Same rule as the Transactions search. An empty search keeps every row.
    /// `onlyRuleIDs` (the conflicts-only filter) first narrows to those rule ids.
    /// The `pinned` row (the rule open in the inline editor) is always kept, in
    /// its catalog position.
    static func filter(_ rows: [CategoryRuleRow], searchText: String, onlyRuleIDs: Set<Int>? = nil,
                       pinned: Int? = nil) -> [CategoryRuleRow] {
        let terms = searchText.split(whereSeparator: \.isWhitespace)
        return rows.filter { row in
            if row.id == pinned { return true }
            if let onlyRuleIDs, !onlyRuleIDs.contains(row.id) { return false }
            let fields = [row.categoryName, row.subcategoryName, row.pattern, row.transactionType.displayName]
            return terms.allSatisfy { term in fields.contains { $0.localizedCaseInsensitiveContains(term) } }
        }
    }
}
