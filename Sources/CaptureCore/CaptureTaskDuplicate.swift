import Foundation

/// One checked copy of a saved task, as one insertion into the draft that was
/// sent with it. Bob decides what is copied and where it goes. This type only
/// checks that the reply is an insertion and turns Bob's lines into offsets.
public struct CaptureTaskDuplicate: Equatable, Sendable {
    /// Shown when the resolved Bob is older than `capture-draft --task-ref`.
    public static let unsupportedText = "Update bob to duplicate tasks"
    public static let actionLine = "Inserts a copy into your draft"
    /// Bob's code for a picked row that no longer names a task line.
    public static let taskChangedCode = "task_changed"

    /// The copy and the line breaks that set it apart.
    public let insertion: String
    /// UTF-16 offset in the draft where `insertion` goes. Nothing is replaced.
    public let location: Int
    /// UTF-16 offset of the end of the copy's title in the resulting draft.
    public let caret: Int
    /// What the copy left out or moved, in Bob's words.
    public let notices: [String]
    /// The original as `capture-related --exclude` takes it.
    public let original: String

    /// What the strip says when Bob gave no refusal of its own.
    public static func failureText(for error: Error) -> String {
        switch error {
        case BobClientError.unsupportedCommand, BobClientError.unsupportedOption:
            unsupportedText
        case BobClientError.timedOut:
            "Bob took too long to copy that task. Try again."
        default:
            "Bob couldn't copy that task. Try again."
        }
    }
}

public struct CaptureTaskDuplicateRefusal: Decodable, Equatable, Sendable {
    public let code: String
    public let message: String

    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }
}

public enum CaptureTaskDuplicateResponse: Equatable, Sendable {
    case success(CaptureTaskDuplicate)
    case refusal(CaptureTaskDuplicateRefusal)

    private struct Envelope: Decodable {
        let ok: Bool
        let schemaVersion: Int

        enum CodingKeys: String, CodingKey {
            case ok
            case schemaVersion = "schema_version"
        }
    }

    private struct Copy: Decodable {
        struct Insert: Decodable {
            let afterLine: Int
            let text: String
            let caretLine: Int

            enum CodingKeys: String, CodingKey {
                case text
                case afterLine = "after_line"
                case caretLine = "caret_line"
            }
        }

        let line: Int
        let text: String
        let notices: [String]
        let insert: Insert
    }

    static func decode(
        _ result: BobProcessResult, notePath: String, ref: String, draft: String,
        using decoder: JSONDecoder
    ) throws -> Self {
        let stderr = boundedProcessText(result.stderr)
        guard result.exitStatus == 0 || (result.exitStatus == 1 && !result.stdout.isEmpty) else {
            throw BobClientError.processFailed(
                command: result.command, exitStatus: result.exitStatus, stderr: stderr
            )
        }
        guard !result.stdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: result.command, exitStatus: result.exitStatus, stderr: stderr
            )
        }
        let reply = Data(result.stdout.utf8)
        if let envelope = try? decoder.decode(Envelope.self, from: reply) {
            guard envelope.schemaVersion == 1 else {
                throw BobClientError.schemaMismatch(
                    command: result.command, expected: 1, actual: envelope.schemaVersion
                )
            }
            if envelope.ok, result.exitStatus == 0,
                let copy = try? decoder.decode(Copy.self, from: reply),
                let duplicate = placed(copy, notePath: notePath, ref: ref, in: draft)
            {
                return .success(duplicate)
            }
            if !envelope.ok, result.exitStatus == 1,
                let refusal = try? decoder.decode(CaptureTaskDuplicateRefusal.self, from: reply),
                !refusal.code.isEmpty,
                !refusal.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                return .refusal(refusal)
            }
        }
        throw BobClientError.malformedJSON(
            command: result.command, exitStatus: result.exitStatus, stderr: stderr,
            reason: "Invalid capture-draft reply for this draft"
        )
    }

    /// Nil unless the reply is the copy alone, padded only by line breaks, on
    /// lines of its own, with the caret line on its title.
    private static func placed(
        _ copy: Copy, notePath: String, ref: String, in draft: String
    ) -> CaptureTaskDuplicate? {
        let insert = Array(copy.insert.text.utf16)
        let text = Array(copy.text.utf16)
        let digest = ref.split(separator: ":", omittingEmptySubsequences: false).last ?? ""
        guard copy.line > 0, !digest.isEmpty,
            let first = text.first, !CaptureDraftLines.isBreak(first),
            let last = text.last, !CaptureDraftLines.isBreak(last),
            let lead = insert.firstIndex(where: { !CaptureDraftLines.isBreak($0) }),
            insert.dropFirst(lead).starts(with: text),
            insert.dropFirst(lead + text.count).allSatisfy(CaptureDraftLines.isBreak),
            let line = CaptureDraftLines.utf16Range(ofLine: copy.insert.afterLine, in: draft),
            // Without a break of its own the title would join the typed line.
            lead > 0 || line.isEmpty
        else { return nil }
        var result = Array(draft.utf16)
        result.insert(contentsOf: insert, at: line.upperBound)
        let title = line.upperBound + lead
        guard CaptureDraftLines.number(at: title, in: result) == copy.insert.caretLine else {
            return nil
        }
        let titleLength = text.firstIndex(where: CaptureDraftLines.isBreak) ?? text.count
        return CaptureTaskDuplicate(
            insertion: copy.insert.text,
            location: line.upperBound,
            caret: title + titleLength,
            notices: copy.notices.filter { !$0.isEmpty },
            original: "\(notePath):\(copy.line):\(digest)"
        )
    }
}

/// Bob's line numbers for a draft. LF, CRLF and a lone CR each end a line, and
/// the empty line after a final break counts.
public enum CaptureDraftLines {
    private static let lineFeed = UInt16(10)
    private static let carriageReturn = UInt16(13)

    static func isBreak(_ unit: UInt16) -> Bool {
        unit == lineFeed || unit == carriageReturn
    }

    /// The 1-based line that holds a UTF-16 offset.
    public static func number(at offset: Int, in draft: String) -> Int {
        number(at: offset, in: Array(draft.utf16))
    }

    static func number(at offset: Int, in units: [UInt16]) -> Int {
        var line = 1
        var index = 0
        while index < min(offset, units.count) {
            let end = endOfBreak(at: index, in: units)
            if let end, end <= offset { line += 1 }
            index = end ?? index + 1
        }
        return line
    }

    /// The UTF-16 range of a line's text, without its break. Nil when the
    /// draft has no such line.
    static func utf16Range(ofLine wanted: Int, in draft: String) -> Range<Int>? {
        guard wanted > 0 else { return nil }
        let units = Array(draft.utf16)
        var line = 1
        var start = 0
        var index = 0
        while index < units.count {
            guard let end = endOfBreak(at: index, in: units) else {
                index += 1
                continue
            }
            if line == wanted { return start..<index }
            line += 1
            start = end
            index = end
        }
        return line == wanted ? start..<units.count : nil
    }

    private static func endOfBreak(at index: Int, in units: [UInt16]) -> Int? {
        guard isBreak(units[index]) else { return nil }
        let isPair =
            units[index] == carriageReturn && index + 1 < units.count
            && units[index + 1] == lineFeed
        return index + (isPair ? 2 : 1)
    }
}

/// The originals that Similar tasks leaves out while their copies are in the
/// draft. Undo brings back the exact text a copy went into, and redo the exact
/// text it left, so comparing the draft with both is enough to follow them.
public struct CaptureDuplicateExclusions: Equatable, Sendable {
    private struct Copy: Equatable, Sendable {
        let original: String
        let before: String
        let after: String
        var isActive = false
    }

    private var copies: [Copy] = []
    /// The draft that was just emptied, and the copies it held. Undo can bring
    /// that draft back in one step.
    private var emptied: (draft: String, active: [Bool])?
    private var draft = ""

    public init() {}

    public static func == (left: Self, right: Self) -> Bool {
        left.copies == right.copies && left.draft == right.draft
    }

    public var active: [String] {
        var seen: Set<String> = []
        return copies.filter(\.isActive).map(\.original).filter { seen.insert($0).inserted }
    }

    /// Call before the edit. The copy counts once the draft reads `after`.
    public mutating func record(_ original: String, before: String, after: String) {
        copies.removeAll { !$0.isActive && Self.same($0.after, after) }
        copies.append(Copy(original: original, before: before, after: after))
        emptied = nil
        draft = before
    }

    /// The edit failed, so its copy never reached the draft.
    public mutating func forgetLast() {
        _ = copies.popLast()
    }

    /// Follow the draft. Costs nothing until something was duplicated.
    public mutating func follow(_ text: String) {
        guard !copies.isEmpty, !Self.same(text, draft) else { return }
        if text.isEmpty {
            emptied = (draft, copies.map(\.isActive))
            for index in copies.indices { copies[index].isActive = false }
        } else {
            if let emptied, draft.isEmpty, Self.same(emptied.draft, text) {
                for (index, isActive) in zip(copies.indices, emptied.active) {
                    copies[index].isActive = isActive
                }
            }
            emptied = nil
            for index in copies.indices {
                if Self.same(copies[index].after, text) {
                    copies[index].isActive = true
                } else if Self.same(copies[index].before, text) {
                    copies[index].isActive = false
                }
            }
        }
        draft = text
    }

    /// Other captures of a held-back draft return to the editor. Take up what
    /// was known when they left, and keep what was copied into the one that was
    /// alone. Call before `follow` sees their text.
    public mutating func restore(_ held: Self) {
        let added = copies.filter { copy in
            copy.isActive
                && !held.copies.contains {
                    $0.original == copy.original && Self.same($0.after, copy.after)
                }
        }
        self = held
        copies += added
    }

    /// Undo does not reach past a capture, stash or discard.
    public mutating func reset() {
        self = Self()
    }

    /// Two spellings of one letter are equal in Swift but not in the draft.
    private static func same(_ left: String, _ right: String) -> Bool {
        left.utf8.count == right.utf8.count && left.utf8.elementsEqual(right.utf8)
    }
}
