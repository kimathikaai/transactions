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

    @Test("isMatch mirrors the pipeline's firstMatch test, zero-width included")
    func isMatchMirrorsFirstMatch() {
        #expect(PatternMatcher.isMatch(regex("globex"), in: "PAY GLOBEX CORP"))
        #expect(PatternMatcher.isMatch(regex("^"), in: "GLOBEX"))
        #expect(!PatternMatcher.isMatch(regex("xyz"), in: "GLOBEX CORP"))
    }

    @Test("Ranges land on the right characters in non-ASCII text")
    func unicodeRangesAreCorrect() {
        #expect(matched("paris", "CAFÉ ☕ PARIS") == ["PARIS"])
    }
}
