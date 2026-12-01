import Foundation
import Testing
@testable import transactions_ui

@Suite("Subcategory breakdown")
struct SubcategoryBreakdownTests {

    // MARK: - Helpers

    private func snapshot(
        amount: Double,
        type: TransactionType = .expense,
        subcategory: SubcategoryID? = nil
    ) -> TransactionSnapshot {
        let category = CategoryID(rawValue: "cat_home")
        let tx = Transaction(
            contentHash: UUID().uuidString,
            date: Date(timeIntervalSince1970: 0),
            details: "row",
            debit: amount < 0 ? -amount : 0,
            credit: amount > 0 ? amount : 0,
            transactionType: type,
            category: category,
            accountID: UUID()
        )
        return TransactionSnapshot(
            transaction: tx,
            id: tx.id,
            date: tx.date,
            accountID: tx.accountID,
            accountName: "Chequing",
            details: tx.details,
            effectiveType: type,
            effectiveCategory: category,
            effectiveSubcategory: subcategory,
            effectiveAmount: amount,
            notes: nil,
            isEdited: false,
            isReimbursed: false,
            isUsed: false
        )
    }

    private let rent = SubcategoryID(rawValue: "sub_rent")
    private let util = SubcategoryID(rawValue: "sub_util")
    private let furn = SubcategoryID(rawValue: "sub_furn")

    // MARK: - Aggregation

    @Test("Groups by subcategory and sorts descending by amount")
    func groupsBySubcategoryDescending() {
        let result = SubcategoryBreakdownCard.breakdown(from: [
            snapshot(amount: -50, subcategory: rent),
            snapshot(amount: -20, subcategory: util),
            snapshot(amount: -30, subcategory: rent),
        ], type: .expense)

        #expect(result.total == 100)
        #expect(result.slices.map(\.id) == [rent, util])
        #expect(result.slices.map(\.amount) == [80, 20])
    }

    @Test("Rows without a subcategory land in the unassigned slice")
    func nilSubcategoryBecomesUnassignedSlice() {
        let result = SubcategoryBreakdownCard.breakdown(from: [
            snapshot(amount: -10, subcategory: nil),
        ], type: .expense)

        #expect(result.slices.count == 1)
        #expect(result.slices[0].id == .unassigned)
        #expect(result.slices[0].amount == 10)
    }

    @Test("Only the requested type is counted")
    func ignoresOtherTypes() {
        let result = SubcategoryBreakdownCard.breakdown(from: [
            snapshot(amount: -40, type: .expense, subcategory: rent),
            snapshot(amount: 500, type: .income, subcategory: rent),
            snapshot(amount: -300, type: .transfer_out, subcategory: rent),
        ], type: .expense)

        #expect(result.total == 40)
        #expect(result.slices.map(\.id) == [rent])
    }

    @Test("Equal amounts break ties by id so colours stay stable")
    func tiesBreakByIDForStableColours() {
        let result = SubcategoryBreakdownCard.breakdown(from: [
            snapshot(amount: -10, subcategory: util),
            snapshot(amount: -10, subcategory: furn),
            snapshot(amount: -10, subcategory: rent),
        ], type: .expense)

        #expect(result.slices.map(\.id) == [furn, rent, util])
    }

    @Test("The unassigned slice sorts after a real subcategory on a tie")
    func unassignedSortsAfterRealIDOnTie() {
        let result = SubcategoryBreakdownCard.breakdown(from: [
            snapshot(amount: -10, subcategory: nil),
            snapshot(amount: -10, subcategory: rent),
        ], type: .expense)

        #expect(result.slices.map(\.id) == [rent, .unassigned])
    }

    // MARK: - Gradient

    @Test("Gradient positions are evenly spaced from 0 to 1")
    func gradientPositionsEvenlySpaced() {
        #expect(SubcategoryBreakdownCard.gradientPositions(count: 3) == [0, 0.5, 1])
        #expect(SubcategoryBreakdownCard.gradientPositions(count: 1) == [0])
        #expect(SubcategoryBreakdownCard.gradientPositions(count: 0) == [])
    }

    @Test("The no-subcategory slice takes no gradient position")
    func noSubcategoryExcludedFromGradient() {
        let slices = [
            SubcategoryBreakdownCard.SubcategorySlice(id: rent, amount: 30, share: 0.5),
            SubcategoryBreakdownCard.SubcategorySlice(id: .unassigned, amount: 20, share: 0.3),
            SubcategoryBreakdownCard.SubcategorySlice(id: util, amount: 10, share: 0.2),
        ]

        #expect(SubcategoryBreakdownCard.colorPositions(for: slices) == [0, nil, 1])
    }

    // MARK: - Filter matching

    @Test("A real subcategory filter matches only that subcategory")
    func realFilterMatchesOnlyItself() {
        #expect(rent.matches(rent))
        #expect(!rent.matches(util))
        #expect(!rent.matches(nil))
    }

    @Test("The unassigned filter matches only rows with no subcategory")
    func unassignedFilterMatchesOnlyNil() {
        #expect(SubcategoryID.unassigned.matches(nil))
        #expect(!SubcategoryID.unassigned.matches(rent))
    }
}
