import Foundation

/// Pure formatter: turns `CategoryValidationResult` sub-lists into a
/// pretty-printed JSON array string suitable for clipboard export.
///
/// Kept outside `#if DEBUG` so it stays unit-testable via `xcodebuild test`.
/// The only caller is the DEBUG-only `DebugPanelView` copy buttons.
enum DebugValidationClipboard {

    static func brokenEditsJSON(_ items: [BrokenEdit]) -> String {
        let objects = items.map { b -> [String: String] in
            [
                "contentHash": b.contentHash,
                "field": b.field.rawValue,
                "referencedID": b.referencedID,
            ]
        }
        return encode(objects)
    }

    static func structuralViolationsJSON(_ items: [StructuralViolation]) -> String {
        let objects = items.map { v -> [String: String] in
            [
                "categoryID": v.categoryID,
                "displayName": v.displayName,
                "kind": v.kind.rawValue,
            ]
        }
        return encode(objects)
    }

    static func staleRefsJSON(_ items: [StaleEditRef]) -> String {
        let objects = items.map { ["contentHash": $0.contentHash] }
        return encode(objects)
    }

    static func danglingReserveLinksJSON(_ items: [AppViewModel.DanglingReserveLink]) -> String {
        let objects = items.map {
            ["reserve": $0.reserveName, "type": $0.type.rawValue, "contentHash": $0.contentHash]
        }
        return encode(objects)
    }

    static func danglingReimbursementLinksJSON(_ items: [AppViewModel.DanglingReimbursementLink]) -> String {
        let objects = items.map { link -> [String: String] in
            [
                "expenseHash": link.expenseHash,
                "reimbursementHash": link.reimbursementHash,
                "missing": [link.expenseMissing ? "expense" : nil,
                            link.sourceMissing ? "source" : nil]
                    .compactMap { $0 }.joined(separator: "+"),
            ]
        }
        return encode(objects)
    }

    /// The Rule overlaps check as one object: invalid patterns, then each overlap
    /// group's rules (the first wins today) and transactions. `rules` is indexed by
    /// pipeline position (`CategoryRuleRow.id`); `transactions` maps row id →
    /// `{date, details, amount}`.
    static func ruleOverlapsJSON(
        _ report: RuleOverlapReport,
        rules: [CategoryRuleRow],
        transactions: [String: [String: String]]
    ) -> String {
        func category(_ index: Int) -> String {
            guard rules.indices.contains(index) else { return "" }
            return "\(rules[index].categoryName) · \(rules[index].subcategoryName)"
        }
        func pattern(_ index: Int) -> String {
            rules.indices.contains(index) ? rules[index].pattern : ""
        }
        let object: [String: Any] = [
            "invalidPatterns": report.invalid.map {
                ["category": category($0.ruleIndex), "message": $0.message, "pattern": pattern($0.ruleIndex)]
            },
            "overlaps": report.groups.map { group -> [String: Any] in
                [
                    "rules": group.ruleIndices.enumerated().map { position, index in
                        ["category": category(index), "pattern": pattern(index), "wins": position == 0 ? "true" : "false"]
                    },
                    "transactions": group.rowIDs.compactMap { transactions[$0] },
                ]
            },
        ]
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    // MARK: - Private

    private static func encode(_ objects: [[String: String]]) -> String {
        guard !objects.isEmpty else { return "[]" }
        let data = try! JSONSerialization.data(
            withJSONObject: objects,
            options: [.prettyPrinted, .sortedKeys]
        )
        return String(data: data, encoding: .utf8) ?? "[]"
    }
}
