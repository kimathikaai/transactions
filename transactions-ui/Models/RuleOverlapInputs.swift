import Foundation

extension OverlapSide {
    /// The side whose rows a rule of this type is tried on: Expense and
    /// Transfer Out are money out (debit), Income and Transfer In money in.
    init(type: TransactionType) {
        switch type {
        case .expense, .transfer_out: self = .expense
        case .income, .transfer_in: self = .income
        }
    }

    /// A row's side from its parsed amounts, as in `ImportPipeline`: a debit is
    /// money out, anything else money in. Never the edited type.
    init(debit: Double) {
        self = debit > 0 ? .expense : .income
    }
}

/// Maps the Rules table and the transaction list into `RuleOverlapChecker`'s
/// plain-value inputs (on the main actor, before the check runs off it).
enum RuleOverlapInputs {
    static func make(rules: [CategoryRuleRow], snapshots: [TransactionSnapshot]) -> (rules: [OverlapRule], rows: [OverlapRow]) {
        let overlapRules = rules.map {
            OverlapRule(index: $0.id, side: OverlapSide(type: $0.transactionType), subcategory: $0.leafID, pattern: $0.pattern)
        }
        let overlapRows = snapshots.map {
            OverlapRow(id: $0.id, details: $0.details, side: OverlapSide(debit: $0.transaction.debit))
        }
        return (overlapRules, overlapRows)
    }
}
