# Subcategory Breakdown Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When the Transactions page is filtered to one category, the breakdown cards show that category's subcategories, coloured by a blue→green gradient ordered by amount.

**Architecture:** Extract the bar + legend layout from `CategoryBreakdownCard` into a generic `BreakdownBar<ID>` that renders pre-resolved slices (colour, name, symbol). `CategoryBreakdownCard` (root grouping, category colours) and a new `SubcategoryBreakdownCard` (subcategory grouping, gradient colours) are thin wrappers over it. `TransactionSplitView` picks the card based on `selectedCategory`.

**Tech Stack:** SwiftUI (macOS 26.3), Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-01-subcategory-breakdown-design.md`

## Global Constraints

- No catalog/data changes; no new JSON stores.
- `#Preview` and test data stay synthetic (no real merchant/category names from `Data/real/`).
- Subcategory colours appear only in the drilled-down bar.
- Card layout must stay pixel-identical to today in root mode (bar height 22, 3-row legend, 200pt columns, fixed height, scroll gutter).
- Build/test with `-derivedDataPath /tmp/transactions-dd`.
- Commit messages have no `Co-Authored-By` line.

## Review Focus

- **Tied amounts** — two subcategories with equal totals must get the same colours on every render (dictionary order is random). Pinned by `tiesBreakByIDForStableColours` in Task 2.
- **"No subcategory" slice** — must be grey and must not consume a gradient position, or the real subcategories' colours shift when it appears. Pinned by `noSubcategoryExcludedFromGradient` in Task 2.
- **Tapping "No subcategory"** — there is no filter value for "rows without a subcategory"; the tap must be a no-op, not set a bogus filter. Task 2, Step 3 contract.
- **Dangling subcategory id** (leaf deleted in the Categories tab, edit still references it) — must still render with a gradient colour and fall back to the raw id as the name, like `CategoryBreakdownCard` does for roots. Task 2, Step 3 contract.
- **Uncategorized selected** — must keep the root card (no drill-down). Task 3 manual check.

---

### Task 1: Extract `BreakdownBar` from `CategoryBreakdownCard`

**Files:**
- Create: `transactions-ui/Views/Charts/BreakdownBar.swift`
- Modify: `transactions-ui/Views/Charts/CategoryBreakdownCard.swift`
- Test: `transactions-uiTests/CategoryBreakdownTests.swift`

**Interfaces:**
- Produces:
  - `struct BreakdownSlice<ID: Hashable>: Identifiable { let id: ID; let amount: Double; let share: Double; let color: Color; let name: String; let symbol: String }`
  - `struct BreakdownBar<ID: Hashable>: View` with `init(slices: [BreakdownSlice<ID>], accessibilityLabel: String, onSelect: @escaping (ID) -> Void)`. Empty `slices` renders the existing "No transactions" empty state at the populated height.
  - `enum BreakdownLayout { static func columnChunks<T>(_ items: [T], rowsPerColumn: Int) -> [[T]] }` (moved from `CategoryBreakdownCard.columnChunks`, same semantics).
- Unchanged: `CategoryBreakdownCard.init(snapshots:type:startMonth:endMonth:onSelectCategory:)`, `CategoryBreakdownCard.CategorySlice`, `CategoryBreakdownCard.breakdown(from:type:)`.

- [ ] **Step 1: Update the chunking test to the new home**

In `columnMajorChunking`, replace both `CategoryBreakdownCard.columnChunks(` calls with `BreakdownLayout.columnChunks(`. Assertions unchanged (`[3, 3, 3, 3, 2]`, `c0` tops column 1, `c3` tops column 2, empty → empty).

- [ ] **Step 2: Run it to verify it fails**

Run: `xcodebuild test -scheme transactions-ui -destination 'platform=macOS' -derivedDataPath /tmp/transactions-dd '-only-testing:transactions-uiTests/CategoryBreakdownTests'`
Expected: build failure, `cannot find 'BreakdownLayout' in scope`.

- [ ] **Step 3: Create `BreakdownBar.swift`**

Move into it, unchanged in look and behaviour: the bar, `width(for:in:)`, legend, `legendColumn`, `legendRow`, the hover state and cross-highlight, all layout constants, `legendViewportHeight`, `contentHeight`, and the empty state. Replace the `color(for:)`/`symbol(for:)`/`name(for:)` lookups with the slice's own `color`/`symbol`/`name`. Taps call `onSelect(slice.id)`.

- [ ] **Step 4: Slim `CategoryBreakdownCard` to a wrapper**

Its `body` maps `slices` to `BreakdownSlice<CategoryID>` with the existing `color(for:)`/`symbol(for:)`/`name(for:)` lookups and renders `BreakdownBar(slices:accessibilityLabel:onSelect: onSelectCategory)`, keeping today's label (`"Expense breakdown by category"` / `"Income breakdown by category"`). Delete `columnChunks` from the card. Leave the unused `header`, `tint`, `startMonth`, `endMonth`, `total` and the commented-out `// header` line in place (out of scope). Previews stay as they are.

- [ ] **Step 5: Run the tests and build**

Run the Step 2 command. Expected: all 7 `CategoryBreakdownTests` pass.
Then open the "Typical" and "Long tail" previews (or run the app) and confirm they look the same as on `development`.

- [ ] **Step 6: Commit**

```bash
git add transactions-ui/Views/Charts/BreakdownBar.swift transactions-ui/Views/Charts/CategoryBreakdownCard.swift transactions-uiTests/CategoryBreakdownTests.swift
git commit -m "Extract shared breakdown bar and legend from CategoryBreakdownCard"
```

### Task 2: `SubcategoryBreakdownCard`

**Files:**
- Create: `transactions-ui/Views/Charts/SubcategoryBreakdownCard.swift`
- Test: `transactions-uiTests/SubcategoryBreakdownTests.swift`

**Interfaces:**
- Consumes: `BreakdownSlice`, `BreakdownBar` (Task 1).
- Produces:
  - `struct SubcategoryBreakdownCard: View` with `init(snapshots: [TransactionSnapshot], type: TransactionType, onSelectSubcategory: @escaping (SubcategoryID) -> Void)`
  - `struct SubcategorySlice: Identifiable { let id: SubcategoryID?; let amount: Double; let share: Double }` nested in the card; `id == nil` is the "No subcategory" bucket.
  - `static func breakdown(from: [TransactionSnapshot], type: TransactionType) -> (slices: [SubcategorySlice], total: Double)`: keeps only `effectiveType == type`, groups by `effectiveSubcategory`, uses `abs(effectiveAmount)`, sorts by amount descending, then by `id.rawValue` ascending for ties, with `nil` after any real id at an equal amount.
  - `static func gradientPositions(count: Int) -> [Double]`: evenly spaced fractions from 0 to 1; `count == 1` → `[0]`; `count <= 0` → `[]`.
  - `static func colorPositions(for slices: [SubcategorySlice]) -> [Double?]`: gradient fraction per slice in rank order; `nil` for the no-subcategory slice, which doesn't consume a position.
  - `static let gradientStart = Color(hex: "#4C8DF6")`, `static let gradientEnd = Color(hex: "#3FBF7F")`.

- [ ] **Step 1: Write the failing tests**

Build snapshots with the same helper as `CategoryBreakdownTests`, plus a `subcategory: SubcategoryID?` parameter feeding `effectiveSubcategory`. Use synthetic ids (`sub_rent`, `sub_util`, `sub_furn`).

```swift
@Test func groupsBySubcategoryDescending()     // -50 rent, -20 util, -30 rent → ids [rent, util], amounts [80, 20], total 100
@Test func nilSubcategoryBecomesOwnSlice()     // -10 nil → one slice, id == nil, amount 10
@Test func ignoresOtherTypes()                 // expense -40 rent + income 500 rent + transfer_out -300 rent → total 40
@Test func tiesBreakByIDForStableColours()     // -10 util, -10 furn, -10 rent (any input order) → ids [furn, rent, util]
@Test func nilSortsAfterRealIDOnTie()          // -10 nil, -10 rent → ids [rent, nil]
@Test func gradientPositionsEvenlySpaced()     // count 3 → [0, 0.5, 1]; count 1 → [0]; count 0 → []
@Test func noSubcategoryExcludedFromGradient() // colorPositions for slices [rent, nil, util] == [0, nil, 1]
```

`noSubcategoryExcludedFromGradient` tests `colorPositions(for:)`. Expected for `[rent, nil, util]`: `[0, nil, 1]`.

- [ ] **Step 2: Run them to verify they fail**

Run: `xcodebuild test -scheme transactions-ui -destination 'platform=macOS' -derivedDataPath /tmp/transactions-dd '-only-testing:transactions-uiTests/SubcategoryBreakdownTests'`
Expected: build failure, `cannot find 'SubcategoryBreakdownCard' in scope`.

- [ ] **Step 3: Implement the card**

- Colour: `gradientStart.mix(with: gradientEnd, by: position)` (default `.perceptual` space; available on macOS 15+) for a non-nil position; `Color(hex: "#d9d9d9")` for `nil`.
- Name: `vm.subcategory(id:)?.displayName ?? id.rawValue`; nil id → `"No subcategory"`.
- Symbol: `vm.subcategory(id:)?.symbol ?? "questionmark.circle.fill"`; nil id → `"questionmark.circle.fill"`.
- `BreakdownBar<SubcategoryID?>` with accessibility label `"Expense breakdown by subcategory"` / `"Income breakdown by subcategory"`. `onSelect` forwards a non-nil id to `onSelectSubcategory` and ignores `nil`.
- Add one `#Preview("Subcategories")` that reuses the synthetic `previewViewModel` pattern from `CategoryBreakdownCard` with 5 synthetic leaves under one root, plus one nil-subcategory row.

- [ ] **Step 4: Run the tests to verify they pass**

Run the Step 2 command. Expected: all 7 tests pass. Check the preview: blue→green left to right, grey "No subcategory" last.

- [ ] **Step 5: Commit**

```bash
git add transactions-ui/Views/Charts/SubcategoryBreakdownCard.swift transactions-uiTests/SubcategoryBreakdownTests.swift
git commit -m "Add subcategory breakdown card with rank-ordered gradient colours"
```

### Task 3: Wire the drill-down into `TransactionSplitView`

**Files:**
- Modify: `transactions-ui/Views/Transactions/TransactionSplitView.swift` (`selectCategory` ~L176, `breakdown(_:)` ~L261)

**Interfaces:**
- Consumes: `SubcategoryBreakdownCard.init(snapshots:type:onSelectSubcategory:)` (Task 2); existing `CategoryBreakdownCard`.

- [ ] **Step 1: Add `selectSubcategory(_ tapped: SubcategoryID)`**

Toggles `selectedSubcategory` (tapping the active one sets it to `nil`, otherwise sets it to `tapped`). Leaves `selectedCategory` untouched.

- [ ] **Step 2: Make `breakdown(_:)` choose the card**

If `selectedCategory` is non-nil and `!= .uncategorized`: `SubcategoryBreakdownCard(snapshots: cachedTransactions, type: type, onSelectSubcategory: selectSubcategory)`. Otherwise: today's `CategoryBreakdownCard` call, unchanged. Mark `breakdown(_:)` `@ViewBuilder`.

- [ ] **Step 3: Build and run the full suite**

Run: `xcodebuild test -scheme transactions-ui -destination 'platform=macOS' -derivedDataPath /tmp/transactions-dd`
Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 4: Manual check in the app (demo profile)**

1. Click an expense category segment: Expense card shows its subcategories in blue→green, largest first.
2. Click a subcategory: list and Monthly Cash Flow filter to it; the bar shows that one segment.
3. Click that segment again: siblings return and the category filter is still set.
4. Choose Uncategorized from the filter menu: the root card stays (single grey segment).
5. Pick a subcategory from the filter menu: the bar shows that one segment.
6. Reset: back to the root-category bar.

- [ ] **Step 5: Commit**

```bash
git add transactions-ui/Views/Transactions/TransactionSplitView.swift
git commit -m "Show subcategory breakdown when filtered to one category"
```
