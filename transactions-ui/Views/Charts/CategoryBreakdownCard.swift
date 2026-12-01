import SwiftUI

/// One proportional bar of a single transaction type's mix (expenses or income)
/// across the selected month range, grouped by root category, plus a three-column
/// legend.
///
/// The caller passes already-filtered snapshots, so the card mirrors exactly the transactions
/// rendered below it — every filter on the transactions page is reflected here.
struct CategoryBreakdownCard: View {
    @Environment(AppViewModel.self) private var vm

    /// One category's slice of the range total.
    struct CategorySlice: Identifiable {
        let id: CategoryID
        let amount: Double
        /// Fraction of the range total, 0...1.
        let share: Double
    }

    /// Which transaction type this card breaks down — `.expense` or `.income`.
    private let type: TransactionType
    private let slices: [CategorySlice]
    private let total: Double
    private let startMonth: Date
    private let endMonth: Date
    /// Reports the tapped category to the parent, which owns toggle/reset of the page filter.
    private let onSelectCategory: (CategoryID) -> Void

    init(snapshots: [TransactionSnapshot], type: TransactionType, startMonth: Date, endMonth: Date,
         onSelectCategory: @escaping (CategoryID) -> Void) {
        let aggregate = Self.breakdown(from: snapshots, type: type)
        self.type = type
        self.slices = aggregate.slices
        self.total = aggregate.total
        self.startMonth = startMonth
        self.endMonth = endMonth
        self.onSelectCategory = onSelectCategory
    }

    // MARK: - Aggregation

    /// Groups the given transaction `type` by root category, descending by amount. All
    /// other types (the opposite flow and both transfer directions) are dropped, matching
    /// `AppViewModel.computeMonthlyMetrics`.
    static func breakdown(from snapshots: [TransactionSnapshot], type: TransactionType) -> (slices: [CategorySlice], total: Double) {
        var amountByCategory: [CategoryID: Double] = [:]
        var total: Double = 0

        for snap in snapshots where snap.effectiveType == type {
            let amount = abs(snap.effectiveAmount)
            amountByCategory[snap.effectiveCategory ?? .uncategorized, default: 0] += amount
            total += amount
        }

        guard total > 0 else { return ([], 0) }

        let slices = amountByCategory
            .sorted { $0.value > $1.value }
            .map { CategorySlice(id: $0.key, amount: $0.value, share: $0.value / total) }

        return (slices, total)
    }

    // MARK: - Body

    var body: some View {
        // Card chrome (background/glass/padding) is supplied by the enclosing SectionContainer.
        // `header` is not shown: BreakdownBar starts directly with the bar.
        BreakdownBar(
            slices: slices.map { slice in
                BreakdownSlice(
                    id: slice.id,
                    amount: slice.amount,
                    share: slice.share,
                    color: color(for: slice.id),
                    name: name(for: slice.id),
                    symbol: symbol(for: slice.id)
                )
            },
            accessibilityLabel: "\(type == .income ? "Income" : "Expense") breakdown by category",
            onSelect: onSelectCategory
        )
    }

    /// Headline tint for the type, matching the finance color tokens.
    private var tint: Color {
        type == .income ? .income : .expense
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(startMonth, format: .monthYear)
            Text("–")
                .foregroundStyle(.secondary)
            Text(endMonth, format: .monthYear)
            Spacer(minLength: 8)
            Text(total, format: .cadWhole)
                .foregroundStyle(tint)
        }
        .font(.system(size: 11, weight: .semibold))
        .monospacedDigit()
    }

    // MARK: - Category lookup

    private func color(for id: CategoryID) -> Color {
        if id == .uncategorized { return Color(hex: "#d9d9d9") }
        guard let def = vm.category(id: id) else { return .gray }
        return Color(hex: def.color)
    }

    private func symbol(for id: CategoryID) -> String {
        vm.category(id: id)?.symbol ?? "questionmark.circle.fill"
    }

    private func name(for id: CategoryID) -> String {
        if id == .uncategorized { return "Uncategorized" }
        return vm.category(id: id)?.displayName ?? id.rawValue    }
}

// MARK: - Preview

/// `(id, displayName, hex, SF Symbol, amount)`. The first six drive the "Typical" preview;
/// all fourteen drive "Long tail", whose last entries are deliberately sub-1% of the total.
private let previewFixtures: [(String, String, String, String, Double)] = [
    ("cat_food", "Food & Dining", "#EB5757", "fork.knife", 1_240),
    ("cat_transport", "Transportation", "#2D9CDB", "car.fill", 890),
    ("cat_housing", "Housing", "#F2994A", "house.fill", 610),
    ("cat_utilities", "Utilities", "#BB6BD9", "bolt.fill", 412),
    ("cat_groceries", "Groceries", "#27AE60", "cart.fill", 305),
    ("cat_health", "Health & Wellness", "#EB5757", "heart.fill", 190),
    ("cat_subscriptions", "Subscriptions & Memberships", "#56CCF2", "repeat.circle.fill", 96),
    ("cat_travel", "Travel", "#F2C94C", "airplane", 74),
    ("cat_shopping", "Shopping", "#9B51E0", "bag.fill", 58),
    ("cat_pets", "Pets", "#6FCF97", "pawprint.fill", 41),
    ("cat_gifts", "Gifts & Donations", "#EB8C57", "gift.fill", 22),
    ("cat_education", "Education", "#4F7FEA", "book.fill", 14),
    ("cat_fees", "Bank Fees", "#828282", "building.columns.fill", 6),
    ("cat_parking", "Parking", "#5B8C7B", "parkingsign.circle.fill", 3),
]

/// A view model whose six stores all point at a throwaway temp directory, pre-seeded with
/// `categories`. Passing `categoryStore:`/`csvDirectory:` explicitly matters: their defaults
/// resolve through `DataPaths` to the real source-tree `Data/` folder, so omitting them (as
/// the older previews in this project do) would read — and risk writing — live project data.
private func previewViewModel(categories: [Category]) -> AppViewModel {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("preview-\(UUID())", isDirectory: true)
    let categoryStore = CategoryStore(fileURL: dir.appendingPathComponent("categories.json"))
    // Written before the VM is built so the VM's own load() picks the catalog up.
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

private func previewSnapshot(amount: Double, categoryID: String) -> TransactionSnapshot {
    let category = CategoryID(rawValue: categoryID)
    let tx = Transaction(
        contentHash: "preview-\(categoryID)",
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
        effectiveSubcategory: nil,
        effectiveAmount: -amount,
        notes: nil,
        isEdited: false,
        isReimbursed: false,
        isUsed: false
    )
}

/// Renders the card exactly as `TransactionsPage` does — 650pt wide, so legend column widths
/// and name truncation in the canvas match production.
private func previewCard(fixtureCount: Int) -> some View {
    let fixtures = Array(previewFixtures.prefix(fixtureCount))
    let vm = previewViewModel(categories: fixtures.map { id, name, color, symbol, _ in
        Category(
            id: id,
            displayName: name,
            parent: nil,
            color: color,
            symbol: symbol,
            transactionType: .expense,
            patterns: []
        )
    })

    return SectionContainer(title: "Spending") {
        CategoryBreakdownCard(
            snapshots: fixtures.map { id, _, _, _, amount in
                previewSnapshot(amount: amount, categoryID: id)
            },
            type: .expense,
            startMonth: Date(timeIntervalSince1970: 1_735_689_600),  // Jan 2025
            endMonth: Date(timeIntervalSince1970: 1_743_465_600),    // Apr 2025
            onSelectCategory: { _ in }
        )
    }
    .frame(width: 650)
    .padding(20)
    .environment(vm)
}

#Preview("Typical") {
    previewCard(fixtureCount: 6)
}

#Preview("Long tail") {
    previewCard(fixtureCount: previewFixtures.count)
}
