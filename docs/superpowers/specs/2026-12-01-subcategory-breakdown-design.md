# Subcategory Breakdown — Design

## Intent

See what makes up a category, for example Household's rent and utilities versus one-off furniture and hardware, without restructuring the catalog. `Rent` and `Household Utilities` already exist as Household subcategories. Today the breakdown bar always groups by root category, so filtering to Household shows one uninformative 100% segment.

## Behaviour

- When the Transactions page's category filter is a real category (set by clicking a breakdown segment or from the filter menu), each breakdown card shows that category's subcategories instead of root categories.
- Subcategory colours come from an evenly spaced blue→green gradient, assigned by rank within the current rows: the largest amount gets blue, the smallest gets green. A single slice gets the blue end. Colours can shift when the date range changes the ranking; this is accepted.
- Clicking a subcategory segment or legend row sets the subcategory filter. The card gets the same rows as the list, so it collapses to that one segment (siblings disappear). Clicking it again clears the subcategory filter and the siblings come back.
- Getting back to the full root-category view uses the existing Reset button for now. A dedicated back control is out of scope and will be designed later.
- Rows in the focused category with no subcategory (e.g. roots with no leaves, like Lend) get a grey "No subcategory" slice.
- `Uncategorized` has no drill-down; with it selected, the card behaves as it does today.
- Both cards (Expense and Income) follow the same rule. A card with no rows of its type keeps showing "No transactions".

## Non-goals

- No catalog changes. Rent is not promoted to a root category, and the `Utilities` root vs `Household Utilities` overlap is not touched.
- Subcategory colours appear only in the drilled-down bar. List rows and other views keep category colours.
- No back/breadcrumb control.

## Approaches

- **A. Subcategory mode inside `CategoryBreakdownCard`.** Smallest change, but mixes two groupings in one view.
- **B. Separate `SubcategoryBreakdownCard`, with the parent choosing which one to show.** Chosen by the user. It keeps each card single-purpose. Sub-choice (user picked option 1): extract the shared bar + legend layout into one view used by both cards, rather than duplicating about 200 lines.
- **C. The card as a plain renderer, with the parent supplying fully resolved slices.** The cleanest separation, but it touches more call sites for the same result.

## Shape (user-decided parts)

- **Shared layout view** (e.g. `BreakdownBar`): takes pre-built slices, each carrying id, amount, share, colour, name and symbol, plus a tap callback. It owns the bar, the column-major legend, the hover cross-highlight, the fixed-height scroll viewport and the empty state. It moves out of `CategoryBreakdownCard` unchanged in look and behaviour.
- **`CategoryBreakdownCard`**: groups by `effectiveCategory` (as today) and resolves category colour, symbol and name, then renders the shared view.
- **`SubcategoryBreakdownCard`**: groups by `effectiveSubcategory` for the given type, ranks by amount, assigns the gradient colours and resolves subcategory names and symbols, then renders the shared view.
- **`TransactionSplitView`**: if `selectedCategory` is set and isn't `.uncategorized`, it shows `SubcategoryBreakdownCard`, otherwise `CategoryBreakdownCard`. A subcategory tap toggles `selectedSubcategory`; the category tap handler is unchanged.

## Left to the builder

- Exact gradient endpoints and the interpolation method. Suggestion: SwiftUI's `Color.mix(with:by:)` between a blue and a green; check availability against the Apple docs JSON.
- Names of the shared view and the slice type, and the file layout under `Views/Charts/`.
- Tests: aggregation and rank→colour assignment as static functions, unit-tested like `breakdown(from:type:)` and `columnChunks`. Previews keep synthetic data.
