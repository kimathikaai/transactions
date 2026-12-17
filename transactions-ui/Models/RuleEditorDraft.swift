import Foundation

/// Where the Rules card shows the inline editor: in place of the rule being
/// edited, or above every rule for a new one.
enum RuleEditorPlacement: Equatable {
    case replacing(PatternRuleID)
    case atTop
}

/// The open rule on the Patterns tab: what the inline editor's fields hold.
/// Owned by `PatternExplorerPage`, which feeds it to both the editor and the
/// Matches preview.
struct RuleEditorDraft: Equatable {
    enum Mode: Equatable {
        case edit(CategoryRuleRow)
        case add
    }

    let mode: Mode
    var pattern: String
    var side: OverlapSide
    var leafID: String?
    /// The user picked Debit/Credit, so a new rule's default side no longer applies.
    var sideTouched: Bool
    var confirmingRemoval = false
    var saveError: String?

    init(editing row: CategoryRuleRow) {
        mode = .edit(row)
        pattern = row.pattern
        side = row.side
        leafID = row.leafID
        sideTouched = true
    }

    init(adding pattern: String) {
        mode = .add
        self.pattern = pattern
        side = .expense
        leafID = nil
        sideTouched = false
    }

    var editingID: PatternRuleID? {
        if case .edit(let row) = mode { row.ruleID } else { nil }
    }

    var placement: RuleEditorPlacement {
        if case .edit(let row) = mode { .replacing(row.ruleID) } else { .atTop }
    }

    /// An edit back at the saved regex and leaf; a new rule is never unchanged.
    var isUnchanged: Bool {
        guard case .edit(let row) = mode else { return false }
        return pattern == row.pattern && leafID == row.leafID
    }

    /// Nothing blocks, something changed, and the last finished search is for the
    /// regex on screen (not an older keystroke).
    func canSave(check: PatternCheck, finishedSearchPattern: String?) -> Bool {
        check.canSave && !isUnchanged && finishedSearchPattern == pattern
    }

    /// False once the edited rule's leaf no longer holds its regex (a catalog
    /// change made elsewhere); a new rule always exists.
    func ruleStillExists(in categories: [Category]) -> Bool {
        guard case .edit(let row) = mode else { return true }
        return categories.contains { $0.id == row.leafID && $0.patterns.contains(row.pattern) }
    }
}
