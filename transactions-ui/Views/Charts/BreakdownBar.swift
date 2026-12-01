import SwiftUI

/// One segment of a `BreakdownBar`, already resolved to what it displays.
struct BreakdownSlice<ID: Hashable>: Identifiable {
    let id: ID
    let amount: Double
    /// Fraction of the bar's total, 0...1.
    let share: Double
    let color: Color
    let name: String
    let symbol: String
}

/// Layout helpers shared by the breakdown cards.
enum BreakdownLayout {
    /// Splits ranked items column-major into columns of `rowsPerColumn` rows each (the
    /// last column may be short), so reading down each column follows descending rank and
    /// the column count grows with the item count. For 14 items at 3 rows this yields
    /// chunks of 3 / 3 / 3 / 3 / 2 (5 columns).
    static func columnChunks<T>(_ items: [T], rowsPerColumn: Int) -> [[T]] {
        guard !items.isEmpty, rowsPerColumn > 0 else { return [] }
        return stride(from: 0, to: items.count, by: rowsPerColumn).map {
            Array(items[$0 ..< min($0 + rowsPerColumn, items.count)])
        }
    }
}

/// One proportional bar of pre-resolved slices plus a column-major legend, with a linked
/// hover cross-highlight between the two. Grouping and colouring are the caller's job.
struct BreakdownBar<ID: Hashable>: View {
    private let slices: [BreakdownSlice<ID>]
    private let accessibilityLabel: String
    /// Reports the tapped slice to the caller, which owns what a tap means.
    private let onSelect: (ID) -> Void

    /// Slice currently hovered (via bar segment or legend row); drives the linked
    /// cross-highlight — greys the matching legend row and dims the other bar segments.
    @State private var hoveredID: ID? = nil

    private let barHeight: CGFloat = 22
    private let segmentSpacing: CGFloat = 1
    /// Floor so a sub-1% slice still leaves a visible mark.
    private let minSegmentWidth: CGFloat = 2

    private let legendRowsPerColumn = 3
    private let amountRailWidth: CGFloat = 52   // fits "$6,620"; trailing-aligned
    private let percentRailWidth: CGFloat = 30  // fits "100%";  trailing-aligned
    private let legendRowSpacing: CGFloat = 3
    private let legendRowHeight: CGFloat = 18    // fixed so a 3-row column has an exact height
    private let legendColumnWidth: CGFloat = 200 // fixed width → ~3 columns visible, rest scroll
    private let legendScrollBarGutter: CGFloat = 6 // reserved strip so the scroll bar sits below the rows

    private let contentSpacing: CGFloat = 10

    init(slices: [BreakdownSlice<ID>], accessibilityLabel: String, onSelect: @escaping (ID) -> Void) {
        self.slices = slices
        self.accessibilityLabel = accessibilityLabel
        self.onSelect = onSelect
    }

    /// Constant legend height: exactly `legendRowsPerColumn` rows tall regardless of how many
    /// slices are present, so the card never changes height as filters change the count.
    private var legendViewportHeight: CGFloat {
        CGFloat(legendRowsPerColumn) * legendRowHeight
            + CGFloat(legendRowsPerColumn - 1) * legendRowSpacing
    }

    /// Height of the populated content (bar + legend), so the empty state can match it
    /// and the card doesn't shrink when a filter leaves no transactions.
    private var contentHeight: CGFloat {
        barHeight + contentSpacing + legendViewportHeight + legendScrollBarGutter
    }

    var body: some View {
        if !slices.isEmpty {
            // Card chrome (background/glass/padding) is supplied by the enclosing
            // SectionContainer.
            VStack(alignment: .leading, spacing: contentSpacing) {
                bar
                legend
            }
        } else {
            Text("No transactions")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: contentHeight)
        }
    }

    // MARK: - Bar

    private var bar: some View {
        GeometryReader { geo in
            HStack(spacing: segmentSpacing) {
                ForEach(slices) { slice in
                    Rectangle()
                        .fill(slice.color)
                        .frame(width: width(for: slice, in: geo.size.width))
                        .opacity(hoveredID == nil || hoveredID == slice.id ? 1 : 0.35)
                        .contentShape(Rectangle())
                        .onHover { hovering in
                            withAnimation(.easeInOut(duration: 0.15)) {
                                hoveredID = hovering ? slice.id : nil
                            }
                        }
                        .onTapGesture { onSelect(slice.id) }
                        .pointerStyle(.link)
                }
            }
        }
        .frame(height: barHeight)
        .clipShape(.rect(cornerRadius: 5))
        .accessibilityLabel(accessibilityLabel)
    }

    /// Reserves `minSegmentWidth` per slice plus the inter-segment spacing, then hands the
    /// remainder out by share — so the row never overflows its clip and drops the tail.
    private func width(for slice: BreakdownSlice<ID>, in totalWidth: CGFloat) -> CGFloat {
        let count = CGFloat(slices.count)
        let reserved = count * minSegmentWidth + max(0, count - 1) * segmentSpacing
        let distributable = max(0, totalWidth - reserved)
        return minSegmentWidth + slice.share * distributable
    }

    // MARK: - Legend

    private var legend: some View {
        // Fixed-height viewport (exactly `legendRowsPerColumn` rows tall) so the card never
        // changes height as filters change the slice count. Extra columns overflow to the
        // right and are reached by horizontal scrolling; the indicator stays visible on overflow.
        // The bottom padding on the content itself reserves a strip so the horizontal scroll bar
        // sits below the rows instead of overlaying the last one (SwiftUI overlays it by default,
        // and short content is vertically centered — so an empty strip must live inside the content).
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                let cols = BreakdownLayout.columnChunks(slices, rowsPerColumn: legendRowsPerColumn)
                ForEach(Array(cols.enumerated()), id: \.offset) { index, column in
                    if index > 0 { Divider() }
                    legendColumn(column)
                }
            }
            // Full viewport height, top-aligned: otherwise a column shorter than
            // `legendRowsPerColumn` rows is vertically centered in the scroll view.
            .frame(height: legendViewportHeight, alignment: .top)
            .padding(.bottom, legendScrollBarGutter)
        }
        .frame(height: legendViewportHeight + legendScrollBarGutter)
        .scrollIndicators(.visible)
        .font(.caption2)
    }

    private func legendColumn(_ column: [BreakdownSlice<ID>]) -> some View {
        VStack(alignment: .leading, spacing: legendRowSpacing) {
            ForEach(column) { slice in legendRow(slice) }
        }
        .frame(width: legendColumnWidth, alignment: .leading)
    }

    private func legendRow(_ slice: BreakdownSlice<ID>) -> some View {
        HStack(spacing: 6) {
            Image(systemName: slice.symbol)
                .foregroundStyle(slice.color)   // colored SF Symbol = the key
            Text(slice.name)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Text(slice.amount, format: .cadWhole)
                .monospacedDigit()
                .frame(width: amountRailWidth, alignment: .trailing)
            Text("\(Int((slice.share * 100).rounded()))%")
                .monospacedDigit()
                .frame(width: percentRailWidth, alignment: .trailing)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .frame(height: legendRowHeight)   // fixed so the 3-row viewport height is exact
        // Legend text (name, amount, percent) is grey until this row is hovered — directly or
        // via the linked bar segment — then brightens to full strength. The symbol keeps its
        // own slice color (its explicit foregroundStyle overrides this default).
        .foregroundStyle(hoveredID == slice.id ? .primary : .secondary)
        .contentShape(Rectangle())
        // Shared hover state (not `.hoverHighlight()`, whose internal state can't cross-link
        // to the bar). Mirrors HoverHighlight's Color.primary.opacity(0.07) look.
        .background(
            Color.primary.opacity(hoveredID == slice.id ? 0.07 : 0),
            in: RoundedRectangle(cornerRadius: 4)
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                hoveredID = hovering ? slice.id : nil
            }
        }
        .onTapGesture { onSelect(slice.id) }
        .pointerStyle(.link)
    }
}
