import Foundation

/// One display-only row of a batch-level block diff card, shared by the
/// Pomodoro and parent-task presentations. `content` is the line with its
/// leading spaces and tabs dropped; `depth` is the nesting level relative
/// to the headline, clamped to `CapturePomodoroBlockPresentation.maxDepth`;
/// `beforeContent` holds the old text on `changed` rows, likewise stripped,
/// and is nil otherwise. Tokenizing never adds, drops, or reorders
/// characters: `tokens.map(\.text).joined()` always equals `content`.
public struct CaptureBlockDiffRow: Equatable, Sendable {
    public let content: String
    public let depth: Int
    public let change: CapturePomodoroBlockChange
    public let beforeContent: String?
    /// True for a non-empty depth-0 row.
    public let isHeadline: Bool
    /// The row's text, already cut at the edges of its TODOs.
    public let tokens: [CapturePomodoroLineToken]
    /// True for an added line Bob marked `reason == "unblocked"`: a
    /// surviving successor link. Renders a trailing badge.
    public let isUnblocked: Bool
    /// True for an added keep-moving link. Its separate glyph avoids
    /// presenting it as an unblocked dependent.
    public let isKeepMoving: Bool
    /// True for an added line Bob marked with `reason == "relation"`.
    public let isRelationSuccessor: Bool
    /// Leaf-project label for the keep-moving badge tooltip, when the
    /// matching offer row was available to the caller.
    public let keepMovingProjectName: String?
    /// Bob's exact merge-source identity for rows moved under a merge target.
    /// Older Bob omits it; presentation folds only when a matching merge
    /// descriptor is also available.
    public let origin: String?
    /// Bob's clip provenance: the batch item and `%c` site whose clipboard
    /// rows this capture wrote on this line. Older Bob omits it.
    public let clip: CaptureBlockLineClip?
    /// True on the first row of each contiguous run of rows one clip site
    /// wrote; that row carries the clipboard glyph in the diff gutter, like
    /// the preview stack's clip runs.
    public let clipRunStart: Bool
    public let req: CaptureRequirementAnnotation?
    public let drawer: CaptureDrawerAnnotation?
    /// Bob's answer annotation: the card draws the A mark and this row's
    /// text in place of the list marker, the emoji, and the verbatim line.
    public let answer: CaptureAnswerAnnotation?
    /// `answer`'s text, tokenized like every other task row. Empty elsewhere.
    public let answerTokens: [CapturePomodoroLineToken]
    /// True for a row inside a block Bob marked `sase_block_edited`: the
    /// card renders exact Zone 3 before and after text in monospace.
    public let saseEdited: Bool
    /// How many TODOs the task whose own line this is still has.
    public let todo: CaptureTodoPill?
    /// Resolved drawable task marks in Bob's draw order.
    public let marks: [CaptureTaskMark]
    /// Validated split of `tokens` around Bob's `link_range` on a Pomodoro
    /// Task Link row with marks; nil on task-block rows, unmarked rows, and
    /// rows whose `link_range` did not validate cleanly against `content`.
    public let linkSplit: CapturePomodoroLineTokens.LinkSplit?

    /// Marks placed before the link (`event_time`, `in_progress`).
    public var beforeMarks: [CaptureTaskMark] {
        marks.filter { $0.place == .before }
    }

    /// Marks placed after the link (`agent`, `todo`, `off_clock`).
    public var afterMarks: [CaptureTaskMark] {
        marks.filter { $0.place == .after }
    }

    /// True for a row a `%c` site wrote: the card paints it with the
    /// Clip-card band.
    public var isClip: Bool { clip != nil }

    /// The row as the card shows it: an answer drops the list marker and the
    /// emoji its mark replaces.
    public var displayText: String {
        answer?.text ?? content
    }

    /// Row content as VoiceOver reads it: clip rows gain the same
    /// "clipboard:" prefix as the preview stack.
    public var spokenContent: String {
        isClip ? "clipboard: \(displayText)" : displayText
    }

    /// `label` followed by this row's marks (or legacy TODO pill), in order.
    public func spoken(_ label: String) -> String {
        CaptureTaskMark.spoken(label, marks: marks, legacyTodo: todo)
    }

    /// True on the first row of each contiguous run of rows from one clip
    /// site, given the previous visible row's provenance.
    public static func startsClipRun(
        _ clip: CaptureBlockLineClip?, after previous: CaptureBlockLineClip?
    ) -> Bool {
        guard let clip else { return false }
        return clip != previous
    }

    /// Only an annotated row may replace its checkbox with a requirement mark.
    /// The original tokens remain untouched for copy, diffs, and compatibility.
    public var requirementCheckboxIndex: Int? {
        guard req != nil else { return nil }
        return tokens.firstIndex { token in
            if case .checkbox = token.role { return true }
            return false
        }
    }

    /// Whether BlockDiffCard paints this row as a drawer header (outline
    /// tray plus Bob's verbatim title) instead of the verbatim line. Keyed
    /// only on Bob's `drawer` annotation: an unannotated row, including a
    /// bold ordinary note, never takes this branch. Rows with a requirement,
    /// relation-successor, keep-moving, or unblocked badge keep their current
    /// precedence and render as today even when annotated, so those badges
    /// never lose to the tray. A removed annotated row still takes this
    /// branch; the card strikes and dims it like any other removed row.
    /// `.unknown` markers take it too: the tray plus the verbatim title is
    /// the conservative render, and the row's other context is unchanged.
    public var showsDrawerHeader: Bool {
        guard drawer != nil else { return false }
        if req != nil { return false }
        if isRelationSuccessor || isKeepMoving || isUnblocked { return false }
        return true
    }

    public init(
        content: String,
        depth: Int,
        change: CapturePomodoroBlockChange,
        beforeContent: String? = nil,
        isHeadline: Bool,
        tokens: [CapturePomodoroLineToken],
        isUnblocked: Bool = false,
        isKeepMoving: Bool = false,
        isRelationSuccessor: Bool = false,
        keepMovingProjectName: String? = nil,
        origin: String? = nil,
        clip: CaptureBlockLineClip? = nil,
        clipRunStart: Bool = false,
        req: CaptureRequirementAnnotation? = nil,
        drawer: CaptureDrawerAnnotation? = nil,
        answer: CaptureAnswerAnnotation? = nil,
        saseEdited: Bool = false,
        todoMarks: [CaptureTodoMark] = [],
        todo: CaptureTodoPill? = nil,
        marks: [CaptureTaskMark] = [],
        linkSplit: CapturePomodoroLineTokens.LinkSplit? = nil
    ) {
        self.content = content
        self.depth = depth
        self.change = change
        self.beforeContent = beforeContent
        self.isHeadline = isHeadline
        let markedTokens = CapturePomodoroLineTokens.marking(tokens, of: content, with: todoMarks)
        self.tokens = markedTokens
        self.isUnblocked = isUnblocked
        self.isKeepMoving = isKeepMoving
        self.isRelationSuccessor = isRelationSuccessor
        self.keepMovingProjectName = keepMovingProjectName
        self.origin = origin
        self.clip = clip
        self.clipRunStart = clip != nil && clipRunStart
        self.req = req
        self.drawer = drawer
        self.answer = answer
        answerTokens =
            answer.map {
                CapturePomodoroLineTokens.marking(
                    CapturePomodoroLineTokens.tokenizeTaskRow($0.text, isHeadline: false),
                    of: $0.text,
                    with: CaptureTodoMark.marks(todoMarks, of: content, onTail: $0.text))
            } ?? []
        self.saseEdited = saseEdited
        self.todo = todo
        self.marks = marks
        self.linkSplit = linkSplit
    }
}
