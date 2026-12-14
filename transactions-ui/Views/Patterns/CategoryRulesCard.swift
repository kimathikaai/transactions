import SwiftUI

/// The Patterns tab's Rules card: every category regex pattern in pipeline
/// (first-match-wins) order, with a plain-text search. Clicking a row hands its
/// pattern to the Matches card. Read-only.
struct CategoryRulesCard: View {
    @Environment(AppViewModel.self) private var viewModel
    /// The Matches query; the row with this exact pattern is shown as selected.
    let activePattern: String
    let onSelect: (String) -> Void

    @State private var searchText = ""

    var body: some View {
        let all = CategoryRuleList.rows(from: viewModel.categories)
        let rows = CategoryRuleList.filter(all, searchText: searchText)

        SectionContainer(title: "Rules") {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    // Short enough for the ~170pt field; the tooltip carries what it searches.
                    PatternsSearchPill(placeholder: "Plain text search", text: $searchText)
                        .help("Plain text (not regex): matches category, subcategory or pattern")
                    PatternsCountLabel(count: rows.count, total: all.count, noun: "rules")
                }
                Divider()
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(rows) { row in
                            ruleRow(row)
                        }
                    }
                    .padding(.trailing, 8)
                }
            }
        }
    }

    private func ruleRow(_ row: CategoryRuleRow) -> some View {
        let name = "\(row.categoryName) · \(row.subcategoryName)"
        return Button { onSelect(row.pattern) } label: {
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
                    Text(name)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(name)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .background(
                row.pattern == activePattern ? Color.accentColor.opacity(0.15) : .clear,
                in: .rect(cornerRadius: 6)
            )
            .contentShape(.rect(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .hoverHighlight(in: .rect(cornerRadius: 6))
    }
}
