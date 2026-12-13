import Foundation
import Testing
@testable import transactions_ui

@Suite("Source breakdown")
struct SourceBreakdownTests {

    private func acct(_ name: String) -> Account {
        Account(id: UUID(), name: name, type: .savings, initialBalance: 0, csvFileName: "")
    }

    private func breakdown(_ pairs: [(String, Double)]) -> [SourceBreakdownEntry] {
        sourceBreakdown(pairs.map { (account: acct($0.0), balance: $0.1) })
    }

    @Test func ordersPositiveBalancesDescending() {
        let entries = breakdown([("Chequing", 1_000), ("Savings", 3_000), ("TFSA", 2_000)])
        #expect(entries.map(\.account.name) == ["Savings", "TFSA", "Chequing"])
    }

    @Test func sharesAreOfPositiveTotal() {
        let entries = breakdown([("Savings", 3_000), ("Chequing", 1_000), ("Overdraft", -500)])
        let share = Dictionary(uniqueKeysWithValues: entries.map { ($0.account.name, $0.share) })
        #expect(share["Savings"] == 0.75)
        #expect(share["Chequing"] == 0.25)
        #expect(share["Overdraft"] == .some(nil))
    }

    @Test func zeroBalanceIsOmitted() {
        let entries = breakdown([("Savings", 1_000), ("Empty", 0)])
        #expect(entries.map(\.account.name) == ["Savings"])
    }

    @Test func negativeBalancesAreLastWithNoRamp() {
        let entries = breakdown([("B", -500), ("Savings", 1_000), ("A", -50)])
        #expect(entries.map(\.account.name) == ["Savings", "A", "B"])
        #expect(entries.dropFirst().allSatisfy { $0.share == nil && $0.rampPosition == nil })
    }

    @Test func rampPositionsAreRankSpaced() {
        let entries = breakdown([("Small", 1), ("Big", 10_000), ("Close", 9_999)])
        #expect(entries.map(\.rampPosition) == [0, 0.5, 1])
    }

    @Test func singlePositiveHasRampZero() {
        let entries = breakdown([("Savings", 500)])
        #expect(entries.first?.rampPosition == 0)
        #expect(entries.first?.share == 1)
    }

    @Test func tiedBalancesOrderByName() {
        let entries = breakdown([("Zeta", 1_000), ("Alpha", 1_000)])
        #expect(entries.map(\.account.name) == ["Alpha", "Zeta"])
    }

    @Test func allNonPositiveYieldsOnlyLegendOnlyRows() {
        let entries = breakdown([("A", -100), ("B", 0)])
        #expect(entries.map(\.account.name) == ["A"])
        #expect(entries.first?.share == .some(nil))
        #expect(entries.first?.rampPosition == .some(nil))
    }

    @Test func emptyInputYieldsEmpty() {
        #expect(sourceBreakdown([]).isEmpty)
    }
}
