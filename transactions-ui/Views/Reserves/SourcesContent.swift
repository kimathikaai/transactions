import SwiftUI

/// Sources card: where the reservoir's money sits, as one proportional bar of pool
/// accounts by balance. Informational only — reserves draw from the pool as a whole.
/// Positive balances get rank-spaced blue segments (largest = darkest); negative
/// balances are listed in the legend only, in red.
struct SourcesContent: View {
    let entries: [SourceBreakdownEntry]

    var body: some View {
        BreakdownBar(
            slices: entries.map(slice(for:)),
            accessibilityLabel: "Reservoir breakdown by account",
            emptyMessage: "No funds"
        )
    }

    private func slice(for entry: SourceBreakdownEntry) -> BreakdownSlice<UUID> {
        let isLegendOnly = entry.share == nil
        return BreakdownSlice(
            id: entry.id,
            amount: entry.balance,
            share: entry.share ?? 0,
            color: entry.rampPosition.map(Color.sourceRamp(at:)) ?? .red,
            name: entry.account.name,
            symbol: entry.account.type.symbol,
            isLegendOnly: isLegendOnly
        )
    }
}

// MARK: - Preview

#Preview("Mixed sources") {
    let balances: [(account: Account, balance: Double)] = [
        (Account(name: "Chequing", type: .chequing, initialBalance: 4_200, csvFileName: ""), 4_200),
        (Account(name: "High-Interest Savings", type: .savings, initialBalance: 22_000, csvFileName: ""), 22_000),
        (Account(name: "TFSA", type: .investment, initialBalance: 18_200, csvFileName: ""), 18_200),
        (Account(name: "Overdraft Line", type: .chequing, initialBalance: -350, csvFileName: ""), -350),
    ]

    SectionContainer(title: "Sources") {
        SourcesContent(entries: sourceBreakdown(balances))
    }
    .frame(width: 720)
    .padding(20)
}
