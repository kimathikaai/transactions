import SwiftUI

/// A single hierarchical menu that drives both a transaction's category and its
/// subcategory. Root categories sit at the top level (alphabetical), and every
/// root opens a submenu: the bare category first, then its leaves (alphabetical),
/// then "New Subcategory…", which opens a small popover to create a leaf and pick it.
/// A plain `Menu` is used
/// instead of a nested `Picker` because SwiftUI does not surface a selection made
/// inside a nested picker on the collapsed row.
///
/// Used by the transaction modal's Category section (`CategorySection`), and in
/// leaves-only mode by the Patterns tab's rule modal (patterns live on leaves, and
/// one side spans two types, e.g. Expense + Transfer Out). Renders as a
/// `LabeledContent("Category")` row; the two bindings are the flat category /
/// subcategory state the caller owns.
struct CategoryPickerMenu: View {
    @Environment(AppViewModel.self) private var viewModel

    /// The menu only offers roots of these types. For a transaction that is its
    /// (effective) type; for a transfer type that is the single fixed transfer root
    /// (its subcategories still selectable), with no "None".
    let allowedTypes: Set<TransactionType>
    /// Only leaves are selectable: no "None" and no bare-root entries.
    let leavesOnly: Bool
    /// Sits in a compact row (the Patterns rule editor): the menu fills the
    /// remaining width and takes the surrounding font and control size.
    let inline: Bool

    @Binding var selectedCategory: CategoryID?
    @Binding var selectedSubcategory: SubcategoryID?

    /// A transaction's Category row: roots of its type, the bare root selectable.
    init(transactionType: TransactionType,
         selectedCategory: Binding<CategoryID?>,
         selectedSubcategory: Binding<SubcategoryID?>) {
        self.init(allowedTypes: [transactionType], leavesOnly: false,
                  selectedCategory: selectedCategory, selectedSubcategory: selectedSubcategory)
    }

    init(allowedTypes: Set<TransactionType>,
         leavesOnly: Bool,
         inline: Bool = false,
         selectedCategory: Binding<CategoryID?>,
         selectedSubcategory: Binding<SubcategoryID?>) {
        self.allowedTypes = allowedTypes
        self.leavesOnly = leavesOnly
        self.inline = inline
        self._selectedCategory = selectedCategory
        self._selectedSubcategory = selectedSubcategory
    }

    /// Root the New Subcategory popover is creating under; non-nil while it's shown.
    @State private var newSubcategoryParent: CategoryID?
    @State private var newSubcategoryName = ""
    /// Save failure from `addSubcategory`, shown in the popover (which stays open).
    @State private var newSubcategoryError: String?
    @FocusState private var isNameFieldFocused: Bool

    var body: some View {
        if inline {
            picker
        } else {
            picker.font(.callout)
        }
    }

    private var picker: some View {
        LabeledContent("Category") {
            sizedMenu
                // Anchored to the row: a popover can't anchor to a menu item.
                .popover(isPresented: isNewSubcategoryPresented, arrowEdge: .bottom) {
                    newSubcategoryPopover
                }
        }
    }

    @ViewBuilder
    private var sizedMenu: some View {
        if inline {
            menu.frame(maxWidth: .infinity)
        } else {
            menu.fixedSize()
        }
    }

    private var menu: some View {
        Menu {
            // A transfer always sits on its fixed root, so it has no "None".
            if !leavesOnly && !isTransfer {
                categoryButton(title: "None", symbol: nil, choice: .none)
            }
            ForEach(sortedRootCategories, id: \.id) { root in
                categoryMenuItem(for: root)
            }
        } label: {
            Text(categorySelectionLabel)
        }
    }

    private var isTransfer: Bool {
        allowedTypes.contains(.transfer_in) || allowedTypes.contains(.transfer_out)
    }

    /// One top-level submenu per root category (leafless roots too, so every root
    /// offers "New Subcategory…"). The first entry re-selects the bare category.
    private func categoryMenuItem(for root: Category) -> some View {
        let rootID = CategoryID(rawValue: root.id)
        let leaves = viewModel.leafCategories(under: root.id)
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        return Menu {
            if !leavesOnly {
                categoryButton(title: root.displayName, symbol: root.symbol, choice: .category(rootID))
            }
            if !leaves.isEmpty {
                if !leavesOnly { Divider() }
                ForEach(leaves, id: \.id) { leaf in
                    categoryButton(
                        title: leaf.displayName,
                        symbol: nil,
                        choice: .subcategory(root: rootID, leaf: SubcategoryID(rawValue: leaf.id))
                    )
                }
            }
            Divider()
            Button("New Subcategory…") {
                newSubcategoryName = ""
                newSubcategoryError = nil
                newSubcategoryParent = rootID
            }
        } label: {
            Label(root.displayName, systemImage: root.symbol)
        }
    }

    // MARK: - New Subcategory popover

    private var isNewSubcategoryPresented: Binding<Bool> {
        Binding(
            get: { newSubcategoryParent != nil },
            set: { if !$0 { newSubcategoryParent = nil } }
        )
    }

    /// Existing category/subcategory already using the typed name (case-insensitive).
    private var nameConflict: Category? {
        CategoryNameCheck.conflict(for: newSubcategoryName, in: viewModel.categories)
    }

    private var canCommitNewSubcategory: Bool {
        !newSubcategoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && nameConflict == nil
    }

    private var newSubcategoryPopover: some View {
        let parentName = newSubcategoryParent.flatMap { viewModel.category(id: $0)?.displayName } ?? ""
        let message = nameConflict.map { CategoryNameCheck.conflictMessage(for: $0, in: viewModel.categories) }
            ?? newSubcategoryError
        return VStack(alignment: .leading, spacing: 8) {
            Text("New subcategory in \(parentName)")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("Name", text: $newSubcategoryName)
                .textFieldStyle(.roundedBorder)
                .focused($isNameFieldFocused)
                .onSubmit(commitNewSubcategory)
                .onChange(of: newSubcategoryName) { newSubcategoryError = nil }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    // Wrap rather than truncate: the owner at the end is the useful part.
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { newSubcategoryParent = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: commitNewSubcategory)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canCommitNewSubcategory)
            }
        }
        .padding(12)
        .frame(width: 260)
        .onAppear { isNameFieldFocused = true }
    }

    /// Shared by Add and Return: creates the leaf and selects it, which `CategorySection`
    /// saves through its existing `onChange`. Keeps the popover open on failure.
    private func commitNewSubcategory() {
        guard canCommitNewSubcategory, let parent = newSubcategoryParent else { return }
        guard let id = viewModel.addSubcategory(named: newSubcategoryName, under: parent) else {
            newSubcategoryError = viewModel.lastSaveError?.localizedDescription ?? "Couldn't save the subcategory"
            return
        }
        selectedCategory = parent
        selectedSubcategory = id
        newSubcategoryParent = nil
    }

    /// A selectable menu row that sets the combined choice and shows a leading
    /// checkmark when it is the current selection.
    @ViewBuilder
    private func categoryButton(title: String, symbol: String?, choice: CategoryChoice) -> some View {
        Button {
            categoryChoiceBinding.wrappedValue = choice
        } label: {
            if categoryChoiceBinding.wrappedValue == choice {
                Label(title, systemImage: "checkmark")
            } else if let symbol {
                Label(title, systemImage: symbol)
            } else {
                Text(title)
            }
        }
    }

    /// Text shown on the collapsed Category row: the leaf name when a subcategory
    /// is chosen, otherwise the category name, otherwise "None" ("Choose…" when
    /// only leaves are selectable).
    private var categorySelectionLabel: String {
        if leavesOnly {
            guard case .subcategory(_, let leaf) = categoryChoiceBinding.wrappedValue else { return "Choose…" }
            return viewModel.subcategory(id: leaf)?.displayName ?? "Choose…"
        }
        switch categoryChoiceBinding.wrappedValue {
        case .none:
            return "None"
        case .category(let cat):
            return viewModel.category(id: cat)?.displayName ?? "None"
        case .subcategory(_, let leaf):
            return viewModel.subcategory(id: leaf)?.displayName ?? "None"
        }
    }

    /// A single selection value spanning the category → subcategory hierarchy, so
    /// one menu picker can drive both `selectedCategory` and `selectedSubcategory`.
    private enum CategoryChoice: Hashable {
        case none
        case category(CategoryID)
        case subcategory(root: CategoryID, leaf: SubcategoryID)
    }

    /// Root categories of the allowed types, alphabetized for the top-level menu.
    /// Filtering by type keeps the transfer roots out of the menu for
    /// Expense/Income (and vice versa).
    private var sortedRootCategories: [Category] {
        viewModel.rootCategories()
            .filter { allowedTypes.contains($0.transactionType) }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    /// Bridges the flat `selectedCategory` / `selectedSubcategory` state to the
    /// hierarchical picker's single tag value. When a subcategory is set, its root
    /// is resolved (falling back to the stored category) so the tag matches the one
    /// declared inside the submenu.
    private var categoryChoiceBinding: Binding<CategoryChoice> {
        Binding(
            get: {
                if let sub = selectedSubcategory {
                    let root = selectedCategory
                        ?? viewModel.root(forSubcategory: sub).map { CategoryID(rawValue: $0.id) }
                    if let root {
                        return .subcategory(root: root, leaf: sub)
                    }
                }
                if let cat = selectedCategory {
                    return .category(cat)
                }
                return .none
            },
            set: { choice in
                switch choice {
                case .none:
                    selectedCategory = nil
                    selectedSubcategory = nil
                case .category(let cat):
                    selectedCategory = cat
                    selectedSubcategory = nil
                case .subcategory(let root, let leaf):
                    selectedCategory = root
                    selectedSubcategory = leaf
                }
            }
        )
    }
}
