import SwiftUI

/// A quick-action popup for moving money between the reservoir and a reserve.
/// Styled after `ReserveEditSheet`. `Mode` decides the flow direction (which the
/// arrow points along) and the labels:
///   - `.allocate`  →  [Reservoir] → [Reserve]   (money into the reserve)
///   - `.release`   →  [Reserve] → [Reservoir]   (money back to the pool)
/// Both ends are fixed: the reserve is the card that opened the sheet, and the
/// reservoir is the pool of all non-debt accounts.
/// A transaction may optionally be linked as provenance (e.g. the paycheque behind
/// an add); it never sets or limits the amount.
struct ReserveTransferSheet: View {
    enum Mode {
        case allocate, release

        var actionLabel: String { self == .allocate ? "Add Funds" : "Release Funds" }
        var amountPlaceholder: String { self == .allocate ? "Amount to add" : "Amount to release" }
        var accent: Color { self == .allocate ? .green : .orange }
    }

    let mode: Mode
    let reserve: Reserve

    @Environment(AppViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    @State private var transferAmount: Double = 0
    @State private var errorMessage: String?
    @State private var note: String = ""
    @State private var linkedTxHash: String?
    @State private var showTxPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            selectionCard
            amountCard
            footer
        }
        .padding(20)
        .frame(minWidth: 460)
        .presentationBackground(.clear)
        .sheet(isPresented: $showTxPicker) {
            TransactionPicker(
                transactions: viewModel.transactionsByDateDesc,
                linkedHashes: [],
                onSelect: { linkedTxHash = $0.id }
            )
            .environment(viewModel)
        }
    }

    // MARK: - Headroom

    /// The most this action can move:
    ///   - allocate: the reservoir's free (unreserved) amount.
    ///   - release: what this reserve holds.
    private var available: Double {
        switch mode {
        case .allocate: return viewModel.reservoirSummary.unreserved
        case .release:  return held(of: reserve.id, in: viewModel.heldByReserve)
        }
    }

    private var canSubmit: Bool {
        transferAmount > 0 && fits(transferAmount, within: available)
    }

    // MARK: - Cards

    // Reserve and reservoir labels, ordered by flow direction with a tinted arrow.
    private var selectionCard: some View {
        HStack(spacing: 12) {
            if mode == .allocate {
                reservoirLabel
                arrow
                reserveLabel
            } else {
                reserveLabel
                arrow
                reservoirLabel
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.regularMaterial)
        )
    }

    private var arrow: some View {
        Image(systemName: "arrow.right")
            .font(.callout.weight(.semibold))
            .foregroundStyle(mode.accent)
    }

    // The fixed target reserve (the card that opened this sheet).
    private var reserveLabel: some View {
        Text("\(reserve.emoji) \(reserve.name)")
            .font(.callout)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity)
    }

    // The fixed pool end of the flow.
    private var reservoirLabel: some View {
        Label("Reservoir", systemImage: "drop.fill")
            .font(.callout)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
    }

    // Amount field (CAD) + available-headroom caption, mirroring the target card.
    private var amountCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(
                mode.amountPlaceholder,
                value: Binding(
                    get: { transferAmount == 0 ? nil : transferAmount },
                    set: { transferAmount = $0 ?? 0 }
                ),
                format: .cad
            )
            .textFieldStyle(.plain)
            .font(.callout)

            Text(availabilityCaption(available))
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()
            TextField("Add a note (optional)", text: $note)
                .textFieldStyle(.plain)
                .font(.callout)
                .foregroundStyle(.secondary)

            Divider()
            transactionField
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.regularMaterial)
        )
    }

    /// The optionally linked transaction (for display), when one is chosen.
    private var linkedTx: TransactionSnapshot? {
        guard let hash = linkedTxHash else { return nil }
        return viewModel.transactionsByDateDesc.first { $0.id == hash }
    }

    // Tappable row that opens the transaction picker; × clears the link.
    private var transactionField: some View {
        HStack {
            Button {
                showTxPicker = true
            } label: {
                HStack {
                    if let tx = linkedTx {
                        Image(systemName: "link")
                            .foregroundStyle(.secondary)
                        Text(tx.details)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        Text(tx.signedAmountText)
                            .monospacedDigit()
                            .foregroundStyle(tx.amountTint)
                    } else {
                        Text("Link a transaction (optional)")
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if linkedTx != nil {
                Button {
                    linkedTxHash = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove the linked transaction")
            }
        }
        .font(.callout)
    }

    private func availabilityCaption(_ available: Double) -> String {
        switch mode {
        case .allocate: return "\(available.formatted(.cad)) free to add"
        case .release:  return "\(available.formatted(.cad)) held"
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Spacer(minLength: 0)

            Button("Cancel") { dismiss() }
                .buttonStyle(.glass)
                .keyboardShortcut(.cancelAction)

            Button(mode.actionLabel, action: submit)
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSubmit)
        }
    }

    private func submit() {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let noteValue = trimmed.isEmpty ? nil : trimmed
        do {
            switch mode {
            case .allocate:
                try viewModel.claim(amount: transferAmount, to: reserve, note: noteValue,
                                    transactionContentHash: linkedTxHash)
            case .release:
                try viewModel.release(amount: transferAmount, from: reserve, note: noteValue,
                                      transactionContentHash: linkedTxHash)
            }
            dismiss()
        } catch let err as ReserveError {
            errorMessage = err.userMessage
        } catch {
            errorMessage = "Something went wrong"
        }
    }
}

// MARK: - Previews

private let previewReserve = Reserve(name: "Vacation", emoji: "🏖️", colorHex: "", target: 5_000, tagline: "")

private func previewViewModel() -> AppViewModel {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("preview-\(UUID())", isDirectory: true)
    let vm = AppViewModel(
        accountStore: AccountStore(fileURL: dir.appendingPathComponent("accounts.json")),
        reserveStore: ReserveStore(fileURL: dir.appendingPathComponent("reserves.json")),
        reserveEventStore: ReserveEventStore(fileURL: dir.appendingPathComponent("reserveEvents.json")),
        editStore: EditStore(fileURL: dir.appendingPathComponent("edits.json"))
    )
    vm.upsertReserve(previewReserve)
    vm.upsertReserve(Reserve(name: "New Bike", emoji: "🚲", colorHex: "", target: 850, tagline: ""))
    return vm
}

#Preview("Add Funds") {
    ReserveTransferSheet(mode: .allocate, reserve: previewReserve)
        .frame(width: 500)
        .padding(40)
        .environment(previewViewModel())
}

#Preview("Release Funds") {
    ReserveTransferSheet(mode: .release, reserve: previewReserve)
        .frame(width: 500)
        .padding(40)
        .environment(previewViewModel())
}
