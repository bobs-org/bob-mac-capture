import Foundation

/// Tells a typed or deleted character from every other way text can change.
/// Each key is noted against the live editor before AppKit handles it. The
/// change AppKit then makes must be exactly that key's, or it is `other`.
public struct SaseCompletionKeystrokes {
    /// One change to report, in order. Two fast keys can arrive as one.
    public struct Step: Equatable, Sendable {
        public let text: String
        public let caretUTF16: Int?
        public let cause: SaseCompletionRules.Cause
    }

    fileprivate struct Key {
        /// Nil for a deletion, whose extent only AppKit knows.
        let typed: String?
        let text: String
        let selection: NSRange
    }

    private var keys: [Key] = []

    public init() {}

    /// `typed` is nil for a deleting key.
    public mutating func note(typed: String?, text: String, selection: NSRange) {
        guard selection.location >= 0, NSMaxRange(selection) <= text.utf16.count else { return }
        // Enough for any burst, and bounded when AppKit ignores the keys.
        if keys.count == 32 { keys.removeFirst() }
        keys.append(Key(typed: typed, text: text, selection: selection))
    }

    public mutating func forget() { keys = [] }

    /// Explains the change from `old` to the live text and forgets its keys.
    public mutating func steps(
        from old: String, to text: String, caretUTF16: Int?
    ) -> [Step] {
        defer { keys = [] }
        let other = [Step(text: text, caretUTF16: caretUTF16, cause: .other)]
        guard let first = keys.firstIndex(where: { $0.text.utf8.elementsEqual(old.utf8) }) else {
            return other
        }
        var steps: [Step] = []
        for index in keys.indices[first...] {
            let key = keys[index]
            let isLast = index == keys.count - 1
            let result = isLast ? text : keys[index + 1].text
            let caret =
                isLast
                ? caretUTF16
                : (keys[index + 1].selection.length == 0 ? keys[index + 1].selection.location : nil)
            // AppKit may ignore a key, such as Delete at the end of the text.
            if result.utf8.elementsEqual(key.text.utf8) { continue }
            guard let caret, key.explains(result, caret: caret) else { return other }
            steps.append(
                Step(
                    text: result, caretUTF16: caret,
                    cause: key.typed == nil ? .deleted : .typed))
        }
        return steps.isEmpty ? other : steps
    }
}

extension SaseCompletionKeystrokes.Key {
    func explains(_ result: String, caret: Int) -> Bool {
        let source = text as NSString
        if let typed {
            return caret == selection.location + typed.utf16.count
                && source.replacingCharacters(in: selection, with: typed).utf8
                    .elementsEqual(result.utf8)
        }
        // One run went away, and it touched the caret or was the selection.
        let length = source.length - result.utf16.count
        guard length > 0, caret >= 0, caret + length <= source.length else { return false }
        let gone = NSRange(location: caret, length: length)
        guard
            selection.length > 0
                ? gone == selection
                : caret == selection.location || NSMaxRange(gone) == selection.location
        else { return false }
        return source.replacingCharacters(in: gone, with: "").utf8.elementsEqual(result.utf8)
    }
}
