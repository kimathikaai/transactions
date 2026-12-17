import Foundation
import Testing
@testable import transactions_ui

@Suite("DebugValidationClipboard")
struct DebugValidationClipboardTests {

    @Test("brokenEditsJSON: empty input → []")
    func brokenEmpty() {
        #expect(DebugValidationClipboard.brokenEditsJSON([]) == "[]")
    }

    @Test("brokenEditsJSON: one item → sorted-key JSON")
    func brokenOne() {
        let items = [
            BrokenEdit(contentHash: "3787ae6d0fd6", field: .subcategory, referencedID: "apparel.clothing")
        ]
        let expected = """
        [
          {
            "contentHash" : "3787ae6d0fd6",
            "field" : "subcategory",
            "referencedID" : "apparel.clothing"
          }
        ]
        """
        #expect(DebugValidationClipboard.brokenEditsJSON(items) == expected)
    }

    @Test("brokenEditsJSON: preserves input order")
    func brokenOrder() {
        let items = [
            BrokenEdit(contentHash: "b", field: .category,    referencedID: "x"),
            BrokenEdit(contentHash: "a", field: .subcategory, referencedID: "y"),
        ]
        let s = DebugValidationClipboard.brokenEditsJSON(items)
        let iB = s.range(of: "\"b\"")!.lowerBound
        let iA = s.range(of: "\"a\"")!.lowerBound
        #expect(iB < iA)
    }

    @Test("structuralViolationsJSON: one item → sorted-key JSON with kind rawValue")
    func structuralOne() {
        let items = [
            StructuralViolation(categoryID: "cat_food", displayName: "Food", kind: .orphanLeaf)
        ]
        let expected = """
        [
          {
            "categoryID" : "cat_food",
            "displayName" : "Food",
            "kind" : "orphanLeaf"
          }
        ]
        """
        #expect(DebugValidationClipboard.structuralViolationsJSON(items) == expected)
    }

    @Test("staleRefsJSON: one item → sorted-key JSON")
    func staleOne() {
        let items = [StaleEditRef(contentHash: "abc123def456")]
        let expected = """
        [
          {
            "contentHash" : "abc123def456"
          }
        ]
        """
        #expect(DebugValidationClipboard.staleRefsJSON(items) == expected)
    }

    @Test("structuralViolationsJSON: empty → []")
    func structuralEmpty() {
        #expect(DebugValidationClipboard.structuralViolationsJSON([]) == "[]")
    }

    @Test("staleRefsJSON: empty → []")
    func staleEmpty() {
        #expect(DebugValidationClipboard.staleRefsJSON([]) == "[]")
    }

    @Test("ruleOverlapsJSON: invalid patterns, rules with the winner flagged, and transactions")
    func ruleOverlapsJSONIncludesRulesAndTransactions() throws {
        let rules = [
            CategoryRuleRow(id: 0, categoryName: "Food", subcategoryName: "Coffee", leafID: "cat_coffee", symbol: "cup", color: "#000", transactionType: .expense, pattern: "CAFE("),
            CategoryRuleRow(id: 1, categoryName: "Food", subcategoryName: "Coffee", leafID: "cat_coffee", symbol: "cup", color: "#000", transactionType: .expense, pattern: "CAFE"),
            CategoryRuleRow(id: 2, categoryName: "Food", subcategoryName: "Dining", leafID: "cat_dining", symbol: "cup", color: "#000", transactionType: .expense, pattern: "ROYAL"),
        ]
        let report = RuleOverlapReport(
            invalid: [InvalidRule(ruleIndex: 0, message: "bad pattern")],
            groups: [OverlapGroup(ruleIndices: [1, 2], rowIDs: ["r1"])]
        )
        let transactions = ["r1": ["date": "Jan 2, 2026", "details": "CAFE ROYAL", "amount": "-$4.50"]]

        let json = DebugValidationClipboard.ruleOverlapsJSON(report, rules: rules, transactions: transactions)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let invalid = try #require(object["invalidPatterns"] as? [[String: String]])
        #expect(invalid == [["category": "Food · Coffee", "message": "bad pattern", "pattern": "CAFE("]])
        let overlaps = try #require(object["overlaps"] as? [[String: Any]])
        let groupRules = try #require(overlaps.first?["rules"] as? [[String: String]])
        #expect(groupRules == [
            ["category": "Food · Coffee", "pattern": "CAFE"],
            ["category": "Food · Dining", "pattern": "ROYAL"],
        ])
        let groupTransactions = try #require(overlaps.first?["transactions"] as? [[String: String]])
        #expect(groupTransactions == [transactions["r1"]!])
    }
}
