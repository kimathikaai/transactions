import Foundation

// Plain-value inputs and outputs, all `nonisolated`: the target defaults to
// `MainActor`, and the check runs off it. `OverlapSide` stands in for
// `TransactionType` (main-actor isolated) inside the concurrent code.

/// Which rules a row is tried against, as in `ImportPipeline`: `.expense` is the
/// money-out side (debit rows; Transfer Out and Expense rules), `.income` the
/// money-in side (credit rows; Transfer In and Income rules).
nonisolated enum OverlapSide: Sendable, Equatable {
    case expense, income
}

/// One category pattern. `index` is its position in `CategoryLookup.rules`
/// (catalog order; carries no priority).
nonisolated struct OverlapRule: Sendable, Equatable {
    let index: Int
    let side: OverlapSide
    let subcategory: String
    let pattern: String
}

/// One transaction.
nonisolated struct OverlapRow: Sendable, Equatable {
    let id: String
    let details: String
    let side: OverlapSide
}

nonisolated struct InvalidRule: Sendable, Equatable {
    let ruleIndex: Int
    let message: String
}

/// Rows matched by exactly this set of rules. `ruleIndices` ascend for a stable key; `rowIDs` keep input order. These rows are
/// Uncategorized: the pipeline leaves a row unmatched when two leaves claim it.
nonisolated struct OverlapGroup: Sendable, Equatable {
    let ruleIndices: [Int]
    let rowIDs: [String]
}

nonisolated struct RuleOverlapReport: Sendable, Equatable {
    let invalid: [InvalidRule]
    let groups: [OverlapGroup]
    /// Rule index → ids of the rows (on the rule's side) it matches, in input
    /// order. Rules that match nothing are absent.
    var matchedRowIDs: [Int: [String]] = [:]
}

nonisolated enum RuleOverlapOutcome: Sendable, Equatable {
    case finished(RuleOverlapReport)
    /// The budget ran out (e.g. catastrophic backtracking) before every row was checked.
    case timedOut
    case cancelled
}

/// Checks that category patterns are mutually exclusive: reports every row that
/// patterns from two or more different subcategories match, counting only the
/// rules the pipeline would try on that row, plus patterns that don't compile.
nonisolated enum RuleOverlapChecker {

    @concurrent
    static func check(rules: [OverlapRule], rows: [OverlapRow], budget: Duration = .seconds(15)) async -> RuleOverlapOutcome {
        var invalid: [InvalidRule] = []
        var compiled: [(rule: OverlapRule, regex: NSRegularExpression)] = []
        for rule in rules {
            switch PatternMatcher.compile(rule.pattern) {
            case .success(let regex?): compiled.append((rule, regex))
            // `compile` treats "" as "no query", but the pipeline's NSRegularExpression
            // rejects it, so an empty pattern is a dead rule like any invalid one.
            case .success(nil): invalid.append(InvalidRule(ruleIndex: rule.index, message: "Empty pattern"))
            case .failure(let error): invalid.append(InvalidRule(ruleIndex: rule.index, message: error.message))
            }
        }

        let deadline = ContinuousClock.now + budget
        let shouldStop = { Task.isCancelled || ContinuousClock.now >= deadline }
        var rowsByRules: [[Int]: [String]] = [:]
        var matchedRowIDs: [Int: [String]] = [:]

        for row in rows {
            var matched: [OverlapRule] = []
            for (rule, regex) in compiled where rule.side == row.side {
                switch firstMatch(of: regex, in: row.details, shouldStop: shouldStop) {
                case .matched: matched.append(rule)
                case .noMatch: break
                case .interrupted: return Task.isCancelled ? .cancelled : .timedOut
                }
            }
            for rule in matched { matchedRowIDs[rule.index, default: []].append(row.id) }
            if Set(matched.map(\.subcategory)).count >= 2 {
                rowsByRules[matched.map(\.index).sorted(), default: []].append(row.id)
            }
        }

        let groups = rowsByRules
            .map { OverlapGroup(ruleIndices: $0.key, rowIDs: $0.value) }
            .sorted { a, b in
                a.rowIDs.count != b.rowIDs.count
                    ? a.rowIDs.count > b.rowIDs.count
                    : a.ruleIndices.lexicographicallyPrecedes(b.ruleIndices)
            }
        return .finished(RuleOverlapReport(invalid: invalid, groups: groups, matchedRowIDs: matchedRowIDs))
    }

    private enum MatchResult { case matched, noMatch, interrupted }

    /// `firstMatch`, but interruptible mid-match: `.reportProgress` makes ICU call
    /// back periodically even inside one runaway match.
    private static func firstMatch(of regex: NSRegularExpression, in text: String,
                                   shouldStop: () -> Bool) -> MatchResult {
        var result = MatchResult.noMatch
        regex.enumerateMatches(in: text, options: .reportProgress,
                               range: NSRange(text.startIndex..., in: text)) { match, _, stop in
            if match != nil {
                result = .matched
                stop.pointee = true
            } else if shouldStop() {
                result = .interrupted
                stop.pointee = true
            }
        }
        if result == .noMatch, shouldStop() { return .interrupted }
        return result
    }
}
