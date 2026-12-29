import Foundation

/// The words of a draft worth a spelling check, from `spelling`. Bob decides
/// which bytes are prose; the app never scans the draft for words. Ranges are
/// half-open UTF-8 byte offsets into the parse's `input`.
public struct CaptureSpelling: Equatable, Sendable, Codable {
    public let words: [Range<Int>]

    public init(words: [Range<Int>]) {
        self.words = words
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        words = try container.decode([[Int]].self, forKey: .words).map { pair in
            guard pair.count == 2, pair[0] >= 0, pair[0] < pair[1] else {
                throw DecodingError.dataCorruptedError(
                    forKey: .words, in: container, debugDescription: "Not a byte range: \(pair)")
            }
            return pair[0]..<pair[1]
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(words.map { [$0.lowerBound, $0.upperBound] }, forKey: .words)
    }

    private enum CodingKeys: String, CodingKey {
        case words
    }
}

/// One of Bob's words, placed in the draft it came from.
public struct CaptureSpellingWord: Equatable, Sendable {
    public let text: String
    /// Where the word sits in the draft's UTF-8.
    public let bytes: Range<Int>
    public let range: Range<String.Index>

    public init(text: String, bytes: Range<Int>, range: Range<String.Index>) {
        self.text = text
        self.bytes = bytes
        self.range = range
    }

    /// Whether the caret is in the word. Its start and its end both count, as
    /// they do for a type name that is still being typed.
    public func holdsCaret(_ caretUTF8: Int?) -> Bool {
        CaptureUnconfiguredThemePresentation.caretIsInName(
            start: bytes.lowerBound, end: bytes.upperBound, caretUTF8: caretUTF8)
    }
}

/// Bob's words in the exact `draft`, in order. One that is out of bounds,
/// splits a character, or starts before the last one ended is dropped.
public func validatedSpellingWords(
    in draft: String, spelling: CaptureSpelling
) -> [CaptureSpellingWord] {
    var words: [CaptureSpellingWord] = []
    var end = 0
    for bytes in spelling.words {
        guard bytes.lowerBound >= end,
            let range = stringRange(in: draft, start: bytes.lowerBound, end: bytes.upperBound)
        else {
            continue
        }
        words.append(CaptureSpellingWord(text: String(draft[range]), bytes: bytes, range: range))
        end = bytes.upperBound
    }
    return words
}

/// `bob capture-lexicon`: the words the vault already uses, in lowercase.
public struct CaptureLexiconResponse: Decodable, Equatable, Sendable, SchemaVersioned {
    public let ok: Bool
    public let schemaVersion: Int
    public let words: Set<String>

    private enum CodingKeys: String, CodingKey {
        case ok
        case schemaVersion = "schema_version"
        case words
    }
}

/// What the spell checker said about each word, kept by word and language. No
/// position is kept, so a late answer cannot mark other text.
public struct CaptureSpellingMemory: Sendable {
    public enum Verdict: Equatable, Sendable {
        case fine
        case typo
        /// The checker must be asked this first.
        case ask(Question)
    }

    public enum Question: Equatable, Sendable {
        case isKnown
        case firstSuggestion
    }

    private struct Key: Hashable, Sendable {
        let word: String
        let language: String
    }

    private var known: [Key: Bool] = [:]
    private var closeTypos: [Key: Bool] = [:]

    public init() {}

    /// A word the checker does not know is fine when the vault uses it, unless
    /// it looks like a slip in a common word.
    public func verdict(
        on word: String, language: String, vaultWords: Set<String>
    ) -> Verdict {
        let key = Key(word: word, language: language)
        guard let isKnown = known[key] else { return .ask(.isKnown) }
        guard !isKnown else { return .fine }
        guard vaultWords.contains(word.lowercased()) else { return .typo }
        guard CaptureSpellingGuard.covers(word) else { return .fine }
        guard let isCloseTypo = closeTypos[key] else { return .ask(.firstSuggestion) }
        return isCloseTypo ? .typo : .fine
    }

    public mutating func remember(isKnown: Bool, word: String, language: String) {
        known[Key(word: word, language: language)] = isKnown
    }

    public mutating func remember(firstSuggestion: String?, word: String, language: String) {
        closeTypos[Key(word: word, language: language)] =
            firstSuggestion.map { CaptureSpellingGuard.isCloseTypo(word, of: $0) } ?? false
    }

    /// Forgets `word` in any case and language, because it was just learned or
    /// unlearned.
    public mutating func forget(_ word: String) {
        let word = word.lowercased()
        known = known.filter { $0.key.word.lowercased() != word }
    }

    /// Forgets which words are unknown, because another app may have learned one.
    public mutating func forgetUnknownWords() {
        known = known.filter(\.value)
    }
}

/// Which of the vault's own words are still marked. Some typos are common
/// enough to be in the vault's list.
public enum CaptureSpellingGuard {
    static let minimumLetters = 6

    static func covers(_ word: String) -> Bool {
        word.filter(\.isLetter).count >= minimumLetters
    }

    /// One edit away from `suggestion`, with the same first letter.
    static func isCloseTypo(_ word: String, of suggestion: String) -> Bool {
        let word = Array(word.lowercased())
        let suggestion = Array(suggestion.lowercased())
        return covers(String(word)) && word.first == suggestion.first
            && isOneEdit(word, suggestion)
    }

    /// One letter added, dropped, or changed, or two neighbours swapped.
    static func isOneEdit(_ left: [Character], _ right: [Character]) -> Bool {
        guard left != right else { return false }
        let start = zip(left, right).prefix { $0 == $1 }.count
        let end = zip(left.dropFirst(start).reversed(), right.dropFirst(start).reversed())
            .prefix { $0 == $1 }.count
        let old = left[start..<(left.count - end)]
        let new = right[start..<(right.count - end)]
        return (old.count <= 1 && new.count <= 1)
            || (old.count == 2 && new.elementsEqual(old.reversed()))
    }
}

/// The status line while marks are on screen.
public enum CaptureSpellingHint {
    /// What Command-semicolon says when it has nothing to fix.
    public static let noTypos = "No typos found"
    public static let notReady = "Spelling is not ready yet"

    public static func text(count: Int) -> String? {
        summary(count).map { "\($0) · ⌘; to fix" }
    }

    /// The same line for VoiceOver, which skips the key symbols.
    public static func spoken(count: Int) -> String? {
        summary(count).map { "\($0), Command-semicolon to fix" }
    }

    private static func summary(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count == 1 ? "1 possible typo" : "\(count) possible typos"
    }
}
