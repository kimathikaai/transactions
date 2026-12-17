import SwiftUI

/// The Matches card while a rule is open: what saving the draft would do, as
/// groups under pinned headers (title, category pills, count). Rows are plain
/// `PatternMatchRow`s showing today's rules pick; only their tint marks the group.
struct PatternImpactList: View {
    @Environment(AppViewModel.self) private var viewModel
    let groups: [PatternImpactGroup]
    let snapshotsByID: [String: TransactionSnapshot]
    /// Bold ranges from the last finished search (rows it didn't match have none).
    let rangesByID: [String: [Range<String.Index>]]
    /// Shown when there are no groups; nil shows nothing (no search has landed yet).
    let emptyMessage: String?

    var body: some View {
        if groups.isEmpty {
            Text(emptyMessage ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 4, pinnedViews: .sectionHeaders) {
                    ForEach(groups, id: \.self) { group in
                        Section {
                            ForEach(group.rowIDs, id: \.self) { id in
                                if let snapshot = snapshotsByID[id] {
                                    PatternMatchRow(snapshot: snapshot, ranges: rangesByID[id] ?? [], tint: tint(group.kind))
                                }
                            }
                        } header: {
                            header(group)
                        }
                    }
                }
                .padding(.trailing, 8)
            }
        }
    }

    // MARK: - Header

    private func header(_ group: PatternImpactGroup) -> some View {
        HStack(spacing: 6) {
            Text(group.kind.title)
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.6)
                .foregroundStyle(titleColor(group.kind))
            ForEach(group.leafIDs, id: \.self) { pill($0) }
            Text("\(group.rowIDs.count)")
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(.quaternary, in: Capsule())
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
        .padding(.bottom, 3)
        .background(.thickMaterial)   // opaque enough to cover rows scrolling under it
    }

    /// "symbol Category · Subcategory", in normal case so it reads apart from the title.
    private func pill(_ leafID: String) -> some View {
        let leaf = SubcategoryID(rawValue: leafID)
        let root = viewModel.root(forSubcategory: leaf)
        return HStack(spacing: 4) {
            Image(systemName: root?.symbol ?? "questionmark.circle.fill")
                .foregroundStyle(root.map { Color(hex: $0.color) } ?? .secondary)
            Text(root?.displayName ?? leafID)
            Text("·").foregroundStyle(.secondary)
            Text(viewModel.subcategory(id: leaf)?.displayName ?? leafID)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.primary)
        .lineLimit(1)
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .padding(.vertical, 2)
        .background(.quaternary, in: Capsule())
    }

    // MARK: - Colors

    private func tint(_ kind: PatternImpactKind) -> Color? {
        switch kind {
        case .conflict: Color.red.opacity(0.12)
        case .moves: Color.accentColor.opacity(0.15)
        case .uncategorized: Color.orange.opacity(0.15)
        case .manual: Color.secondary.opacity(0.12)
        case .unchanged, .matched: nil
        }
    }

    private func titleColor(_ kind: PatternImpactKind) -> Color {
        switch kind {
        case .conflict: .red
        case .moves: .accentColor
        case .uncategorized: .orange
        case .unchanged, .matched, .manual: .secondary
        }
    }
}
