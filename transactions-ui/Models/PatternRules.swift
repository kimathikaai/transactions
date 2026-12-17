import Foundation

/// A category pattern's identity: the leaf holding it and its exact regex text.
/// A leaf never holds the same regex twice, so this is unique.
struct PatternRuleID: Hashable {
    let leafID: String
    let pattern: String
}

extension CategoryRuleRow {
    var ruleID: PatternRuleID { PatternRuleID(leafID: leafID, pattern: pattern) }
    /// The rows this rule is tried on (debit = `.expense`, credit = `.income`).
    var side: OverlapSide { OverlapSide(type: transactionType) }
}

/// A finished conflict check plus the Rules rows it was computed against, so
/// rule indices in the report always resolve against the right catalog.
struct PatternConflictState: Equatable {
    let rules: [CategoryRuleRow]
    let report: RuleOverlapReport
}

/// Another leaf's rule that shares rows with the pattern being edited.
struct PatternConflict: Equatable {
    let rule: CategoryRuleRow
    let sharedRowIDs: [String]
}

/// Why the rule modal can't save.
enum PatternBlocker: Equatable {
    case invalidRegex(String)
    case noCategory
    /// The background conflict check hasn't finished (or timed out, or is stale).
    case conflictsUnavailable
    case conflicts
    /// The exact regex already sits on another leaf of the same side.
    case sameRegexOnOtherLeaf(CategoryRuleRow)
    /// The exact regex already sits on the chosen leaf.
    case duplicateOnLeaf
}

/// What the rule modal is about to save.
struct PatternDraft: Equatable {
    var pattern: String
    var side: OverlapSide
    var leafID: String?
}

/// The modal's live verdict on a draft.
struct PatternCheck: Equatable {
    let debitCount: Int
    let creditCount: Int
    /// Rows the draft matches on its chosen side, in input order.
    let sideRowIDs: [String]
    let conflicts: [PatternConflict]
    let blockers: [PatternBlocker]
    var canSave: Bool { blockers.isEmpty }
}

/// What a draft rule would do to a group of rows, in the Matches preview's order.
enum PatternImpactKind: Hashable {
    /// The draft matches the row and so does another leaf's rule: Update is blocked.
    case conflict
    /// The row's rules pick changes to a single leaf.
    case moves
    /// The row had a leaf and would end up with none.
    case uncategorized
    /// The draft matches the row and its pick stays the same.
    case unchanged
    /// Like `unchanged`, but no leaf is chosen yet (or conflicts can't be checked).
    case matched
    /// The pick would change, but a manual classification edit hides it.
    case manual

    var title: String {
        switch self {
        case .conflict: "⚠ Conflicts with"
        case .moves: "Moves to"
        case .uncategorized: "Becomes Uncategorized"
        case .unchanged: "Already here"
        case .matched: "Matched"
        case .manual: "Manual edits"
        }
    }
}

/// One transaction as the impact preview sees it.
struct PatternImpactRow: Equatable {
    let id: String
    let side: OverlapSide
    /// Today's rules pick (`transaction.subcategory`), not the effective category.
    let currentLeafID: String?
    let hasManualClassification: Bool
}

/// Rows sharing an outcome. `leafIDs` are the header's pills: the other leaves
/// for `.conflict`, the destination for `.moves`, none otherwise.
struct PatternImpactGroup: Hashable {
    let kind: PatternImpactKind
    let leafIDs: [String]
    let rowIDs: [String]
}

/// Pure decisions behind the Patterns tab's rule editing: same-side patterns
/// must be mutually exclusive across leaves, so a draft is checked against the
/// background conflict report rather than any rule order.
enum PatternRules {

    static func defaultSide(debitCount: Int, creditCount: Int) -> OverlapSide {
        creditCount > debitCount ? .income : .expense
    }

    /// `candidateMatches` are the ids of every row (either side) the draft's regex
    /// matches; `rowSides` gives each row's side. `editing` is excluded from every
    /// comparison, so an unchanged edit never conflicts with itself.
    static func check(
        _ draft: PatternDraft,
        candidateMatches: [String],
        rowSides: [String: OverlapSide],
        state: PatternConflictState?,
        editing: PatternRuleID?
    ) -> PatternCheck {
        let debitCount = candidateMatches.filter { rowSides[$0] == .expense }.count
        let creditCount = candidateMatches.filter { rowSides[$0] == .income }.count
        let sideRowIDs = candidateMatches.filter { rowSides[$0] == draft.side }

        var blockers: [PatternBlocker] = []
        if case .failure(let error) = compileForPipeline(draft.pattern) {
            blockers.append(.invalidRegex(error.message))
        }
        guard let leafID = draft.leafID else {
            blockers.append(.noCategory)
            return PatternCheck(debitCount: debitCount, creditCount: creditCount, sideRowIDs: sideRowIDs,
                                conflicts: [], blockers: blockers)
        }
        guard let state else {
            blockers.append(.conflictsUnavailable)
            return PatternCheck(debitCount: debitCount, creditCount: creditCount, sideRowIDs: sideRowIDs,
                                conflicts: [], blockers: blockers)
        }

        let others = state.rules.filter { $0.ruleID != editing }
        let rivals = others.filter { $0.side == draft.side && $0.leafID != leafID }
        let sideRows = Set(sideRowIDs)
        let conflicts = rivals.compactMap { rival -> PatternConflict? in
            let shared = (state.report.matchedRowIDs[rival.id] ?? []).filter(sideRows.contains)
            return shared.isEmpty ? nil : PatternConflict(rule: rival, sharedRowIDs: shared)
        }
        .sorted { $0.sharedRowIDs.count != $1.sharedRowIDs.count
            ? $0.sharedRowIDs.count > $1.sharedRowIDs.count : $0.rule.id < $1.rule.id }

        if !conflicts.isEmpty { blockers.append(.conflicts) }
        if let twin = rivals.first(where: { $0.pattern == draft.pattern }) {
            blockers.append(.sameRegexOnOtherLeaf(twin))
        }
        if others.contains(where: { $0.ruleID == PatternRuleID(leafID: leafID, pattern: draft.pattern) }) {
            blockers.append(.duplicateOnLeaf)
        }
        return PatternCheck(debitCount: debitCount, creditCount: creditCount, sideRowIDs: sideRowIDs,
                            conflicts: conflicts, blockers: blockers)
    }

    /// The rule editor's line for a blocker; nil for `.invalidRegex`, which shows
    /// under the regex field, and `.conflicts`, which the Matches preview shows.
    static func message(for blocker: PatternBlocker, conflictCheckTimedOut: Bool) -> String? {
        switch blocker {
        case .invalidRegex: nil
        case .noCategory: "Choose a subcategory"
        case .conflictsUnavailable:
            conflictCheckTimedOut ? "Conflict check timed out — can't verify this rule" : "Checking conflicts…"
        case .conflicts: nil   // the Matches preview's Conflicts group explains it
        case .sameRegexOnOtherLeaf(let rule): "Already a rule on \(rule.categoryName) · \(rule.subcategoryName)"
        case .duplicateOnLeaf: "Already a rule on this subcategory"
        }
    }

    /// `PatternMatcher.compile`, except an empty pattern is an error: the pipeline
    /// can't compile one, so it would be a dead rule.
    static func compileForPipeline(_ pattern: String) -> Result<NSRegularExpression, PatternError> {
        switch PatternMatcher.compile(pattern) {
        case .success(let regex?): .success(regex)
        case .success(nil): .failure(PatternError(message: "Empty pattern"))
        case .failure(let error): .failure(error)
        }
    }

    // MARK: - Conflict state

    /// Rules to outline in red: every rule in a conflict group, plus invalid ones.
    static func flaggedRuleIDs(_ state: PatternConflictState) -> Set<Int> {
        Set(state.report.groups.flatMap(\.ruleIndices)).union(state.report.invalid.map(\.ruleIndex))
    }

    /// Every flagged rule by identity, with its tooltip: the compiler message, or
    /// the other leaves' rules it shares rows with. Keyed by identity rather than
    /// index so the Rules card can keep showing a finished check's flags while
    /// the next check runs after a catalog change.
    static func flags(_ state: PatternConflictState) -> [PatternRuleID: String] {
        var out: [PatternRuleID: String] = [:]
        for rule in state.rules where flaggedRuleIDs(state).contains(rule.id) {
            if let invalid = state.report.invalid.first(where: { $0.ruleIndex == rule.id }) {
                out[rule.ruleID] = "Doesn't compile: \(invalid.message)"
            } else {
                let partners = conflictPartners(of: rule.id, in: state)
                    .map { "\($0.pattern) · \($0.categoryName) · \($0.subcategoryName)" }
                out[rule.ruleID] = (["Conflicts with:"] + partners).joined(separator: "\n")
            }
        }
        return out
    }

    /// Other leaves' rules that share a conflict group with `ruleIndex`, by rule id.
    static func conflictPartners(of ruleIndex: Int, in state: PatternConflictState) -> [CategoryRuleRow] {
        guard let rule = state.rules.first(where: { $0.id == ruleIndex }) else { return [] }
        let partnerIDs = Set(state.report.groups
            .filter { $0.ruleIndices.contains(ruleIndex) }
            .flatMap(\.ruleIndices))
        return state.rules.filter { partnerIDs.contains($0.id) && $0.leafID != rule.leafID }
    }

    /// How many rows go from the rule's leaf to Uncategorized when it's removed:
    /// its matches that no other same-side rule matches. (A same-leaf match keeps
    /// the row in the leaf; another leaf's match means the row already conflicts.)
    static func removalImpact(of id: PatternRuleID, in state: PatternConflictState) -> Int {
        guard let rule = state.rules.first(where: { $0.ruleID == id }) else { return 0 }
        let matchedElsewhere = Set(state.rules
            .filter { $0.id != rule.id && $0.side == rule.side }
            .flatMap { state.report.matchedRowIDs[$0.id] ?? [] })
        return (state.report.matchedRowIDs[rule.id] ?? []).filter { !matchedElsewhere.contains($0) }.count
    }

    /// Every rule's match count by identity: rows on its side its regex matches,
    /// shared rows included; 0 for rules that match nothing or don't compile.
    static func matchCounts(_ state: PatternConflictState) -> [PatternRuleID: Int] {
        Dictionary(state.rules.map { ($0.ruleID, state.report.matchedRowIDs[$0.id]?.count ?? 0) },
                   uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Impact preview

    /// What saving `draft` would do, grouped for the Matches preview. `draftMatches`
    /// are the ids (either side) the draft's last finished search matched; `rows`
    /// are every transaction, newest first. Affected rows are the draft's matches
    /// on its side plus, when editing, every row the saved rule matches today (so a
    /// narrowed regex or a side flip shows the rows it would drop). Each affected
    /// row's new pick comes from the other rules' matches in `state` plus the draft.
    /// Without `state`, the draft's side matches are one `.matched` group.
    static func impact(of draft: PatternDraft, draftMatches: [String], editing: PatternRuleID?,
                       rows: [PatternImpactRow], state: PatternConflictState?) -> [PatternImpactGroup] {
        let matched = Set(draftMatches)
        let draftHits = { (row: PatternImpactRow) in row.side == draft.side && matched.contains(row.id) }
        guard let state else {
            let ids = rows.filter(draftHits).map(\.id)
            return ids.isEmpty ? [] : [PatternImpactGroup(kind: .matched, leafIDs: [], rowIDs: ids)]
        }

        let editingIndex = state.rules.first { $0.ruleID == editing }?.id
        let editingRows = Set(editingIndex.flatMap { state.report.matchedRowIDs[$0] } ?? [])
        var leavesByRow: [String: Set<String>] = [:]
        for rule in state.rules where rule.id != editingIndex {
            for rowID in state.report.matchedRowIDs[rule.id] ?? [] { leavesByRow[rowID, default: []].insert(rule.leafID) }
        }
        let leafOrder = Dictionary(state.rules.map { ($0.leafID, $0.id) }, uniquingKeysWith: min)

        var groups: [PatternImpactGroup] = []
        for row in rows where draftHits(row) || editingRows.contains(row.id) {
            guard let (kind, leafIDs) = outcome(of: row, draft: draft, hit: draftHits(row),
                                                otherLeaves: leavesByRow[row.id] ?? [], leafOrder: leafOrder)
            else { continue }
            if let index = groups.firstIndex(where: { $0.kind == kind && $0.leafIDs == leafIDs }) {
                groups[index] = PatternImpactGroup(kind: kind, leafIDs: leafIDs, rowIDs: groups[index].rowIDs + [row.id])
            } else {
                groups.append(PatternImpactGroup(kind: kind, leafIDs: leafIDs, rowIDs: [row.id]))
            }
        }
        let order: [PatternImpactKind] = [.conflict, .moves, .uncategorized, .unchanged, .matched, .manual]
        // Stable: within a kind, groups keep the order their first row appeared in.
        return order.flatMap { kind in groups.filter { $0.kind == kind } }
    }

    /// One affected row's group, or nil when nothing visible happens to it.
    private static func outcome(of row: PatternImpactRow, draft: PatternDraft, hit: Bool,
                                otherLeaves: Set<String>, leafOrder: [String: Int]) -> (PatternImpactKind, [String])? {
        var after = otherLeaves
        if hit, let leaf = draft.leafID { after.insert(leaf) }
        if hit, let leaf = draft.leafID, after.count > 1 {
            let others = after.subtracting([leaf]).sorted { (leafOrder[$0] ?? .max, $0) < (leafOrder[$1] ?? .max, $1) }
            return (.conflict, others)
        }
        let pick = after.count == 1 ? after.first : nil
        if pick == row.currentLeafID {
            guard hit else { return nil }
            return (draft.leafID == nil ? .matched : .unchanged, [])
        }
        if row.hasManualClassification { return (.manual, []) }
        guard let pick else { return (.uncategorized, []) }
        return (.moves, [pick])
    }

    // MARK: - Catalog edits

    static func adding(_ pattern: String, toLeaf leafID: String, in categories: [Category]) -> [Category] {
        categories.map { category in
            guard category.id == leafID, !category.patterns.contains(pattern) else { return category }
            var updated = category
            updated.patterns.append(pattern)
            return updated
        }
    }

    static func removing(_ id: PatternRuleID, in categories: [Category]) -> [Category] {
        categories.map { category in
            guard category.id == id.leafID else { return category }
            var updated = category
            updated.patterns.removeAll { $0 == id.pattern }
            return updated
        }
    }

    /// Same leaf: the new regex takes the old one's position (or the old one is
    /// dropped if the leaf already has the new one). Another leaf: removed from
    /// the old leaf and appended to the new one. One catalog value either way.
    static func replacing(_ old: PatternRuleID, with pattern: String, leafID: String,
                          in categories: [Category]) -> [Category] {
        guard old.leafID == leafID else {
            return adding(pattern, toLeaf: leafID, in: removing(old, in: categories))
        }
        return categories.map { category in
            guard category.id == leafID, let index = category.patterns.firstIndex(of: old.pattern) else { return category }
            var updated = category
            if pattern != old.pattern, category.patterns.contains(pattern) {
                updated.patterns.remove(at: index)
            } else {
                updated.patterns[index] = pattern
            }
            return updated
        }
    }
}
