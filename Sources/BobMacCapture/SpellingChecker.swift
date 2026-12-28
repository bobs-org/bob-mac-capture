import AppKit

/// The macOS spell checker, as far as Capture uses it. Tests use their own, so
/// they never touch the dictionary of the Mac they run on.
@MainActor
protocol SpellingChecker: AnyObject {
    /// Goes along with every call. One word is too little text for macOS to
    /// tell its language.
    var language: String { get }
    func knows(_ word: String, language: String) -> Bool
    func suggestions(for word: String, language: String) -> [String]
    /// Adds the word to the dictionary that all Mac apps share.
    func learn(_ word: String)
    func unlearn(_ word: String)
}

@MainActor
final class MacSpellingChecker: SpellingChecker {
    private let checker = NSSpellChecker.shared

    var language: String { checker.language() }

    func knows(_ word: String, language: String) -> Bool {
        checker.checkSpelling(
            of: word, startingAt: 0, language: language, wrap: false,
            inSpellDocumentWithTag: 0, wordCount: nil
        ).location == NSNotFound
    }

    func suggestions(for word: String, language: String) -> [String] {
        checker.guesses(
            forWordRange: NSRange(location: 0, length: word.utf16.count), in: word,
            language: language, inSpellDocumentWithTag: 0) ?? []
    }

    func learn(_ word: String) { checker.learnWord(word) }

    func unlearn(_ word: String) { checker.unlearnWord(word) }
}
