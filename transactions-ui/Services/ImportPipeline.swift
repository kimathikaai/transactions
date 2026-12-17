import Foundation

/// Stateless transaction builder. Turns parsed bank rows into value-typed
/// `Transaction` structs. Every launch, `AppViewModel` calls this once per
/// account with the parsed CSV rows; there is no persistence pass anymore.
///
/// - debit > 0 is money out: it tries Transfer Out, then Expense patterns.
///   Anything else is money in: Transfer In, then Income patterns.
/// - every pattern of the row's side is tried (case-insensitive). Same-side
///   patterns must be mutually exclusive, so order never matters: when the
///   matches all belong to one leaf, that leaf sets the type, category and
///   subcategory. No match, or matches from two or more leaves (a conflict),
///   → expense/income with a nil category.
enum ImportPipeline {

    static func makeTransactions(
        from rows: [BankRow],
        accountID: UUID,
        categories: [Category]
    ) -> [Transaction] {
        let compiledRules = compileLeafRules(CategoryLookup.rules(from: categories))

        // Walk rows in CSV order, assigning per-row-content occurrence indices.
        // Two byte-identical rows in the same CSV (e.g. two $5 coffees on the
        // same day) get indices 0, 1, … so their hashes are distinct.
        var occurrenceCounts: [String: Int] = [:]

        return rows.map { row in
            let isMoneyOut = row.debit > 0
            let baseType: TransactionType = isMoneyOut ? .expense : .income
            let transferType: TransactionType = isMoneyOut ? .transfer_out : .transfer_in

            let occurrenceKey = "\(row.date.timeIntervalSinceReferenceDate)|\(row.details)|\(row.debit)|\(row.credit)"
            let occurrenceIndex = occurrenceCounts[occurrenceKey, default: 0]
            occurrenceCounts[occurrenceKey] = occurrenceIndex + 1

            let hash = ContentHasher.hash(
                accountID: accountID,
                date: row.date,
                details: row.details,
                debit: row.debit,
                credit: row.credit,
                occurrenceIndex: occurrenceIndex
            )

            let range = NSRange(row.details.startIndex..., in: row.details)
            let matched = compiledRules.filter { rule in
                (rule.txType == baseType || rule.txType == transferType)
                    && rule.regex.firstMatch(in: row.details, range: range) != nil
            }
            if let rule = matched.first, Set(matched.map(\.subcategory)).count == 1 {
                return Transaction(
                    contentHash: hash,
                    date: row.date,
                    details: row.details,
                    debit: row.debit,
                    credit: row.credit,
                    transactionType: rule.txType,
                    category: rule.category,
                    subcategory: rule.subcategory,
                    accountID: accountID
                )
            }

            return Transaction(
                contentHash: hash,
                date: row.date,
                details: row.details,
                debit: row.debit,
                credit: row.credit,
                transactionType: baseType,
                category: nil,
                subcategory: nil,
                accountID: accountID
            )
        }
    }

    private typealias LeafRule = (txType: TransactionType, category: CategoryID, subcategory: SubcategoryID, regex: NSRegularExpression)

    /// One regex per leaf: its valid patterns joined as `(?:a)|(?:b)|…`. The
    /// pipeline only needs to know which leaves match a row, and this makes
    /// ~7× fewer regex calls than one per pattern. Patterns that don't compile
    /// are skipped on their own, as before. A pattern that uses a backreference
    /// or a named group would change meaning inside the alternation (group
    /// numbers shift), and a few valid patterns don't survive being joined, so
    /// such leaves keep a regex per pattern.
    private static func compileLeafRules(
        _ rules: [(txType: TransactionType, category: CategoryID, subcategory: SubcategoryID, pattern: String)]
    ) -> [LeafRule] {
        let valid = rules.filter { (try? NSRegularExpression(pattern: $0.pattern, options: .caseInsensitive)) != nil }
        var leafOrder: [SubcategoryID] = []
        var byLeaf: [SubcategoryID: [(txType: TransactionType, category: CategoryID, subcategory: SubcategoryID, pattern: String)]] = [:]
        for rule in valid {
            if byLeaf[rule.subcategory] == nil { leafOrder.append(rule.subcategory) }
            byLeaf[rule.subcategory, default: []].append(rule)
        }
        return leafOrder.flatMap { leaf -> [LeafRule] in
            let leafRules = byLeaf[leaf] ?? []
            guard let first = leafRules.first else { return [] }
            let usesGroupReferences = leafRules.contains { $0.pattern.range(of: #"\\[1-9]|\\k<|\(\?<[A-Za-z]"#, options: .regularExpression) != nil }
            let compile = { (source: String) in try? NSRegularExpression(pattern: source, options: .caseInsensitive) }
            let joined = leafRules.map { "(?:\($0.pattern))" }.joined(separator: "|")
            // Some valid patterns break the join (an unterminated `\Q`, an `(?x)`
            // comment swallowing the wrapper's `)|(?:`); then keep one regex per pattern.
            let regexes = usesGroupReferences ? [] : compile(joined).map { [$0] } ?? []
            let leafRegexes = regexes.isEmpty ? leafRules.compactMap { compile($0.pattern) } : regexes
            return leafRegexes.map { (first.txType, first.category, first.subcategory, $0) }
        }
    }
}
