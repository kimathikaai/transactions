import SwiftUI

/// Row date formatter, matching `TransactionCard`: CSV dates are anchored at
/// 00:00 UTC, so render in UTC to keep the calendar day.
let patternRowDateFormatter: DateFormatter = {
    let fmt = DateFormatter()
    fmt.dateFormat = "MMM d, yyyy"
    fmt.timeZone = TimeZone(identifier: "UTC")
    return fmt
}()

/// `text` in secondary, with each match in bold primary. Zero-width matches
/// (e.g. `^`) have nothing to paint and are skipped.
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

/// What the open rule's search depends on: which rule is open, its regex, the data.
private struct DraftSearchKey: Equatable {
    let placement: RuleEditorPlacement?
    let pattern: String?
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
    /// The rule open in the Rules card's inline editor.
    @State private var draft: RuleEditorDraft?
    /// The open rule's last finished search. Kept while a newer one is pending,
    /// so the preview and check don't flash empty between keystrokes.
    @State private var finishedSearch: PatternCandidateSearch?
    /// The regex whose search ran out of budget, if it's still on screen.
    @State private var tooSlowPattern: String?

    private static let tooSlowMessage = "Pattern too slow — stopped after 2 seconds"

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SectionContainer(title: "Matches") {
                VStack(spacing: 8) {
                    if let draft {
                        // The open rule's field drives this list, so the search,
                        // count, Add as Rule… and divider are hidden.
                        impactPreview(for: draft)
                    } else {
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
            }
            .frame(maxHeight: .infinity, alignment: .top)

            CategoryRulesCard(
                selectedRule: selectedRule,
                flags: conflictState.map(PatternRules.flags) ?? [:],
                matchCounts: conflictState.map { PatternRules.matchCounts($0) } ?? [:],
                conflictCheckTimedOut: conflictCheckTimedOut,
                editorPlacement: draft?.placement,
                onOpen: openRule,
                editor: { ruleEditor }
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
        .task(id: DraftSearchKey(placement: draft?.placement, pattern: draft?.pattern, dataVersion: viewModel.dataVersion)) {
            await runDraftSearch()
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
        // A catalog change made elsewhere can take the open rule away.
        if let draft, !draft.ruleStillExists(in: viewModel.categories) { self.draft = nil }
        guard let selectedRule else { return }
        let exists = viewModel.categories.contains { $0.id == selectedRule.leafID && $0.patterns.contains(selectedRule.pattern) }
        if !exists { self.selectedRule = nil }
    }

    // MARK: - Rule editor

    @ViewBuilder
    private var ruleEditor: some View {
        if let draft {
            let check = editorCheck(draft)
            PatternRuleEditor(
                draft: editorBinding(draft),
                check: check,
                canSave: draft.canSave(check: check, finishedSearchPattern: finishedSearch?.pattern),
                searchTooSlow: tooSlowPattern == draft.pattern,
                conflictCheckTimedOut: conflictCheckTimedOut,
                removalImpact: draft.editingID.flatMap { id in
                    currentConflictState.map { PatternRules.removalImpact(of: id, in: $0) }
                },
                onSave: saveEditor,
                onCancel: cancelEditor,
                onRemove: removeOpenRule
            )
        }
    }

    /// The draft's effect, from its last finished search (empty until one lands).
    private func impactPreview(for draft: RuleEditorDraft) -> some View {
        let snapshots = viewModel.transactionsByDateDesc
        let groups: [PatternImpactGroup] = finishedSearch.map { search in
            PatternRules.impact(
                of: PatternDraft(pattern: draft.pattern, side: draft.side, leafID: draft.leafID),
                draftMatches: search.matchedIDs,
                editing: draft.editingID,
                rows: snapshots.map {
                    PatternImpactRow(id: $0.id, side: OverlapSide(debit: $0.transaction.debit),
                                     currentLeafID: $0.transaction.subcategory?.rawValue,
                                     hasManualClassification: $0.transaction.edit?.overridesClassification == true)
                },
                state: currentConflictState
            )
        } ?? []
        return PatternImpactList(
            groups: groups,
            snapshotsByID: Dictionary(snapshots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
            rangesByID: finishedSearch?.rangesByID ?? [:],
            emptyMessage: finishedSearch == nil ? nil : (draft.side == .expense ? "Matches no debits" : "Matches no credits")
        )
    }

    /// Writes go only to the draft they came from: a late write from a collapsed
    /// or replaced editor (e.g. a text field committing on focus loss) is dropped.
    private func editorBinding(_ current: RuleEditorDraft) -> Binding<RuleEditorDraft> {
        Binding(get: { draft ?? current },
                set: { if draft?.mode == $0.mode { draft = $0 } })
    }

    /// Conflicts are checked against the search for the regex on screen only;
    /// an older search's matches would vouch for text that's no longer there.
    private func editorCheck(_ draft: RuleEditorDraft) -> PatternCheck {
        let current = finishedSearch?.pattern == draft.pattern ? finishedSearch : nil
        return PatternRules.check(
            PatternDraft(pattern: draft.pattern, side: draft.side, leafID: draft.leafID),
            candidateMatches: current?.matchedIDs ?? [],
            rowSides: finishedSearch?.rowSides ?? [:],
            state: currentConflictState,
            editing: draft.editingID
        )
    }

    /// Opening another rule silently replaces any unsaved draft.
    private func openRule(_ row: CategoryRuleRow) {
        guard draft?.editingID != row.ruleID else { return }
        draft = RuleEditorDraft(editing: row)
        finishedSearch = nil
        tooSlowPattern = nil
        selectedRule = row.ruleID
        query = row.pattern
    }

    /// Add as Rule…: a "New rule" draft with the query, at the top of the Rules list.
    private func openNewRule() {
        draft = RuleEditorDraft(adding: query)
        finishedSearch = nil
        tooSlowPattern = nil
        selectedRule = nil
    }

    private func saveEditor() {
        guard let draft, let leafID = draft.leafID else { return }
        let saved: Bool = switch draft.mode {
        case .edit(let row): viewModel.updatePattern(row.ruleID, to: draft.pattern, leafID: leafID)
        case .add: viewModel.addPattern(draft.pattern, toLeaf: leafID)
        }
        guard saved else {
            self.draft?.saveError = viewModel.lastSaveError?.localizedDescription ?? "Couldn't save the rule"
            return
        }
        query = draft.pattern
        selectedRule = PatternRuleID(leafID: leafID, pattern: draft.pattern)
        self.draft = nil
    }

    private func cancelEditor() {
        if case .edit(let row) = draft?.mode { query = row.pattern }
        draft = nil
    }

    private func removeOpenRule() {
        guard case .edit(let row) = draft?.mode else { return }
        guard viewModel.removePattern(row.ruleID) else {
            draft?.saveError = viewModel.lastSaveError?.localizedDescription ?? "Couldn't remove the rule"
            draft?.confirmingRemoval = false
            return
        }
        draft = nil
        selectedRule = nil
    }

    /// Debounced; SwiftUI restarts it when the open rule, its regex or the data
    /// changes. An invalid regex starts no search, so the last result stays.
    private func runDraftSearch() async {
        guard let pattern = draft?.pattern else { return }
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }
        guard case .success = PatternRules.compileForPipeline(pattern) else { return }
        let snapshots = viewModel.transactionsByDateDesc
        let outcome = await PatternMatcher.search(pattern: pattern, in: snapshots.map(\.details))
        if Task.isCancelled { return }
        switch outcome {
        case .matched(let rows):
            let search = PatternCandidateSearch(pattern: pattern, snapshots: snapshots, rows: rows)
            finishedSearch = search
            tooSlowPattern = nil
            applyDefaultSide(from: search)
        case .tooSlow:
            tooSlowPattern = pattern
        case .cancelled:
            return
        }
    }

    /// A new rule follows its matches to the busier side until the user picks a
    /// side or a leaf.
    private func applyDefaultSide(from search: PatternCandidateSearch) {
        guard let draft, draft.editingID == nil, !draft.sideTouched, draft.leafID == nil else { return }
        let debits = search.matchedIDs.filter { search.rowSides[$0] == .expense }.count
        self.draft?.side = PatternRules.defaultSide(debitCount: debits, creditCount: search.matchedIDs.count - debits)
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
            Button("Add as Rule…", action: openNewRule)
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
/// Also the impact preview's row, where `tint` marks its group.
struct PatternMatchRow: View {
    @Environment(AppViewModel.self) private var viewModel
    let snapshot: TransactionSnapshot
    /// Where the pattern matched, computed by the background search.
    let ranges: [Range<String.Index>]
    var tint: Color? = nil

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
        .background(tint ?? .clear, in: .rect(cornerRadius: 6))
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
