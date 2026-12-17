import Foundation
import Testing
@testable import transactions_ui

@Suite("Pattern rules")
struct PatternRulesTests {

    private func category(_ id: String, _ name: String, parent: String? = nil,
                          type: TransactionType, patterns: [String] = []) -> transactions_ui.Category {
        transactions_ui.Category(id: id, displayName: name, parent: parent, color: "#000",
                                 symbol: "circle", transactionType: type, patterns: patterns)
    }

    /// Rule ids by position: 0 cafe STARBUCKS, 1 dining STAR, 2 sent QUESTRADE, 3 received QUESTRADE.
    private func catalog(cafe: [String] = ["STARBUCKS"]) -> [transactions_ui.Category] {
        [
            category("food", "Food", type: .expense),
            category("cafe", "Cafe", parent: "food", type: .expense, patterns: cafe),
            category("dining", "Dining", parent: "food", type: .expense, patterns: ["STAR"]),
            category("tout", "Transfer Out", type: .transfer_out),
            category("sent", "Sent", parent: "tout", type: .transfer_out, patterns: ["QUESTRADE"]),
            category("tin", "Transfer In", type: .transfer_in),
            category("received", "Received", parent: "tin", type: .transfer_in, patterns: ["QUESTRADE"]),
        ]
    }

    private func state(_ categories: [transactions_ui.Category], matched: [Int: [String]],
                       groups: [OverlapGroup] = [], invalid: [InvalidRule] = []) -> PatternConflictState {
        PatternConflictState(rules: CategoryRuleList.rows(from: categories),
                             report: RuleOverlapReport(invalid: invalid, groups: groups, matchedRowIDs: matched))
    }

    private let sides: [String: OverlapSide] = ["d1": .expense, "d2": .expense, "d3": .expense, "c1": .income]

    private func check(_ pattern: String, _ side: OverlapSide = .expense, leaf: String?,
                       matches: [String] = [], state: PatternConflictState?,
                       editing: PatternRuleID? = nil) -> PatternCheck {
        PatternRules.check(PatternDraft(pattern: pattern, side: side, leafID: leaf),
                           candidateMatches: matches, rowSides: sides, state: state, editing: editing)
    }

    private func rule(_ id: Int, in categories: [transactions_ui.Category]) -> CategoryRuleRow {
        CategoryRuleList.rows(from: categories)[id]
    }

    // MARK: - Default side

    @Test("The default side is the one with more matches, debit on a tie")
    func defaultSidePrefersMoreMatches() {
        #expect(PatternRules.defaultSide(debitCount: 11, creditCount: 13) == .income)
        #expect(PatternRules.defaultSide(debitCount: 3, creditCount: 1) == .expense)
        #expect(PatternRules.defaultSide(debitCount: 2, creditCount: 2) == .expense)
    }

    // MARK: - Check

    @Test("Matches are counted per side, and the chosen side's rows are kept in order")
    func checkCountsBySide() {
        let result = check("NEW", leaf: "cafe", matches: ["d1", "d2", "c1"], state: state(catalog(), matched: [:]))
        #expect(result.debitCount == 2)
        #expect(result.creditCount == 1)
        #expect(result.sideRowIDs == ["d1", "d2"])
    }

    @Test("Invalid and empty regexes block saving")
    func checkBlocksInvalidAndEmpty() {
        let st = state(catalog(), matched: [:])
        #expect(check("(", leaf: "cafe", state: st).blockers.contains { if case .invalidRegex = $0 { true } else { false } })
        #expect(check("", leaf: "cafe", state: st).blockers.contains(.invalidRegex("Empty pattern")))
    }

    @Test("No category blocks saving")
    func checkBlocksMissingCategory() {
        #expect(check("NEW", leaf: nil, state: state(catalog(), matched: [:])).blockers.contains(.noCategory))
    }

    @Test("Without a conflict report, saving is blocked")
    func checkBlocksWhenReportUnavailable() {
        let result = check("NEW", leaf: "cafe", matches: ["d1"], state: nil)
        #expect(result.blockers.contains(.conflictsUnavailable))
        #expect(result.conflicts == [])
        #expect(!result.canSave)
    }

    @Test("Rows shared with another leaf's same-side rule are conflicts")
    func checkReportsConflictsWithSharedRows() {
        let cats = catalog()
        let st = state(cats, matched: [0: ["d1", "d2"]])
        let onDining = check("STARBUCKS COFFEE", leaf: "dining", matches: ["d1"], state: st)
        #expect(onDining.conflicts == [PatternConflict(rule: rule(0, in: cats), sharedRowIDs: ["d1"])])
        #expect(onDining.blockers.contains(.conflicts))
        let onCafe = check("STARBUCKS COFFEE", leaf: "cafe", matches: ["d1"], state: st)
        #expect(onCafe.conflicts == [])
        #expect(onCafe.canSave)
    }

    @Test("The same regex on another leaf of the side blocks, even with no matches")
    func checkBlocksSameRegexOnOtherLeaf() {
        let cats = catalog()
        let result = check("STARBUCKS", leaf: "dining", state: state(cats, matched: [:]))
        #expect(result.blockers.contains(.sameRegexOnOtherLeaf(rule(0, in: cats))))
    }

    @Test("The same regex already on the chosen leaf is a duplicate")
    func checkBlocksDuplicateOnLeaf() {
        #expect(check("STARBUCKS", leaf: "cafe", state: state(catalog(), matched: [:])).blockers.contains(.duplicateOnLeaf))
    }

    @Test("Editing a rule never checks it against itself")
    func checkExcludesEditedRule() {
        let result = check("STARBUCKS", leaf: "cafe", matches: ["d1", "d2"],
                           state: state(catalog(), matched: [0: ["d1", "d2"]]),
                           editing: PatternRuleID(leafID: "cafe", pattern: "STARBUCKS"))
        #expect(result.blockers == [])
    }

    @Test("A shared transfer regex on the other side is neither a conflict nor a duplicate")
    func checkIgnoresOtherSide() {
        let result = check("QUESTRADE", .expense, leaf: "sent", matches: ["d1", "c1"],
                           state: state(catalog(), matched: [2: ["d1"], 3: ["c1"]]),
                           editing: PatternRuleID(leafID: "sent", pattern: "QUESTRADE"))
        #expect(result.conflicts == [])
        #expect(result.blockers == [])
    }

    @Test("A new pattern that matches nothing yet can be saved")
    func zeroMatchesAllowed() {
        #expect(check("NOTHING YET", leaf: "cafe", state: state(catalog(), matched: [:])).canSave)
    }

    @Test("Blocker messages say when the conflict check timed out")
    func blockerMessages() {
        let cats = catalog()
        #expect(PatternRules.message(for: .conflictsUnavailable, conflictCheckTimedOut: false) == "Checking conflicts…")
        #expect(PatternRules.message(for: .conflictsUnavailable, conflictCheckTimedOut: true)
                == "Conflict check timed out — can't verify this rule")
        #expect(PatternRules.message(for: .sameRegexOnOtherLeaf(rule(0, in: cats)), conflictCheckTimedOut: false)
                == "Already a rule on Food · Cafe")
        #expect(PatternRules.message(for: .invalidRegex("bad"), conflictCheckTimedOut: false) == nil)
        #expect(PatternRules.message(for: .conflicts, conflictCheckTimedOut: false) == nil)
    }

    // MARK: - Conflict state

    @Test("Flagged rules are those in a conflict group or invalid")
    func flaggedRules() {
        let st = state(catalog(), matched: [:], groups: [OverlapGroup(ruleIndices: [0, 1], rowIDs: ["d1"])],
                       invalid: [InvalidRule(ruleIndex: 3, message: "bad")])
        #expect(PatternRules.flaggedRuleIDs(st) == [0, 1, 3])
    }

    @Test("Conflict partners are the other leaves' rules sharing a group")
    func conflictPartners() {
        let cats = catalog(cafe: ["STARBUCKS", "SBUX"])   // ids: 0 STARBUCKS, 1 SBUX, 2 STAR, …
        let st = state(cats, matched: [:], groups: [OverlapGroup(ruleIndices: [0, 1, 2], rowIDs: ["d1"])])
        #expect(PatternRules.conflictPartners(of: 0, in: st) == [rule(2, in: cats)])
        #expect(PatternRules.conflictPartners(of: 2, in: st) == [rule(0, in: cats), rule(1, in: cats)])
    }

    @Test("Flags are keyed by rule identity, with the tooltip text")
    func flagsByIdentity() {
        // ids: 0 cafe STARBUCKS, 1 cafe SBUX, 2 dining STAR, 3 sent QUESTRADE, 4 received QUESTRADE
        let cats = catalog(cafe: ["STARBUCKS", "SBUX"])
        let st = state(cats, matched: [:], groups: [OverlapGroup(ruleIndices: [0, 2], rowIDs: ["d1"])],
                       invalid: [InvalidRule(ruleIndex: 1, message: "bad")])
        #expect(PatternRules.flags(st) == [
            PatternRuleID(leafID: "cafe", pattern: "STARBUCKS"): "Conflicts with:\nSTAR · Food · Dining",
            PatternRuleID(leafID: "cafe", pattern: "SBUX"): "Doesn't compile: bad",
            PatternRuleID(leafID: "dining", pattern: "STAR"): "Conflicts with:\nSTARBUCKS · Food · Cafe",
        ])
    }

    @Test("Removal counts only rows that leave the leaf for Uncategorized")
    func removalImpactCountsOnlyRowsLeavingTheLeaf() {
        // 0 cafe STARBUCKS → d1 d2 d3; 1 cafe SBUX → d2; 2 dining STAR → d3 (so d3 already conflicts).
        let cats = catalog(cafe: ["STARBUCKS", "SBUX"])
        let st = state(cats, matched: [0: ["d1", "d2", "d3"], 1: ["d2"], 2: ["d3"]])
        #expect(PatternRules.removalImpact(of: PatternRuleID(leafID: "cafe", pattern: "STARBUCKS"), in: st) == 1)
    }

    // MARK: - Catalog edits

    private func patterns(_ leaf: String, _ categories: [transactions_ui.Category]) -> [String] {
        categories.first { $0.id == leaf }?.patterns ?? []
    }

    @Test("Adding appends to the leaf")
    func addingAppends() {
        let next = PatternRules.adding("SBUX", toLeaf: "cafe", in: catalog())
        #expect(patterns("cafe", next) == ["STARBUCKS", "SBUX"])
        #expect(patterns("dining", next) == ["STAR"])
    }

    @Test("Removing drops only that leaf's pattern")
    func removingRemoves() {
        let next = PatternRules.removing(PatternRuleID(leafID: "sent", pattern: "QUESTRADE"), in: catalog())
        #expect(patterns("sent", next) == [])
        #expect(patterns("received", next) == ["QUESTRADE"])
    }

    @Test("Replacing on the same leaf keeps the pattern's position")
    func replacingInPlaceKeepsIndex() {
        let next = PatternRules.replacing(PatternRuleID(leafID: "cafe", pattern: "B"), with: "X", leafID: "cafe",
                                          in: catalog(cafe: ["A", "B", "C"]))
        #expect(patterns("cafe", next) == ["A", "X", "C"])
    }

    @Test("Replacing onto another leaf moves the pattern, never duplicating it")
    func replacingMovesAtomically() {
        let moved = PatternRules.replacing(PatternRuleID(leafID: "cafe", pattern: "B"), with: "B", leafID: "dining",
                                           in: catalog(cafe: ["A", "B", "C"]))
        #expect(patterns("cafe", moved) == ["A", "C"])
        #expect(patterns("dining", moved) == ["STAR", "B"])
        let ontoExisting = PatternRules.replacing(PatternRuleID(leafID: "cafe", pattern: "STAR"), with: "STAR", leafID: "dining",
                                                  in: catalog(cafe: ["STAR"]))
        #expect(patterns("cafe", ontoExisting) == [])
        #expect(patterns("dining", ontoExisting) == ["STAR"])
    }

    // MARK: - Impact

    private func impact(_ pattern: String, _ side: OverlapSide = .expense, leaf: String?, matches: [String],
                        editing: PatternRuleID? = nil, current: [String: String] = [:], manual: Set<String> = [],
                        state: PatternConflictState?) -> [PatternImpactGroup] {
        let rows = ["d1", "d2", "d3", "c1"].map {
            PatternImpactRow(id: $0, side: sides[$0]!, currentLeafID: current[$0], hasManualClassification: manual.contains($0))
        }
        return PatternRules.impact(of: PatternDraft(pattern: pattern, side: side, leafID: leaf),
                                   draftMatches: matches, editing: editing, rows: rows, state: state)
    }

    @Test("A row another leaf's rule already matches is a conflict, naming that leaf")
    func impactConflict() {
        let groups = impact("STARLIGHT", leaf: "cafe", matches: ["d2"], current: ["d2": "dining"],
                            state: state(catalog(), matched: [1: ["d2"]]))
        #expect(groups == [PatternImpactGroup(kind: .conflict, leafIDs: ["dining"], rowIDs: ["d2"])])
    }

    @Test("A conflict outranks a manual edit")
    func impactConflictBeatsManual() {
        let groups = impact("STARLIGHT", leaf: "cafe", matches: ["d2"], current: ["d2": "dining"], manual: ["d2"],
                            state: state(catalog(), matched: [1: ["d2"]]))
        #expect(groups.map(\.kind) == [.conflict])
    }

    @Test("Moving a rule to another leaf moves its rows; manual edits are set apart")
    func impactMoves() {
        let cats = catalog()
        let groups = impact("STAR", leaf: "cafe", matches: ["d2", "d3"], editing: rule(1, in: cats).ruleID,
                            current: ["d2": "dining", "d3": "dining"], manual: ["d2"],
                            state: state(cats, matched: [1: ["d2", "d3"]]))
        #expect(groups == [PatternImpactGroup(kind: .moves, leafIDs: ["cafe"], rowIDs: ["d3"]),
                           PatternImpactGroup(kind: .manual, leafIDs: [], rowIDs: ["d2"])])
    }

    @Test("Resolving an old conflict moves the row to the other leaf")
    func impactResolvesConflict() {
        let cats = catalog()
        let groups = impact("STAR$", leaf: "dining", matches: ["d2"], editing: rule(1, in: cats).ruleID,
                            current: ["d2": "dining"], state: state(cats, matched: [0: ["d1"], 1: ["d1", "d2"]]))
        #expect(groups == [PatternImpactGroup(kind: .moves, leafIDs: ["cafe"], rowIDs: ["d1"]),
                           PatternImpactGroup(kind: .unchanged, leafIDs: [], rowIDs: ["d2"])])
    }

    @Test("Narrowing a regex leaves the rows it stops matching Uncategorized")
    func impactNarrowed() {
        let cats = catalog()
        let groups = impact("STARX", leaf: "dining", matches: ["d2"], editing: rule(1, in: cats).ruleID,
                            current: ["d2": "dining", "d3": "dining"], state: state(cats, matched: [1: ["d2", "d3"]]))
        #expect(groups == [PatternImpactGroup(kind: .uncategorized, leafIDs: [], rowIDs: ["d3"]),
                           PatternImpactGroup(kind: .unchanged, leafIDs: [], rowIDs: ["d2"])])
    }

    @Test("Rows the draft matches on the other side are left out")
    func impactExcludesWrongSide() {
        let groups = impact("QUEST", leaf: "sent", matches: ["d1", "c1"], state: state(catalog(), matched: [:]))
        #expect(groups == [PatternImpactGroup(kind: .moves, leafIDs: ["sent"], rowIDs: ["d1"])])
    }

    @Test("Flipping a rule's side leaves its old-side rows Uncategorized")
    func impactSideFlip() {
        let cats = catalog()
        let groups = impact("QUESTRADE", .income, leaf: nil, matches: ["d1", "c1"], editing: rule(2, in: cats).ruleID,
                            current: ["d1": "sent", "c1": "received"], state: state(cats, matched: [2: ["d1"], 3: ["c1"]]))
        #expect(groups == [PatternImpactGroup(kind: .uncategorized, leafIDs: [], rowIDs: ["d1"]),
                           PatternImpactGroup(kind: .matched, leafIDs: [], rowIDs: ["c1"])])
    }

    @Test("Editing one half of a shared transfer regex never touches the other side")
    func impactSharedTransferTwin() {
        let cats = catalog()
        let groups = impact("QUESTRADE INC", leaf: "sent", matches: ["d1", "c1"], editing: rule(2, in: cats).ruleID,
                            current: ["d1": "sent", "c1": "received"], state: state(cats, matched: [2: ["d1"], 3: ["c1"]]))
        #expect(groups == [PatternImpactGroup(kind: .unchanged, leafIDs: [], rowIDs: ["d1"])])
    }

    @Test("Another pattern of the same leaf matching the row is not a conflict")
    func impactSameLeafOverlap() {
        let groups = impact("STARB", leaf: "cafe", matches: ["d1"], current: ["d1": "cafe"],
                            state: state(catalog(), matched: [0: ["d1"]]))
        #expect(groups == [PatternImpactGroup(kind: .unchanged, leafIDs: [], rowIDs: ["d1"])])
    }

    @Test("With no leaf chosen, matched rows are just Matched")
    func impactNoLeaf() {
        let groups = impact("STAR", leaf: nil, matches: ["d2"], current: ["d2": "dining"],
                            state: state(catalog(), matched: [1: ["d2"]]))
        #expect(groups == [PatternImpactGroup(kind: .matched, leafIDs: [], rowIDs: ["d2"])])
    }

    @Test("Unchanged rows the draft doesn't match are dropped")
    func impactDropsUnmatchedUnchanged() {
        let cats = catalog(cafe: ["STARBUCKS", "BUCKS"])   // 0 cafe STARBUCKS, 1 cafe BUCKS, 2 dining STAR
        let groups = impact("STARBUCKZ", leaf: "cafe", matches: [], editing: rule(0, in: cats).ruleID,
                            current: ["d1": "cafe"], state: state(cats, matched: [0: ["d1"], 1: ["d1"]]))
        #expect(groups.isEmpty)
    }

    @Test("Without a conflict report, the draft's side matches are one Matched group")
    func impactUnavailableState() {
        let groups = impact("STAR", leaf: "cafe", matches: ["d1", "c1"], state: nil)
        #expect(groups == [PatternImpactGroup(kind: .matched, leafIDs: [], rowIDs: ["d1"])])
    }

    @Test("Match counts cover every rule by identity, 0 for rules that match nothing")
    func matchCountsByIdentity() {
        let cats = catalog()
        let counts = PatternRules.matchCounts(state(cats, matched: [0: ["d1"], 2: ["d1", "d2"]]))
        #expect(counts == [rule(0, in: cats).ruleID: 1, rule(1, in: cats).ruleID: 0,
                           rule(2, in: cats).ruleID: 2, rule(3, in: cats).ruleID: 0])
    }
}
