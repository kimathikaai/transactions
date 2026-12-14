import Foundation
import Testing
@testable import transactions_ui

@Suite("Pattern matcher")
struct PatternMatcherTests {

    private func regex(_ query: String) -> NSRegularExpression {
        try! PatternMatcher.compile(query).get()!
    }

    /// The matched substrings of `text`, in order.
    private func matched(_ query: String, _ text: String) -> [String] {
        PatternMatcher.matchRanges(of: regex(query), in: text).map { String(text[$0]) }
    }

    @Test("An empty query compiles to nil (show everything)")
    func emptyQueryCompilesToNil() throws {
        #expect(try PatternMatcher.compile("").get() == nil)
    }

    @Test("An invalid query fails with a message")
    func invalidQueryFails() {
        guard case .failure(let error) = PatternMatcher.compile("(") else {
            Issue.record("expected failure")
            return
        }
        #expect(!error.message.isEmpty)
    }

    @Test("A whitespace-only query is a pattern, not empty")
    func whitespaceQueryIsAPattern() {
        #expect(matched(" ", "A B") == [" "])
    }

    @Test("Matching ignores case, like ImportPipeline")
    func matchIsCaseInsensitive() {
        #expect(matched("globex", "PAY GLOBEX CORP") == ["GLOBEX"])
    }

    @Test("Every match is returned, in order")
    func everyMatchIsReturned() {
        #expect(matched("an", "BANANA") == ["AN", "AN"])
    }

    @Test("No match yields no ranges")
    func noMatchIsEmpty() {
        #expect(matched("xyz", "GLOBEX CORP").isEmpty)
    }

    @Test("A zero-width match still counts as a match")
    func zeroWidthMatchCounts() {
        let ranges = PatternMatcher.matchRanges(of: regex("^"), in: "GLOBEX")
        #expect(ranges.count == 1)
        #expect(ranges.first?.isEmpty == true)
    }

    // MARK: - Background search

    /// Catastrophic backtracking for `(a+)+$`: exponential in the run of a's.
    private let runawayPattern = "(a+)+$"
    private let runawayText = String(repeating: "a", count: 40) + "X"

    @Test("Search returns the matching rows with their ranges")
    func searchReturnsMatchingRowsWithRanges() async {
        let texts = ["BANANA", "GLOBEX", "AN"]
        guard case .matched(let rows) = await PatternMatcher.search(pattern: "an", in: texts) else {
            Issue.record("expected matches")
            return
        }
        #expect(rows.map(\.index) == [0, 2])
        #expect(rows.map(\.ranges.count) == [2, 1])
    }

    @Test("Search with an empty pattern returns every row, unhighlighted")
    func searchWithEmptyPatternReturnsEveryRow() async {
        let outcome = await PatternMatcher.search(pattern: "", in: ["A", "B"])
        #expect(outcome == .matched([PatternRowMatch(index: 0, ranges: []), PatternRowMatch(index: 1, ranges: [])]))
    }

    @Test("Search counts zero-width matches, like the pipeline")
    func searchCountsZeroWidthMatches() async {
        guard case .matched(let rows) = await PatternMatcher.search(pattern: "^", in: ["X"]) else {
            Issue.record("expected matches")
            return
        }
        #expect(rows.count == 1)
        #expect(rows.first?.ranges.count == 1)
        #expect(rows.first?.ranges.first?.isEmpty == true)
    }

    @Test("A runaway pattern is stopped when the budget runs out")
    func runawayPatternStopsWithinBudget() async {
        let start = ContinuousClock.now
        let outcome = await PatternMatcher.search(pattern: runawayPattern, in: [runawayText], budget: .milliseconds(100))
        #expect(outcome == .tooSlow)
        #expect(ContinuousClock.now - start < .seconds(1))
    }

    @Test("A cancelled search stops promptly")
    func cancelledSearchStops() async {
        let pattern = runawayPattern
        let text = runawayText
        let start = ContinuousClock.now
        let task = Task { await PatternMatcher.search(pattern: pattern, in: [text], budget: .seconds(60)) }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        #expect(await task.value == .cancelled)
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test("Ranges land on the right characters in non-ASCII text")
    func unicodeRangesAreCorrect() {
        #expect(matched("paris", "CAFÉ ☕ PARIS") == ["PARIS"])
    }
}
