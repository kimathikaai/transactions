import Foundation
import Testing
@testable import transactions_ui

@Suite("Rule editor draft")
struct RuleEditorDraftTests {

    private func category(_ id: String, _ name: String, parent: String? = nil,
                          patterns: [String] = []) -> transactions_ui.Category {
        transactions_ui.Category(id: id, displayName: name, parent: parent, color: "#000",
                                 symbol: "circle", transactionType: .expense, patterns: patterns)
    }

    private func catalog(cafe: [String] = ["STARBUCKS"]) -> [transactions_ui.Category] {
        [
            category("food", "Food"),
            category("cafe", "Cafe", parent: "food", patterns: cafe),
            category("dining", "Dining", parent: "food", patterns: ["STAR"]),
        ]
    }

    private var cafeRow: CategoryRuleRow { CategoryRuleList.rows(from: catalog())[0] }

    private let ok = PatternCheck(debitCount: 0, creditCount: 0, sideRowIDs: [], conflicts: [], blockers: [])

    @Test("Editing starts from the rule and is unchanged until a field changes")
    func editingStartsFromRule() {
        var draft = RuleEditorDraft(editing: cafeRow)
        #expect(draft.pattern == "STARBUCKS")
        #expect(draft.side == .expense)
        #expect(draft.leafID == "cafe")
        #expect(draft.isUnchanged)
        #expect(draft.editingID == cafeRow.ruleID)
        #expect(draft.placement == .replacing(cafeRow.ruleID))
        draft.pattern = "STARBUCK"
        #expect(!draft.isUnchanged)
        draft.pattern = "STARBUCKS"
        #expect(draft.isUnchanged)
        draft.leafID = "dining"
        #expect(!draft.isUnchanged)
    }

    @Test("A new rule starts on debit with no leaf, at the top, never unchanged")
    func addingStartsEmpty() {
        let draft = RuleEditorDraft(adding: "SHOPPERS")
        #expect(draft.pattern == "SHOPPERS")
        #expect(draft.side == .expense)
        #expect(draft.leafID == nil)
        #expect(!draft.sideTouched)
        #expect(draft.editingID == nil)
        #expect(draft.placement == .atTop)
        #expect(!draft.isUnchanged)
    }

    @Test("Saving waits for the search of the text on screen")
    func canSaveWaitsForSearch() {
        var draft = RuleEditorDraft(editing: cafeRow)
        draft.pattern = "STARBUCK"
        #expect(draft.canSave(check: ok, finishedSearchPattern: "STARBUCK"))
        #expect(!draft.canSave(check: ok, finishedSearchPattern: "STARBUC"))
        #expect(!draft.canSave(check: ok, finishedSearchPattern: nil))
    }

    @Test("Saving needs a change and no blockers")
    func canSaveNeedsChangeAndNoBlockers() {
        #expect(!RuleEditorDraft(editing: cafeRow).canSave(check: ok, finishedSearchPattern: "STARBUCKS"))
        var draft = RuleEditorDraft(editing: cafeRow)
        draft.pattern = "STARBUCK"
        let blocked = PatternCheck(debitCount: 0, creditCount: 0, sideRowIDs: [], conflicts: [], blockers: [.noCategory])
        #expect(!draft.canSave(check: blocked, finishedSearchPattern: "STARBUCK"))
    }

    @Test("An edited rule that left the catalog no longer exists; a new rule always does")
    func ruleStillExists() {
        #expect(RuleEditorDraft(editing: cafeRow).ruleStillExists(in: catalog()))
        #expect(!RuleEditorDraft(editing: cafeRow).ruleStillExists(in: catalog(cafe: [])))
        #expect(RuleEditorDraft(adding: "X").ruleStillExists(in: []))
    }
}
