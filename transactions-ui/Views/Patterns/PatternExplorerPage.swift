import SwiftUI

/// Row date formatter, matching `TransactionCard`: CSV dates are anchored at
/// 00:00 UTC, so render in UTC to keep the calendar day. Shared with `PatternRuleSheet`.
let patternRowDateFormatter: DateFormatter = {
    let fmt = DateFormatter()
    fmt.dateFormat = "MMM d, yyyy"
    fmt.timeZone = TimeZone(identifier: "UTC")
    return fmt
}()

/// `text` in secondary, with each match in bold primary. Zero-width matches
/// (e.g. `^`) have nothing to paint and are skipped. Shared with `PatternRuleSheet`.
func highlightedMatches(in text: String, ranges: [Range<String.Index>]) -> AttributedString {
    var attributed = AttributedString(text)
    attributed.foregroundColor = .secondary
    for range in ranges where !range.isEmpty {
        guard let attributedRange = Range(range, in: attributed) else { continue }
        attributed[attributedRange].foregroundColor = .primary
        attributed[attributedRange].inlinePresentationIntent = .stronglyEmphasized
    }
    return attributed
}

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
    /// The Rules card's selection: a rule's identity, since the same regex can
    /// sit on two leaves (shared transfer patterns).
    @State private var selectedRule: PatternRuleID?
    /// The last finished background conflict check (see `runConflictCheck`).
    @State private var conflictState: PatternConflictState?
    @State private var conflictCheckTimedOut = false
    /// The rule modal, when open.
    @State private var ruleSheet: PatternRuleSheet.Mode?

    private static let tooSlowMessage = "Pattern too slow — stopped after 2 seconds"

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SectionContainer(title: "Matches") {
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

            CategoryRulesCard(
                selectedRule: selectedRule,
                conflictState: currentConflictState,
                flags: conflictState.map(PatternRules.flags) ?? [:],
                matchCounts: conflictState.map(PatternRules.matchCounts) ?? [:],
                conflictCheckTimedOut: conflictCheckTimedOut,
                onSelect: { row in
                    selectedRule = row.ruleID
                    query = row.pattern
                },
                onEdit: { row in ruleSheet = .edit(row) }
            )
            .frame(width: 340)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(20)
        .onChange(of: query, initial: true) {
            applyQuery()
            // Typing a different query leaves the selected rule.
            if let selectedRule, selectedRule.pattern != query { self.selectedRule = nil }
        }
        .onChange(of: viewModel.categories) { dropMissingSelection() }
        .task(id: SearchKey(pattern: lastValidPattern, dataVersion: viewModel.dataVersion)) {
            await runSearch()
        }
        .task(id: viewModel.dataVersion) {
            await runConflictCheck()
        }
        .sheet(item: $ruleSheet) { mode in
            PatternRuleSheet(mode: mode, conflictState: currentConflictState,
                             conflictCheckTimedOut: conflictCheckTimedOut) { saved in
                query = saved.pattern
                selectedRule = saved
            }
            .environment(viewModel)
        }
    }

    // MARK: - Conflicts

    /// Runs `RuleOverlapChecker` over every rule and transaction off the main
    /// thread. SwiftUI restarts it on every data change; until it finishes, the
    /// previous state stays but `currentConflictState` hides it if the catalog moved on.
    private func runConflictCheck() async {
        let rules = CategoryRuleList.rows(from: viewModel.categories)
        let (overlapRules, overlapRows) = RuleOverlapInputs.make(rules: rules, snapshots: viewModel.transactionsByDateDesc)
        let outcome = await RuleOverlapChecker.check(rules: overlapRules, rows: overlapRows)
        if Task.isCancelled { return }   // a newer check has taken over
        switch outcome {
        case .finished(let report):
            conflictState = PatternConflictState(rules: rules, report: report)
            conflictCheckTimedOut = false
        case .timedOut:
            conflictState = nil
            conflictCheckTimedOut = true
        case .cancelled:
            return
        }
    }

    /// The conflict state only while it describes the catalog on screen: its rule
    /// indices are positions in that catalog's rule list.
    private var currentConflictState: PatternConflictState? {
        guard let conflictState, conflictState.rules == CategoryRuleList.rows(from: viewModel.categories) else { return nil }
        return conflictState
    }

    private func dropMissingSelection() {
        guard let selectedRule else { return }
        let exists = viewModel.categories.contains { $0.id == selectedRule.leafID && $0.patterns.contains(selectedRule.pattern) }
        if !exists { self.selectedRule = nil }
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

    /// The pill fills the row; the spinner fades in place rather than leaving the
    /// layout, so the pill's edge doesn't jump while typing.
    private var header: some View {
        HStack(spacing: 8) {
            // Short enough to fit beside Add as Rule…; the tooltip carries the full hint.
            PatternsSearchPill(placeholder: "Regex, e.g. coffee|cafe", text: $query)
                .help("Enter a regex to match transaction descriptions, e.g. coffee|cafe")
            ProgressView()
                .controlSize(.small)
                .opacity(isSearching ? 1 : 0)
            PatternsCountLabel(count: results.count, total: viewModel.transactionsByDateDesc.count, noun: "transactions")
            Button("Add as Rule…") { ruleSheet = .add(pattern: query) }
                .buttonStyle(.bordered)
                .disabled(query.isEmpty || errorMessage != nil)
        }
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

/// A read-only row: date → rules' category → details (matches highlighted) →
/// amount, in `TransactionCard`'s column order minus the account (dropped so
/// details stay readable beside the Rules card). No click, hover or context menu.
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

    private var highlightedDetails: AttributedString {
        highlightedMatches(in: snapshot.details, ranges: ranges)
    }
}
