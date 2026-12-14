import Foundation

/// A regex that failed to compile, carrying a message fit for display.
struct PatternError: Error, Equatable {
    let message: String
}

/// Stateless helpers for the Patterns tab. Compiles a query exactly as
/// `ImportPipeline` compiles category patterns (`.caseInsensitive`, no other
/// options), so "matches here" means "would match as a category pattern".
enum PatternMatcher {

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

    /// Whether `regex` matches `text` at all — the pipeline's own `firstMatch`
    /// test. Cheap enough to filter every transaction on each keystroke.
    static func isMatch(_ regex: NSRegularExpression, in text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// Every match of `regex` in `text`, in order. Zero-width matches (e.g. `^`)
    /// are included, so a non-empty result means the text matches.
    static func matchRanges(of regex: NSRegularExpression, in text: String) -> [Range<String.Index>] {
        let fullRange = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: fullRange).compactMap { Range($0.range, in: text) }
    }
}
