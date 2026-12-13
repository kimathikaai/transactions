import Foundation
import Testing
@testable import transactions_ui

@Suite("Category name check")
struct CategoryNameCheckTests {

    private let home = transactions_ui.Category(id: "cat_home", displayName: "Home", parent: nil, color: "#000",
                                                symbol: "house", transactionType: .expense, patterns: [])
    private let rent = transactions_ui.Category(id: "cat_rent", displayName: "Rent", parent: "cat_home", color: "#000",
                                                symbol: "house", transactionType: .expense, patterns: [])
    private let salary = transactions_ui.Category(id: "cat_salary", displayName: "Salary", parent: nil, color: "#000",
                                                  symbol: "banknote", transactionType: .income, patterns: [])

    private var catalog: [transactions_ui.Category] { [home, rent, salary] }

    @Test("Conflicts ignore case and surrounding spaces")
    func conflictIgnoresCaseAndSpaces() {
        #expect(CategoryNameCheck.conflict(for: " rent ", in: catalog)?.id == rent.id)
    }

    @Test("Names are unique across transaction types")
    func conflictSpansAllTypes() {
        #expect(CategoryNameCheck.conflict(for: "salary", in: catalog)?.id == salary.id)
    }

    @Test("An unused name has no conflict")
    func noConflictForNewName() {
        #expect(CategoryNameCheck.conflict(for: "Utilities", in: catalog) == nil)
    }

    @Test("A blank name is not a conflict")
    func blankNameIsNotAConflict() {
        #expect(CategoryNameCheck.conflict(for: "   ", in: catalog) == nil)
    }

    @Test("A leaf conflict names its root and leaf")
    func messageNamesLeafWithRoot() {
        #expect(CategoryNameCheck.conflictMessage(for: rent, in: catalog) == "'Rent' is already used by Home › Rent")
    }

    @Test("A root conflict names the root alone")
    func messageNamesRootAlone() {
        #expect(CategoryNameCheck.conflictMessage(for: salary, in: catalog) == "'Salary' is already used by Salary")
    }
}
