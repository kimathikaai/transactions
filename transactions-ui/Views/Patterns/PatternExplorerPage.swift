import SwiftUI

/// Row date formatter, matching `TransactionCard`: CSV dates are anchored at
/// 00:00 UTC, so render in UTC to keep the calendar day.
private let patternRowDateFormatter: DateFormatter = {
    let fmt = DateFormatter()
    fmt.dateFormat = "MMM d, yyyy"
    fmt.timeZone = TimeZone(identifier: "UTC")
    return fmt
}()

/// One transaction that matched the current pattern, with where it matched.
private struct PatternMatch: Identifiable {
    let snapshot: TransactionSnapshot
    let ranges: [Range<String.Index>]
    var id: String { snapshot.id }
}

/// What a search depends on: a new pattern or a data reload restarts it.
private struct SearchKey: Equatable {
    let pattern: String
    let dataVersion: Int
}

/// Read-only scratchpad for trying regex patterns against every transaction's raw
/// details, matched the way `ImportPipeline` matches category patterns. Matching
/// runs off the main thread with a time budget, so a runaway pattern can't freeze
/// the window. An invalid or too-slow pattern keeps the last results on screen and
/// shows the error underneath.
struct PatternExplorerPage: View {
    @Environment(AppViewModel.self) private var viewModel
    @State private var query = ""
    /// The most recent query that compiled; empty means "show everything".
    @State private var lastValidPattern = ""
    /// The compile error for the current query, if it doesn't compile.
    @State private var errorMessage: String?
    /// The last search ran out of budget before checking every row.
    @State private var searchTooSlow = false
    @State private var results: [PatternMatch] = []
    @State private var isSearching = false

    private static let tooSlowMessage = "Pattern too slow — stopped after 2 seconds"

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionContainer(title: "Patterns") {
                VStack(spacing: 8) {
                    header
                    if let message = errorMessage ?? (searchTooSlow ? Self.tooSlowMessage : nil) {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Divider()
                    resultsList
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(20)
        .onChange(of: query, initial: true) { applyQuery() }
        .task(id: SearchKey(pattern: lastValidPattern, dataVersion: viewModel.dataVersion)) {
            await runSearch()
        }
    }

    // MARK: - Matching

    private func applyQuery() {
        switch PatternMatcher.compile(query) {
        case .success:
            lastValidPattern = query
            errorMessage = nil
        case .failure(let error):
            errorMessage = error.message
        }
    }

    /// Runs the current pattern in the background. SwiftUI cancels this task when
    /// the pattern or data changes, which stops the old search mid-match.
    private func runSearch() async {
        let snapshots = viewModel.transactionsByDateDesc
        isSearching = true
        let outcome = await PatternMatcher.search(pattern: lastValidPattern, in: snapshots.map(\.details))
        // A search can finish just as a newer one starts; its result is stale, and
        // the newer task owns `results` and the spinner.
        if Task.isCancelled { return }
        switch outcome {
        case .matched(let rows):
            results = rows.map { PatternMatch(snapshot: snapshots[$0.index], ranges: $0.ranges) }
            searchTooSlow = false
        case .tooSlow:
            searchTooSlow = true
        case .cancelled:
            return   // a newer search has taken over
        }
        isSearching = false
    }

    // MARK: - Sections

    /// The pill fills the row. The spinner and count keep fixed widths so the pill's
    /// edge doesn't jump while typing: the spinner fades instead of leaving the layout,
    /// and the count reserves the width of its widest value ("M of M").
    private var header: some View {
        let total = viewModel.transactionsByDateDesc.count
        return HStack(spacing: 8) {
            searchPill
            ProgressView()
                .controlSize(.small)
                .opacity(isSearching ? 1 : 0)
            countText("\(total) of \(total) transactions")
                .hidden()
                .overlay(alignment: .trailing) {
                    countText("\(results.count) of \(total) transactions")
                }
        }
    }

    private func countText(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }

    /// Styled like the Transactions page search pill, with trailing padding so the
    /// clear button sits inside the capsule.
    private var searchPill: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Enter a regex to match descriptions, e.g. coffee|cafe", text: $query)
                .textFieldStyle(.plain)
                .font(.body)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .glassEffect(in: Capsule())
    }

    @ViewBuilder
    private var resultsList: some View {
        if results.isEmpty, !lastValidPattern.isEmpty, !isSearching {
            Text("No matches")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(results) { match in
                        PatternMatchRow(snapshot: match.snapshot, ranges: match.ranges)
                    }
                }
                .padding(.trailing, 8)
            }
        }
    }
}

/// A read-only row: date → rules' category → account → details (matches
/// highlighted) → amount, in `TransactionCard`'s column order. No click, hover
/// or context menu.
private struct PatternMatchRow: View {
    @Environment(AppViewModel.self) private var viewModel
    let snapshot: TransactionSnapshot
    /// Where the pattern matched, computed by the background search.
    let ranges: [Range<String.Index>]

    var body: some View {
        HStack(spacing: 8) {
            Text(patternRowDateFormatter.string(from: snapshot.date))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)

            ruleCategoryCell

            Text(snapshot.accountName ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .leading)
                .lineLimit(1)

            Text(highlightedDetails)
                .font(.caption)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(snapshot.details)

            Text(snapshot.signedAmountText)
                .font(.caption)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(snapshot.amountTint)
                .fixedSize()
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }

    /// The import-time (rules') pick, not the effective category: this page is about
    /// what the patterns match, so manual recategorizations are ignored. Styled like
    /// `TransactionCard`'s category cell.
    private var ruleCategoryCell: some View {
        let category = snapshot.transaction.category.flatMap { viewModel.category(id: $0) }
        return HStack(spacing: 8) {
            Image(systemName: category?.symbol ?? "questionmark.circle.fill")
                .foregroundStyle(category.map { Color(hex: $0.color) } ?? .secondary)
                .frame(width: 24)
            Text(ruleCategoryLabel ?? "Uncategorized")
                .font(.caption)
                .fontWeight(.medium)
                .foregroundStyle(category == nil ? .secondary : .primary)
                .frame(width: 120, alignment: .leading)
                .lineLimit(1)
        }
    }

    /// "Category · Subcategory", falling back to raw ids for unknown entries.
    private var ruleCategoryLabel: String? {
        guard let categoryID = snapshot.transaction.category else { return nil }
        let categoryName = viewModel.category(id: categoryID)?.displayName ?? categoryID.rawValue
        guard let subID = snapshot.transaction.subcategory else { return categoryName }
        let subName = viewModel.subcategory(id: subID)?.displayName ?? subID.rawValue
        return "\(categoryName) · \(subName)"
    }

    /// Details in secondary, with each match in bold primary. Zero-width
    /// matches (e.g. `^`) have nothing to paint and are skipped.
    private var highlightedDetails: AttributedString {
        var text = AttributedString(snapshot.details)
        text.foregroundColor = .secondary
        for range in ranges where !range.isEmpty {
            guard let attributedRange = Range(range, in: text) else { continue }
            text[attributedRange].foregroundColor = .primary
            text[attributedRange].inlinePresentationIntent = .stronglyEmphasized
        }
        return text
    }
}
