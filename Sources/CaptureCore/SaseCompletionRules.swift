import Foundation

/// Why the client asks the server for rows. This is also the LSP context.
public enum SaseCompletionRequest: Equatable, Sendable {
    /// Typing or deleting. Carries the last trigger in the token.
    case automatic(String)
    /// Ctrl+Space.
    case explicit

    var context: SaseLspObject {
        switch self {
        case .automatic(let trigger): return ["triggerKind": 2, "triggerCharacter": trigger]
        case .explicit: return ["triggerKind": 1]
        }
    }
}

/// The pure half of the completion contract Capture shares with the Obsidian
/// plugin. `Tests/Fixtures/sase-completion-contract.json` drives every case here.
public enum SaseCompletionRules {
    /// What moved the caret or the text. `other` covers paste, undo, redo,
    /// preload, restore, composition, caret motion and unrelated analysis.
    public enum Cause: String, Sendable {
        case typed, deleted, explicit, other
    }

    public struct Decision: Equatable, Sendable {
        /// Nil sends nothing and ends the session.
        public let request: SaseCompletionRequest?
        /// Whether usable rows may be visible at this input.
        public let shows: Bool

        public static let quiet = Decision(request: nil, shows: false)
    }

    /// The non-whitespace run that ends at the caret.
    public static func token(in before: String) -> String {
        let scalars = before.unicodeScalars
        guard let space = scalars.lastIndex(where: { $0.properties.isWhitespace }) else {
            return before
        }
        return String(scalars[scalars.index(after: space)...])
    }

    public static func lastTrigger(in token: String, triggers: [String]) -> String? {
        let text = token as NSString
        var last: (location: Int, trigger: String)?
        for trigger in triggers where !trigger.isEmpty {
            let found = text.range(of: trigger, options: [.backwards, .literal]).location
            if found != NSNotFound, found >= (last?.location ?? 0) { last = (found, trigger) }
        }
        return last?.trigger
    }

    /// `before` is the payload line up to the caret. `active` includes a
    /// pending or hidden request in the same token.
    public static func decide(
        before: String, cause: Cause, active: Bool, silenced: Bool = false, triggers: [String]
    ) -> Decision {
        if cause == .explicit { return Decision(request: .explicit, shows: true) }
        guard !silenced, cause == .typed || (cause == .deleted && active) else { return .quiet }
        let token = token(in: before)
        guard let trigger = lastTrigger(in: token, triggers: triggers) else { return .quiet }
        // A bare `#` matches everything, so it only warms the next key.
        return Decision(request: .automatic(trigger), shows: token != "#")
    }

    /// The selected visible row beside the text it would replace right now.
    public struct Selection: Equatable, Sendable {
        public let live: String
        public let template: String
        public let isSnippet: Bool
        public let hasAdditionalEdits: Bool

        public init(
            live: String, template: String, isSnippet: Bool, hasAdditionalEdits: Bool = false
        ) {
            self.live = live
            self.template = template
            self.isSnippet = isSnippet
            self.hasAdditionalEdits = hasAdditionalEdits
        }

        /// True when accepting could at most add one trailing space.
        public var isFinished: Bool {
            guard !hasAdditionalEdits else { return false }
            let inserted = (isSnippet ? SaseLspSnippet.parse(template).text : template).utf8
            if inserted.elementsEqual(live.utf8) { return true }
            return inserted.last == UInt8(ascii: " ")
                && inserted.dropLast().elementsEqual(live.utf8)
        }
    }

    public enum Key: Sendable {
        case returnKey, tab
    }

    public enum KeyAction: String, Sendable {
        /// Completion does not own this key. Route the original event.
        case host
        case accept
        /// Consume the key once and queue a `SasePendingAccept`.
        case wait
    }

    /// Decided at keydown. `selection` is nil without visible rows, and
    /// `pending` means the rows are not from a current reply.
    public static func action(for key: Key, selection: Selection?, pending: Bool) -> KeyAction {
        guard let selection else { return .host }
        if key == .returnKey, selection.isFinished { return .host }
        return pending ? .wait : .accept
    }
}

/// One editor input. `revision` moves on every edit and user selection, so an
/// edit followed by undo is a different input with the same text.
public struct SaseCompletionInput: Equatable, Sendable {
    public let session: UInt64
    public let revision: UInt64
    public let item: Int
    public let position: SasePayload.Position

    public init(session: UInt64, revision: UInt64, item: Int, position: SasePayload.Position) {
        self.session = session
        self.revision = revision
        self.item = item
        self.position = position
    }
}

/// Everything a reply depends on. Only rows from a reply whose snapshot equals
/// the live one may edit the draft.
public struct SaseCompletionSnapshot: Equatable, Sendable {
    public let input: SaseCompletionInput
    public let server: UInt64
    public let document: SaseLspDocument

    public init(input: SaseCompletionInput, server: UInt64, document: SaseLspDocument) {
        self.input = input
        self.server = server
        self.document = document
    }
}

/// What the user chose, without offsets that move while the reply is out.
public struct SaseCompletionIdentity: Hashable, Sendable {
    public let label: String
    public let kind: Int?
    public let detail: String?
    public let template: String

    public init(_ item: SaseLspCompletionItem) {
        label = item.label
        kind = item.kind
        detail = item.detail
        template = item.insertionTemplate
    }
}

/// One consumed accept that waits for the reply to the input it was pressed on.
/// It never falls back to another row, a newline or a submit.
public struct SasePendingAccept: Sendable {
    public static let limit: Duration = .milliseconds(250)

    public enum Outcome: Equatable, Sendable {
        /// Superseded reply. Keep waiting for the current one.
        case wait
        /// Index into the current reply's items.
        case apply(Int)
        case cancel
    }

    public let row: SaseCompletionIdentity
    private let input: SaseCompletionInput
    private let server: UInt64
    private let uri: String
    private let limit: Duration

    public init(
        row: SaseCompletionIdentity, input: SaseCompletionInput, server: UInt64, uri: String,
        limit: Duration = Self.limit
    ) {
        self.limit = limit
        self.row = row
        self.input = input
        self.server = server
        self.uri = uri
    }

    /// Check on every change while waiting. Dismissal, blur and hide end the
    /// completion session, so they arrive here as another input.
    public func survives(
        input: SaseCompletionInput, server: UInt64, uri: String, elapsed: Duration
    ) -> Bool {
        elapsed <= limit && input == self.input && server == self.server && uri == self.uri
    }

    public func outcome(
        reply: SaseCompletionSnapshot, items: [SaseLspCompletionItem],
        live: SaseCompletionSnapshot, elapsed: Duration
    ) -> Outcome {
        guard
            survives(
                input: live.input, server: live.server, uri: live.document.uri, elapsed: elapsed)
        else { return .cancel }
        guard reply == live else { return .wait }
        let matches = items.indices.filter { SaseCompletionIdentity(items[$0]) == row }
        guard matches.count == 1, let match = matches.first else { return .cancel }
        return .apply(match)
    }
}
