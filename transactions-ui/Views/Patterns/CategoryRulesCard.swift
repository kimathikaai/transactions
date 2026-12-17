import SwiftUI

/// The Patterns tab's Rules card: every category regex pattern in catalog
/// order, with a plain-text search. Clicking a row selects it and hands its
/// pattern to the Matches card; the selected row's pencil and every row's
/// context menu edit or remove it. Same-side patterns must be mutually
/// exclusive, so rules in a conflict (or that don't compile) are outlined in
/// red, and a ⚠ button narrows the list to them.
struct CategoryRulesCard: View {
    @Environment(AppViewModel.self) private var viewModel
    /// The rule last clicked (or saved), tinted as selected.
    let selectedRule: PatternRuleID?
    /// The background conflict check for the current catalog; nil while it runs,
    /// after a timeout, or when the catalog changed since. Used for remove counts.
    let conflictState: PatternConflictState?
    /// Flagged rules (conflicting or invalid) with their tooltips, from the last
    /// finished check: kept while the next one runs, so a save doesn't blank the
    /// red borders or reset the ⚠ filter.
    let flags: [PatternRuleID: String]
    /// Each rule's match count from the last finished check; a rule without an
    /// entry shows no count.
    let matchCounts: [PatternRuleID: Int]
    let conflictCheckTimedOut: Bool
    let onSelect: (CategoryRuleRow) -> Void
    let onEdit: (CategoryRuleRow) -> Void

    @State private var searchText = ""
    @State private var showConflictsOnly = false
    @State private var pendingRemoval: CategoryRuleRow?

    var body: some View {
        let all = CategoryRuleList.rows(from: viewModel.categories)
        let flagged = Set(all.filter { flags[$0.ruleID] != nil }.map(\.id))
        let rows = CategoryRuleList.filter(all, searchText: searchText,
                                           onlyRuleIDs: showConflictsOnly ? flagged : nil)

        SectionContainer(title: "Rules") {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    // Short enough for the ~170pt field; the tooltip carries what it searches.
                    PatternsSearchPill(placeholder: "Plain text search", text: $searchText)
                        .help("Plain text (not regex): matches category, subcategory, pattern or type")
                    if !flagged.isEmpty {
                        conflictFilterButton(count: flagged.count)
                    }
                }
                if conflictCheckTimedOut {
                    Text("Conflict check timed out")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(rows) { row in
                            ruleRow(row, flag: flags[row.ruleID])
                        }
                    }
                }
            }
        }
        .onChange(of: flags.isEmpty) { _, isEmpty in
            if isEmpty { showConflictsOnly = false }
        }
        .confirmationDialog(removalTitle, isPresented: isRemovalPresented, titleVisibility: .visible,
                            presenting: pendingRemoval) { row in
            Button("Remove Rule", role: .destructive) { viewModel.removePattern(row.ruleID) }
        } message: { row in
            Text(removalMessage(for: row))
        }
    }

    // MARK: - Header

    private func conflictFilterButton(count: Int) -> some View {
        Button {
            showConflictsOnly.toggle()
        } label: {
            Label("\(count)", systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(showConflictsOnly ? Color.white : Color.red)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(showConflictsOnly ? Color.red : Color.red.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(showConflictsOnly ? "Show all rules" : "Show only rules in a conflict or that don't compile")
    }

    // MARK: - Rows

    /// `flag` is the tooltip of a flagged (conflicting or invalid) rule.
    private func ruleRow(_ row: CategoryRuleRow, flag: String?) -> some View {
        let isFlagged = flag != nil
        let name = "\(row.categoryName) · \(row.subcategoryName)"
        let isSelected = row.ruleID == selectedRule
        return HStack(spacing: 4) {
            Button { onSelect(row) } label: {
                // Two lines so both get the full row width: the pattern (the point of
                // this table) on top, its category in a smaller font underneath.
                HStack(spacing: 8) {
                    Image(systemName: row.symbol)
                        .foregroundStyle(row.color.isEmpty ? Color.secondary : Color(hex: row.color))
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.pattern)
                            .font(.caption.monospaced())
                            .lineLimit(1)
                            .help(row.pattern)
                        HStack(spacing: 4) {
                            typeGlyph(row.transactionType)
                            Text("· \(name)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .help(name)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if let count = matchCounts[row.ruleID] {
                Text("\(count)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .help("Matches \(count) transaction\(count == 1 ? "" : "s")")
            }
            if isSelected {
                Button { onEdit(row) } label: {
                    Image(systemName: "pencil")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .help("Edit Rule…")
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .background(isSelected ? Color.accentColor.opacity(0.15) : .clear, in: .rect(cornerRadius: 6))
        .overlay {
            if isFlagged {
                RoundedRectangle(cornerRadius: 6).strokeBorder(.red, lineWidth: 1)
            }
        }
        // The red border is the only marker; the row's tooltip says why.
        .help(flag ?? "")
        .contentShape(.rect(cornerRadius: 6))
        .hoverHighlight(in: .rect(cornerRadius: 6))
        .contextMenu {
            Button("Edit Rule…") { onEdit(row) }
            Button("Remove Rule", role: .destructive) { requestRemoval(row) }
        }
    }

    /// The rule's transaction type as a tinted arrow: money out (expense, red),
    /// money in (income, green), or between accounts (transfer, grey — the
    /// amount tints the Transactions list uses).
    private func typeGlyph(_ type: TransactionType) -> some View {
        let (symbol, tint): (String, Color) = switch type {
        case .expense: ("arrow.up.right", .expense)
        case .income: ("arrow.down.left", .income)
        case .transfer_in, .transfer_out: ("arrow.left.arrow.right", .gray)
        }
        return Image(systemName: symbol)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .help(type.displayName)
    }

    // MARK: - Remove

    /// Asks first unless nothing would change: a rule whose matches stay
    /// categorized (or that matches nothing) is removed straight away.
    private func requestRemoval(_ row: CategoryRuleRow) {
        if let conflictState, PatternRules.removalImpact(of: row.ruleID, in: conflictState) == 0 {
            viewModel.removePattern(row.ruleID)
        } else {
            pendingRemoval = row
        }
    }

    private var isRemovalPresented: Binding<Bool> {
        Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })
    }

    private var removalTitle: String {
        guard let row = pendingRemoval else { return "" }
        return "Remove \(row.pattern) from \(row.categoryName) · \(row.subcategoryName)?"
    }

    private func removalMessage(for row: CategoryRuleRow) -> String {
        guard let conflictState else { return "Transactions it matches will become Uncategorized." }
        let count = PatternRules.removalImpact(of: row.ruleID, in: conflictState)
        return "\(count) transaction\(count == 1 ? "" : "s") will become Uncategorized."
    }
}
