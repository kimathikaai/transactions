import Foundation

/// Stateless transaction builder. Turns parsed bank rows into value-typed
/// `Transaction` structs. Every launch, `AppViewModel` calls this once per
/// account with the parsed CSV rows; there is no persistence pass anymore.
///
/// - debit > 0 is money out: it tries Transfer Out, then Expense patterns.
///   Anything else is money in: Transfer In, then Income patterns.
/// - the first matching pattern (case-insensitive, `CategoryLookup.rules`
///   order, which puts transfer patterns first) sets the type, category and
///   subcategory. No match → expense/income with a nil category.
enum ImportPipeline {

    static func makeTransactions(
        from rows: [BankRow],
        accountID: UUID,
        categories: [Category]
    ) -> [Transaction] {
        let derivedRules = CategoryLookup.rules(from: categories)
        let compiledRules: [(txType: TransactionType, category: CategoryID, subcategory: SubcategoryID, regex: NSRegularExpression)] =
            derivedRules.compactMap { rule in
                guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: .caseInsensitive)
                else { return nil }
                return (rule.txType, rule.category, rule.subcategory, regex)
            }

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
            for rule in compiledRules {
                if rule.txType != baseType && rule.txType != transferType { continue }
                if rule.regex.firstMatch(in: row.details, range: range) != nil {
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
}
