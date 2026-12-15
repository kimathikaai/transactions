import Foundation
import Testing
@testable import transactions_ui

/// Decodes the committed seed file and asserts its structural invariants.
/// The seed is the single source of truth for categories — the runtime read
/// path is CategoryLookup + CategoryStore.
struct CategorySeedDecodesTests {

    private var seedURL: URL {
        // #filePath => .../transactions-uiTests/CategorySeedDecodesTests.swift
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // transactions-uiTests/
            .deletingLastPathComponent()   // repo root
            .appendingPathComponent("transactions-ui/Data/demo/categories.json")
    }

    private func loadSeed() throws -> [transactions_ui.Category] {
        let data = try Data(contentsOf: seedURL)
        return try JSONDecoder().decode([transactions_ui.Category].self, from: data)
    }

    @Test("Seed decodes as [Category]")
    func decodes() throws {
        let cats = try loadSeed()
        #expect(!cats.isEmpty)
    }

    @Test("Every id has the cat_<uuid> shape and is unique")
    func idShape() throws {
        let cats = try loadSeed()
        var seen = Set<String>()
        for c in cats {
            #expect(c.id.hasPrefix("cat_"), "\(c.id) missing prefix")
            let suffix = String(c.id.dropFirst(4))
            #expect(UUID(uuidString: suffix) != nil, "\(c.id) not a uuid")
            #expect(!seen.contains(c.id), "duplicate id \(c.id)")
            seen.insert(c.id)
        }
    }

    @Test("displayName is globally unique across the whole catalog")
    func namesUnique() throws {
        let cats = try loadSeed()
        var seen = Set<String>()
        for c in cats {
            #expect(!seen.contains(c.displayName), "duplicate displayName \(c.displayName)")
            seen.insert(c.displayName)
        }
    }

    @Test("Every leaf's parent exists, is a root, and shares its transactionType")
    func parentIntegrity() throws {
        let cats = try loadSeed()
        let byID = Dictionary(uniqueKeysWithValues: cats.map { ($0.id, $0) })
        for c in cats where c.parent != nil {
            guard let parent = byID[c.parent!] else {
                Issue.record("leaf \(c.displayName) references missing parent \(c.parent!)")
                continue
            }
            #expect(parent.parent == nil, "\(c.displayName)'s parent is itself a leaf")
            #expect(parent.transactionType == c.transactionType,
                    "\(c.displayName) transactionType mismatch with parent")
        }
    }

    @Test("Roots have empty patterns; leaves may have patterns")
    func rootsHaveNoPatterns() throws {
        let cats = try loadSeed()
        for c in cats where c.parent == nil {
            #expect(c.patterns.isEmpty, "root \(c.displayName) unexpectedly has patterns")
        }
    }

    @Test("No pattern string is blank")
    func noBlankPatterns() throws {
        let cats = try loadSeed()
        for c in cats {
            for pattern in c.patterns {
                #expect(!pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        "\(c.displayName) has a blank pattern (would match everything)")
            }
        }
    }

    @Test("Both transfer roots have patterned leaves (transfers are detected only by patterns)")
    func transferRootsHavePatternedLeaves() throws {
        let cats = try loadSeed()
        for type in [TransactionType.transfer_in, .transfer_out] {
            let root = try #require(cats.first { $0.parent == nil && $0.transactionType == type })
            #expect(cats.contains { $0.parent == root.id && !$0.patterns.isEmpty },
                    "\(root.displayName) has no patterned subcategory")
        }
    }

    @Test("No pattern is shared across leaves, except one Transfer In and one Transfer Out leaf")
    func patternsAreUniqueAcrossLeaves() throws {
        let cats = try loadSeed()
        // Match-time is case-insensitive, so compare normalized to catch
        // patterns that would ambiguously claim the same rows across two leaves.
        // A transfer pattern may sit under both transfer roots: debit rows only try
        // Transfer Out rules and credit rows only Transfer In, so they never compete.
        let ownersByPattern = Dictionary(grouping: cats.flatMap { c in c.patterns.map { ($0.lowercased(), c) } },
                                         by: \.0).mapValues { $0.map(\.1) }
        let transferPair: Set<TransactionType> = [.transfer_in, .transfer_out]
        for (pattern, owners) in ownersByPattern where owners.count > 1 {
            if owners.count == 2, Set(owners.map(\.transactionType)) == transferPair { continue }
            Issue.record("pattern \"\(pattern)\" is claimed by \(owners.map(\.displayName).joined(separator: ", "))")
        }
    }
}
