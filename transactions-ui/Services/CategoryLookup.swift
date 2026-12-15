import Foundation

/// Pure lookup helpers over a `[Category]` catalog. Stateless; every call
/// takes the catalog explicitly. Callers with hot loops should cache the
/// result of `byID` and pass it in where a helper accepts a byID map.
enum CategoryLookup {

    static func byID(_ categories: [Category]) -> [String: Category] {
        Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
    }

    static func children(of parentID: String, in categories: [Category]) -> [Category] {
        categories.filter { $0.parent == parentID }
    }

    static func root(of leaf: Category, in byID: [String: Category]) -> Category? {
        guard let parentID = leaf.parent else { return leaf }
        return byID[parentID]
    }

    static func firstRoot(ofType type: TransactionType, in categories: [Category]) -> Category? {
        categories.first { $0.parent == nil && $0.transactionType == type }
    }

    /// Enforce the type↔category coupling. A transfer type snaps to its matching
    /// transfer root, keeping the subcategory only if it is a leaf of that root;
    /// an expense/income type drops any
    /// category of a different type (transfer, or expense-on-income and vice versa)
    /// to None. Matching categories pass through unchanged. Single source of truth
    /// reused by the transaction modal's Type picker and `AppViewModel.saveEdit`.
    static func coerceCategory(
        for type: TransactionType,
        category: CategoryID?,
        subcategory: SubcategoryID?,
        in categories: [Category]
    ) -> (category: CategoryID?, subcategory: SubcategoryID?) {
        switch type {
        case .transfer_in, .transfer_out:
            guard let root = firstRoot(ofType: type, in: categories) else { return (nil, nil) }
            let keptLeaf = subcategory.flatMap { byID(categories)[$0.rawValue] }?.parent == root.id
            return (CategoryID(rawValue: root.id), keptLeaf ? subcategory : nil)
        case .expense, .income:
            if let category,
               let resolved = byID(categories)[category.rawValue],
               resolved.transactionType != type {
                return (nil, nil)
            }
            return (category, subcategory)
        }
    }

    /// The category to carry into a Type change: the selection coerced to the new
    /// type, except that returning to the parsed type with a selection that doesn't
    /// fit it restores the rules' pick. Without that, Transfer Out → Expense →
    /// Transfer Out would pin the bare transfer root over the rules' subcategory.
    static func categoryForTypeChange(
        to type: TransactionType,
        selected: (category: CategoryID?, subcategory: SubcategoryID?),
        parsedType: TransactionType,
        rulesPick: (category: CategoryID?, subcategory: SubcategoryID?),
        in categories: [Category]
    ) -> (category: CategoryID?, subcategory: SubcategoryID?) {
        let coerced = coerceCategory(for: type, category: selected.category,
                                     subcategory: selected.subcategory, in: categories)
        let fits = coerced.category == selected.category && coerced.subcategory == selected.subcategory
        return type == parsedType && !fits ? rulesPick : coerced
    }

    /// Flattens every leaf's `patterns` into the shape ImportPipeline consumes,
    /// in the order it tries them: transfer patterns first, then the rest, each
    /// group in catalog order. Roots contribute nothing. Orphan leaves (parent
    /// missing from the catalog) are silently skipped — they surface in the
    /// debug panel as a structural violation.
    static func rules(from categories: [Category])
    -> [(txType: TransactionType, category: CategoryID, subcategory: SubcategoryID, pattern: String)] {
        let byIDMap = byID(categories)
        var out: [(TransactionType, CategoryID, SubcategoryID, String)] = []
        out.reserveCapacity(categories.reduce(0) { $0 + $1.patterns.count })
        for leaf in categories {
            guard let parentID = leaf.parent, let parent = byIDMap[parentID] else { continue }
            let catID = CategoryID(rawValue: parent.id)
            let subID = SubcategoryID(rawValue: leaf.id)
            for pattern in leaf.patterns {
                out.append((parent.transactionType, catID, subID, pattern))
            }
        }
        let isTransfer = { (type: TransactionType) in type == .transfer_in || type == .transfer_out }
        let ordered = out.filter { isTransfer($0.0) } + out.filter { !isTransfer($0.0) }
        return ordered.map { (txType: $0.0, category: $0.1, subcategory: $0.2, pattern: $0.3) }
    }
}
