import Foundation
import Testing
@testable import transactions_ui

struct ImportPipelineTests {

    private func date(_ s: String) -> Date {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.timeZone = TimeZone(identifier: "UTC")
        return fmt.date(from: s)!
    }

    private func makeAccount(name: String = "Test") -> Account {
        Account(name: name, type: .chequing, initialBalance: 0, csvFileName: "")
    }

    // Reusable fixture with two expense leaves, one transfer_in root, one
    // transfer_out root. No other categories — unmatched rows should surface
    // as (nil, nil).
    private func fixture() -> [transactions_ui.Category] {
        [
            transactions_ui.Category(id: "cat_food", displayName: "Food", parent: nil,
                     color: "#8dd3c7", symbol: "fork.knife",
                     transactionType: .expense, patterns: []),
            transactions_ui.Category(id: "cat_cafe", displayName: "Cafe", parent: "cat_food",
                     color: "#8dd3c7", symbol: "cup.and.saucer.fill",
                     transactionType: .expense, patterns: ["STARBUCKS"]),
            transactions_ui.Category(id: "cat_dining", displayName: "Dining", parent: "cat_food",
                     color: "#8dd3c7", symbol: "fork.knife",
                     transactionType: .expense, patterns: ["STAR"]),
            transactions_ui.Category(id: "cat_tin", displayName: "Transfer In", parent: nil,
                     color: "#aec6cf", symbol: "arrow.down.circle.fill",
                     transactionType: .transfer_in, patterns: []),
            transactions_ui.Category(id: "cat_tout", displayName: "Transfer Out", parent: nil,
                     color: "#aec6cf", symbol: "arrow.up.circle.fill",
                     transactionType: .transfer_out, patterns: []),
        ]
    }

    /// `fixture()` plus a transfer leaf under each root sharing one pattern, and
    /// an expense leaf listed first whose pattern also hits those rows.
    private func transferFixture() -> [transactions_ui.Category] {
        [
            transactions_ui.Category(id: "cat_fees", displayName: "Fees", parent: "cat_food",
                     color: "#8dd3c7", symbol: "fork.knife",
                     transactionType: .expense, patterns: ["TRANSFER"]),
        ] + fixture() + [
            transactions_ui.Category(id: "cat_tin_acct", displayName: "Received", parent: "cat_tin",
                     color: "#aec6cf", symbol: "arrow.down.circle.fill",
                     transactionType: .transfer_in, patterns: ["INTERNET TRANSFER"]),
            transactions_ui.Category(id: "cat_tout_acct", displayName: "Sent", parent: "cat_tout",
                     color: "#aec6cf", symbol: "arrow.up.circle.fill",
                     transactionType: .transfer_out, patterns: ["INTERNET TRANSFER", "QUESTRADE"]),
        ]
    }

    @Test("Debit becomes expense with negative amount")
    func debitIsExpense() throws {
        let acct = makeAccount()
        let rows = [BankRow(date: date("2025-01-10"), details: "STARBUCKS", debit: 5.50, credit: 0)]
        let txs = ImportPipeline.makeTransactions(from: rows, accountID: acct.id, categories: [])
        #expect(txs.count == 1)
        #expect(txs[0].transactionType == .expense)
        #expect(txs[0].amount == -5.50)
    }

    @Test("Credit becomes income with positive amount")
    func creditIsIncome() throws {
        let acct = makeAccount()
        let rows = [BankRow(date: date("2025-01-12"), details: "PAYROLL", debit: 0, credit: 2000.00)]
        let txs = ImportPipeline.makeTransactions(from: rows, accountID: acct.id, categories: [])
        #expect(txs[0].transactionType == .income)
        #expect(txs[0].amount == 2000.00)
    }

    @Test("Transfer patterns classify by side: debit rows try Transfer Out, credit rows Transfer In")
    func transferPatternsClassifyBySide() throws {
        let acct = makeAccount()
        let rows = [
            BankRow(date: date("2025-01-05"), details: "INTERNET TRANSFER TO SAVINGS", debit: 500, credit: 0),
            BankRow(date: date("2025-01-06"), details: "INTERNET TRANSFER FROM SAVINGS", debit: 0, credit: 500),
        ]
        let txs = ImportPipeline.makeTransactions(from: rows, accountID: acct.id, categories: transferFixture())
        #expect(txs.map(\.transactionType) == [.transfer_out, .transfer_in])
        #expect(txs.map(\.category?.rawValue) == ["cat_tout", "cat_tin"])
        #expect(txs.map(\.subcategory?.rawValue) == ["cat_tout_acct", "cat_tin_acct"])
    }

    @Test("Transfer patterns win over expense/income patterns wherever they sit in the catalog")
    func transferPatternsWinFirst() throws {
        let acct = makeAccount()
        let rows = [BankRow(date: date("2025-01-05"), details: "INTERNET TRANSFER", debit: 500, credit: 0)]
        let txs = ImportPipeline.makeTransactions(from: rows, accountID: acct.id, categories: transferFixture())
        #expect(txs[0].transactionType == .transfer_out)
        #expect(txs[0].subcategory?.rawValue == "cat_tout_acct")
    }

    @Test("A transfer pattern of the other direction never applies")
    func transferPatternOfOtherSideIsIgnored() throws {
        let acct = makeAccount()
        // QUESTRADE is only a Transfer Out pattern; a credit row stays income.
        let rows = [BankRow(date: date("2025-01-05"), details: "QUESTRADE", debit: 0, credit: 500)]
        let txs = ImportPipeline.makeTransactions(from: rows, accountID: acct.id, categories: transferFixture())
        #expect(txs[0].transactionType == .income)
        #expect(txs[0].category == nil)

        // And a Transfer In-only pattern never claims a debit row.
        let inOnly = transferFixture().filter { $0.id != "cat_tout_acct" }
        let debit = [BankRow(date: date("2025-01-05"), details: "INTERNET TRANSFER", debit: 500, credit: 0)]
        let out = ImportPipeline.makeTransactions(from: debit, accountID: acct.id, categories: inOnly)
        #expect(out[0].transactionType == .expense)
        #expect(out[0].subcategory?.rawValue == "cat_fees")
    }

    @Test("First matching leaf wins (source order across catalog)")
    func firstMatchWins() throws {
        let acct = makeAccount()
        let cats = fixture()
        let rows = [BankRow(date: date("2025-01-10"), details: "STARBUCKS", debit: 5.00, credit: 0)]
        let txs = ImportPipeline.makeTransactions(from: rows, accountID: acct.id, categories: cats)
        #expect(txs[0].category?.rawValue == "cat_food")
        #expect(txs[0].subcategory?.rawValue == "cat_cafe")
    }

    @Test("Unmatched non-transfer rows yield nil category/subcategory")
    func unmatchedIsNil() throws {
        let acct = makeAccount()
        let rows = [BankRow(date: date("2025-01-10"), details: "MYSTERY MERCHANT", debit: 1.00, credit: 0)]
        let txs = ImportPipeline.makeTransactions(from: rows, accountID: acct.id, categories: fixture())
        #expect(txs[0].category == nil)
        #expect(txs[0].subcategory == nil)
    }

    @Test("Without transfer patterns, transfer-looking rows stay expense/income")
    func noTransferPatternsMeansNoTransfers() throws {
        let acct = makeAccount()
        let rows = [BankRow(date: date("2025-01-05"), details: "INTERNET TRANSFER TO SAVINGS", debit: 500, credit: 0)]
        let txs = ImportPipeline.makeTransactions(from: rows, accountID: acct.id, categories: fixture())
        #expect(txs[0].transactionType == .expense)
        #expect(txs[0].category == nil)
    }
}
