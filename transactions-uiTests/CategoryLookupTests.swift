import Foundation
import Testing
@testable import transactions_ui

struct CategoryLookupTests {

    private func fixture() -> [transactions_ui.Category] {
        [
            transactions_ui.Category(id: "cat_food",  displayName: "Food",       parent: nil,
                     color: "#8dd3c7", symbol: "fork.knife",
                     transactionType: .expense, patterns: []),
            transactions_ui.Category(id: "cat_gro",   displayName: "Groceries",  parent: "cat_food",
                     color: "#8dd3c7", symbol: "cart.fill",
                     transactionType: .expense, patterns: ["SOBEYS", "COSTCO"]),
            transactions_ui.Category(id: "cat_din",   displayName: "Dining",     parent: "cat_food",
                     color: "#8dd3c7", symbol: "cup.and.saucer.fill",
                     transactionType: .expense, patterns: ["MCDONALD"]),
            transactions_ui.Category(id: "cat_tin",   displayName: "Transfer In",  parent: nil,
                     color: "#aec6cf", symbol: "arrow.down.circle.fill",
                     transactionType: .transfer_in, patterns: []),
            transactions_ui.Category(id: "cat_tout",  displayName: "Transfer Out", parent: nil,
                     color: "#aec6cf", symbol: "arrow.up.circle.fill",
                     transactionType: .transfer_out, patterns: []),
            transactions_ui.Category(id: "cat_orphan", displayName: "Orphan",    parent: "cat_missing",
                     color: "#000000", symbol: "questionmark",
                     transactionType: .expense, patterns: ["ORPHAN"]),
        ]
    }

    /// `fixture()` plus one leaf under each transfer root, listed after the expense leaves.
    private func transferFixture() -> [transactions_ui.Category] {
        fixture() + [
            transactions_ui.Category(id: "cat_tin_acct", displayName: "Received", parent: "cat_tin",
                     color: "#aec6cf", symbol: "arrow.down.circle.fill",
                     transactionType: .transfer_in, patterns: ["INTERNET TRANSFER"]),
            transactions_ui.Category(id: "cat_tout_acct", displayName: "Sent", parent: "cat_tout",
                     color: "#aec6cf", symbol: "arrow.up.circle.fill",
                     transactionType: .transfer_out, patterns: ["INTERNET TRANSFER"]),
        ]
    }

    @Test("children returns direct children only")
    func children() {
        let cats = fixture()
        let ch = CategoryLookup.children(of: "cat_food", in: cats)
        #expect(ch.map { $0.id }.sorted() == ["cat_din", "cat_gro"])
    }

    @Test("firstRoot picks the first matching root by TransactionType")
    func firstRoot() {
        let cats = fixture()
        let type1: TransactionType = .transfer_in
        let type2: TransactionType = .transfer_out
        let type3: TransactionType = .expense
        #expect(CategoryLookup.firstRoot(ofType: type1, in: cats)?.id == "cat_tin")
        #expect(CategoryLookup.firstRoot(ofType: type2, in: cats)?.id == "cat_tout")
        #expect(CategoryLookup.firstRoot(ofType: type3, in: cats)?.id == "cat_food")
    }

    @Test("rules flattens leaves' patterns and skips orphan leaves")
    func rules() {
        let cats = fixture()
        let rs = CategoryLookup.rules(from: cats)
        #expect(rs.count == 3) // SOBEYS, COSTCO, MCDONALD; orphan skipped
        let sobeys = rs.first { $0.pattern == "SOBEYS" }
        #expect(sobeys?.category.rawValue == "cat_food")
        #expect(sobeys?.subcategory.rawValue == "cat_gro")
        let expenseType: TransactionType = .expense
        #expect(sobeys?.txType == expenseType)
    }

    @Test("rules lists transfer patterns first, then the rest in catalog order")
    func rulesPutTransfersFirst() {
        let rs = CategoryLookup.rules(from: transferFixture())
        #expect(rs.map(\.subcategory.rawValue) == ["cat_tin_acct", "cat_tout_acct", "cat_gro", "cat_gro", "cat_din"])
    }

    @Test("coerceCategory keeps a subcategory of the matching transfer root")
    func coerceTransferKeepsItsOwnLeaf() {
        let cats = transferFixture()
        let kept = CategoryLookup.coerceCategory(
            for: .transfer_out,
            category: CategoryID(rawValue: "cat_tout"),
            subcategory: SubcategoryID(rawValue: "cat_tout_acct"),
            in: cats
        )
        #expect(kept.category?.rawValue == "cat_tout")
        #expect(kept.subcategory?.rawValue == "cat_tout_acct")

        // A Transfer In leaf on a Transfer Out row is dropped, like any other mismatch.
        let dropped = CategoryLookup.coerceCategory(
            for: .transfer_out,
            category: CategoryID(rawValue: "cat_tin"),
            subcategory: SubcategoryID(rawValue: "cat_tin_acct"),
            in: cats
        )
        #expect(dropped.category?.rawValue == "cat_tout")
        #expect(dropped.subcategory == nil)
    }

    @Test("A type change coerces the current selection to the new type")
    func typeChangeCoercesSelection() {
        let pick = CategoryLookup.categoryForTypeChange(
            to: .income, selected: (CategoryID(rawValue: "cat_food"), SubcategoryID(rawValue: "cat_gro")),
            parsedType: .expense, rulesPick: (CategoryID(rawValue: "cat_food"), SubcategoryID(rawValue: "cat_gro")),
            in: transferFixture()
        )
        #expect(pick.category == nil)
        #expect(pick.subcategory == nil)
    }

    @Test("Returning to the parsed type restores the rules' pick when the selection doesn't fit")
    func typeChangeBackToParsedTypeRestoresRulesPick() {
        let rulesPick = (CategoryID(rawValue: "cat_tout"), SubcategoryID(rawValue: "cat_tout_acct"))
        // Transfer Out → Expense left no category; Transfer Out → Transfer In left the other root.
        for selected in [(CategoryID?.none, SubcategoryID?.none), (CategoryID(rawValue: "cat_tin"), nil)] {
            let pick = CategoryLookup.categoryForTypeChange(
                to: .transfer_out, selected: selected, parsedType: .transfer_out,
                rulesPick: (rulesPick.0, rulesPick.1), in: transferFixture()
            )
            #expect(pick.category?.rawValue == "cat_tout")
            #expect(pick.subcategory?.rawValue == "cat_tout_acct")
        }
    }

    @Test("Returning to the parsed type keeps a selection that already fits it")
    func typeChangeBackToParsedTypeKeepsFittingSelection() {
        let pick = CategoryLookup.categoryForTypeChange(
            to: .expense, selected: (CategoryID(rawValue: "cat_food"), SubcategoryID(rawValue: "cat_din")),
            parsedType: .expense, rulesPick: (CategoryID(rawValue: "cat_food"), SubcategoryID(rawValue: "cat_gro")),
            in: transferFixture()
        )
        #expect(pick.subcategory?.rawValue == "cat_din")
    }

    @Test("coerceCategory snaps a transfer type to its transfer root, dropping a non-transfer subcategory")
    func coerceTransferSnapsToRoot() {
        let cats = fixture()
        // A transfer type ignores whatever category/subcategory was passed and snaps.
        let inResult = CategoryLookup.coerceCategory(
            for: .transfer_in,
            category: CategoryID(rawValue: "cat_food"),
            subcategory: SubcategoryID(rawValue: "cat_gro"),
            in: cats
        )
        #expect(inResult.category?.rawValue == "cat_tin")
        #expect(inResult.subcategory == nil)

        let outResult = CategoryLookup.coerceCategory(
            for: .transfer_out,
            category: nil,
            subcategory: nil,
            in: cats
        )
        #expect(outResult.category?.rawValue == "cat_tout")
        #expect(outResult.subcategory == nil)
    }

    @Test("coerceCategory strips a transfer category from an expense/income type")
    func coerceStripsTransferFromNonTransfer() {
        let cats = fixture()
        let result = CategoryLookup.coerceCategory(
            for: .expense,
            category: CategoryID(rawValue: "cat_tin"),
            subcategory: nil,
            in: cats
        )
        #expect(result.category == nil)
        #expect(result.subcategory == nil)
    }

    @Test("coerceCategory strips a category of the other type (expense category on income)")
    func coerceStripsMismatchedType() {
        let cats = fixture()
        let result = CategoryLookup.coerceCategory(
            for: .income,
            category: CategoryID(rawValue: "cat_food"),
            subcategory: SubcategoryID(rawValue: "cat_gro"),
            in: cats
        )
        #expect(result.category == nil)
        #expect(result.subcategory == nil)
    }

    @Test("coerceCategory leaves a normal category untouched on a non-transfer type")
    func coercePassesThroughNormalCategory() {
        let cats = fixture()
        let result = CategoryLookup.coerceCategory(
            for: .expense,
            category: CategoryID(rawValue: "cat_food"),
            subcategory: SubcategoryID(rawValue: "cat_gro"),
            in: cats
        )
        #expect(result.category?.rawValue == "cat_food")
        #expect(result.subcategory?.rawValue == "cat_gro")
    }
}
