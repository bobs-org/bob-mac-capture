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
    }

    /// Applies the edits to `draft`. `token` is the picker's replacement
    /// range: exactly one edit must start there, and it widens to the end of
    /// `token` because the picker can hold a filter typed after Bob's range.
    /// `trailing` lands right after the reference. Returns nil when an edit
    /// is off a character boundary, out of bounds, or overlapping, so a
    /// stale or malformed splice never edits the draft.
    public func applied(
        to draft: String,
        token: CaptureRange,
        trailing: String = ""
    ) -> Applied? {
        var ordered = edits.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        let tokenIndexes = ordered.indices.filter { ordered[$0].start == token.start }
        guard tokenIndexes.count == 1, let tokenIndex = tokenIndexes.first else {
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
            tokenRange: CaptureRange(start: tokenStart, end: tokenEnd)
        )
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

    /// Whether completion at `cursorUTF8` is a relationship context, where
    /// `--draft-candidates` adds the draft's own tasks.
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
        ]
        let needKinds: Set<String> = [
            "task_dependency", "dependency_target", "blocked_task",
            "relation_target", "relation_to", "relation_from",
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
