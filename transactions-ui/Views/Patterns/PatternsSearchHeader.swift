import SwiftUI

/// The Patterns tab's search field: styled like the Transactions search pill,
/// filling its row, with the clear button inset inside the capsule.
struct PatternsSearchPill: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.body)
            if !text.isEmpty {
                Button {
                    text = ""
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
}

/// "N of M <noun>" that reserves the width of its widest value ("M of M"), so the
/// search pill beside it doesn't jump as N changes while typing.
struct PatternsCountLabel: View {
    let count: Int
    let total: Int
    let noun: String

    var body: some View {
        label("\(total) of \(total) \(noun)")
            .hidden()
            .overlay(alignment: .trailing) { label("\(count) of \(total) \(noun)") }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }
}
