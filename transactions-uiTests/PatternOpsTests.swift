import Foundation
import Testing
@testable import transactions_ui

@Suite("Pattern ops (via AppViewModel)")
struct PatternOpsTests {

    private let accountID = UUID()

    /// Food › Groceries and Food › Dining (expense), one Chequing account whose CSV
    /// holds a single SOBEYS debit.
    private func makeVM(_ dir: TempDataDirectory, groceries: [String] = [], dining: [String] = []) throws -> AppViewModel {
        let seed: [transactions_ui.Category] = [
            .init(id: "cat_food", displayName: "Food", parent: nil, color: "#000", symbol: "folder",
                  transactionType: .expense, patterns: []),
            .init(id: "cat_gro", displayName: "Groceries", parent: "cat_food", color: "#000", symbol: "folder",
                  transactionType: .expense, patterns: groceries),
            .init(id: "cat_din", displayName: "Dining", parent: "cat_food", color: "#000", symbol: "folder",
                  transactionType: .expense, patterns: dining),
        ]
        try AtomicJSONFile.save(seed, to: dir.file("categories.json"))
        let account = Account(id: accountID, name: "Chequing", type: .chequing, initialBalance: 0, csvFileName: "chq.csv")
        try AtomicJSONFile.save([account], to: dir.file("accounts.json"))
        try FileManager.default.createDirectory(at: dir.file("csv"), withIntermediateDirectories: true)
        try "2026-01-05,SOBEYS #123,40.00,\n".write(to: dir.file("csv").appendingPathComponent("chq.csv"), atomically: true, encoding: .utf8)
        return AppViewModel(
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

    private func reload(_ dir: TempDataDirectory) -> AppViewModel {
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

    private func patterns(_ vm: AppViewModel, _ leaf: String) -> [String] {
        vm.categories.first { $0.id == leaf }?.patterns ?? []
    }

    @Test("Adding a pattern recategorizes and persists")
    func addPatternRecategorizesAndPersists() throws {
        let dir = TempDataDirectory(); defer { dir.cleanup() }
        let vm = try makeVM(dir)
        #expect(vm.allTransactions.first?.subcategory == nil)
        #expect(vm.addPattern("SOBEYS", toLeaf: "cat_gro"))
        #expect(vm.allTransactions.first?.subcategory?.rawValue == "cat_gro")
        #expect(patterns(reload(dir), "cat_gro") == ["SOBEYS"])
    }

    @Test("Updating a pattern onto another leaf moves it in one write")
    func updatePatternMovesInOneWrite() throws {
        let dir = TempDataDirectory(); defer { dir.cleanup() }
        let vm = try makeVM(dir, groceries: ["SOBEYS"])
        #expect(vm.updatePattern(PatternRuleID(leafID: "cat_gro", pattern: "SOBEYS"), to: "SOBEYS #", leafID: "cat_din"))
        #expect(patterns(vm, "cat_gro") == [])
        #expect(patterns(vm, "cat_din") == ["SOBEYS #"])
        #expect(vm.allTransactions.first?.subcategory?.rawValue == "cat_din")
        let reloaded = reload(dir)
        #expect(patterns(reloaded, "cat_gro") == [] && patterns(reloaded, "cat_din") == ["SOBEYS #"])
    }

    @Test("Removing a pattern uncategorizes its rows")
    func removePatternUncategorizes() throws {
        let dir = TempDataDirectory(); defer { dir.cleanup() }
        let vm = try makeVM(dir, groceries: ["SOBEYS"])
        #expect(vm.removePattern(PatternRuleID(leafID: "cat_gro", pattern: "SOBEYS")))
        #expect(vm.allTransactions.first?.category == nil)
        #expect(patterns(reload(dir), "cat_gro") == [])
    }

    @Test("Invalid, empty, duplicate and root targets are rejected without writing")
    func addPatternRejectsInvalidAndDuplicate() throws {
        let dir = TempDataDirectory(); defer { dir.cleanup() }
        let vm = try makeVM(dir, groceries: ["SOBEYS"])
        #expect(vm.addPattern("(", toLeaf: "cat_gro") == false)
        #expect(vm.lastSaveError != nil)
        #expect(vm.addPattern("", toLeaf: "cat_gro") == false)
        #expect(vm.addPattern("SOBEYS", toLeaf: "cat_gro") == false)
        #expect(vm.addPattern("NEW", toLeaf: "cat_food") == false)
        #expect(vm.updatePattern(PatternRuleID(leafID: "cat_gro", pattern: "MISSING"), to: "X", leafID: "cat_gro") == false)
        #expect(patterns(reload(dir), "cat_gro") == ["SOBEYS"])
    }

    @Test("Saving an edit unchanged is not a duplicate of itself")
    func updatePatternUnchangedSucceeds() throws {
        let dir = TempDataDirectory(); defer { dir.cleanup() }
        let vm = try makeVM(dir, groceries: ["SOBEYS"])
        #expect(vm.updatePattern(PatternRuleID(leafID: "cat_gro", pattern: "SOBEYS"), to: "SOBEYS", leafID: "cat_gro"))
        #expect(patterns(vm, "cat_gro") == ["SOBEYS"])
    }
}
