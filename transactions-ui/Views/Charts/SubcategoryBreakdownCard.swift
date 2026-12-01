import SwiftUI

/// The drilled-down breakdown: one category's rows of a single transaction type, grouped by
/// subcategory. Colours come from an evenly spaced blue→green gradient by rank (largest
/// amount = blue), so they show order rather than identity and may shift with the date range.
///
/// The caller passes the same filtered snapshots as the list, so selecting a subcategory
/// leaves a single segment.
struct SubcategoryBreakdownCard: View {
    @Environment(AppViewModel.self) private var vm

    /// One subcategory's slice of the total. `id == nil` collects rows with no subcategory.
    struct SubcategorySlice: Identifiable {
        let id: SubcategoryID?
        let amount: Double
        /// Fraction of the total, 0...1.
        let share: Double
    }

    static let gradientStart = Color(hex: "#4C8DF6")
    static let gradientEnd = Color(hex: "#3FBF7F")
    private static let noSubcategoryColor = Color(hex: "#d9d9d9")
    private static let fallbackSymbol = "questionmark.circle.fill"

    private let type: TransactionType
    private let slices: [SubcategorySlice]
    private let onSelectSubcategory: (SubcategoryID) -> Void

    init(snapshots: [TransactionSnapshot], type: TransactionType,
         onSelectSubcategory: @escaping (SubcategoryID) -> Void) {
        self.type = type
        self.slices = Self.breakdown(from: snapshots, type: type).slices
        self.onSelectSubcategory = onSelectSubcategory
    }

    // MARK: - Aggregation

    /// Groups rows of `type` by subcategory, descending by amount. Ties sort by id so colours
    /// don't flicker between renders, with the no-subcategory bucket after any real id.
    static func breakdown(from snapshots: [TransactionSnapshot], type: TransactionType) -> (slices: [SubcategorySlice], total: Double) {
        var amountBySubcategory: [SubcategoryID?: Double] = [:]
        var total: Double = 0

        for snap in snapshots where snap.effectiveType == type {
            let amount = abs(snap.effectiveAmount)
            amountBySubcategory[snap.effectiveSubcategory, default: 0] += amount
            total += amount
        }

        guard total > 0 else { return ([], 0) }

        let slices = amountBySubcategory
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                switch (lhs.key, rhs.key) {
                case let (l?, r?): return l.rawValue < r.rawValue
                case (_?, nil): return true
                default: return false
                }
            }
            .map { SubcategorySlice(id: $0.key, amount: $0.value, share: $0.value / total) }

        return (slices, total)
    }

    // MARK: - Gradient

    /// `count` evenly spaced fractions from 0 to 1. A single slice sits at the start (blue).
    static func gradientPositions(count: Int) -> [Double] {
        guard count > 1 else { return count == 1 ? [0] : [] }
        return (0..<count).map { Double($0) / Double(count - 1) }
    }

    /// Gradient fraction for each slice in rank order. The no-subcategory slice gets `nil`
    /// (it's drawn grey) and doesn't take a position, so the others keep their spacing.
    static func colorPositions(for slices: [SubcategorySlice]) -> [Double?] {
        var positions = gradientPositions(count: slices.filter { $0.id != nil }.count).makeIterator()
        return slices.map { $0.id == nil ? nil : positions.next() }
    }

    // MARK: - Body

    var body: some View {
        let positions = Self.colorPositions(for: slices)
        BreakdownBar(
            slices: zip(slices, positions).map { slice, position in
                BreakdownSlice(
                    id: slice.id,
                    amount: slice.amount,
                    share: slice.share,
                    color: color(at: position),
                    name: name(for: slice.id),
                    symbol: symbol(for: slice.id)
                )
            },
            accessibilityLabel: "\(type == .income ? "Income" : "Expense") breakdown by subcategory",
            // No filter value means "rows without a subcategory", so that slice ignores taps.
            onSelect: { id in if let id { onSelectSubcategory(id) } }
        )
    }

    // MARK: - Lookup

    private func color(at position: Double?) -> Color {
        guard let position else { return Self.noSubcategoryColor }
        return Self.gradientStart.mix(with: Self.gradientEnd, by: position)
    }

    private func name(for id: SubcategoryID?) -> String {
        guard let id else { return "No subcategory" }
        return vm.subcategory(id: id)?.displayName ?? id.rawValue
    }

    private func symbol(for id: SubcategoryID?) -> String {
        guard let id else { return Self.fallbackSymbol }
        return vm.subcategory(id: id)?.symbol ?? Self.fallbackSymbol
    }
}

// MARK: - Preview

/// `(id, displayName, SF Symbol, amount)` leaves under one synthetic root.
private let previewLeaves: [(String, String, String, Double)] = [
    ("sub_rent", "Rent", "house.fill", 1_800),
    ("sub_utilities", "Utilities", "bolt.fill", 240),
    ("sub_furniture", "Furniture", "sofa.fill", 410),
    ("sub_hardware", "Hardware", "hammer.fill", 95),
    ("sub_supplies", "Supplies", "basket.fill", 60),
]

/// Same temp-directory view model pattern as `CategoryBreakdownCard`'s previews, so the
/// preview never reads or writes the source-tree `Data/` folder.
private func previewSubcategoryViewModel(categories: [Category]) -> AppViewModel {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("preview-\(UUID())", isDirectory: true)
    let categoryStore = CategoryStore(fileURL: dir.appendingPathComponent("categories.json"))
    try? categoryStore.replaceAll(categories)
    return AppViewModel(
        accountStore: AccountStore(fileURL: dir.appendingPathComponent("accounts.json")),
        reserveStore: ReserveStore(fileURL: dir.appendingPathComponent("reserves.json")),
        reserveEventStore: ReserveEventStore(fileURL: dir.appendingPathComponent("reserveEvents.json")),
        editStore: EditStore(fileURL: dir.appendingPathComponent("edits.json")),
        categoryStore: categoryStore,
        csvDirectory: dir.appendingPathComponent("csv")
    )
}

private func previewSubcategorySnapshot(amount: Double, subcategoryID: String?) -> TransactionSnapshot {
    let category = CategoryID(rawValue: "cat_home")
    let tx = Transaction(
        contentHash: "preview-\(subcategoryID ?? "none")",
        date: Date(timeIntervalSince1970: 1_738_368_000),
        details: "Preview row",
        debit: amount,
        credit: 0,
        transactionType: .expense,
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
        effectiveType: .expense,
        effectiveCategory: category,
        effectiveSubcategory: subcategoryID.map { SubcategoryID(rawValue: $0) },
        effectiveAmount: -amount,
        notes: nil,
        isEdited: false,
        isReimbursed: false,
        isUsed: false
    )
}

#Preview("Subcategories") {
    let root = Category(id: "cat_home", displayName: "Home", parent: nil, color: "#F2994A",
                        symbol: "house.fill", transactionType: .expense, patterns: [])
    let leaves = previewLeaves.map { id, name, symbol, _ in
        Category(id: id, displayName: name, parent: "cat_home", color: "#F2994A",
                 symbol: symbol, transactionType: .expense, patterns: [])
    }
    let snapshots = previewLeaves.map { id, _, _, amount in
        previewSubcategorySnapshot(amount: amount, subcategoryID: id)
    } + [previewSubcategorySnapshot(amount: 30, subcategoryID: nil)]

    return SectionContainer(title: "Spending") {
        SubcategoryBreakdownCard(snapshots: snapshots, type: .expense, onSelectSubcategory: { _ in })
    }
    .frame(width: 650)
    .padding(20)
    .environment(previewSubcategoryViewModel(categories: [root] + leaves))
}
