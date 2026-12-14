import Foundation

/// A regex that failed to compile, carrying a message fit for display.
nonisolated struct PatternError: Error, Equatable {
    let message: String
}

/// One row that matched a background search: its position in the searched
/// texts, and where in that text the pattern matched.
nonisolated struct PatternRowMatch: Equatable, Sendable {
    let index: Int
    let ranges: [Range<String.Index>]
}

/// How a background search ended.
nonisolated enum PatternSearchOutcome: Equatable, Sendable {
    case matched([PatternRowMatch])
    /// The budget ran out (e.g. catastrophic backtracking) before every row was checked.
    case tooSlow
    /// The calling task was cancelled, typically because the query changed.
    case cancelled
}

/// Stateless helpers for the Patterns tab. Compiles a query exactly as
/// `ImportPipeline` compiles category patterns (`.caseInsensitive`, no other
/// options), so "matches here" means "would match as a category pattern".
/// `nonisolated` because the target defaults to `MainActor` and `search` runs off it.
nonisolated enum PatternMatcher {

    /// `.success(nil)` for an empty query (show everything), `.success(regex)`
    /// when valid, `.failure` with the compiler's message otherwise. Whitespace
    /// is not trimmed: `" "` is a real pattern, as it would be in the pipeline.
    static func compile(_ query: String) -> Result<NSRegularExpression?, PatternError> {
        guard !query.isEmpty else { return .success(nil) }
        do {
            return .success(try NSRegularExpression(pattern: query, options: .caseInsensitive))
        } catch {
            return .failure(PatternError(message: error.localizedDescription))
        }
    }

    /// Every match of `regex` in `text`, in order. Zero-width matches (e.g. `^`)
    /// are included, so a non-empty result means the text matches.
    static func matchRanges(of regex: NSRegularExpression, in text: String) -> [Range<String.Index>] {
        let fullRange = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: fullRange).compactMap { Range($0.range, in: text) }
    }

    /// Matches `pattern` against every text off the main thread. An empty pattern
    /// returns every row unhighlighted; an invalid one returns no rows.
    ///
    /// A pathological pattern like `(a+)+$` can backtrack for days on one short
    /// string, so matching uses `.reportProgress`: ICU calls back periodically
    /// even mid-match, and the callback stops on cancellation or when `budget`
    /// runs out. Takes and returns plain values (the regex is compiled here), so
    /// nothing non-`Sendable` crosses threads.
    @concurrent
    static func search(pattern: String, in texts: [String], budget: Duration = .seconds(2)) async -> PatternSearchOutcome {
        guard case .success(let compiled) = compile(pattern) else { return .matched([]) }
        guard let regex = compiled else {
            return .matched(texts.indices.map { PatternRowMatch(index: $0, ranges: []) })
        }

        let deadline = ContinuousClock.now + budget
        var rows: [PatternRowMatch] = []
        for (index, text) in texts.enumerated() {
            var ranges: [Range<String.Index>] = []
            var interrupted = false
            regex.enumerateMatches(in: text, options: .reportProgress, range: NSRange(text.startIndex..., in: text)) { result, _, stop in
                if let result, let range = Range(result.range, in: text) {
                    ranges.append(range)
                }
                if Task.isCancelled || ContinuousClock.now >= deadline {
                    interrupted = true
                    stop.pointee = true
                }
            }
            if interrupted || Task.isCancelled || ContinuousClock.now >= deadline {
                return Task.isCancelled ? .cancelled : .tooSlow
            }
            if !ranges.isEmpty { rows.append(PatternRowMatch(index: index, ranges: ranges)) }
        }
        return .matched(rows)
    }
}
