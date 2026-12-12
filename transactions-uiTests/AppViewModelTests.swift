import Foundation
import Testing
@testable import transactions_ui

@Suite("AppViewModel")
struct AppViewModelTests {

    private func makeVM(dir: TempDataDirectory) -> AppViewModel {
        AppViewModel(
            accountStore: AccountStore(fileURL: dir.file("accounts.json")),
            reserveStore: ReserveStore(fileURL: dir.file("reserves.json")),
            reserveEventStore: ReserveEventStore(fileURL: dir.file("reserveEvents.json")),
            editStore: EditStore(fileURL: dir.file("edits.json")),
            categoryStore: CategoryStore(fileURL: dir.file("categories.json")),
            reimbursementStore: ReimbursementStore(fileURL: dir.file("reimbursements.json")),
            linkStore: LinkStore(fileURL: dir.file("links.json")),
            csvDirectory: dir.file("csv")
        )
    }

    // MARK: - Account creation

    @Test("createAccount persists across instances")
    func createAccountPersistsAcrossInstances() {
        let dir = TempDataDirectory()
        let vm1 = makeVM(dir: dir)
        let acct = Account(id: UUID(), name: "New", type: .chequing,
                           initialBalance: 0, csvFileName: "new.csv")
        _ = vm1.createAccount(acct)
        #expect(vm1.accounts.contains(acct))

        let vm2 = makeVM(dir: dir)
        #expect(vm2.accounts.contains(acct))
    }

    @Test("fresh VM with empty store has no accounts")
    func emptyStoreHasNoAccounts() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        #expect(vm.accounts.isEmpty)
    }

    // MARK: - Account updates

    @Test("updateAccount writes draft fields back and persists across instances")
    func updateAccountWritesFields() {
        let dir = TempDataDirectory()
        let vm1 = makeVM(dir: dir)
        let acct = Account(id: UUID(), name: "Chequing", type: .chequing,
                           initialBalance: 0, csvFileName: "chequing.csv")
        _ = vm1.createAccount(acct)

        var draft = AccountDraft()
        draft.name = "Renamed Chequing"
        draft.type = .savings
        draft.initialBalance = 999.99
        _ = vm1.updateAccount(acct, with: draft)

        let vm2 = makeVM(dir: dir)
        let loaded = vm2.accounts.first { $0.id == acct.id }
        #expect(loaded?.name == "Renamed Chequing")
        #expect(loaded?.type == .savings)
        #expect(loaded?.initialBalance == 999.99)
    }

    // MARK: - Account deletion

    @Test("deleteAccount keeps reserve events")
    func deleteAccountKeepsReserveEvents() throws {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let uid = UUID().uuidString
        let chq = Account(id: UUID(), name: "Chequing", type: .chequing,
                          initialBalance: 1_000, csvFileName: "chq_\(uid).csv")
        let sav = Account(id: UUID(), name: "Savings", type: .savings,
                          initialBalance: 500, csvFileName: "sav_\(uid).csv")
        let reserve = Reserve(id: UUID(), name: "House", emoji: "🏠", colorHex: "#80b1d3")
        _ = vm.createAccount(chq)
        _ = vm.createAccount(sav)
        _ = vm.upsertReserve(reserve)
        try vm.claim(amount: 1_200, to: reserve)

        _ = vm.deleteAccount(sav)
        #expect(vm.accounts.contains(sav) == false)
        #expect(vm.reserveEvents.count == 1)
        #expect(vm.heldByReserve[reserve.id] == 1_200)
        #expect(vm.reservoirSummary.unreserved == -200)
    }

    @Test("deleteAccount persists removal across instances")
    func deleteAccountPersistsAcrossInstances() {
        let dir = TempDataDirectory()
        let vm1 = makeVM(dir: dir)
        let acct = Account(id: UUID(), name: "Temp", type: .chequing,
                           initialBalance: 0, csvFileName: "temp.csv")
        _ = vm1.createAccount(acct)
        #expect(vm1.accounts.contains(acct))

        _ = vm1.deleteAccount(acct)

        let vm2 = makeVM(dir: dir)
        #expect(vm2.accounts.contains(acct) == false)
    }

    // MARK: - Edit lifecycle

    @Test("saveEdit creates edit row and persists across instances")
    func saveEditPersistsAcrossInstances() {
        let dir = TempDataDirectory()
        let vm1 = makeVM(dir: dir)
        let tx = Transaction(
            contentHash: "hash-\(UUID().uuidString)",
            date: Date(timeIntervalSince1970: 0),
            details: "STARBUCKS", debit: 5.50, credit: 0,
            transactionType: .expense, accountID: UUID()
        )
        _ = vm1.saveEdit(for: tx, category: CategoryID(rawValue: "food"),
                         subcategory: nil, notes: "coffee")
        #expect(vm1.rowCounts().edits == 1)

        let vm2 = makeVM(dir: dir)
        #expect(vm2.rowCounts().edits == 1)
    }

    @Test("saveEdit twice upserts — row count stays at 1")
    func saveEditUpdatesInPlace() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let tx = Transaction(
            contentHash: "hash-\(UUID().uuidString)",
            date: Date(timeIntervalSince1970: 0),
            details: "SHOPPERS", debit: 12.00, credit: 0,
            transactionType: .expense, accountID: UUID()
        )
        _ = vm.saveEdit(for: tx, category: CategoryID(rawValue: "food"),
                        subcategory: nil, notes: "v1")
        _ = vm.saveEdit(for: tx, category: CategoryID(rawValue: "entertainment"),
                        subcategory: nil, notes: "v2")
        #expect(vm.rowCounts().edits == 1)

        let vm2 = makeVM(dir: dir)
        #expect(vm2.rowCounts().edits == 1)
    }

    @Test("clearEdit removes the edit row and persists across instances")
    func saveEditThenClearEdit() {
        let dir = TempDataDirectory()
        let vm1 = makeVM(dir: dir)
        let tx = Transaction(
            contentHash: "hash-\(UUID().uuidString)",
            date: Date(timeIntervalSince1970: 0),
            details: "TIM HORTONS", debit: 3.00, credit: 0,
            transactionType: .expense, accountID: UUID()
        )
        _ = vm1.saveEdit(for: tx, category: CategoryID(rawValue: "food"),
                         subcategory: nil, notes: "coffee")

        let vm2 = makeVM(dir: dir)
        #expect(vm2.rowCounts().edits == 1)

        _ = vm2.clearEdit(for: tx)
        let vm3 = makeVM(dir: dir)
        #expect(vm3.rowCounts().edits == 0)
    }

    @Test("clearEdit on a transaction without an edit is a no-op success")
    func clearEditNoOp() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let tx = Transaction(
            contentHash: "hash-\(UUID().uuidString)",
            date: Date(timeIntervalSince1970: 0),
            details: "NONE", debit: 1.00, credit: 0,
            transactionType: .expense, accountID: UUID()
        )
        let result = vm.clearEdit(for: tx)
        #expect(result)
        #expect(vm.rowCounts().edits == 0)
    }

    @Test("saveEdit with type override persists to store")
    func saveEditTypeOverridePersists() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let tx = Transaction(
            contentHash: "hash-\(UUID().uuidString)",
            date: Date(timeIntervalSince1970: 0),
            details: "PAYROLL", debit: 0, credit: 5.50,
            transactionType: .expense, accountID: UUID()
        )
        let ok = vm.saveEdit(for: tx, category: nil, subcategory: nil,
                             notes: nil, transactionType: .income)
        #expect(ok)
        #expect(vm.rowCounts().edits == 1)

        let vm2 = makeVM(dir: dir)
        #expect(vm2.rowCounts().edits == 1)
    }

    // MARK: - Transfer type ↔ category coercion (saveEdit)

    /// Seeds categories.json with one expense root and the two transfer roots,
    /// then returns a VM pointed at that dir. Reused by the coercion tests.
    private func seedTransferCategories(_ dir: TempDataDirectory) throws {
        let seed: [transactions_ui.Category] = [
            transactions_ui.Category(id: "cat_food", displayName: "Food", parent: nil,
                     color: "#8dd3c7", symbol: "fork.knife",
                     transactionType: .expense, patterns: []),
            transactions_ui.Category(id: "cat_tin", displayName: "Transfer In", parent: nil,
                     color: "#aec6cf", symbol: "arrow.down.circle.fill",
                     transactionType: .transfer_in, patterns: []),
            transactions_ui.Category(id: "cat_tout", displayName: "Transfer Out", parent: nil,
                     color: "#aec6cf", symbol: "arrow.up.circle.fill",
                     transactionType: .transfer_out, patterns: []),
        ]
        try AtomicJSONFile.encoder().encode(seed).write(to: dir.file("categories.json"))
    }

    /// Decodes the persisted edit record for a contentHash straight off disk.
    private func persistedEdit(_ dir: TempDataDirectory, _ hash: String) throws -> TransactionEdit? {
        let data = try Data(contentsOf: dir.file("edits.json"))
        let edits = try AtomicJSONFile.decoder().decode([String: TransactionEdit].self, from: data)
        return edits[hash]
    }

    @Test("saveEdit strips a transfer category from an expense transaction")
    func saveEditStripsTransferCategoryFromExpense() throws {
        let dir = TempDataDirectory()
        try seedTransferCategories(dir)
        let vm = makeVM(dir: dir)
        let hash = "hash-\(UUID().uuidString)"
        let tx = Transaction(
            contentHash: hash,
            date: Date(timeIntervalSince1970: 0),
            details: "SOBEYS", debit: 40.0, credit: 0,
            transactionType: .expense, accountID: UUID()
        )
        // User (or a bulk write) tries to attach the Transfer In category to an expense.
        let ok = vm.saveEdit(for: tx, category: CategoryID(rawValue: "cat_tin"),
                             subcategory: nil, notes: nil)
        #expect(ok)
        let stored = try persistedEdit(dir, hash)
        #expect(stored?.category == nil)
        #expect(stored?.subcategory == nil)
    }

    @Test("saveEdit with a transfer type override snaps to the transfer category")
    func saveEditTransferTypeSnapsToCategory() throws {
        let dir = TempDataDirectory()
        try seedTransferCategories(dir)
        let vm = makeVM(dir: dir)
        let hash = "hash-\(UUID().uuidString)"
        let tx = Transaction(
            contentHash: hash,
            date: Date(timeIntervalSince1970: 0),
            details: "E-TRANSFER", debit: 0, credit: 100.0,
            transactionType: .income, accountID: UUID()
        )
        // Override to a transfer type with a bogus category + subcategory — both should
        // be coerced to the matching transfer root and nil.
        let ok = vm.saveEdit(for: tx, category: CategoryID(rawValue: "cat_food"),
                             subcategory: SubcategoryID(rawValue: "cat_gro"),
                             notes: nil, transactionType: .transfer_in)
        #expect(ok)
        let stored = try persistedEdit(dir, hash)
        #expect(stored?.category?.rawValue == "cat_tin")
        #expect(stored?.subcategory == nil)
        #expect(stored?.transactionType == .transfer_in)
    }
    func clearEditRevertsType() {
        let dir = TempDataDirectory()
        let vm1 = makeVM(dir: dir)
        let tx = Transaction(
            contentHash: "hash-\(UUID().uuidString)",
            date: Date(timeIntervalSince1970: 0),
            details: "MISC", debit: 5.50, credit: 0,
            transactionType: .expense, accountID: UUID()
        )
        _ = vm1.saveEdit(for: tx, category: nil, subcategory: nil,
                         notes: nil, transactionType: .income)
        #expect(vm1.rowCounts().edits == 1)

        _ = vm1.clearEdit(for: tx)
        #expect(vm1.rowCounts().edits == 0)

        let vm2 = makeVM(dir: dir)
        #expect(vm2.rowCounts().edits == 0)
    }

    // MARK: - Reserves

    @Test("upsertReserve persists across instances")
    func upsertReservePersists() {
        let dir = TempDataDirectory()
        let vm1 = makeVM(dir: dir)
        // Use a whole-second createdAt so ISO-8601 round-trip preserves equality.
        let reserve = Reserve(id: UUID(), name: "House", emoji: "🏠",
                            colorHex: "#80b1d3", target: 10_000,
                            createdAt: Date(timeIntervalSince1970: 1_000_000))
        _ = vm1.upsertReserve(reserve)
        #expect(vm1.reserves.contains(reserve))

        let vm2 = makeVM(dir: dir)
        #expect(vm2.reserves.contains(reserve))
    }

    @Test("reserves list contains all inserted reserves and persists across instances")
    func reservesListedAndPersist() {
        let dir = TempDataDirectory()
        let vm1 = makeVM(dir: dir)
        let a = Reserve(id: UUID(), name: "A", emoji: "🅰️", colorHex: "#000", sortOrder: 2)
        let b = Reserve(id: UUID(), name: "B", emoji: "🅱️", colorHex: "#111", sortOrder: 0)
        let c = Reserve(id: UUID(), name: "C", emoji: "🆎", colorHex: "#222", sortOrder: 1)
        _ = vm1.upsertReserve(a)
        _ = vm1.upsertReserve(b)
        _ = vm1.upsertReserve(c)

        // The store preserves insertion order; verify all three are present.
        let vm2 = makeVM(dir: dir)
        let names = Set(vm2.reserves.map(\.name))
        #expect(names == Set(["A", "B", "C"]))
        #expect(vm2.reserves.count == 3)
    }

    // MARK: - Reservoir / reservations

    @Test("sourceBreakdown covers non-debt accounts only")
    func sourceBreakdownCoversNonDebtAccountsOnly() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let uid = UUID().uuidString
        _ = vm.createAccount(Account(id: UUID(), name: "Chequing", type: .chequing,
                                     initialBalance: 1_000, csvFileName: "chq_\(uid).csv"))
        _ = vm.createAccount(Account(id: UUID(), name: "Savings", type: .savings,
                                     initialBalance: 5_000, csvFileName: "sav_\(uid).csv"))
        _ = vm.createAccount(Account(id: UUID(), name: "Visa", type: .debt,
                                     initialBalance: -300, csvFileName: "cc_\(uid).csv"))

        #expect(vm.sourceBreakdown.map(\.account.name) == ["Savings", "Chequing"])
    }

    @Test("reservoirSummary aggregates over reservoir-eligible accounts only")
    func reservoirSummaryAggregates() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)

        // Use unique csvFileNames so the parser finds no matching CSVs — no transactions loaded.
        let uid = UUID().uuidString
        let chq = Account(id: UUID(), name: "Chequing", type: .chequing,
                          initialBalance: 1_000, csvFileName: "chq_\(uid).csv")
        let sav = Account(id: UUID(), name: "Savings", type: .savings,
                          initialBalance: 5_000, csvFileName: "sav_\(uid).csv")
        let debt = Account(id: UUID(), name: "Visa", type: .debt,
                           initialBalance: -300, csvFileName: "cc_\(uid).csv")
        let reserve = Reserve(id: UUID(), name: "House", emoji: "🏠", colorHex: "#80b1d3")

        _ = vm.createAccount(chq)
        _ = vm.createAccount(sav)
        _ = vm.createAccount(debt)
        _ = vm.upsertReserve(reserve)
        try? vm.claim(amount: 700, to: reserve)

        // debt is excluded (isReservoirSource == false); balance = 1_000 + 5_000 = 6_000.
        let summary = vm.reservoirSummary
        #expect(summary.balance == 6_000)
        #expect(summary.reserved == 700)
        #expect(summary.unreserved == 5_300)

    }

    @Test("claim then release round-trips reservation")
    func claimThenRelease() throws {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let uid = UUID().uuidString
        let acct = Account(id: UUID(), name: "Savings", type: .savings,
                           initialBalance: 2_000, csvFileName: "sav_\(uid).csv")
        let reserve = Reserve(id: UUID(), name: "Emergency", emoji: "🚨", colorHex: "#fb8072")
        _ = vm.createAccount(acct)
        _ = vm.upsertReserve(reserve)

        try vm.claim(amount: 500, to: reserve)
        #expect(vm.heldByReserve[reserve.id] == 500)

        try vm.release(amount: 500, from: reserve)
        #expect(vm.heldByReserve[reserve.id] == nil)
    }

    /// A VM with the given pool accounts (no CSVs) and one reserve.
    private func makePoolVM(dir: TempDataDirectory, balances: [(String, Double)]) -> (AppViewModel, Reserve) {
        let vm = makeVM(dir: dir)
        let uid = UUID().uuidString
        for (name, balance) in balances {
            _ = vm.createAccount(Account(id: UUID(), name: name, type: .savings,
                                         initialBalance: balance, csvFileName: "\(name)_\(uid).csv"))
        }
        let reserve = Reserve(id: UUID(), name: "Trip", emoji: "✈️", colorHex: "#bebada")
        _ = vm.upsertReserve(reserve)
        return (vm, reserve)
    }

    @Test("claim draws from the whole pool across accounts")
    func claimDrawsFromWholePool() throws {
        let dir = TempDataDirectory()
        let (vm, reserve) = makePoolVM(dir: dir, balances: [("Chequing", 1_000), ("Savings", 500)])

        try vm.claim(amount: 1_200, to: reserve)
        #expect(vm.heldByReserve[reserve.id] == 1_200)

        #expect(throws: ReserveError.insufficientFree(requested: 400, available: 300)) {
            try vm.claim(amount: 400, to: reserve)
        }
    }

    @Test("claim when over-reserved throws with negative available")
    func claimWhenOverReservedThrowsWithNegativeAvailable() throws {
        let dir = TempDataDirectory()
        let (vm, reserve) = makePoolVM(dir: dir, balances: [("Savings", 1_000)])
        try vm.claim(amount: 800, to: reserve)

        let account = try #require(vm.accounts.first)
        var draft = AccountDraft()
        draft.name = account.name
        draft.type = account.type
        draft.initialBalance = 500
        _ = vm.updateAccount(account, with: draft)

        #expect(throws: ReserveError.insufficientFree(requested: 10, available: -300)) {
            try vm.claim(amount: 10, to: reserve)
        }
    }

    @Test("release over held throws")
    func releaseOverHeldThrows() throws {
        let dir = TempDataDirectory()
        let (vm, reserve) = makePoolVM(dir: dir, balances: [("Savings", 1_000)])
        try vm.claim(amount: 100, to: reserve)

        #expect(throws: ReserveError.insufficientReservation(reserveID: reserve.id, requested: 150, available: 100)) {
            try vm.release(amount: 150, from: reserve)
        }
    }

    @Test("releasing exactly the held amount succeeds despite float drift")
    func releaseExactHeldDespiteFloatDrift() throws {
        let dir = TempDataDirectory()
        let (vm, reserve) = makePoolVM(dir: dir, balances: [("Savings", 1_000)])
        try vm.claim(amount: 100.10, to: reserve)
        try vm.claim(amount: 200.20, to: reserve)

        try vm.release(amount: 300.30, from: reserve)
        #expect(vm.heldByReserve[reserve.id] == nil)
    }

    @Test("load drops held amounts for a missing reserve with a warning")
    func loadDropsHeldForMissingReserve() throws {
        let dir = TempDataDirectory()
        try AtomicJSONFile.save(
            [ReserveEvent(reserveID: UUID(), type: .allocation, amount: 100)],
            to: dir.file("reserveEvents.json"))

        let vm = makeVM(dir: dir)
        #expect(vm.heldByReserve.isEmpty)
        #expect(vm.loadWarnings.contains { $0.scope == "reserveEvents" })
    }

    // MARK: - Reserve activity ledger

    @Test("claim with a note records a ledger event visible in activity")
    func claimRecordsActivityEvent() throws {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let uid = UUID().uuidString
        let acct = Account(id: UUID(), name: "Savings", type: .savings,
                           initialBalance: 2_000, csvFileName: "sav_\(uid).csv")
        let reserve = Reserve(id: UUID(), name: "Vacation", emoji: "🏖️", colorHex: "#80b1d3")
        _ = vm.createAccount(acct)
        _ = vm.upsertReserve(reserve)

        try vm.claim(amount: 300, to: reserve, note: "summer trip")

        #expect(vm.reserveEvents.count == 1)
        #expect(vm.reserveActivity.count == 1)
        let row = vm.reserveActivity[0]
        #expect(row.type == .allocation)
        #expect(row.amount == 300)
        #expect(row.note == "summer trip")
        #expect(row.reserveEmoji == "🏖️")
        #expect(row.reserveName == "Vacation")
    }

    @Test("activity rows carry reserveID so a single reserve's ledger can be isolated")
    func activityFiltersByReserveID() throws {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let uid = UUID().uuidString
        let acct = Account(id: UUID(), name: "Savings", type: .savings,
                           initialBalance: 5_000, csvFileName: "sav_\(uid).csv")
        let vacation = Reserve(id: UUID(), name: "Vacation", emoji: "🏖️", colorHex: "#80b1d3")
        let emergency = Reserve(id: UUID(), name: "Emergency", emoji: "🚨", colorHex: "#fb8072")
        _ = vm.createAccount(acct)
        _ = vm.upsertReserve(vacation)
        _ = vm.upsertReserve(emergency)

        try vm.claim(amount: 300, to: vacation, note: "trip")
        try vm.claim(amount: 100, to: emergency, note: "buffer")
        try vm.release(amount: 40, from: vacation, note: "refund")

        // Every row reports the reserve it belongs to.
        #expect(vm.reserveActivity.allSatisfy { $0.reserveID == vacation.id || $0.reserveID == emergency.id })

        let vacationRows = vm.reserveActivity.filter { $0.reserveID == vacation.id }
        let emergencyRows = vm.reserveActivity.filter { $0.reserveID == emergency.id }
        #expect(vacationRows.count == 2)
        #expect(emergencyRows.count == 1)
        #expect(vacationRows.allSatisfy { $0.reserveName == "Vacation" })
        #expect(emergencyRows.allSatisfy { $0.reserveName == "Emergency" })
    }

    @Test("activity is ordered newest-first")
    func activityNewestFirst() throws {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let uid = UUID().uuidString
        let acct = Account(id: UUID(), name: "Savings", type: .savings,
                           initialBalance: 2_000, csvFileName: "sav_\(uid).csv")
        let reserve = Reserve(id: UUID(), name: "Emergency", emoji: "🚨", colorHex: "#fb8072")
        _ = vm.createAccount(acct)
        _ = vm.upsertReserve(reserve)

        try vm.claim(amount: 100, to: reserve, note: "first")
        try vm.release(amount: 40, from: reserve, note: "second")

        #expect(vm.reserveActivity.count == 2)
        #expect(vm.reserveActivity[0].note == "second")   // most recent on top
        #expect(vm.reserveActivity[0].type == .release)
        #expect(vm.reserveActivity[1].note == "first")
    }

    @Test("deleteReserve cascades its events out of activity")
    func deleteReserveCascadesEvents() throws {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let uid = UUID().uuidString
        let acct = Account(id: UUID(), name: "Savings", type: .savings,
                           initialBalance: 2_000, csvFileName: "sav_\(uid).csv")
        let reserve = Reserve(id: UUID(), name: "Gone", emoji: "🗑️", colorHex: "#000")
        _ = vm.createAccount(acct)
        _ = vm.upsertReserve(reserve)
        try vm.claim(amount: 100, to: reserve, note: nil)
        #expect(vm.reserveEvents.count == 1)

        _ = vm.deleteReserve(id: reserve.id)
        #expect(vm.reserveEvents.isEmpty)
        #expect(vm.reserveActivity.isEmpty)
    }

    // MARK: - Reserve use

    /// Boot a VM with one expense transaction pre-seeded via a CSV + account on
    /// disk, plus a reserve funded from that account. Returns the VM, account,
    /// reserve, and the expense transaction's contentHash.
    private func makeVMWithExpense(
        dir: TempDataDirectory,
        initialBalance: Double = 2_000,
        claim: Double = 500,
        expenseAmount: Double = 50
    ) throws -> (vm: AppViewModel, acct: Account, reserve: Reserve, txHash: String) {
        let uid = UUID().uuidString
        let csvName = "sav_\(uid).csv"
        let csvDir = dir.file("csv")
        try FileManager.default.createDirectory(at: csvDir, withIntermediateDirectories: true)
        let csv = """
        Date,Details,Debit,Credit
        2026-01-15,COFFEE SHOP,\(expenseAmount),
        """
        try csv.write(to: csvDir.appendingPathComponent(csvName), atomically: true, encoding: .utf8)

        let acct = Account(id: UUID(), name: "Savings", type: .savings,
                           initialBalance: initialBalance, csvFileName: csvName)
        try AccountStore(fileURL: dir.file("accounts.json")).upsert(acct)

        let vm = makeVM(dir: dir)   // loadEverything parses the CSV at boot
        let reserve = Reserve(id: UUID(), name: "Vacation", emoji: "🏖️", colorHex: "#80b1d3", target: 2_000)
        _ = vm.upsertReserve(reserve)
        try vm.claim(amount: claim, to: reserve, note: nil)

        let tx = try #require(vm.expenseTransactions.first { $0.details == "COFFEE SHOP" })
        return (vm, acct, reserve, tx.id)
    }

    @Test("use records an activity row with the linked transaction resolved")
    func useRecordsLinkedActivityRow() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)
        let txDate = try #require(vm.expenseTransactions.first { $0.id == txHash }).date

        try vm.use(amount: 50, on: reserve,
                        transactionContentHash: txHash, note: "coffee run")

        let row = try #require(vm.reserveActivity.first { $0.type == .use })
        #expect(row.amount == 50)
        #expect(row.note == "coffee run")
        #expect(row.transactionContentHash == txHash)
        #expect(row.linkedDetails == "COFFEE SHOP")
        #expect(row.linkedDate == txDate)
    }

    @Test("use reduces reserved/held but leaves filled unchanged")
    func useReducesReservedNotFilled() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)

        let filledBefore = filled(of: reserve, heldByReserve: vm.heldByReserve, events: vm.reserveEvents)
        #expect(filledBefore == 500)

        try vm.use(amount: 50, on: reserve,
                        transactionContentHash: txHash, note: nil)

        // held drops by 50, used rises by 50, filled unchanged.
        #expect(held(of: reserve.id, in: vm.heldByReserve) == 450)
        #expect(used(of: reserve.id, events: vm.reserveEvents) == 50)
        #expect(filled(of: reserve, heldByReserve: vm.heldByReserve, events: vm.reserveEvents) == 500)
    }

    @Test("exercising an already-linked transaction throws")
    func useRejectsDoubleLink() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)
        try vm.use(amount: 50, on: reserve,
                        transactionContentHash: txHash, note: nil)
        #expect(throws: ReserveError.transactionAlreadyLinked(contentHash: txHash)) {
            try vm.use(amount: 50, on: reserve,
                            transactionContentHash: txHash, note: nil)
        }
    }

    @Test("deleteReserveEvent frees the linked transaction to be used again")
    func deleteReserveEventFreesTransaction() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)
        try vm.use(amount: 50, on: reserve,
                        transactionContentHash: txHash, note: nil)
        #expect(vm.usedTransactionIDs.contains(txHash))

        let useEvent = try #require(vm.reserveEvents.first { $0.type == .use })
        _ = vm.deleteReserveEvent(id: useEvent.id)

        #expect(!vm.usedTransactionIDs.contains(txHash))
        #expect(vm.reserveActivity.allSatisfy { $0.type != .use })
        // Held is restored, so it can be used again without throwing.
        #expect(held(of: reserve.id, in: vm.heldByReserve) == 500)
        try vm.use(amount: 50, on: reserve,
                        transactionContentHash: txHash, note: nil)
    }

    @Test("usageEvent resolves the .use event linking an expense, nil otherwise")
    func usageEventResolvesLink() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)

        #expect(vm.usageEvent(forExpense: txHash) == nil)

        try vm.use(amount: 50, on: reserve,
                   transactionContentHash: txHash, note: nil)

        let event = try #require(vm.usageEvent(forExpense: txHash))
        #expect(event.type == .use)
        #expect(event.reserveID == reserve.id)
        #expect(event.amount == 50)
        #expect(event.transactionContentHash == txHash)

        // After unlink it resolves to nil again.
        _ = vm.deleteReserveEvent(id: event.id)
        #expect(vm.usageEvent(forExpense: txHash) == nil)
    }

    // MARK: - Type lock (transaction modal)

    @Test("isTypeLocked is true for a used expense")
    func typeLockedWhenUsed() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)
        let tx = try #require(vm.transaction(withHash: txHash))
        #expect(!vm.isTypeLocked(tx))

        try vm.use(amount: 50, on: reserve,
                   transactionContentHash: txHash, note: nil)
        #expect(vm.isTypeLocked(tx))
    }

    @Test("isTypeLocked covers both sides of a reimbursement")
    func typeLockedWhenReimbursed() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let expense = Transaction(
            contentHash: "hash-exp-\(UUID().uuidString)", date: Date(timeIntervalSince1970: 0),
            details: "GLOBEX DINNER", debit: 60, credit: 0,
            transactionType: .expense, accountID: UUID()
        )
        let income = Transaction(
            contentHash: "hash-inc-\(UUID().uuidString)", date: Date(timeIntervalSince1970: 0),
            details: "E-TRANSFER JANE DOE", debit: 0, credit: 30,
            transactionType: .income, accountID: UUID()
        )
        #expect(!vm.isTypeLocked(expense))
        #expect(!vm.isTypeLocked(income))

        #expect(vm.linkReimbursement(expense: expense, toIncome: income))
        #expect(vm.isTypeLocked(expense))
        #expect(vm.isTypeLocked(income))
    }

    @Test("deleteReserveEvent refuses to delete an allocation event")
    func deleteReserveEventRejectsAllocation() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, _) = try makeVMWithExpense(dir: dir)

        let allocation = try #require(vm.reserveEvents.first { $0.type == .allocation })
        let didDelete = vm.deleteReserveEvent(id: allocation.id)

        #expect(didDelete == false)
        #expect(vm.reserveEvents.contains { $0.id == allocation.id })
        #expect(vm.reserveActivity.contains { $0.id == allocation.id })
        // Held balance untouched by the rejected deletion.
        #expect(held(of: reserve.id, in: vm.heldByReserve) == 500)
    }

    @Test("deleteReserveEvent refuses to delete a release event")
    func deleteReserveEventRejectsRelease() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, _) = try makeVMWithExpense(dir: dir)
        try vm.release(amount: 200, from: reserve, note: nil)

        let releaseEvent = try #require(vm.reserveEvents.first { $0.type == .release })
        let didDelete = vm.deleteReserveEvent(id: releaseEvent.id)

        #expect(didDelete == false)
        #expect(vm.reserveEvents.contains { $0.id == releaseEvent.id })
        #expect(vm.reserveActivity.contains { $0.id == releaseEvent.id })
        // Held balance still reflects the release (500 allocated − 200 released).
        #expect(held(of: reserve.id, in: vm.heldByReserve) == 300)
    }

    @Test("an use event with an unresolvable hash renders as unlinked")
    func useUnlinkedWhenHashUnresolvable() throws {
        let dir = TempDataDirectory()
        let uid = UUID().uuidString
        let acct = Account(id: UUID(), name: "Savings", type: .savings,
                           initialBalance: 2_000, csvFileName: "sav_\(uid).csv")
        let reserve = Reserve(id: UUID(), name: "Vacation", emoji: "🏖️", colorHex: "#80b1d3")
        try AccountStore(fileURL: dir.file("accounts.json")).upsert(acct)
        try ReserveStore(fileURL: dir.file("reserves.json")).upsert(reserve)
        // Pre-seed an event log: an allocation and an use linked to a hash
        // that no live transaction will ever produce.
        try AtomicJSONFile.save([
            ReserveEvent(reserveID: reserve.id, type: .allocation, amount: 100),
            ReserveEvent(reserveID: reserve.id, type: .use, amount: 30,
                         transactionContentHash: "ghost-hash"),
        ], to: dir.file("reserveEvents.json"))

        let vm = makeVM(dir: dir)
        let row = try #require(vm.reserveActivity.first { $0.type == .use })
        #expect(row.transactionContentHash == "ghost-hash")
        #expect(row.linkedDetails == nil)
        #expect(row.linkedDate == nil)
    }

    // MARK: - Reserve activity links

    /// Pre-seed an allocation carrying a hash no live transaction will produce.
    private func makeVMWithGhostAllocation(dir: TempDataDirectory, note: String? = nil) throws -> AppViewModel {
        let acct = Account(id: UUID(), name: "Savings", type: .savings,
                           initialBalance: 2_000, csvFileName: "sav_\(UUID().uuidString).csv")
        let reserve = Reserve(id: UUID(), name: "Tithe", emoji: "🙏", colorHex: "#80b1d3")
        try AccountStore(fileURL: dir.file("accounts.json")).upsert(acct)
        try ReserveStore(fileURL: dir.file("reserves.json")).upsert(reserve)
        try AtomicJSONFile.save([
            ReserveEvent(reserveID: reserve.id, type: .allocation, amount: 100,
                         note: note, transactionContentHash: "ghost-hash"),
        ], to: dir.file("reserveEvents.json"))
        return makeVM(dir: dir)
    }

    @Test("claim stores an optional transaction link")
    func claimStoresOptionalLink() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)
        try vm.claim(amount: 100, to: reserve, note: nil, transactionContentHash: txHash)

        let event = try #require(vm.reserveEvents.last)
        #expect(event.type == .allocation)
        #expect(event.transactionContentHash == txHash)
        let row = try #require(vm.reserveActivity.first { $0.id == event.id })
        #expect(row.linkedDetails == "COFFEE SHOP")
    }

    @Test("release stores an optional transaction link")
    func releaseStoresOptionalLink() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)
        try vm.release(amount: 50, from: reserve, note: nil, transactionContentHash: txHash)

        let event = try #require(vm.reserveEvents.last)
        #expect(event.type == .release)
        #expect(event.transactionContentHash == txHash)
        #expect(held(of: reserve.id, in: vm.heldByReserve) == 450)
    }

    @Test("one transaction can back many add/release activities without being used")
    func oneTransactionBacksManyActivities() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)
        try vm.claim(amount: 100, to: reserve, note: nil, transactionContentHash: txHash)
        try vm.claim(amount: 100, to: reserve, note: nil, transactionContentHash: txHash)
        try vm.release(amount: 30, from: reserve, note: nil, transactionContentHash: txHash)

        #expect(vm.reserveEvents(linkedTo: txHash).count == 3)
        #expect(vm.usedTransactionIDs.isEmpty)
    }

    @Test("an expense linked to an allocation can still be used")
    func allocationLinkDoesNotBlockUse() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)
        try vm.claim(amount: 100, to: reserve, note: nil, transactionContentHash: txHash)
        try vm.use(amount: 50, on: reserve, transactionContentHash: txHash, note: nil)

        #expect(vm.reserveEvents(linkedTo: txHash).count == 2)
        #expect(vm.usageEvent(forExpense: txHash)?.type == .use)
    }

    @Test("setReserveEventLink persists across instances")
    func setLinkPersistsAcrossInstances() throws {
        let dir = TempDataDirectory()
        let (vm, _, _, txHash) = try makeVMWithExpense(dir: dir)
        let allocation = try #require(vm.reserveEvents.first { $0.type == .allocation })

        #expect(vm.setReserveEventLink(eventID: allocation.id, hash: txHash))

        let vm2 = makeVM(dir: dir)
        #expect(vm2.reserveEvents.first { $0.id == allocation.id }?.transactionContentHash == txHash)
    }

    @Test("clearing an allocation's link keeps the event and balances")
    func clearingLinkKeepsBalances() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)
        let allocation = try #require(vm.reserveEvents.first { $0.type == .allocation })
        #expect(vm.setReserveEventLink(eventID: allocation.id, hash: txHash))

        #expect(vm.setReserveEventLink(eventID: allocation.id, hash: nil))

        let event = try #require(vm.reserveEvents.first { $0.id == allocation.id })
        #expect(event.transactionContentHash == nil)
        #expect(held(of: reserve.id, in: vm.heldByReserve) == 500)
    }

    @Test("setReserveEventLink refuses a use event")
    func setLinkRefusesUse() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)
        try vm.use(amount: 50, on: reserve, transactionContentHash: txHash, note: nil)
        let useEvent = try #require(vm.reserveEvents.first { $0.type == .use })

        #expect(vm.setReserveEventLink(eventID: useEvent.id, hash: nil) == false)
        #expect(vm.reserveEvents.first { $0.id == useEvent.id }?.transactionContentHash == txHash)
    }

    @Test("setReserveEventLink returns false for an unknown event")
    func setLinkUnknownEventReturnsFalse() throws {
        let dir = TempDataDirectory()
        let (vm, _, _, txHash) = try makeVMWithExpense(dir: dir)
        let before = vm.reserveEvents

        #expect(vm.setReserveEventLink(eventID: UUID(), hash: txHash) == false)
        #expect(vm.reserveEvents == before)
    }

    @Test("danglingReserveLinks covers allocations whose transaction no longer resolves")
    func danglingCoversAllocation() throws {
        let dir = TempDataDirectory()
        let vm = try makeVMWithGhostAllocation(dir: dir)

        let dangling = try #require(vm.danglingReserveLinks.first)
        #expect(vm.danglingReserveLinks.count == 1)
        #expect(dangling.type == .allocation)
        #expect(dangling.contentHash == "ghost-hash")
        #expect(dangling.reserveName == "Tithe")
    }

    @Test("a linked allocation's activity info is the linked transaction")
    func infoLinkedForAllocation() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, txHash) = try makeVMWithExpense(dir: dir)
        try vm.claim(amount: 100, to: reserve, note: "pay", transactionContentHash: txHash)

        let row = try #require(vm.reserveActivity.first { $0.transactionContentHash == txHash })
        #expect(row.info == .linked(details: "COFFEE SHOP"))
    }

    @Test("an unlinked activity's info is its note")
    func infoNoteWhenUnlinked() throws {
        let dir = TempDataDirectory()
        let (vm, _, reserve, _) = try makeVMWithExpense(dir: dir)
        try vm.claim(amount: 100, to: reserve, note: "trip")

        let row = try #require(vm.reserveActivity.first { $0.note == "trip" })
        #expect(row.info == .note("trip"))
    }

    @Test("a dangling link wins over the note in activity info")
    func infoPrefersDanglingOverNote() throws {
        let dir = TempDataDirectory()
        let vm = try makeVMWithGhostAllocation(dir: dir, note: "pay")

        let row = try #require(vm.reserveActivity.first)
        #expect(row.info == .dangling)
    }

    // MARK: - Categories

    @Test("AppViewModel loads categories.json into `categories` on init")
    func loadsCategories() throws {
        let dir = TempDataDirectory()
        let seed: [transactions_ui.Category] = [
            transactions_ui.Category(id: "cat_food", displayName: "Food", parent: nil,
                     color: "#8dd3c7", symbol: "fork.knife",
                     transactionType: .expense, patterns: [])
        ]
        try JSONEncoder().encode(seed).write(to: dir.file("categories.json"))

        let vm = AppViewModel(
            accountStore:    AccountStore(fileURL: dir.file("accounts.json")),
            reserveStore:     ReserveStore(fileURL: dir.file("reserves.json")),
            reserveEventStore: ReserveEventStore(fileURL: dir.file("reserveEvents.json")),
            editStore:       EditStore(fileURL: dir.file("edits.json")),
            categoryStore:   CategoryStore(fileURL: dir.file("categories.json")),
            csvDirectory:    dir.file("csv")
        )
        #expect(vm.categories.map(\.id) == ["cat_food"])
    }

    @Test("categoryValidation surfaces broken edits and stale refs on load")
    func categoryValidationOnLoad() throws {
        let dir = TempDataDirectory()
        defer { dir.cleanup() }

        // Create categories file with one valid category
        let catURL = dir.file("categories.json")
        try JSONEncoder().encode([
            transactions_ui.Category(id: "cat_food", displayName: "Food", parent: nil,
                                     color: "#000", symbol: "folder",
                                     transactionType: .expense, patterns: [])
        ]).write(to: catURL)

        // Create edits file with a broken edit (references non-existent category)
        let editURL = dir.file("edits.json")
        let editsData: [String: TransactionEdit] = [
            "orphan_hash": TransactionEdit(category: CategoryID(rawValue: "cat_ghost"))
        ]
        try AtomicJSONFile.encoder().encode(editsData).write(to: editURL)

        let csvDir = dir.file("csv")
        try FileManager.default.createDirectory(at: csvDir, withIntermediateDirectories: true)

        let vm = AppViewModel(
            accountStore:    AccountStore(fileURL: dir.file("accounts.json")),
            reserveStore:     ReserveStore(fileURL: dir.file("reserves.json")),
            reserveEventStore: ReserveEventStore(fileURL: dir.file("reserveEvents.json")),
            editStore:       EditStore(fileURL: editURL),
            categoryStore:   CategoryStore(fileURL: catURL),
            csvDirectory:    csvDir
        )

        #expect(vm.categoryValidation.brokenEdits.count == 1)
        #expect(vm.categoryValidation.brokenEdits[0].referencedID == "cat_ghost")
        #expect(vm.categoryValidation.staleRefs.map(\.contentHash) == ["orphan_hash"])
    }

    // MARK: - Reimbursement derived lookups

    /// Seeds the reimbursement store file directly (no VM mutation exists yet),
    /// then verifies the VM loads and exposes the derived lookups.
    @Test("reimbursement links load and drive claimed/remaining/hashes")
    func reimbursementDerivedLookups() throws {
        let dir = TempDataDirectory()
        // Two expenses reimbursed from the same $200 income, plus one from another.
        let links: [String: ReimbursementLink] = [
            "expense-1": ReimbursementLink(reimbursementHash: "income-A", amount: 30),
            "expense-2": ReimbursementLink(reimbursementHash: "income-A", amount: 50),
            "expense-3": ReimbursementLink(reimbursementHash: "income-B", amount: 10)
        ]
        try AtomicJSONFile.save(links, to: dir.file("reimbursements.json"))

        let vm = makeVM(dir: dir)

        #expect(vm.reimbursementLinks.count == 3)
        #expect(vm.reimbursedExpenseHashes == ["expense-1", "expense-2", "expense-3"])
        #expect(vm.reimbursementLinks(forExpense: "expense-2").map(\.amount) == [50])
        #expect(vm.reimbursementLinks(forExpense: "missing").isEmpty)

        // income-A: 30 + 50 = 80 claimed.
        #expect(vm.claimed(forReimbursement: "income-A") == 80)
        #expect(vm.claimed(forReimbursement: "income-B") == 10)
        #expect(vm.claimed(forReimbursement: "income-unused") == 0)

        // Remaining against a $200 capacity, floored at zero.
        #expect(vm.remaining(forReimbursement: "income-A", capacity: 200) == 120)
        #expect(vm.remaining(forReimbursement: "income-B", capacity: 200) == 190)
        // Over-claimed capacity never goes negative.
        #expect(vm.remaining(forReimbursement: "income-A", capacity: 50) == 0)
    }

    @Test("fresh VM has no reimbursement links")
    func emptyReimbursements() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        #expect(vm.reimbursementLinks.isEmpty)
        #expect(vm.reimbursedExpenseHashes.isEmpty)
        #expect(vm.claimed(forReimbursement: "anything") == 0)
    }

    // MARK: - Reimbursement mutations

    private func expenseTx(_ hash: String, _ amount: Double) -> Transaction {
        Transaction(contentHash: hash, date: Date(timeIntervalSince1970: 0), details: "e",
                    debit: amount, credit: 0, transactionType: .expense, accountID: UUID())
    }

    private func incomeTx(_ hash: String, _ amount: Double) -> Transaction {
        Transaction(contentHash: hash, date: Date(timeIntervalSince1970: 0), details: "i",
                    debit: 0, credit: amount, transactionType: .income, accountID: UUID())
    }

    @Test("link uses min(expense, remaining) for full coverage and persists")
    func linkFullCoverage() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        #expect(vm.linkReimbursement(expense: expenseTx("e1", 100), toIncome: incomeTx("inc", 200)))
        #expect(vm.reimbursementLinks(forExpense: "e1").first?.amount == 100)
        #expect(vm.reimbursementLinks(forExpense: "e1").first?.reimbursementHash == "inc")
        #expect(vm.claimed(forReimbursement: "inc") == 100)
        #expect(vm.remaining(forReimbursement: "inc", capacity: 200) == 100)

        let vm2 = makeVM(dir: dir)
        #expect(vm2.reimbursementLinks(forExpense: "e1").first?.amount == 100)
    }

    @Test("link caps at remaining pool for partial coverage (US2)")
    func linkPartialCoverage() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        #expect(vm.linkReimbursement(expense: expenseTx("e1", 100), toIncome: incomeTx("inc", 60)))
        #expect(vm.reimbursementLinks(forExpense: "e1").first?.amount == 60)
        #expect(vm.remaining(forReimbursement: "inc", capacity: 60) == 0)
    }

    @Test("links draw down the same pool in order; exhausted pool blocks more (US7)")
    func linkOrderBasedDrawdown() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let inc = incomeTx("inc", 200)
        #expect(vm.linkReimbursement(expense: expenseTx("e1", 150), toIncome: inc))
        #expect(vm.reimbursementLinks(forExpense: "e1").first?.amount == 150)
        #expect(vm.linkReimbursement(expense: expenseTx("e2", 100), toIncome: inc))
        #expect(vm.reimbursementLinks(forExpense: "e2").first?.amount == 50)   // only 50 left
        #expect(vm.remaining(forReimbursement: "inc", capacity: 200) == 0)
        // Fully claimed → next link rejected.
        #expect(!vm.linkReimbursement(expense: expenseTx("e3", 20), toIncome: inc))
        #expect(vm.reimbursementLinks(forExpense: "e3").isEmpty)
    }

    @Test("linking a fully reimbursed expense to another income is rejected")
    func linkRejectsFullyReimbursedExpense() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        #expect(vm.linkReimbursement(expense: expenseTx("e1", 50), toIncome: incomeTx("a", 100)))
        #expect(!vm.linkReimbursement(expense: expenseTx("e1", 50), toIncome: incomeTx("b", 100)))
        #expect(vm.reimbursementLinks(forExpense: "e1").first?.reimbursementHash == "a")
    }

    @Test("a second income covers what the first left of an expense")
    func secondIncomeCoversRemainder() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let expense = expenseTx("e1", 2000)
        #expect(vm.linkReimbursement(expense: expense, toIncome: incomeTx("a", 40)))
        #expect(vm.linkReimbursement(expense: expense, toIncome: incomeTx("b", 50)))
        #expect(vm.reimbursementLinks(forExpense: "e1").map(\.reimbursementHash) == ["a", "b"])
        #expect(vm.reimbursementLinks(forExpense: "e1").map(\.amount) == [40, 50])
        #expect(vm.reimbursed(forExpense: "e1") == 90)
        #expect(vm.unreimbursed(forExpense: "e1", amount: 2000) == 1910)
    }

    @Test("a link takes only what the expense has left")
    func linkCapsAtExpenseRemainder() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let expense = expenseTx("e1", 100)
        #expect(vm.linkReimbursement(expense: expense, toIncome: incomeTx("a", 70)))
        #expect(vm.linkReimbursement(expense: expense, toIncome: incomeTx("b", 500)))
        #expect(vm.reimbursementLinks(forExpense: "e1").map(\.amount) == [70, 30])
        #expect(vm.unreimbursed(forExpense: "e1", amount: 100) == 0)
        #expect(vm.claimed(forReimbursement: "b") == 30)
    }

    @Test("unlinking one income leaves the expense's other links in place")
    func unlinkOnePairKeepsTheOthers() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let expense = expenseTx("e1", 2000)
        _ = vm.linkReimbursement(expense: expense, toIncome: incomeTx("a", 40))
        _ = vm.linkReimbursement(expense: expense, toIncome: incomeTx("b", 50))
        #expect(vm.unlinkReimbursement(expenseHash: "e1", incomeHash: "a"))
        #expect(vm.reimbursementLinks(forExpense: "e1").map(\.reimbursementHash) == ["b"])
        #expect(vm.reimbursedExpenseHashes == ["e1"])
        #expect(vm.claimed(forReimbursement: "a") == 0)
    }

    @Test("review rows for one expense's two links have distinct ids")
    func reviewRowsPerPair() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let expense = expenseTx("e1", 2000)
        _ = vm.linkReimbursement(expense: expense, toIncome: incomeTx("a", 40))
        _ = vm.linkReimbursement(expense: expense, toIncome: incomeTx("b", 50))
        #expect(Set(vm.reimbursementReview.map(\.id)).count == 2)
        #expect(Set(vm.reimbursementReview.map(\.incomeHash)) == ["a", "b"])
    }

    @Test("unlink frees the expense and returns amount to the pool (US12)")
    func unlinkFreesAndReleases() {
        let dir = TempDataDirectory()
        let vm = makeVM(dir: dir)
        let inc = incomeTx("inc", 200)
        _ = vm.linkReimbursement(expense: expenseTx("e1", 80), toIncome: inc)
        #expect(vm.claimed(forReimbursement: "inc") == 80)
        #expect(vm.unlinkReimbursement(expenseHash: "e1", incomeHash: "inc"))
        #expect(vm.reimbursementLinks(forExpense: "e1").isEmpty)
        #expect(vm.claimed(forReimbursement: "inc") == 0)
        // Freed → can link again.
        #expect(vm.linkReimbursement(expense: expenseTx("e1", 80), toIncome: inc))
    }

    @Test("linking sets the expense snapshot's isReimbursed flag; unlinking clears it")
    func reimbursedSnapshotFlag() throws {
        let dir = TempDataDirectory()
        let (vm, _, _, txHash) = try makeVMWithExpense(dir: dir)   // COFFEE SHOP expense loaded via CSV
        let expense = try #require(vm.expenseTransactions.first { $0.id == txHash }).transaction

        func expenseSnap() throws -> TransactionSnapshot {
            try #require(vm.transactionsByDateDesc.first { $0.id == txHash })
        }

        // Unlinked to start.
        #expect(try expenseSnap().isReimbursed == false)

        #expect(vm.linkReimbursement(expense: expense, toIncome: incomeTx("inc", 500)))
        #expect(try expenseSnap().isReimbursed == true)
        // Only the reimbursed expense row carries the flag.
        #expect(vm.transactionsByDateDesc.filter(\.isReimbursed).count == 1)

        #expect(vm.unlinkReimbursement(expenseHash: txHash, incomeHash: "inc"))
        #expect(try expenseSnap().isReimbursed == false)
    }

    // MARK: - Reimbursement, income side

    @Test("reimbursementLinks(forIncome:) lists the expenses an income covers, in link order")
    func reimbursementLinksForIncome() throws {
        let dir = TempDataDirectory()
        let links: [String: ReimbursementLink] = [
            "second": ReimbursementLink(reimbursementHash: "inc", amount: 20,
                                        linkedAt: Date(timeIntervalSince1970: 2_000)),
            "first": ReimbursementLink(reimbursementHash: "inc", amount: 10,
                                       linkedAt: Date(timeIntervalSince1970: 1_000)),
            "other": ReimbursementLink(reimbursementHash: "other-inc", amount: 5)
        ]
        try AtomicJSONFile.save(links, to: dir.file("reimbursements.json"))
        let vm = makeVM(dir: dir)

        let covered = vm.reimbursementLinks(forIncome: "inc")
        #expect(covered.map(\.expenseHash) == ["first", "second"])
        #expect(covered.map(\.link.amount) == [10, 20])
        #expect(vm.reimbursementLinks(forIncome: "unused").isEmpty)
    }

    @Test("an income that covers an expense carries the isReimbursed flag until unlinked")
    func incomeSnapshotFlagFollowsClaims() throws {
        let dir = TempDataDirectory()
        let (vm, expense, income) = try makeVMWithExpenseAndIncome(dir: dir)

        func incomeSnap() throws -> TransactionSnapshot {
            try #require(vm.transactionsByDateDesc.first { $0.id == income.contentHash })
        }

        #expect(try incomeSnap().isReimbursed == false)
        #expect(vm.linkReimbursement(expense: expense, toIncome: income))
        #expect(try incomeSnap().isReimbursed == true)
        #expect(vm.unlinkReimbursement(expenseHash: expense.contentHash, incomeHash: income.contentHash))
        #expect(try incomeSnap().isReimbursed == false)
    }

    // MARK: - Reimbursement review table (US10)

    /// Boot a VM with one expense and one income transaction pre-seeded via a
    /// CSV + account on disk, so the review table's hash resolution has live
    /// transactions to resolve against. Returns the underlying `Transaction`s.
    private func makeVMWithExpenseAndIncome(
        dir: TempDataDirectory
    ) throws -> (vm: AppViewModel, expense: Transaction, income: Transaction) {
        let uid = UUID().uuidString
        let csvName = "acct_\(uid).csv"
        let csvDir = dir.file("csv")
        try FileManager.default.createDirectory(at: csvDir, withIntermediateDirectories: true)
        let csv = """
        Date,Details,Debit,Credit
        2026-01-15,COFFEE SHOP,50,
        2026-01-10,WORK PAYOUT,,200
        """
        try csv.write(to: csvDir.appendingPathComponent(csvName), atomically: true, encoding: .utf8)

        let acct = Account(id: UUID(), name: "Savings", type: .savings,
                           initialBalance: 0, csvFileName: csvName)
        try AccountStore(fileURL: dir.file("accounts.json")).upsert(acct)

        let vm = makeVM(dir: dir)   // loadEverything parses the CSV at boot
        let expenseSnap = try #require(vm.expenseTransactions.first { $0.details == "COFFEE SHOP" })
        let incomeSnap = try #require(vm.incomeTransactions.first { $0.details == "WORK PAYOUT" })
        return (vm, expenseSnap.transaction, incomeSnap.transaction)
    }

    @Test("reimbursementReview is ordered newest-first by linkedAt")
    func reimbursementReviewNewestFirst() throws {
        let dir = TempDataDirectory()
        let links: [String: ReimbursementLink] = [
            "old": ReimbursementLink(reimbursementHash: "inc", amount: 10,
                                     linkedAt: Date(timeIntervalSince1970: 1_000)),
            "new": ReimbursementLink(reimbursementHash: "inc", amount: 20,
                                     linkedAt: Date(timeIntervalSince1970: 3_000)),
            "mid": ReimbursementLink(reimbursementHash: "inc", amount: 30,
                                     linkedAt: Date(timeIntervalSince1970: 2_000))
        ]
        try AtomicJSONFile.save(links, to: dir.file("reimbursements.json"))
        let vm = makeVM(dir: dir)

        #expect(vm.reimbursementReview.map(\.expenseHash) == ["new", "mid", "old"])
        // Snapshot amount survives even when no transaction resolves.
        #expect(vm.reimbursementReview.first?.amount == 20)
    }

    @Test("reimbursementReview resolves expense/source details from live transactions")
    func reimbursementReviewResolvesDetails() throws {
        let dir = TempDataDirectory()
        let (vm, expense, income) = try makeVMWithExpenseAndIncome(dir: dir)

        #expect(vm.linkReimbursement(expense: expense, toIncome: income))

        #expect(vm.reimbursementReview.count == 1)
        let row = try #require(vm.reimbursementReview.first)
        #expect(row.expenseHash == expense.contentHash)
        #expect(row.incomeHash == income.contentHash)
        #expect(row.expenseDetails == "COFFEE SHOP")
        #expect(row.expenseAccountName == "Savings")
        #expect(row.sourceDetails == "WORK PAYOUT")
        #expect(row.sourceDate == income.date)
        #expect(row.amount == 50)   // min(|expense| 50, remaining 200)
    }

    @Test("dangling link still renders and is flagged in danglingReimbursementLinks (US13)")
    func danglingReimbursementLinksDetectsMissing() throws {
        let dir = TempDataDirectory()
        // Neither hash resolves — no transactions are loaded.
        let links: [String: ReimbursementLink] = [
            "ghost-expense": ReimbursementLink(reimbursementHash: "ghost-income", amount: 42,
                                               linkedAt: Date(timeIntervalSince1970: 500))
        ]
        try AtomicJSONFile.save(links, to: dir.file("reimbursements.json"))
        let vm = makeVM(dir: dir)

        // Still renders in the review table; amount + date intact, details nil.
        let row = try #require(vm.reimbursementReview.first)
        #expect(row.amount == 42)
        #expect(row.expenseDetails == nil)
        #expect(row.sourceDetails == nil)

        // Flagged with both sides missing.
        #expect(vm.danglingReimbursementLinks.count == 1)
        let dangling = try #require(vm.danglingReimbursementLinks.first)
        #expect(dangling.expenseHash == "ghost-expense")
        #expect(dangling.reimbursementHash == "ghost-income")
        #expect(dangling.expenseMissing)
        #expect(dangling.sourceMissing)
    }
}
