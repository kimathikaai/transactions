#if DEBUG
import AppKit
import SwiftUI

/// UTC like every row date (CSV dates are anchored at 00:00 UTC).
private let overlapDateFormatter: DateFormatter = {
    let fmt = DateFormatter()
    fmt.dateFormat = "MMM d, yyyy"
    fmt.timeZone = TimeZone(identifier: "UTC")
    return fmt
}()

/// Body of the Developer panel's "Rule overlaps" section: runs
/// `RuleOverlapChecker` on demand, off the main thread, and lists invalid
/// patterns and overlap groups. `DebugPanelView` supplies the section chrome.
struct RuleOverlapsContent: View {
    @Environment(AppViewModel.self) private var viewModel

    @State private var outcome: RuleOverlapOutcome?
    @State private var checkTask: Task<Void, Never>?
    @State private var isChecking = false
    /// What the last run was checked against, to resolve labels and spot stale results.
    @State private var checkedDataVersion: Int?
    @State private var checkedRules: [CategoryRuleRow] = []
    @State private var checkedSnapshots: [String: TransactionSnapshot] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let checkedDataVersion, checkedDataVersion != viewModel.dataVersion {
                Text("Data changed — run again")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            results
        }
    }

    // MARK: - Running

    private func runCheck() {
        checkTask?.cancel()
        let rules = CategoryLookup.rules(from: viewModel.categories)
        let labels = CategoryRuleList.rows(from: viewModel.categories)
        let snapshots = viewModel.transactionsByDateDesc
        let dataVersion = viewModel.dataVersion

        let overlapRules = rules.enumerated().compactMap { index, rule in
            side(of: rule.txType).map {
                OverlapRule(index: index, side: $0, subcategory: rule.subcategory.rawValue, pattern: rule.pattern)
            }
        }
        // The parsed type, not the edited one: it's what the pipeline matched against.
        let overlapRows = snapshots.map {
            OverlapRow(id: $0.id, details: $0.details, side: side(of: $0.transaction.transactionType))
        }

        isChecking = true
        checkTask = Task {
            let result = await RuleOverlapChecker.check(rules: overlapRules, rows: overlapRows)
            if Task.isCancelled || result == .cancelled { return }   // a newer run took over
            outcome = result
            checkedRules = labels
            checkedSnapshots = Dictionary(snapshots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            checkedDataVersion = dataVersion
            isChecking = false
        }
    }

    /// Transfers never reach the regex rules.
    private func side(of type: TransactionType) -> OverlapSide? {
        switch type {
        case .expense: .expense
        case .income: .income
        case .transfer_in, .transfer_out: nil
        }
    }

    private var finishedReport: RuleOverlapReport? {
        if case .finished(let report) = outcome { return report }
        return nil
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Button("Run check", action: runCheck)
                .buttonStyle(.bordered)
            if isChecking {
                ProgressView().controlSize(.small)
            }
            Spacer()
            Button("Copy") {
                guard let report = finishedReport else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(
                    DebugValidationClipboard.ruleOverlapsJSON(report, rules: checkedRules, transactions: transactionSummaries(report)),
                    forType: .string
                )
            }
            .buttonStyle(.bordered)
            .disabled(finishedReport == nil)
        }
    }

    private func transactionSummaries(_ report: RuleOverlapReport) -> [String: [String: String]] {
        var out: [String: [String: String]] = [:]
        for id in report.groups.flatMap(\.rowIDs) {
            guard let snap = checkedSnapshots[id] else { continue }
            out[id] = ["date": overlapDateFormatter.string(from: snap.date),
                       "details": snap.details,
                       "amount": snap.signedAmountText]
        }
        return out
    }

    // MARK: - Results

    @ViewBuilder
    private var results: some View {
        switch outcome {
        case nil:
            note("Not run yet.")
        case .timedOut:
            Text("Check timed out after 15 seconds")
                .font(.caption)
                .foregroundStyle(.red)
        case .cancelled:
            EmptyView()
        case .finished(let report):
            VStack(alignment: .leading, spacing: 8) {
                invalidList(report.invalid)
                Divider()
                groupList(report.groups)
            }
        }
    }

    @ViewBuilder
    private func invalidList(_ invalid: [InvalidRule]) -> some View {
        if invalid.isEmpty {
            note("No invalid patterns.")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(invalid.count) invalid pattern\(invalid.count == 1 ? "" : "s") (skipped by the pipeline)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                ForEach(invalid, id: \.ruleIndex) { item in
                    HStack(spacing: 8) {
                        Text(pattern(item.ruleIndex)).font(.caption.monospaced())
                        Text(categoryName(item.ruleIndex)).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(item.message).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func groupList(_ groups: [OverlapGroup]) -> some View {
        if groups.isEmpty {
            note("No overlaps.")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(groups, id: \.ruleIndices) { group in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(group.rowIDs, id: \.self) { id in
                                if let snap = checkedSnapshots[id] { transactionLine(snap) }
                            }
                        }
                        .padding(.leading, 4)
                    } label: {
                        groupLabel(group)
                    }
                }
            }
        }
    }

    private func groupLabel(_ group: OverlapGroup) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(group.ruleIndices.enumerated()), id: \.element) { position, index in
                    HStack(spacing: 6) {
                        Text(pattern(index)).font(.caption.monospaced())
                        Text(categoryName(index)).font(.caption).foregroundStyle(.secondary)
                        if position == 0 {
                            Text("wins").font(.caption2.weight(.semibold)).foregroundStyle(.green)
                        }
                    }
                }
            }
            Spacer()
            Text("\(group.rowIDs.count) transaction\(group.rowIDs.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private func transactionLine(_ snap: TransactionSnapshot) -> some View {
        HStack(spacing: 8) {
            Text(overlapDateFormatter.string(from: snap.date))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
            Text(snap.details).font(.caption).lineLimit(1)
            Spacer()
            Text(snap.signedAmountText).font(.caption).monospacedDigit()
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    private func pattern(_ index: Int) -> String {
        checkedRules.indices.contains(index) ? checkedRules[index].pattern : "?"
    }

    private func categoryName(_ index: Int) -> String {
        guard checkedRules.indices.contains(index) else { return "" }
        return "\(checkedRules[index].categoryName) · \(checkedRules[index].subcategoryName)"
    }
}
#endif
