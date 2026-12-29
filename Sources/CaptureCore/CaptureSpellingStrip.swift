import Foundation

/// The one-row strip that fixes the typos of one draft, one word at a time.
public struct CaptureSpellingStrip: Equatable, Sendable {
    /// One suggestion as the row shows it.
    public struct Fix: Equatable, Sendable, Identifiable {
        public let number: Int
        public let text: String
        public let isSelected: Bool

        public var id: Int { number }
        /// Return takes the selected fix, so its keycap says so.
        public var key: String { isSelected ? "↩" : "\(number)" }
    }

    public static let fixLimit = 3

    /// The draft these typos are in. A fix may touch no other.
    public let draft: String
    /// In the order the strip visits them, and never empty.
    public private(set) var typos: [CaptureSpellingWord]
    public private(set) var index = 0
    public private(set) var fixes: [String] = []
    /// The selected fix, counted from 0.
    public private(set) var selection = 0
    /// The word was just learned, and the row offers to take that back.
    public private(set) var isLearned = false

    /// Nil without typos. `suggestions` is asked for the first word only.
    public init?(
        draft: String, typos: [CaptureSpellingWord], caretUTF8: Int,
        suggestions: (String) -> [String]
    ) {
        guard !typos.isEmpty else { return nil }
        self.draft = draft
        self.typos = Self.nearestFirst(typos, caretUTF8: caretUTF8)
        loadFixes(suggestions)
    }

    public var word: CaptureSpellingWord { typos[index] }

    /// The word that the draft shows as being fixed.
    public var washedWord: CaptureSpellingWord? { isLearned ? nil : word }

    /// Typos at or before the caret, nearest first, then the ones after it.
    static func nearestFirst(
        _ typos: [CaptureSpellingWord], caretUTF8: Int
    ) -> [CaptureSpellingWord] {
        typos.filter { $0.bytes.lowerBound <= caretUTF8 }.reversed()
            + typos.filter { $0.bytes.lowerBound > caretUTF8 }
    }

    /// At most `limit` fixes. A selected fix past the limit takes the last
    /// place, so Return never uses one that is not on screen.
    public func shownFixes(limit: Int) -> [Fix] {
        guard limit > 0 else { return [] }
        var shown = Array(fixes.indices.prefix(limit))
        if fixes.indices.contains(selection), !shown.contains(selection) {
            shown[shown.count - 1] = selection
        }
        return shown.map {
            Fix(number: $0 + 1, text: fixes[$0], isSelected: $0 == selection)
        }
    }

    /// Fix `number`, counted from 1, or the selected one.
    public func fix(_ number: Int? = nil) -> String? {
        let place = number.map { $0 - 1 } ?? selection
        return !isLearned && fixes.indices.contains(place) ? fixes[place] : nil
    }

    // MARK: - Changes

    public mutating func moveSelection(by step: Int) {
        guard !fixes.isEmpty else { return }
        selection = (selection + step + fixes.count) % fixes.count
    }

    /// Goes to the next typo and wraps. False when learning a word left none.
    public mutating func goToNextTypo(suggestions: (String) -> [String]) -> Bool {
        var next = index + 1
        if isLearned {
            let learned = word.text.lowercased()
            let isLeft = { (typo: CaptureSpellingWord) in typo.text.lowercased() != learned }
            let left = typos.filter(isLeft)
            guard !left.isEmpty else { return false }
            next = typos[..<index].filter(isLeft).count
            typos = left
            isLearned = false
        }
        index = next % typos.count
        loadFixes(suggestions)
        return true
    }

    public mutating func toggleLearned() { isLearned.toggle() }

    private mutating func loadFixes(_ suggestions: (String) -> [String]) {
        selection = 0
        fixes = Self.fixes(for: word.text, from: suggestions(word.text))
    }

    /// Up to `fixLimit` non-empty unique suggestions, never the word itself.
    public static func fixes(for word: String, from suggestions: [String]) -> [String] {
        var result: [String] = []
        for fix in suggestions where !fix.isEmpty && fix != word && !result.contains(fix) {
            result.append(fix)
            if result.count == fixLimit { break }
        }
        return result
    }

    // MARK: - The caret

    /// Where a caret lands once `range` reads as `length` units of new text. It
    /// keeps its place in the text, and one inside the word goes to its end.
    public static func caret(_ caret: Int, afterReplacing range: NSRange, length: Int) -> Int {
        if caret <= range.location { return caret }
        return max(caret, NSMaxRange(range)) - range.length + length
    }

    // MARK: - Text

    public var position: String { "\(index + 1) of \(typos.count)" }

    /// The status line, or nil for the usual one.
    public var status: String? {
        if isLearned { return nil }
        return fixes.isEmpty ? "⌘; next · esc close" : "↩ fix · ⌘; next · esc close"
    }

    /// The same line for VoiceOver, which skips the key symbols.
    public var spokenStatus: String? {
        if isLearned { return nil }
        return (fixes.isEmpty ? "" : "Return to fix, ")
            + "Command-semicolon for the next typo, Escape to close"
    }

    /// What VoiceOver says when the row shows a word.
    public var spoken: String {
        if isLearned { return "\(word.text), learned for every Mac app. 0 to undo" }
        guard let selected = fix() else {
            return "\(word.text), no suggestions, typo \(position)"
        }
        let count = fixes.count == 1 ? "1 fix" : "\(fixes.count) fixes"
        return "\(word.text), \(count): \(fixes.joined(separator: ", ")). "
            + "\(selected) selected, typo \(position)"
    }

    /// What VoiceOver says when only the selection moved.
    public var spokenSelection: String? {
        fix().map { "\($0), \(selection + 1) of \(fixes.count)" }
    }
}
