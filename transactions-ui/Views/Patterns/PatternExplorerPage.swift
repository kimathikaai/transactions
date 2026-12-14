import SwiftUI

/// Row date formatter, matching `TransactionCard`: CSV dates are anchored at
/// 00:00 UTC, so render in UTC to keep the calendar day.
private let patternRowDateFormatter: DateFormatter = {
    let fmt = DateFormatter()
    fmt.dateFormat = "MMM d, yyyy"
    fmt.timeZone = TimeZone(identifier: "UTC")
    return fmt
}()

/// Read-only scratchpad for trying regex patterns against every transaction's raw
/// details, matched the way `ImportPipeline` matches category patterns. An invalid
/// pattern keeps the last valid results on screen and shows the error underneath.
struct PatternExplorerPage: View {
    @Environment(AppViewModel.self) private var viewModel
    @State private var query = ""
    /// The most recent query that compiled; nil means "show everything".
    @State private var lastValidRegex: NSRegularExpression?
    @State private var errorMessage: String?

    var body: some View {
        let all = viewModel.transactionsByDateDesc
        let matches = matches(in: all)

        VStack(alignment: .leading, spacing: 20) {
            SectionContainer(title: "Patterns") {
                VStack(spacing: 8) {
                    header(matchCount: matches.count, totalCount: all.count)
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Divider()
                    results(matches)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(20)
        .onChange(of: query, initial: true) { applyQuery() }
    }

    // MARK: - Matching

    private func applyQuery() {
        switch PatternMatcher.compile(query) {
        case .success(let regex):
            lastValidRegex = regex
            errorMessage = nil
        case .failure(let error):
            errorMessage = error.message
        }
    }

    /// Rows to show. Filters with the cheap `isMatch`; highlight ranges are
    /// computed per row, only for rows the lazy list actually builds.
    private func matches(in snapshots: [TransactionSnapshot]) -> [TransactionSnapshot] {
        guard let regex = lastValidRegex else { return snapshots }
        return snapshots.filter { PatternMatcher.isMatch(regex, in: $0.details) }
    }

    // MARK: - Sections

    private func header(matchCount: Int, totalCount: Int) -> some View {
        HStack(spacing: 8) {
            searchPill
            Spacer(minLength: 0)
            Text("\(matchCount) of \(totalCount) transactions")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    /// Mirrors the Transactions page search pill.
    private var searchPill: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Regex pattern…", text: $query)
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
        .padding(.vertical, 5)
        .frame(maxWidth: 620)
        .glassEffect(in: Capsule())
    }

    @ViewBuilder
    private func results(_ matches: [TransactionSnapshot]) -> some View {
        if matches.isEmpty, lastValidRegex != nil {
            Text("No matches")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(matches) { snapshot in
                        PatternMatchRow(snapshot: snapshot, regex: lastValidRegex)
                    }
                }
                .padding(.trailing, 8)
            }
        }
    }
}

/// A read-only row: date → account → details (matches highlighted) → amount,
/// in `TransactionCard`'s column order. No click, hover or context menu.
private struct PatternMatchRow: View {
    let snapshot: TransactionSnapshot
    /// The active pattern; nil (empty query) means no highlights.
    let regex: NSRegularExpression?

    var body: some View {
        HStack(spacing: 8) {
            Text(patternRowDateFormatter.string(from: snapshot.date))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)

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

    /// Details in secondary, with each match in bold primary. Zero-width
    /// matches (e.g. `^`) have nothing to paint and are skipped.
    private var highlightedDetails: AttributedString {
        var text = AttributedString(snapshot.details)
        text.foregroundColor = .secondary
        guard let regex else { return text }
        for range in PatternMatcher.matchRanges(of: regex, in: snapshot.details) where !range.isEmpty {
            guard let attributedRange = Range(range, in: text) else { continue }
            text[attributedRange].foregroundColor = .primary
            text[attributedRange].inlinePresentationIntent = .stronglyEmphasized
        }
        return text
    }
}
