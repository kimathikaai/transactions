import SwiftUI

/// The Rules card's inline editor for one rule (or a new one): the regex, its
/// direction and leaf, the messages the Matches preview can't show, and Remove ·
/// Cancel · Update. The page owns the draft and works out the check; the Matches
/// card shows what saving would do, so nothing here repeats it.
struct PatternRuleEditor: View {
    @Environment(AppViewModel.self) private var viewModel
    @Binding var draft: RuleEditorDraft
    let check: PatternCheck
    let canSave: Bool
    let searchTooSlow: Bool
    let conflictCheckTimedOut: Bool
    /// Rows Remove would leave Uncategorized; nil while the conflict state is unavailable.
    let removalImpact: Int?
    let onSave: () -> Void
    let onCancel: () -> Void
    let onRemove: () -> Void

    @FocusState private var focus: Field?

    private enum Field { case regex, category }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 8) {
                regexField
                directionAndCategory
                messages
                if draft.confirmingRemoval { removalConfirmation } else { footer }
            }
            .padding(10)
        }
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 1.5) }
        .padding(.vertical, 4)
        .onExitCommand {
            if draft.confirmingRemoval { draft.confirmingRemoval = false } else { onCancel() }
        }
        .onAppear { focus = draft.editingID == nil ? .category : .regex }
        .onChange(of: draft.side) { clearLeafIfItDoesNotFit() }
    }

    // MARK: - Sections

    /// Clicking the header collapses the editor, like Cancel.
    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: leafRoot?.symbol ?? "plus.circle")
                .foregroundStyle(leafRoot.map { Color(hex: $0.color) } ?? .secondary)
                .frame(width: 22)
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.15))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10))
        .contentShape(.rect)
        .onTapGesture { onCancel() }
        .help("Collapse")
    }

    private var regexField: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Regex", text: $draft.pattern)
                .textFieldStyle(.roundedBorder)
                .font(.caption.monospaced())
                .controlSize(.small)
                .focused($focus, equals: .regex)
                .onSubmit { if canSave { onSave() } }
            if case .failure(let error) = PatternRules.compileForPipeline(draft.pattern) {
                errorLine(error.message)
            } else if searchTooSlow {
                errorLine("Pattern too slow — stopped after 2 seconds")
            }
        }
    }

    private var directionAndCategory: some View {
        HStack(spacing: 8) {
            Picker("Direction", selection: sideBinding) {
                Text("Debit").tag(OverlapSide.expense)
                Text("Credit").tag(OverlapSide.income)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            CategoryPickerMenu(
                allowedTypes: draft.side == .expense ? [.expense, .transfer_out] : [.income, .transfer_in],
                leavesOnly: true,
                inline: true,   // fills the rest of the row
                selectedCategory: .constant(nil),   // derived from the leaf by the menu
                selectedSubcategory: leafBinding
            )
            .labelsHidden()
            .focused($focus, equals: .category)
        }
        // Same font and control size as the regex field above, so all three line up.
        .font(.caption)
        .controlSize(.small)
    }

    /// Blockers the Matches preview can't show (conflicts and regex errors are
    /// shown elsewhere), then a failed save.
    @ViewBuilder
    private var messages: some View {
        let lines = check.blockers.compactMap { PatternRules.message(for: $0, conflictCheckTimedOut: conflictCheckTimedOut) }
            + [draft.saveError].compactMap { $0 }
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(lines, id: \.self) { errorLine($0) }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if draft.editingID != nil {
                Button("Remove", role: .destructive) {
                    if removalImpact == 0 { onRemove() } else { draft.confirmingRemoval = true }
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
            Spacer(minLength: 0)
            Button("Cancel", action: onCancel)
                .buttonStyle(.bordered)
            Button(draft.editingID == nil ? "Add Rule" : "Update", action: onSave)
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
        }
        .controlSize(.small)
    }

    private var removalConfirmation: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(removalQuestion)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                Button("Cancel") { draft.confirmingRemoval = false }
                    .buttonStyle(.bordered)
                Button("Remove Rule", role: .destructive, action: onRemove)
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(Color.red.opacity(0.10), in: .rect(cornerRadius: 8))
    }

    private func errorLine(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Values

    private var title: String {
        if case .edit(let row) = draft.mode { "Editing \(row.pattern)" } else { "New rule" }
    }

    private var removalQuestion: String {
        guard case .edit(let row) = draft.mode else { return "" }
        let question = "Remove \(row.pattern) from \(row.categoryName) · \(row.subcategoryName)?"
        guard let count = removalImpact else { return "\(question) Transactions it matches will become Uncategorized." }
        return "\(question) \(count) transaction\(count == 1 ? "" : "s") will become Uncategorized."
    }

    private var leafRoot: Category? {
        draft.leafID.flatMap { viewModel.root(forSubcategory: SubcategoryID(rawValue: $0)) }
    }

    /// The user choosing a side stops a new rule's default side from overriding it.
    private var sideBinding: Binding<OverlapSide> {
        Binding(get: { draft.side }, set: { draft.side = $0; draft.sideTouched = true })
    }

    private var leafBinding: Binding<SubcategoryID?> {
        Binding(get: { draft.leafID.map { SubcategoryID(rawValue: $0) } }, set: { draft.leafID = $0?.rawValue })
    }

    /// A side change drops a leaf whose root belongs to the other side.
    private func clearLeafIfItDoesNotFit() {
        guard let root = leafRoot else { return }
        if OverlapSide(type: root.transactionType) != draft.side { draft.leafID = nil }
    }
}
