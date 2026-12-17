import Foundation
import Testing
@testable import transactions_ui

@Suite("Rule overlap checker")
struct RuleOverlapCheckerTests {

    private func rule(_ index: Int, _ side: OverlapSide, _ subcategory: String, _ pattern: String) -> OverlapRule {
        OverlapRule(index: index, side: side, subcategory: subcategory, pattern: pattern)
    }

    private func row(_ id: String, _ details: String, _ side: OverlapSide) -> OverlapRow {
        OverlapRow(id: id, details: details, side: side)
    }

    private func report(_ rules: [OverlapRule], _ rows: [OverlapRow]) async -> RuleOverlapReport? {
        guard case .finished(let report) = await RuleOverlapChecker.check(rules: rules, rows: rows) else {
            Issue.record("expected a finished check")
            return nil
        }
        return report
    }

    @Test("Patterns from different subcategories matching one row conflict")
    func overlapAcrossSubcategoriesIsReported() async {
        let result = await report(
            [rule(0, .expense, "coffee", "CAFE"), rule(1, .expense, "restaurants", "CAFE\\b")],
            [row("r1", "CAFE ROYAL", .expense)]
        )
        #expect(result?.groups == [OverlapGroup(ruleIndices: [0, 1], rowIDs: ["r1"])])
        #expect(result?.invalid == [])
    }

    @Test("Report lists the rows each rule matches")
    func matchedRowIDsPerRule() async {
        let result = await report(
            [rule(0, .expense, "coffee", "CAFE"), rule(1, .expense, "dining", "ROYAL"), rule(2, .income, "refunds", "CAFE")],
            [row("r1", "CAFE ROYAL", .expense), row("r2", "CAFE", .expense), row("r3", "CAFE", .income)]
        )
        #expect(result?.matchedRowIDs == [0: ["r1", "r2"], 1: ["r1"], 2: ["r3"]])
    }

    @Test("Overlaps inside one subcategory are not conflicts")
    func sameSubcategoryOverlapIsIgnored() async {
        let result = await report(
            [rule(0, .expense, "coffee", "COFFEE"), rule(1, .expense, "coffee", "CAFE")],
            [row("r1", "COFFEE CAFE", .expense)]
        )
        #expect(result?.groups == [])
    }

    @Test("Every matching rule keys the group once two subcategories are involved")
    func mixedSameAndOtherSubcategoryIsOneGroup() async {
        let result = await report(
            [rule(0, .expense, "coffee", "COFFEE"), rule(1, .expense, "coffee", "CAFE"),
             rule(2, .expense, "restaurants", "ROYAL")],
            [row("r1", "COFFEE CAFE ROYAL", .expense)]
        )
        #expect(result?.groups == [OverlapGroup(ruleIndices: [0, 1, 2], rowIDs: ["r1"])])
    }

    @Test("Rules of the other type never apply, as in the pipeline")
    func rulesOfTheOtherSideAreIgnored() async {
        let result = await report(
            [rule(0, .expense, "coffee", "CAFE"), rule(1, .income, "refunds", "CAFE")],
            [row("r1", "CAFE ROYAL", .expense)]
        )
        #expect(result?.groups == [])
    }

    @Test("Invalid patterns are reported and left out of matching")
    func invalidPatternsReportedAndSkipped() async {
        let result = await report(
            [rule(0, .expense, "coffee", "CAFE("), rule(1, .expense, "coffee", "CAFE"),
             rule(2, .expense, "restaurants", "ROYAL")],
            [row("r1", "CAFE( ROYAL", .expense)]
        )
        #expect(result?.invalid.map(\.ruleIndex) == [0])
        #expect(result?.invalid.first?.message.isEmpty == false)
        #expect(result?.groups == [OverlapGroup(ruleIndices: [1, 2], rowIDs: ["r1"])])
    }

    @Test("An empty pattern is reported invalid, as the pipeline can't compile it")
    func emptyPatternIsReportedInvalid() async {
        let result = await report([rule(0, .expense, "coffee", "")], [row("r1", "CAFE", .expense)])
        #expect(result?.invalid == [InvalidRule(ruleIndex: 0, message: "Empty pattern")])
    }

    @Test("Groups sort by transaction count, then by first rule")
    func groupsSortedByCountThenRuleOrder() async {
        let result = await report(
            [rule(0, .expense, "a", "AAA"), rule(1, .expense, "b", "BBB"),
             rule(2, .expense, "c", "CCC"), rule(3, .expense, "d", "DDD")],
            [row("r1", "AAA BBB", .expense),
             row("r2", "CCC DDD", .expense), row("r3", "CCC DDD", .expense),
             row("r4", "AAA DDD", .expense), row("r5", "AAA DDD", .expense)]
        )
        #expect(result?.groups.map(\.ruleIndices) == [[0, 3], [2, 3], [0, 1]])
        #expect(result?.groups.first?.rowIDs == ["r4", "r5"])
    }

    // MARK: - Runaway patterns

    private let runawayRules: [OverlapRule] = [
        OverlapRule(index: 0, side: .expense, subcategory: "x", pattern: "(a+)+$"),
        OverlapRule(index: 1, side: .expense, subcategory: "y", pattern: "A"),
    ]
    private let runawayRows = [OverlapRow(id: "r1", details: String(repeating: "a", count: 40) + "X", side: .expense)]

    @Test("A runaway pattern times out instead of hanging")
    func runawayPatternTimesOut() async {
        let start = ContinuousClock.now
        let outcome = await RuleOverlapChecker.check(rules: runawayRules, rows: runawayRows, budget: .milliseconds(100))
        #expect(outcome == .timedOut)
        #expect(ContinuousClock.now - start < .seconds(1))
    }

    @Test("A cancelled check stops promptly")
    func cancelledCheckStops() async {
        let rules = runawayRules
        let rows = runawayRows
        let start = ContinuousClock.now
        let task = Task { await RuleOverlapChecker.check(rules: rules, rows: rows, budget: .seconds(60)) }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        #expect(await task.value == .cancelled)
        #expect(ContinuousClock.now - start < .seconds(5))
    }
}
