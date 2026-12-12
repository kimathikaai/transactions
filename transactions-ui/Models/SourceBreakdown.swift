import Foundation

/// One account's row in the reservoir's Sources breakdown. Informational only:
/// reserves draw from the pool as a whole, not from individual accounts.
struct SourceBreakdownEntry: Identifiable, Equatable {
    var id: UUID { account.id }
    let account: Account
    let balance: Double
    /// Fraction of the positive-balance total; nil for negative (legend-only) rows.
    let share: Double?
    /// 0 = largest (darkest) … 1 = smallest (lightest); nil for negative rows.
    let rampPosition: Double?
}

/// Positive balances descending, then negative balances descending (closest to
/// zero first); ties broken by account name. Zero balances are omitted. Ramp
/// positions are spaced by rank so neighbouring segments stay distinguishable.
func sourceBreakdown(_ balances: [(account: Account, balance: Double)]) -> [SourceBreakdownEntry] {
    let ordered = balances
        .filter { abs($0.balance) >= 0.005 }
        .sorted { ($0.balance, $1.account.name) > ($1.balance, $0.account.name) }
    let positives = ordered.filter { $0.balance > 0 }
    let negatives = ordered.filter { $0.balance < 0 }
    let positiveTotal = positives.reduce(0) { $0 + $1.balance }
    let lastRank = Double(max(positives.count - 1, 1))

    let positiveEntries = positives.enumerated().map { rank, item in
        SourceBreakdownEntry(
            account: item.account,
            balance: item.balance,
            share: item.balance / positiveTotal,
            rampPosition: positives.count == 1 ? 0 : Double(rank) / lastRank
        )
    }
    let negativeEntries = negatives.map {
        SourceBreakdownEntry(account: $0.account, balance: $0.balance, share: nil, rampPosition: nil)
    }
    return positiveEntries + negativeEntries
}
