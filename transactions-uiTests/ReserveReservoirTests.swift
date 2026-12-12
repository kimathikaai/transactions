import Foundation
import Testing
@testable import transactions_ui

@Suite("Reservoir computations")
struct ReserveReservoirTests {

    // MARK: - Helpers

    private func tx(accountID: UUID, credit: Double = 0, debit: Double = 0) -> Transaction {
        Transaction(
            contentHash: UUID().uuidString,
            date: Date(timeIntervalSince1970: 0),
            details: "t",
            debit: debit, credit: credit,
            transactionType: debit > 0 ? .expense : .income,
            accountID: accountID
        )
    }

    // MARK: - netBalance

    @Test func netBalanceAddsInitialAndTransactions() {
        let a = Account(id: UUID(), name: "A", type: .chequing,
                        initialBalance: 100, csvFileName: "a.csv")
        let txs = [
            tx(accountID: a.id, credit: 50),
            tx(accountID: a.id, debit: 20),
        ]
        #expect(netBalance(of: a, transactions: txs) == 130)
    }

    @Test func netBalanceIgnoresOtherAccounts() {
        let a = Account(id: UUID(), name: "A", type: .chequing,
                        initialBalance: 500, csvFileName: "a.csv")
        let other = UUID()
        let txs = [
            tx(accountID: a.id, credit: 100),
            tx(accountID: other, credit: 9_999), // should be ignored
        ]
        #expect(netBalance(of: a, transactions: txs) == 600)
    }

    @Test func netBalanceEqualsInitialWhenNoTransactions() {
        let a = Account(id: UUID(), name: "A", type: .savings,
                        initialBalance: 1_200, csvFileName: "a.csv")
        #expect(netBalance(of: a, transactions: []) == 1_200)
    }

    // MARK: - reservoirSources / isReservoirSource

    @Test func reservoirSourcesExcludesDebt() {
        let cheq = Account(id: UUID(), name: "C", type: .chequing, initialBalance: 0, csvFileName: "c.csv")
        let debt = Account(id: UUID(), name: "D", type: .debt,     initialBalance: 0, csvFileName: "d.csv")
        let sources = reservoirSources([cheq, debt])
        #expect(sources == [cheq])
    }

    @Test func reservoirSourcesIncludesAllNonDebtTypes() {
        let chq = Account(id: UUID(), name: "Chequing",   type: .chequing,   initialBalance: 1, csvFileName: "c.csv")
        let sav = Account(id: UUID(), name: "Savings",    type: .savings,    initialBalance: 1, csvFileName: "s.csv")
        let inv = Account(id: UUID(), name: "TFSA",       type: .investment, initialBalance: 1, csvFileName: "t.csv")
        let cc  = Account(id: UUID(), name: "Visa",       type: .debt,       initialBalance: 0, csvFileName: "v.csv")
        let sources = reservoirSources([chq, sav, inv, cc])
        #expect(sources.count == 3)
        #expect(!sources.contains { $0.type == .debt })
    }

    @Test func isReservoirSourceFlagReflectsType() {
        let chq = Account(id: UUID(), name: "Chequing",   type: .chequing,   initialBalance: 0, csvFileName: "c.csv")
        let sav = Account(id: UUID(), name: "Savings",    type: .savings,    initialBalance: 0, csvFileName: "s.csv")
        let inv = Account(id: UUID(), name: "TFSA",       type: .investment, initialBalance: 0, csvFileName: "t.csv")
        let cc  = Account(id: UUID(), name: "Visa",       type: .debt,       initialBalance: 0, csvFileName: "v.csv")
        #expect(chq.isReservoirSource)
        #expect(sav.isReservoirSource)
        #expect(inv.isReservoirSource)
        #expect(!cc.isReservoirSource)
    }

    // MARK: - held

    @Test func heldReturnsAmountForReserve() {
        let reserveID = UUID()
        let heldByReserve = [reserveID: 5_000.0, UUID(): 999]
        #expect(held(of: reserveID, in: heldByReserve) == 5_000)
    }

    @Test func heldIsZeroWhenAbsent() {
        #expect(held(of: UUID(), in: [UUID(): 100]) == 0)
    }

    // MARK: - Headroom tolerance

    @Test func fitsAcceptsExactSumDespiteFloatDrift() {
        #expect(fits(300.30, within: 100.10 + 200.20))
    }

    @Test func fitsRejectsMoreThanACentOver() {
        #expect(!fits(300.32, within: 300.30))
    }

    // MARK: - Over-reservation

    @Test func summaryIsOverReservedWhenUnreservedIsNegative() {
        #expect(ReservoirSummary(balance: 1_000, reserved: 1_200, unreserved: -200).isOverReserved)
    }

    @Test func summaryIsNotOverReservedAtZeroFree() {
        #expect(!ReservoirSummary(balance: 1_000, reserved: 1_000, unreserved: 0).isOverReserved)
    }
}
