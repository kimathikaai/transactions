import Foundation
import Testing
@testable import transactions_ui

@Suite("Category rule list")
struct CategoryRuleListTests {

    private func category(_ id: String, _ name: String, parent: String? = nil, type: TransactionType = .expense,
                          symbol: String = "tag", color: String = "#000", patterns: [String] = []) -> transactions_ui.Category {
        transactions_ui.Category(id: id, displayName: name, parent: parent, color: color,
                                 symbol: symbol, transactionType: type, patterns: patterns)
    }

    private var catalog: [transactions_ui.Category] {
        [
            category("cat_food", "Food", symbol: "fork.knife", color: "#F00"),
            category("sub_coffee", "Coffee", parent: "cat_food", patterns: ["COFFEE", "CAFE\\b"]),
            category("sub_groceries", "Groceries", parent: "cat_food", patterns: ["GLOBEX MART"]),
            category("sub_empty", "Empty", parent: "cat_food"),
            category("cat_pay", "Pay", type: .income, symbol: "banknote", color: "#0F0"),
            category("sub_salary", "Salary", parent: "cat_pay", type: .income, patterns: ["MAPLE UNIVERSITY"]),
            category("sub_lost", "Lost", parent: "cat_missing", patterns: ["LOST"]),
        ]
    }

    private func patterns(matching searchText: String) -> [String] {
        CategoryRuleList.filter(CategoryRuleList.rows(from: catalog), searchText: searchText).map(\.pattern)
    }

    @Test("Rows follow the pipeline's rule order, ids are positions")
    func rowsFollowPipelineOrder() {
        let rows = CategoryRuleList.rows(from: catalog)
        #expect(rows.map(\.pattern) == CategoryLookup.rules(from: catalog).map(\.pattern))
        #expect(rows.map(\.id) == Array(0..<rows.count))
    }

    @Test("Rows carry their leaf's id")
    func rowsCarryLeafID() {
        let rows = CategoryRuleList.rows(from: catalog)
        #expect(rows.map(\.leafID) == CategoryLookup.rules(from: catalog).map(\.subcategory.rawValue))
    }

    @Test("Rows carry the root's symbol and color, and both names")
    func rowsCarryRootStyleAndNames() {
        let first = CategoryRuleList.rows(from: catalog).first
        #expect(first?.categoryName == "Food")
        #expect(first?.subcategoryName == "Coffee")
        #expect(first?.symbol == "fork.knife")
        #expect(first?.color == "#F00")
    }

    @Test("Rows carry the transaction type their root category belongs to")
    func rowsCarryTransactionType() {
        let rows = CategoryRuleList.rows(from: catalog)
        #expect(rows.map(\.transactionType) == [.expense, .expense, .expense, .income])
    }

    @Test("Leaves without patterns and orphan leaves produce no rows")
    func rowsSkipLeavesWithoutPatternsAndOrphans() {
        let rows = CategoryRuleList.rows(from: catalog)
        #expect(rows.map(\.pattern) == ["COFFEE", "CAFE\\b", "GLOBEX MART", "MAPLE UNIVERSITY"])
        #expect(!rows.contains { $0.subcategoryName == "Empty" || $0.pattern == "LOST" })
    }

    @Test("The conflicts-only filter keeps flagged rows and combines with the search")
    func onlyFlaggedCombinesWithSearch() {
        let rows = CategoryRuleList.rows(from: catalog)   // COFFEE, CAFE\b, GLOBEX MART, MAPLE UNIVERSITY
        #expect(CategoryRuleList.filter(rows, searchText: "", onlyRuleIDs: [1, 3]).map(\.pattern) == ["CAFE\\b", "MAPLE UNIVERSITY"])
        #expect(CategoryRuleList.filter(rows, searchText: "maple", onlyRuleIDs: [1, 3]).map(\.pattern) == ["MAPLE UNIVERSITY"])
        #expect(CategoryRuleList.filter(rows, searchText: "", onlyRuleIDs: nil).count == 4)
    }

    @Test("A pinned row survives the search and the conflicts filter, in catalog order")
    func pinnedRowSurvivesFilters() {
        let rows = CategoryRuleList.rows(from: catalog)   // COFFEE, CAFE\b, GLOBEX MART, MAPLE UNIVERSITY
        let kept = CategoryRuleList.filter(rows, searchText: "zzz-no-match", onlyRuleIDs: [], pinned: rows[1].id)
        #expect(kept.map(\.id) == [rows[1].id])
        let mixed = CategoryRuleList.filter(rows, searchText: rows[2].pattern, pinned: rows[0].id)
        #expect(mixed.map(\.id) == [rows[0].id, rows[2].id])
    }

    @Test("A flagged rule's flag replaces every tooltip on its row")
    func flaggedTooltipWins() {
        #expect(CategoryRuleList.tooltip("COFFEE", flag: "Conflicts with: X") == "Conflicts with: X")
        #expect(CategoryRuleList.tooltip("COFFEE", flag: nil) == "COFFEE")
    }

    @Test("An empty search keeps every row")
    func emptySearchKeepsEveryRow() {
        #expect(patterns(matching: "  ").count == 4)
    }

    @Test("Search hits category, subcategory or pattern, ignoring case")
    func filterMatchesCategorySubcategoryOrPatternIgnoringCase() {
        #expect(patterns(matching: "food") == ["COFFEE", "CAFE\\b", "GLOBEX MART"])
        #expect(patterns(matching: "salary") == ["MAPLE UNIVERSITY"])
        #expect(patterns(matching: "globex") == ["GLOBEX MART"])
    }

    @Test("Search also hits the rule's transaction type")
    func filterMatchesTransactionType() {
        #expect(patterns(matching: "income") == ["MAPLE UNIVERSITY"])
        #expect(patterns(matching: "expense globex") == ["GLOBEX MART"])
    }

    @Test("Every search term must match")
    func filterRequiresEveryTerm() {
        #expect(patterns(matching: "food cafe") == ["CAFE\\b"])
    }

    @Test("The search is plain text, not regex")
    func filterTreatsQueryAsPlainText() {
        #expect(patterns(matching: "\\b") == ["CAFE\\b"])
        #expect(patterns(matching: ".").isEmpty)
    }
}
