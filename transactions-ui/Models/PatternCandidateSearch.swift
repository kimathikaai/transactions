import Foundation

/// One finished search of a draft rule's regex over every transaction.
struct PatternCandidateSearch {
    let pattern: String
    /// Matched row ids (either side), newest first (the transaction list's order).
    let matchedIDs: [String]
    let rangesByID: [String: [Range<String.Index>]]
    /// Every row's side, for `PatternRules.check`.
    let rowSides: [String: OverlapSide]

    init(pattern: String, snapshots: [TransactionSnapshot], rows: [PatternRowMatch]) {
        self.pattern = pattern
        matchedIDs = rows.map { snapshots[$0.index].id }
        rangesByID = Dictionary(rows.map { (snapshots[$0.index].id, $0.ranges) }, uniquingKeysWith: { first, _ in first })
        rowSides = Dictionary(snapshots.map { ($0.id, OverlapSide(debit: $0.transaction.debit)) }, uniquingKeysWith: { first, _ in first })
    }
}
