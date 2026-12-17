import SwiftUI

/// Add or edit one category pattern: a regex, the side it applies to (debit or
/// credit), and the subcategory it sends matching rows to. Same-side patterns
/// must be mutually exclusive, so the sheet previews the draft against every
/// transaction and the background conflict report, and only saves when
/// `PatternRules.check` finds nothing blocking.
struct PatternRuleSheet: View {
    enum Mode: Identifiable {
        case add(pattern: String)
        case edit(CategoryRuleRow)

        var id: String {
            switch self {
            case .add(let pattern): "add|\(pattern)"
            case .edit(let row): "edit|\(row.leafID)|\(row.pattern)"
            }
        }
    }

    @Environment(AppViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    let mode: Mode
    /// The page's conflict report for the current catalog; nil when unavailable.
    let conflictState: PatternConflictState?
    /// The page's last conflict check ran out of time (so `conflictState` won't arrive).
    let conflictCheckTimedOut: Bool
    let onSaved: (PatternRuleID) -> Void

    @State private var pattern: String
    @State private var side: OverlapSide
    @State private var selectedCategory: CategoryID?
    @State private var selectedSubcategory: SubcategoryID?
    /// The last finished search: which pattern it was for, and what it matched.
    @State private var search: CandidateSearch?
    @State private var isSearching = false
    @State private var didApplyDefaultSide = false
    @State private var saveError: String?

    init(mode: Mode, conflictState: PatternConflictState?, conflictCheckTimedOut: Bool,
         onSaved: @escaping (PatternRuleID) -> Void) {
        self.mode = mode
        self.conflictState = conflictState
        self.conflictCheckTimedOut = conflictCheckTimedOut
        self.onSaved = onSaved
        switch mode {
        case .add(let pattern):
            _pattern = State(initialValue: pattern)
            _side = State(initialValue: .expense)
        case .edit(let row):
            _pattern = State(initialValue: row.pattern)
            _side = State(initialValue: row.side)
            _selectedSubcategory = State(initialValue: SubcategoryID(rawValue: row.leafID))
            _didApplyDefaultSide = State(initialValue: true)
        }
    }

    var body: some View {
        let check = currentCheck
        VStack(alignment: .leading, spacing: 12) {
            Text(isEditing ? "Edit Rule" : "Add Rule")
                .font(.headline)
            regexField
            directionRow(check)
            CategoryPickerMenu(
                allowedTypes: allowedTypes,
                leavesOnly: true,
                selectedCategory: $selectedCategory,
                selectedSubcategory: $selectedSubcategory
            )
            Divider()
            preview(check)
            Spacer(minLength: 0)
            footer(check)
        }
        .padding(20)
        .frame(width: 560, height: 520)
        .task(id: SearchKey(pattern: pattern, dataVersion: viewModel.dataVersion)) {
            await runSearch()
        }
        .onChange(of: side) { clearLeafIfItDoesNotFit() }
    }

    // MARK: - Sections

    private var regexField: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Regex", text: $pattern)
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
            if case .failure(let error) = PatternRules.compileForPipeline(pattern) {
                Text(error.message).font(.caption).foregroundStyle(.red)
            } else if search?.tooSlow == true, search?.pattern == pattern {
                Text("Pattern too slow — stopped after 2 seconds").font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func directionRow(_ check: PatternCheck) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Direction", selection: $side) {
                Text("Debit").tag(OverlapSide.expense)
                Text("Credit").tag(OverlapSide.income)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            Text(check.debitCount + check.creditCount == 0
                 ? "Matches no transactions yet"
                 : "Matches \(check.debitCount) debit\(check.debitCount == 1 ? "" : "s") · \(check.creditCount) credit\(check.creditCount == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func preview(_ check: PatternCheck) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Matches \(check.sideRowIDs.count) transaction\(check.sideRowIDs.count == 1 ? "" : "s")")
                    .font(.callout.weight(.medium))
                if isSearching { ProgressView().controlSize(.small) }
            }
            let manualEdits = check.sideRowIDs.filter { search?.snapshotsByID[$0]?.transaction.edit?.overridesClassification == true }.count
            if manualEdits > 0 {
                Text("\(manualEdits) have manual edits and won't change")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !check.conflicts.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(check.conflicts, id: \.rule.id) { conflict in
                            conflictGroup(conflict)
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
        }
    }

    private func conflictGroup(_ conflict: PatternConflict) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(conflict.sharedRowIDs, id: \.self) { id in
                    if let snapshot = search?.snapshotsByID[id] {
                        SharedRowLine(snapshot: snapshot, ranges: search?.rangesByID[id] ?? [])
                    }
                }
            }
            .padding(.leading, 4)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Text(conflict.rule.pattern).font(.caption.monospaced())
                Text("· \(conflict.rule.categoryName) · \(conflict.rule.subcategoryName) · \(conflict.sharedRowIDs.count) row\(conflict.sharedRowIDs.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func footer(_ check: PatternCheck) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            ForEach(blockerMessages(check), id: \.self) { message in
                Text(message).font(.caption).foregroundStyle(.red)
            }
            if let saveError {
                Text(saveError).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave(check))
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    // MARK: - Checking

    private var isEditing: Bool {
        if case .edit = mode { true } else { false }
    }

    private var editingID: PatternRuleID? {
        if case .edit(let row) = mode { row.ruleID } else { nil }
    }

    private var allowedTypes: Set<TransactionType> {
        side == .expense ? [.expense, .transfer_out] : [.income, .transfer_in]
    }

    /// Checked against the last finished search, even while a newer one runs;
    /// `canSave` waits for the search of the pattern on screen.
    private var currentCheck: PatternCheck {
        PatternRules.check(
            PatternDraft(pattern: pattern, side: side, leafID: selectedSubcategory?.rawValue),
            candidateMatches: search?.pattern == pattern ? search?.matchedIDs ?? [] : [],
            rowSides: search?.rowSides ?? [:],
            state: conflictState,
            editing: editingID
        )
    }

    private func canSave(_ check: PatternCheck) -> Bool {
        check.canSave && search?.pattern == pattern && search?.tooSlow == false
    }

    /// Footer lines for blockers not already shown next to their field.
    private func blockerMessages(_ check: PatternCheck) -> [String] {
        check.blockers.compactMap { PatternRules.message(for: $0, conflictCheckTimedOut: conflictCheckTimedOut) }
    }

    private func clearLeafIfItDoesNotFit() {
        guard let leaf = selectedSubcategory, let root = viewModel.root(forSubcategory: leaf) else { return }
        if !allowedTypes.contains(root.transactionType) {
            selectedCategory = nil
            selectedSubcategory = nil
        }
    }

    // MARK: - Searching

    /// Debounced so typing doesn't launch a search per keystroke; SwiftUI cancels
    /// this task when the pattern or data changes.
    private func runSearch() async {
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }
        let snapshots = viewModel.transactionsByDateDesc
        let searchedPattern = pattern
        isSearching = true
        // An empty pattern matches nothing as a rule (the pipeline can't compile it).
        let outcome: PatternSearchOutcome = searchedPattern.isEmpty
            ? .matched([])
            : await PatternMatcher.search(pattern: searchedPattern, in: snapshots.map(\.details))
        if Task.isCancelled { return }
        isSearching = false
        switch outcome {
        case .matched(let rows):
            search = CandidateSearch(pattern: searchedPattern, snapshots: snapshots, rows: rows, tooSlow: false)
        case .tooSlow:
            search = CandidateSearch(pattern: searchedPattern, snapshots: snapshots, rows: [], tooSlow: true)
        case .cancelled:
            return
        }
        if !didApplyDefaultSide, let search {
            didApplyDefaultSide = true
            let check = PatternRules.check(PatternDraft(pattern: searchedPattern, side: side, leafID: nil),
                                           candidateMatches: search.matchedIDs, rowSides: search.rowSides,
                                           state: nil, editing: nil)
            side = PatternRules.defaultSide(debitCount: check.debitCount, creditCount: check.creditCount)
        }
    }

    // MARK: - Saving

    private func save() {
        guard let leafID = selectedSubcategory?.rawValue else { return }
        let saved: Bool = switch mode {
        case .add: viewModel.addPattern(pattern, toLeaf: leafID)
        case .edit(let row): viewModel.updatePattern(row.ruleID, to: pattern, leafID: leafID)
        }
        guard saved else {
            saveError = viewModel.lastSaveError?.localizedDescription ?? "Couldn't save the rule"
            return
        }
        onSaved(PatternRuleID(leafID: leafID, pattern: pattern))
        dismiss()
    }
}

/// What a search depends on: a new pattern or a data reload restarts it.
private struct SearchKey: Equatable {
    let pattern: String
    let dataVersion: Int
}

/// One finished search of the draft pattern over every transaction.
private struct CandidateSearch {
    let pattern: String
    let tooSlow: Bool
    /// Matched row ids, newest first (the transaction list's order).
    let matchedIDs: [String]
    let rangesByID: [String: [Range<String.Index>]]
    /// Every row's side and snapshot, for counts, shared rows and the edit footnote.
    let rowSides: [String: OverlapSide]
    let snapshotsByID: [String: TransactionSnapshot]

    init(pattern: String, snapshots: [TransactionSnapshot], rows: [PatternRowMatch], tooSlow: Bool) {
        self.pattern = pattern
        self.tooSlow = tooSlow
        matchedIDs = rows.map { snapshots[$0.index].id }
        rangesByID = Dictionary(rows.map { (snapshots[$0.index].id, $0.ranges) }, uniquingKeysWith: { first, _ in first })
        rowSides = Dictionary(snapshots.map { ($0.id, OverlapSide(debit: $0.transaction.debit)) }, uniquingKeysWith: { first, _ in first })
        snapshotsByID = Dictionary(snapshots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

/// A transaction two rules both match: date · details (matches bold) · amount.
private struct SharedRowLine: View {
    let snapshot: TransactionSnapshot
    let ranges: [Range<String.Index>]

    var body: some View {
        HStack(spacing: 8) {
            Text(patternRowDateFormatter.string(from: snapshot.date))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
            Text(highlightedDetails)
                .font(.caption)
                .lineLimit(1)
                .help(snapshot.details)
            Spacer()
            Text(snapshot.signedAmountText)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(snapshot.amountTint)
        }
    }

    private var highlightedDetails: AttributedString {
        highlightedMatches(in: snapshot.details, ranges: ranges)
    }
}
