import CaptureCore
import Foundation

/// Snapshot of one open capture picker session. The draft must still equal
/// `draftSnapshot` for any accept to edit; otherwise the accept is refused as
/// stale so a late pick can never splice into a changed draft.
struct CapturePickerState: Equatable {
    /// Which source this session belongs to.
    var source: CapturePickerSource
    /// The exact draft the snapshot was fetched for.
    var draftSnapshot: String
    /// Bob's replacement range the accept splices into.
    var replacementRange: CaptureRange
    /// Caret to restore on cancel (the caret the picker opened with).
    var restoreCursor: Int
    /// Bob-order candidates from the opening snapshot.
    var candidates: [CaptureCompletionCandidate]
    /// Bob warnings, shown in the picker instead of the status line.
    var warnings: [String]
    /// Current filter text. Seeded from the draft at open; keystrokes typed
    /// before the picker appears are captured by the seed query.
    var filterText: String
    /// Selected row ID (`replacement`). Always a visible row while the picker
    /// is open with candidates, else nil.
    var selectedRowID: String?
    /// Fixed at open from the grouped presentation's budget. Filtering never
    /// resizes the panel.
    var visibleRowBudget: Int
    /// True when the snapshot came from the caret response instead of the
    /// full `r.start` snapshot (the refetch disagreed or failed).
    var snapshotIsPartial: Bool
    /// Physical line (1-based) of the block-ID marker token, shown in the
    /// scope capsule as `· line N`. Set only for the block-ID source on
    /// multi-line drafts; nil for `^`, whose visuals are frozen.
    var scopeLineNumber: Int? = nil
    /// Availability category last announced for the New ID filter
    /// (`available`, `unchecked`, `taken`, `invalid`). Availability is
    /// announced only when this changes, so typing within one category stays
    /// quiet. A fresh session starts unannounced.
    var lastAvailabilityKey: String? = nil
    /// Lexical owner of the `task_dependency` or `blocked_task` modifier
    /// the session opened on (nil for every other source, and for an
    /// ownerless leading sigil).
    /// A capture-and-open Return submits after insert only when this is non-nil: an
    /// ownerless pick must first gain task text or `@note+id`.
    var dependencyOwner: DependencyOwner? = nil
    /// Bob's `action_continuation_keys` for the Complete (`!`) picker:
    /// `["!", "["]` on a bare whole-item `!`, else empty. While the filter
    /// is empty, typing one closes the picker and types the key so `!!`
    /// falls back to prose and `![` hands off to embed completion.
    var taskCompleteContinuationKeys: [String] = []
    /// Whether this closed-scope session (`/`, `((`, `~`, `~~`) shows
    /// Bob's closed-only list. `true` describes the closed-only scope. New
    /// sessions start open-only; Escape carries this into its chip.
    var includesClosedTasks = false
    /// Whether this Go To Notes session shows Bob's archived catalog.
    /// `true` describes the Archive scope. New `//` sessions start living;
    /// Escape carries this into its chip.
    var includesArchivedNotes = false
    /// Bob's advertised `/` continuation on a bare Tasks picker.
    var taskGotoContinuationKeys: [String] = []
    /// Read-only note-catalog metadata returned with `note_goto`.
    var noteGoto: CaptureCompletionNoteGoto? = nil
    /// Bob's byte range for peeling `//query` back to `/`.
    var triggerRemovalRange: CaptureRange? = nil
    /// Count of history rows omitted by Bob's `--open-first` response.
    /// Zero-match empty states read it so the miss row can offer the
    /// closed scope without a subprocess.
    var omittedClosedTasks: Int? = nil
}

/// The compact reopen affordance shown instead of the picker: after a
/// two-stage Escape cancel, after a caret-only move into a picker's token, or
/// while auto-open is suppressed for the token.
struct CapturePickerChipState: Equatable {
    /// Which source this chip reopens.
    var source: CapturePickerSource
    /// The draft the chip's snapshot belongs to.
    var draftSnapshot: String
    var replacementRange: CaptureRange
    /// Caret the chip was shown with; the reopen query derives from it.
    var cursor: Int
    var candidates: [CaptureCompletionCandidate]
    var warnings: [String]
    /// Lexical dependency owner the chip's snapshot belongs to, so a
    /// refetch-free reopen keeps the capture-and-open gate. Nil for other
    /// sources and ownerless picks.
    var dependencyOwner: DependencyOwner? = nil
    /// The closed-scope toggle (`/`, `((`, `~`, `~~`) for this session.
    /// This is the desired scope; `snapshotIncludesClosedTasks` records the
    /// scope actually represented by `candidates` while a refetch is pending.
    var includesClosedTasks = false
    var snapshotIncludesClosedTasks = false
    /// Go To Notes archive toggle for this session. `includesArchivedNotes`
    /// is the desired scope; `snapshotIncludesArchivedNotes` records the
    /// scope of `candidates` while a refetch is pending.
    var includesArchivedNotes = false
    var snapshotIncludesArchivedNotes = false
    var taskGotoContinuationKeys: [String] = []
    var noteGoto: CaptureCompletionNoteGoto? = nil
    var triggerRemovalRange: CaptureRange? = nil
    /// Bob's `--open-first` omission count for an open snapshot, so a
    /// reopened picker can name the closed scope in its empty state.
    var omittedClosedTasks: Int? = nil
}

/// Whether an analysis was triggered by a draft edit or by a caret-only
/// selection move. Edits may auto-open the picker; selection moves only ever
/// show the reopen chip.
enum CompletionTrigger {
    case edit
    case selection
}

/// The picker's local fuzzy index, wrapping the per-source index.
enum CapturePickerIndex: Sendable {
    case activeTask(ActiveTaskPickerIndex)
    case taskLink(TaskLinkPickerIndex)
    case taskGoto(TaskLinkPickerIndex)
    case noteGoto(NoteGotoPickerIndex)
    case dependency(DependencyPickerIndex)
    case blockedTask(DependencyPickerIndex)
    case linksTo(DependencyPickerIndex)
    case linkedFrom(DependencyPickerIndex)
    case taskComplete(TaskCompletePickerIndex)
    case wikilinkTask(WikilinkTaskPickerIndex)
    case blockID(BlockIDPickerIndex)
    case parentTask(ParentTaskPickerIndex)
    case projectTaskMove(ProjectTaskMovePickerIndex)

    var count: Int {
        switch self {
        case .activeTask(let index): return index.count
        case .taskLink(let index), .taskGoto(let index): return index.count
        case .noteGoto(let index): return index.count
        case .dependency(let index), .blockedTask(let index), .linksTo(let index),
            .linkedFrom(let index): return index.count
        case .taskComplete(let index): return index.count
        case .wikilinkTask(let index): return index.count
        case .blockID(let index): return index.count
        case .parentTask(let index): return index.count
        case .projectTaskMove(let index): return index.count
        }
    }

    func presentation(filter: String) -> CapturePickerPresentation {
        switch self {
        case .activeTask(let index):
            return index.presentation(filter: filter)
        case .taskLink(let index):
            return index.presentation(filter: filter)
        case .taskGoto(let index):
            return index.presentation(filter: filter)
        case .noteGoto(let index):
            return index.presentation(filter: filter)
        case .dependency(let index):
            return index.presentation(filter: filter)
        case .blockedTask(let index):
            return index.presentation(filter: filter)
        case .linksTo(let index), .linkedFrom(let index):
            return index.presentation(filter: filter)
        case .taskComplete(let index):
            return index.presentation(filter: filter)
        case .wikilinkTask(let index):
            return index.presentation(filter: filter)
        case .blockID(let index):
            return index.presentation(filter: filter)
        case .parentTask(let index):
            return index.presentation(filter: filter)
        case .projectTaskMove(let index):
            return index.presentation(filter: filter)
        }
    }

    func actionLine(for row: CapturePickerRow) -> String? {
        switch self {
        case .parentTask(let index):
            return index.actionLine(for: row)
        case .projectTaskMove(let index):
            return index.actionLine(for: row)
        case .taskComplete(let index):
            return index.actionLine(for: row)
        case .wikilinkTask(let index):
            return index.actionLine(for: row)
        case .taskGoto(let index):
            return index.actionLine(for: row)
        case .noteGoto(let index):
            return index.actionLine(for: row)
        case .dependency(let index), .blockedTask(let index), .linksTo(let index),
            .linkedFrom(let index):
            return index.actionLine(for: row)
        default:
            return nil
        }
    }
}

/// Immutable source data from which a picker index can be built away from
/// the main actor. Bob's candidates and the source-specific metadata are the
/// only values crossing the worker boundary.
enum CapturePickerIndexRequest: Sendable {
    case activeTask([CaptureCompletionCandidate])
    case taskLink([CaptureCompletionCandidate])
    case taskGoto(
        [CaptureCompletionCandidate],
        includesClosedTasks: Bool,
        omittedClosedTasks: Int?,
        otherScopeCandidates: [CaptureCompletionCandidate]?
    )
    case noteGoto(
        [CaptureCompletionCandidate],
        noteGoto: CaptureCompletionNoteGoto,
        recentNotePaths: [String]
    )
    case dependency([CaptureCompletionCandidate])
    case blockedTask([CaptureCompletionCandidate])
    case linksTo(
        [CaptureCompletionCandidate],
        includesClosedTasks: Bool,
        omittedClosedTasks: Int?,
        otherScopeCandidates: [CaptureCompletionCandidate]?
    )
    case linkedFrom(
        [CaptureCompletionCandidate],
        includesClosedTasks: Bool,
        omittedClosedTasks: Int?,
        otherScopeCandidates: [CaptureCompletionCandidate]?
    )
    case taskComplete([CaptureCompletionCandidate])
    case wikilinkTask(
        [CaptureCompletionCandidate],
        includesClosedTasks: Bool,
        omittedClosedTasks: Int?,
        otherScopeCandidates: [CaptureCompletionCandidate]?
    )
    case blockID(
        field: CaptureBlockIDField?,
        candidates: [CaptureCompletionCandidate],
        route: String,
        scope: CaptureBlockIDScope,
        markerLine: Int?
    )
    case parentTask([CaptureCompletionCandidate], context: ParentTaskPickerContext)
    case projectTaskMove([CaptureCompletionCandidate], context: ProjectTaskMovePickerContext)

    func makeIndex() -> CapturePickerIndex {
        switch self {
        case .activeTask(let candidates):
            return .activeTask(ActiveTaskPickerIndex(candidates: candidates))
        case .taskLink(let candidates):
            return .taskLink(TaskLinkPickerIndex(candidates: candidates))
        case .taskGoto(
            let candidates, let includesClosedTasks, let omittedClosedTasks,
            let otherScopeCandidates
        ):
            return .taskGoto(
                TaskLinkPickerIndex(
                    candidates: candidates,
                    mode: .taskGoto,
                    includesClosedTasks: includesClosedTasks,
                    omittedClosedTasks: omittedClosedTasks,
                    otherScopeCandidates: otherScopeCandidates
                )
            )
        case .noteGoto(let candidates, let noteGoto, let recentNotePaths):
            return .noteGoto(
                NoteGotoPickerIndex(
                    candidates: candidates,
                    noteGoto: noteGoto,
                    recentNotePaths: recentNotePaths
                )
            )
        case .dependency(let candidates):
            return .dependency(DependencyPickerIndex(candidates: candidates))
        case .blockedTask(let candidates):
            return .blockedTask(
                DependencyPickerIndex(candidates: candidates, direction: .blocks)
            )
        case .linksTo(
            let candidates, let includesClosedTasks, let omittedClosedTasks,
            let otherScopeCandidates
        ):
            return .linksTo(
                DependencyPickerIndex(
                    candidates: candidates,
                    direction: .linksTo,
                    includesClosedTasks: includesClosedTasks,
                    omittedClosedTasks: omittedClosedTasks,
                    otherScopeCandidates: otherScopeCandidates
                )
            )
        case .linkedFrom(
            let candidates, let includesClosedTasks, let omittedClosedTasks,
            let otherScopeCandidates
        ):
            return .linkedFrom(
                DependencyPickerIndex(
                    candidates: candidates,
                    direction: .linkedFrom,
                    includesClosedTasks: includesClosedTasks,
                    omittedClosedTasks: omittedClosedTasks,
                    otherScopeCandidates: otherScopeCandidates
                )
            )
        case .taskComplete(let candidates):
            return .taskComplete(TaskCompletePickerIndex(candidates: candidates))
        case .wikilinkTask(
            let candidates, let includesClosedTasks, let omittedClosedTasks,
            let otherScopeCandidates
        ):
            return .wikilinkTask(
                WikilinkTaskPickerIndex(
                    candidates: candidates,
                    includesClosedTasks: includesClosedTasks,
                    omittedClosedTasks: omittedClosedTasks,
                    otherScopeCandidates: otherScopeCandidates
                )
            )
        case .blockID(let field, let candidates, let route, let scope, let markerLine):
            return .blockID(
                BlockIDPickerIndex(
                    field: field,
                    candidates: candidates,
                    route: route,
                    scope: scope,
                    markerLine: markerLine
                )
            )
        case .parentTask(let candidates, let context):
            return .parentTask(
                ParentTaskPickerIndex(candidates: candidates, context: context)
            )
        case .projectTaskMove(let candidates, let context):
            return .projectTaskMove(
                ProjectTaskMovePickerIndex(candidates: candidates, context: context)
            )
        }
    }
}
