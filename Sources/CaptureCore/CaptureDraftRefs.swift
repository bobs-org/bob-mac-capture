import Foundation

/// Draft-local reference on a `&`, `*`, `~`, or `~~` marker (grammar 53):
/// `previous` for `&-`, or `anchor` for `&^id` with the named `block_id`.
/// A kind this client does not know still decodes.
public struct CaptureDraftRef: Codable, Equatable, Sendable {
    public let kind: String
    public let blockID: String?

    public init(kind: String, blockID: String? = nil) {
        self.kind = kind
        self.blockID = blockID
    }

    public var isAnchor: Bool { kind == "anchor" }

    private enum CodingKeys: String, CodingKey {
        case kind
        case blockID = "block_id"
    }
}

/// Where an `In this capture` completion row sits relative to its owner.
/// `item` is Bob's one-based draft item number.
public struct CaptureDraftTaskPosition: Codable, Equatable, Sendable {
    public let item: Int
    /// `previous`, `above`, or `below`.
    public let relation: String

    public init(item: Int, relation: String) {
        self.item = item
        self.relation = relation
    }

    public var isPrevious: Bool { relation == "previous" }

    public var badgeText: String {
        relation == "below" ? "↓ below" : "↑ above"
    }

    public var spokenText: String {
        switch relation {
        case "previous":
            return "previous task"
        case "below":
            return "below"
        default:
            return "above"
        }
    }
}

/// One Bob-authored edit against the draft the completion was fetched for.
/// Offsets are UTF-8 bytes.
public struct CaptureDraftEdit: Codable, Equatable, Sendable {
    public let start: Int
    public let end: Int
    public let replacement: String

    public init(start: Int, end: Int, replacement: String) {
        self.start = start
        self.end = end
        self.replacement = replacement
    }
}

/// Bob's multi-edit accept for an unnamed draft task: one edit names the
/// target line and another writes the reference. The app applies both as one
/// replacement, so a single Undo reverts both lines.
public struct CaptureDraftSplice: Equatable, Sendable {
    public let edits: [CaptureDraftEdit]
    /// Caret after every edit, in UTF-8 bytes of the edited draft. Nil puts
    /// it after the reference.
    public let finalCursor: Int?
    /// Bob's one-line summary of both edits, shown before Return.
    public let summary: String?

    public init(edits: [CaptureDraftEdit], finalCursor: Int?, summary: String? = nil) {
        self.edits = edits
        self.finalCursor = finalCursor
        self.summary = summary
    }

    public struct Applied: Equatable, Sendable {
        /// The draft after every edit.
        public let draft: String
        /// UTF-8 caret in `draft`.
        public let caret: Int
        /// The one range of the original draft that covers every edit.
        public let range: CaptureRange
        /// The text written over `range`.
        public let written: String
        /// The reference token in `draft`, without `trailing`.
        public let tokenRange: CaptureRange
        /// The edits that were made, in the original draft's offsets and in
        /// order, with the reference widened and `trailing` included.
        public let edits: [CaptureDraftEdit]
    }

    /// Applies the edits to `draft`. `token` is the picker's replacement
    /// range: exactly one edit must start there, and it widens to the end of
    /// `token` because the picker can hold a filter typed after Bob's range.
    /// With `widensToToken` off, `token` is the range Bob proved the edits
    /// against, so the reference edit must cover exactly that range.
    /// `trailing` lands right after the reference. Returns nil when an edit
    /// is off a character boundary, out of bounds, or overlapping, so a
    /// stale or malformed splice never edits the draft.
    public func applied(
        to draft: String,
        token: CaptureRange,
        widensToToken: Bool = true,
        trailing: String = ""
    ) -> Applied? {
        var ordered = edits.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        let tokenIndexes = ordered.indices.filter { ordered[$0].start == token.start }
        guard tokenIndexes.count == 1, let tokenIndex = tokenIndexes.first,
            widensToToken || ordered[tokenIndex].end == token.end
        else {
            return nil
        }
        let reference = ordered[tokenIndex].replacement
        ordered[tokenIndex] = CaptureDraftEdit(
            start: token.start,
            end: max(ordered[tokenIndex].end, token.end),
            replacement: reference + trailing
        )
        for (previous, next) in zip(ordered, ordered.dropFirst())
        where previous.end > next.start {
            return nil
        }
        var text = draft
        // Descending order keeps every earlier offset valid.
        for edit in ordered.reversed() {
            // Validate on the original draft: an edit further right can
            // never move a boundary to its left.
            guard stringRange(in: draft, start: edit.start, end: edit.end) != nil,
                let target = stringRange(in: text, start: edit.start, end: edit.end)
            else {
                return nil
            }
            text.replaceSubrange(target, with: edit.replacement)
        }
        guard let first = ordered.first, let last = ordered.last else {
            return nil
        }
        let shiftBeforeToken = ordered[..<tokenIndex].reduce(0) {
            $0 + $1.replacement.utf8.count - ($1.end - $1.start)
        }
        let tokenStart = token.start + shiftBeforeToken
        let tokenEnd = tokenStart + reference.utf8.count
        let cursor = finalCursor ?? tokenEnd
        let caret = cursor >= tokenEnd ? cursor + trailing.utf8.count : cursor
        let growth = text.utf8.count - draft.utf8.count
        guard stringRange(in: text, start: caret, end: caret) != nil,
            stringRange(in: text, start: tokenStart, end: tokenEnd) != nil,
            let written = stringRange(in: text, start: first.start, end: last.end + growth)
        else {
            return nil
        }
        return Applied(
            draft: text,
            caret: caret,
            range: CaptureRange(start: first.start, end: last.end),
            written: String(text[written]),
            tokenRange: CaptureRange(start: tokenStart, end: tokenEnd),
            edits: ordered
        )
    }
}

/// What the relationship and Task Wikilink pickers share when they list the
/// draft's own tasks as `In this capture`.
enum CaptureDraftTaskRows: Sendable {
    static let sectionTitle = "In this capture"

    /// The row key of a draft task, or nil for a vault row. `task_ref` keeps
    /// project siblings apart, because they share one item number.
    static func key(for candidate: CaptureCompletionCandidate) -> String? {
        candidate.inDraft.map { candidate.draftTaskRef ?? "draft:\($0.item)" }
    }

    /// `Item 3, below`: the detail strip and VoiceOver name the position
    /// where a vault row names its status.
    static func positionDetail(for candidate: CaptureCompletionCandidate) -> String? {
        candidate.inDraft.map { "Item \($0.item), \($0.spokenText)" }
    }

    /// The tokens after a leading `^`, which narrows the picker to this
    /// capture's tasks. Nil without a `^`, and nil when Bob sent no draft
    /// rows, so an older Bob filters as before.
    static func narrowedTokens(for query: FuzzyQuery, hasDraftRows: Bool) -> [String]? {
        guard hasDraftRows, let first = query.tokens.first, first.hasPrefix("^") else {
            return nil
        }
        let rest = String(first.dropFirst())
        return (rest.isEmpty ? [] : [rest]) + query.tokens.dropFirst()
    }

    /// Bob's multi-edit accept, or nil for a row that inserts one link.
    static func splice(for candidate: CaptureCompletionCandidate) -> CaptureDraftSplice? {
        candidate.draftEdits.isEmpty
            ? nil
            : CaptureDraftSplice(
                edits: candidate.draftEdits,
                finalCursor: candidate.finalCursor,
                summary: candidate.actionSummary
            )
    }
}

/// The draft rows Bob proved at the caret, with the `((` range every one of
/// their edits covers. The panel's wider vault pool is asked for at another
/// cursor, where the end of an unclosed multiword token can differ.
public struct CaptureProvenDraftLinks: Equatable, Sendable {
    public let draft: String
    public let markerRange: CaptureRange
    public let candidates: [CaptureCompletionCandidate]

    public init(
        draft: String,
        markerRange: CaptureRange,
        candidates: [CaptureCompletionCandidate]
    ) {
        self.draft = draft
        self.markerRange = markerRange
        self.candidates = candidates.filter { $0.inDraft != nil }
    }

    /// `pool` with only the draft rows that edit `markerRange`. Bob answered
    /// for `poolRange`: when that is the proven range the pool stands as it
    /// is, else its vault rows stay and the proven draft rows lead them.
    public func merged(
        into pool: [CaptureCompletionCandidate],
        poolRange: CaptureRange
    ) -> [CaptureCompletionCandidate] {
        poolRange == markerRange
            ? pool : candidates + pool.filter { $0.inDraft == nil }
    }
}

/// Editor presentation of Bob's `draft_ref` spans and `resolved_span`s.
/// Everything here reads Bob's parse; nothing inspects draft text.
public enum CaptureDraftRefPresentation: Sendable {
    public static let spanKind = "draft_ref"

    /// The hue family of each complete `draft_ref` span, keyed by the span's
    /// start: the category of the sigil span that ends where it begins.
    public static func categories(
        in spans: [CaptureSpan]
    ) -> [Int: CaptureSemanticCategory] {
        var sigils: [Int: CaptureSemanticCategory] = [:]
        for span in spans where span.kind.hasSuffix("_sigil") {
            sigils[span.end] = captureSemanticCategory(forSpanKind: span.kind)
        }
        var categories: [Int: CaptureSemanticCategory] = [:]
        for span in spans where span.kind == spanKind && span.end > span.start {
            categories[span.start] = sigils[span.start] ?? .route
        }
        return categories
    }

    /// The matching endpoints to underline while the caret rests on a
    /// draft-local reference or on the `^id` it names. On a reference that is
    /// the target's `^id`; on a `^id` it is the tail of every reference to it.
    /// Only spans Bob reports as block IDs count, so a `&-` onto an unnamed
    /// task never underlines that task's whole line.
    public static func endpointRanges(
        in parse: CaptureParseResponse,
        cursorUTF8: Int?
    ) -> [CaptureRange] {
        guard let cursorUTF8, CaptureGrammarGate.supportsDraftRefs(parse.grammar) else {
            return []
        }
        let blockIDs = Set(
            parse.spans.filter { $0.kind.hasSuffix("_block_id") }.map { [$0.start, $0.end] }
        )
        let resolved = markers(in: parse).compactMap {
            marker -> (tail: CaptureRange, whole: CaptureRange, target: CaptureRange)? in
            guard marker.draftRef != nil, let whole = marker.range,
                let target = marker.resolvedSpan,
                blockIDs.contains([target.start, target.end]),
                let tail = parse.spans.first(where: {
                    $0.kind == spanKind && $0.start >= whole.start && $0.end <= whole.end
                })
            else {
                return nil
            }
            return (CaptureRange(start: tail.start, end: tail.end), whole, target)
        }
        func touches(_ range: CaptureRange) -> Bool {
            range.start <= cursorUTF8 && cursorUTF8 <= range.end
        }
        if let marker = resolved.first(where: { touches($0.whole) }) {
            return [marker.target]
        }
        return resolved.filter { touches($0.target) }.map(\.tail)
    }

    /// True when the caret touches a `&^id` tail that names no draft task
    /// yet. It is still a query, so completion may narrow it; a resolved
    /// reference and `&-` are finished and never reopen the picker.
    public static func caretTouchesUnresolvedAnchor(
        in parse: CaptureParseResponse,
        cursorUTF8: Int
    ) -> Bool {
        markers(in: parse).contains { marker in
            guard marker.draftRef?.isAnchor == true, marker.resolvedItem == nil,
                let range = marker.range
            else {
                return false
            }
            return range.start <= cursorUTF8 && cursorUTF8 <= range.end
        }
    }

    /// Whether completion at `cursorUTF8` is a relationship or Task Wikilink
    /// context, where `--draft-candidates` adds the draft's own tasks.
    public static func wantsDraftCandidates(
        in parse: CaptureParseResponse,
        cursorUTF8: Int
    ) -> Bool {
        guard CaptureGrammarGate.supportsDraftRefs(parse.grammar) else {
            return false
        }
        let spanKinds: Set<String> = [
            "dependency_sigil", "dependency_note", "dependency_block_id",
            "blocked_task_sigil", "blocked_task_note", "blocked_task_block_id",
            "relation_sigil", "relation_note", "relation_block_id", spanKind,
            "wikilink_task_delimiter", "wikilink_task_query",
        ]
        let needKinds: Set<String> = [
            "task_dependency", "dependency_target", "blocked_task",
            "relation_target", "relation_to", "relation_from", "wikilink_task",
        ]
        let needs = Set(parse.needs).union(parse.items.flatMap(\.needs))
        return parse.spans.contains { span in
            guard span.start <= cursorUTF8, cursorUTF8 <= span.end else {
                return false
            }
            return spanKinds.contains(span.kind)
                || (span.kind == "interactive_placeholder" && !needKinds.isDisjoint(with: needs))
        }
    }

    private static func markers(
        in parse: CaptureParseResponse
    ) -> [CaptureParseRelationshipMarker] {
        guard parse.items.isEmpty else {
            return parse.items.flatMap { $0.dependencies + $0.blockedTasks + $0.relations }
        }
        return parse.dependencies + parse.blockedTasks + parse.relations
    }
}
