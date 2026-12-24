import Foundation

/// The semantic family a piece of capture-marker or wikilink syntax belongs to. Shared by
/// editor highlighting and completion-row presentation so both draw from one palette instead
/// of duplicating a kind-to-color mapping.
public enum CaptureSemanticCategory: Equatable, Sendable {
    case route
    case section
    case blockID
    case schedule
    case priority
    /// A `%f` / `%f0` freshness stamp. Blue, the same reviewed family as `[*]` Next.
    case fresh
    /// The `%o:` sigil of a task-tag directive (grammar 50). A receded
    /// directive tint, so the tag name reads first.
    case taskTagSigil
    /// The name of a `%o:<tag>` directive in Bob's tag hue. A nil hue
    /// (`off`, `hide`, personal tags, unknown names) paints muted tag ink.
    case taskTag(PomodoroHomeHue?)
    case saseBlockPayload
    /// A machine name on `%sase:` or a recipe fence opener (grammar 54), in
    /// Bob's machine hue. An unknown name has none and paints muted.
    case saseMachine(PomodoroHomeHue?)
    case directive
    case wikilinkDelimiter
    case wikilinkTarget
    case wikilinkHeading
    case wikilinkBlock
    case wikilinkAlias
    case interactivePlaceholder
    case explicitToggle
    /// The route-and-ID half of a sealed project-note marker
    /// (`@cash^goog-exit@`): the new project note's name. Brown, like a
    /// manila folder.
    case projectNoteName
    /// The separator and `@` seal of the create form (`@route^id@`).
    case projectNoteSeal
    /// The separator and `@` seal of the offer form (`@route:id@`). Green,
    /// the Pull-In card's "will be linked" color: a choice card follows.
    case projectNoteOfferSeal
    case blockedTaskSigil
    case relationSigil
    case relationLabel
    case relationCancelLabel
    case relationCompleteLabel
    case relationSuccessorLabel
    case taskType
    case taskTypeMarker
    case requirementMarker
    case pomodoroStart
    case pomodoroPastSegment
    case pomodoroPastRepair
    case pomodoroCloseInProgress
    case pomodoroClosePark
    case pomodoroCloseComplete
    case pomodoroCloseDrop
    case pomodoroCloseLog
    case pomodoroStartDrop
    case link
    /// The `@eat/` route token of a record item. Accent chip; the type
    /// emoji is a presentation overlay on the route chip and Record Card,
    /// never draft bytes.
    case recordRoute
    /// An explicit `@eat/^stem` filename span. Block-ID family.
    case recordStem
    /// A `- key::` field name. Dim; color is supplemental to the state text.
    case recordFieldKey
    /// A field value. Tinted by Bob's field state in the editor painter.
    case recordFieldValue
    /// A `+stem` record link in note text. Tinted by Bob's `record_ref` state.
    case recordRef
    case templateSlot(Int)
    case neutral
}

extension CaptureSemanticCategory {
    /// Only link spans underline: `ref_url` and `gmail_url` render as
    /// underlined links, every other span kind renders without one.
    public var isUnderlined: Bool {
        self == .link
    }

    /// Relation labels render italic in the editor. Cancel, complete, and
    /// successor labels keep the italic and take their effect tint.
    public var isItalic: Bool {
        self == .relationLabel || self == .relationCancelLabel
            || self == .relationCompleteLabel || self == .relationSuccessorLabel
    }
}

/// Maps a `capture-parse` span kind to its semantic category. Unrecognized kinds fall back to
/// `.neutral`, matching ordinary prose rather than signaling an error.
public func captureSemanticCategory(forSpanKind kind: String) -> CaptureSemanticCategory {
    switch kind {
    case "route", "task_block_id_route", "pomodoro_route", "sub_bullet_route",
         "global_route", "task_toggle_route",
         "active_task_route",
         // A configured `@<digit>` scope (grammar 46) still says where.
         "route_scope":
        return .route
    case "section", "drawer", "drawer_bullet", "pomodoro_name", "task_toggle_pomodoro_name":
        // Drawer names, including first-level bullet titles, take the section
        // color family because they name a place inside the destination.
        return .section
    case "task_block_id", "pomodoro_block_id", "sub_bullet_block_id",
         "task_toggle_block_id", "active_task_block_id",
         "project_task_block_id", "dependency_block_id":
        return .blockID
    case "dependency_sigil", "dependency_note":
        // `&note:id` renders like `@route:id`: the sigil and note share
        // the route family, the ID the block family. Never claimed by a
        // Swift-side regex — only Bob's semantic spans highlight here.
        return .route
    case "blocked_task_sigil":
        return .blockedTaskSigil
    case "req_marker":
        return .requirementMarker
    case "blocked_task_note":
        return .route
    case "blocked_task_block_id":
        return .blockID
    case "relation_sigil":
        return .relationSigil
    case "transfer_source", "transfer_destination":
        return .route
    case "transfer_arrow":
        return .interactivePlaceholder
    case "merge_in_arrow":
        return .section
    case "merge_in_source":
        return .route
    case "relation_note":
        return .route
    case "relation_block_id":
        return .blockID
    case "relation_label_separator":
        return .interactivePlaceholder
    case "relation_label":
        return .relationLabel
    case "task_complete_sigil":
        // The `!` sigil completes like `x!`: it shares the complete-green
        // with the close-list complete digits.
        return .pomodoroCloseComplete
    case "task_complete_note":
        // The note side of `!note:id` renders like `@route:id`'s route.
        return .route
    case "task_complete_block_id":
        // The ID side of `!note:id` renders like every other block ID.
        return .blockID
    case "schedule":
        return .schedule
    case "snooze":
        // Bob's `%z` snooze range rides the editor as a time marker, the
        // same schedule-family tint as `[scheduled::]` dates. Display
        // only: no regex or Swift-side time interpretation here.
        return .schedule
    case "priority":
        return .priority
    case "fresh":
        return .fresh
    case "sase_block_payload":
        return .saseBlockPayload
    case "sase_machine":
        // The span's `hue` arrives through `captureSemanticCategory(forSpan:)`.
        return .saseMachine(nil)
    case "task_tag_sigil":
        return .taskTagSigil
    case "task_tag":
        // Kind alone carries no hue; `captureSemanticCategory(forSpan:)`
        // reads Bob's span `hue`.
        return .taskTag(nil)
    case "directive":
        return .directive
    case "wikilink_delimiter":
        return .wikilinkDelimiter
    case "wikilink_task_delimiter":
        return .wikilinkDelimiter
    case "wikilink_target":
        return .wikilinkTarget
    case "wikilink_heading":
        return .wikilinkHeading
    case "wikilink_block_id":
        return .wikilinkBlock
    case "wikilink_alias":
        return .wikilinkAlias
    case "interactive_placeholder":
        return .interactivePlaceholder
    case "project_task_move_marker":
        return .route
    case "project_task_move_choice_marker":
        return .route
    case "project_task_move_block_id":
        return .blockID
    case "task_toggle_explicit_toggle", "task_toggle_force_next", "project_task_link_marker",
         "project_task_move_link_marker":
        return .explicitToggle
    case "project_note_marker":
        // The `@` seal of the create form (`@route^id@`). The separator span
        // (`project_note_separator`) takes its color from the `project_note`
        // modifier, so `captureSemanticCategory(forSpan:)` owns it.
        return .projectNoteSeal
    case "project_note_offer_marker":
        // The `@` seal of the offer form (`@route:id@`).
        return .projectNoteOfferSeal
    case "pomodoro_start":
        return .pomodoroStart
    case "pomodoro_adjust":
        // The whole-item `+N`/`-N` token is Pomodoro-family syntax like the
        // `=<X>` suffix, so it shares the Pomodoro highlight rather than taking
        // a distinct palette category.
        return .pomodoroStart
    case "pomodoro_shift":
        // The whole-item `++N`/`--N` token shifts the running session, so it
        // shares the Pomodoro-session highlight with the start and adjust
        // spans.
        return .pomodoroStart
    case "pomodoro_close":
        // The whole-item `x` token and the `=x` link suffix close the running
        // session, so they share the Pomodoro-session highlight with the start
        // and adjust spans.
        return .pomodoroStart
    case "pomodoro_past":
        // The `x=` past token and its `@D` count share the session-operator
        // highlight; the repair `!` takes its own warning category below.
        return .pomodoroStart
    case "pomodoro_past_segment":
        // Distinct from the gray `~N` task-drop marker after the second `=`.
        return .pomodoroPastSegment
    case "pomodoro_past_repair":
        // The repair `!` on `x=` warns distinctly from the close-selection
        // `!` (which stays `.pomodoroCloseComplete`).
        return .pomodoroPastRepair
    case "pomodoro_split", "pomodoro_merge":
        // Whole-item split/merge gestures select Pomodoros, so Bob's tokens
        // share the established session highlight.
        return .pomodoroStart
    case "pomodoro_close_in_progress":
        // The `<N>` digits select the rows that stay in progress, so they
        // share the badge color of an in-progress outcome.
        return .pomodoroCloseInProgress
    case "pomodoro_close_park":
        // The `*<P>` digits select the rows that park (recorded but not
        // carried), so they share the teal parking accent.
        return .pomodoroClosePark
    case "pomodoro_close_complete":
        // The `!<M>` digits select the rows that complete, so they share the
        // badge color of a complete outcome.
        return .pomodoroCloseComplete
    case "pomodoro_close_drop":
        // The `~<K>` digits select the rows that drop from today, so they
        // get their own muted category distinct from neutral text.
        return .pomodoroCloseDrop
    case "pomodoro_close_log_index":
        // Each Work Log entry index chip shares the log tint with the typed
        // entry line it lands on in the close card.
        return .pomodoroCloseLog
    case "pomodoro_start_drop":
        // The `~<K>` digits on a whole-item start select the queued rows
        // that drop as the session starts: the same muted gray as the close
        // drop list.
        return .pomodoroStartDrop
    case "ref_url":
        // The whole reference URL token on a `ref` item renders as a link.
        return .link
    case "gmail_url":
        // A Gmail URL token paints exactly like a reference URL: link
        // color, underlined. Bob owns detection and the offline verdict;
        // the app only renders the span.
        return .link
    case "task_type":
        return .taskType
    case "task_type_marker":
        return .taskTypeMarker
    case "record_route":
        return .recordRoute
    case "record_stem":
        return .recordStem
    case "record_field_key":
        return .recordFieldKey
    case "record_field_value":
        return .recordFieldValue
    case "record_ref":
        return .recordRef
    case "record_section":
        return .section
    default:
        return .neutral
    }
}

/// Maps a typed span while retaining the template slot index carried by Bob.
/// Template spans without a field index remain neutral; every other span kind
/// follows the established kind-only mapping.
public func captureSemanticCategory(
    forSpan span: CaptureSpan,
    mode: String? = nil
) -> CaptureSemanticCategory {
    if span.kind == "transfer_arrow" {
        switch mode {
        case "task_move": return .route
        case "task_merge": return .section
        default: return .interactivePlaceholder
        }
    }
    switch span.kind {
    case "template_placeholder", "template_field":
        guard let field = span.field else {
            return .neutral
        }
        return .templateSlot(field)
    case "relation_label" where span.completesSource:
        return .relationCompleteLabel
    case "relation_label" where span.cancelsSource:
        return .relationCancelLabel
    case "relation_label" where span.offersSource:
        return .relationSuccessorLabel
    case "task_tag":
        return .taskTag(span.hue)
    case "sase_machine":
        return .saseMachine(span.hue)
    case "task_block_id", "pomodoro_block_id", "project_note_separator":
        // Inside a sealed project-note marker the block ID is the new note's
        // name and the separator follows the form: the create form seals brown,
        // the offer form shares the green of its closing `@`. A span with no
        // modifier, or one this app does not know, keeps its kind-only color.
        let isOffer = span.projectNote == "offer"
        guard isOffer || span.projectNote == "create" else {
            return captureSemanticCategory(forSpanKind: span.kind)
        }
        if span.kind == "project_note_separator" {
            return isOffer ? .projectNoteOfferSeal : .projectNoteSeal
        }
        return .projectNoteName
    default:
        return captureSemanticCategory(forSpanKind: span.kind)
    }
}

/// The completion contexts `capture-complete` can report, typed so row presentation cannot
/// silently mishandle an unrecognized string. `capture-complete --help` documents these exact
/// wire values.
public enum CaptureCompletionContext: Equatable, Sendable {
    case route
    case section
    case notebookSectionBullet
    case pomodoroBlockID
    case taskBlockID
    case projectTaskBlockID
    case pomodoroName
    case pomodoroStartName
    case pomodoroPastName
    case pomodoroPastSegment
    case pomodoroSplitBase
    case pomodoroSplitType
    case pomodoroMergeSource
    case pomodoroMergeDestination
    case workLog
    case task
    case drawer
    case activeTask
    case taskLink
    case taskGoto
    case noteGoto
    case taskParent
    case taskDependency
    case blockedTask
    case relationTo
    case relationFrom
    case relationLabel
    case taskType
    case taskComplete
    case wikilinkNote
    case wikilinkHeading
    case wikilinkBlock
    case wikilinkTask
    case projectTaskMove
    case directive
    case snooze
    /// The TAGS menu (grammar 50): one row per listed catalog tag.
    case taskTag
    case recordField
    case recordValue
    case recordTarget
    case recordRef
    case recordTag
    case recordSection

    public init?(rawContext: String?) {
        switch rawContext {
        case "route": self = .route
        case "section": self = .section
        case "notebook_section_bullet": self = .notebookSectionBullet
        case "pomodoro_block_id": self = .pomodoroBlockID
        case "task_block_id": self = .taskBlockID
        case "project_task_block_id": self = .projectTaskBlockID
        case "pomodoro_name": self = .pomodoroName
        case "pomodoro_start_name": self = .pomodoroStartName
        case "pomodoro_past_name": self = .pomodoroPastName
        case "pomodoro_past_segment": self = .pomodoroPastSegment
        case "pomodoro_split_base": self = .pomodoroSplitBase
        case "pomodoro_split_type": self = .pomodoroSplitType
        case "pomodoro_merge_src": self = .pomodoroMergeSource
        case "pomodoro_merge_dest": self = .pomodoroMergeDestination
        case "work_log": self = .workLog
        case "task": self = .task
        case "drawer": self = .drawer
        case "active_task": self = .activeTask
        case "task_link": self = .taskLink
        case "task_goto": self = .taskGoto
        case "note_goto": self = .noteGoto
        case "task_parent": self = .taskParent
        case "task_dependency": self = .taskDependency
        case "blocked_task": self = .blockedTask
        case "relation_to": self = .relationTo
        case "relation_from": self = .relationFrom
        case "relation_label": self = .relationLabel
        case "task_type": self = .taskType
        case "task_complete": self = .taskComplete
        case "wikilink_note": self = .wikilinkNote
        case "wikilink_heading": self = .wikilinkHeading
        case "wikilink_block": self = .wikilinkBlock
        case "wikilink_task": self = .wikilinkTask
        case "project_task_move": self = .projectTaskMove
        case "directive": self = .directive
        case "snooze": self = .snooze
        case "task_tag": self = .taskTag
        case "record_field": self = .recordField
        case "record_value": self = .recordValue
        case "record_target": self = .recordTarget
        case "record_ref": self = .recordRef
        case "record_tag": self = .recordTag
        case "record_section": self = .recordSection
        default: return nil
        }
    }
}

/// Everything a completion row needs to render its context icon, primary/secondary text,
/// badges, and accessibility description, computed once per candidate so `CompletionRow` in
/// the app target stays a thin SwiftUI layer instead of branching on raw candidate fields.
public struct CompletionRowContent: Equatable, Sendable {
    public let category: CaptureSemanticCategory
    public let symbolName: String
    public let contextLabel: String
    public let primaryText: String
    /// Character-offset range within `primaryText` that matches the in-progress query,
    /// case-insensitively, for restrained emphasis. `nil` when the query is empty or the
    /// matched field isn't the one shown as `primaryText`.
    public let primaryMatchRange: Range<Int>?
    /// The leading match, or the first matching character for a one-character
    /// Bob `accelerator`. `nil` when no supported match appears in `primaryText`.
    public let acceleratorRange: Range<Int>?
    public let secondaryText: String?
    public let badges: [String]
  /// Bob-reported hue swatches for Pomodoro-name rows, in component order.
  public let themeSwatches: [CaptureThemeSwatch]
  /// A hidden history row remains visible as an undo affordance until the
  /// next editor change refreshes Bob's completion result.
  public let isHiddenThemeGhost: Bool
    /// When Bob preselects this `pomodoro_name` row, the hue of the
    /// declaring note (`theme_suggestion.from.hue`) so the view can tint
    /// the `●` dot in the secondary text.
    public let suggestedFromHue: PomodoroHomeHue?
    public let accessibilityLabel: String
    public let accessibilityHint: String
    /// Third line for directive detail or a record-choice description.
    public let detailText: String?
    /// Bob's timeline segment kind, used for picker badge styling.
    public let pastSegmentKind: String?
    /// Dimmed rows whose acceptance is a no-op (Bob's `disabled_reason` or
    /// a refused typed task type).
    public let isDisabled: Bool
    /// Bob's task-home `role` shown as an outlined pill after `badges`
    /// (a `root` project inside a scope that mixes roles). Nil otherwise.
    public let roleBadge: String?
    /// Scoped task-home stems keep their distinctive end when they truncate
    /// (`sase_agent_ha…reliability`), since many share one prefix.
    public let primaryTruncatesMiddle: Bool
    /// Most lines `detailText` may take; nil lets it wrap.
    public let detailLineLimit: Int?
    /// Bob's word for what choosing this row does to the draft's task, such as
    /// `↪ move` or `⤵ becomes a note`. Bob sends it only after a `>`.
    public let outcomeText: String?

    public init(
        category: CaptureSemanticCategory,
        symbolName: String,
        contextLabel: String,
        primaryText: String,
        primaryMatchRange: Range<Int>?,
        acceleratorRange: Range<Int>? = nil,
        secondaryText: String?,
        badges: [String],
        themeSwatches: [CaptureThemeSwatch] = [],
        isHiddenThemeGhost: Bool = false,
        suggestedFromHue: PomodoroHomeHue? = nil,
        accessibilityLabel: String,
        accessibilityHint: String,
        detailText: String? = nil,
        pastSegmentKind: String? = nil,
        isDisabled: Bool = false,
        roleBadge: String? = nil,
        primaryTruncatesMiddle: Bool = false,
        detailLineLimit: Int? = nil,
        outcomeText: String? = nil
    ) {
        self.category = category
        self.symbolName = symbolName
        self.contextLabel = contextLabel
        self.primaryText = primaryText
        self.primaryMatchRange = primaryMatchRange
        self.acceleratorRange = acceleratorRange
        self.secondaryText = secondaryText
        self.badges = badges
        self.themeSwatches = themeSwatches
        self.isHiddenThemeGhost = isHiddenThemeGhost
        self.suggestedFromHue = suggestedFromHue
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityHint = accessibilityHint
        self.detailText = detailText
        self.pastSegmentKind = pastSegmentKind
        self.isDisabled = isDisabled
        self.roleBadge = roleBadge
        self.primaryTruncatesMiddle = primaryTruncatesMiddle
        self.detailLineLimit = detailLineLimit
        self.outcomeText = outcomeText
    }
}

/// One Bob-reported theme color, retaining the known/unknown distinction so
/// unknown typed names stay neutral while exempt themes can use a hollow mark.
public struct CaptureThemeSwatch: Equatable, Sendable {
    public let hue: PomodoroHomeHue?
    public let known: Bool
    /// `false` when Bob reports the name is outside the configured vocabulary.
    public let configured: Bool?

    public var isUnconfigured: Bool { configured == false }

    public init(hue: PomodoroHomeHue?, known: Bool, configured: Bool? = nil) {
        self.hue = hue
        self.known = known
        self.configured = configured
    }

    public init(_ ref: CapturePomodoroThemeRef) {
        self.init(hue: ref.hue, known: ref.known, configured: ref.configured)
    }
}

/// Resolves per-component swatches for a Pomodoro name from Bob-owned
/// theme refs, so agenda headers, preview rows, and the Refs Today pill
/// draw the same colors as the completion rows without re-implementing
/// the hue rule. Components without a matching ref resolve to an
/// unknown swatch and render neutral, never a guessed hue.
public enum PomodoroThemeSwatches {
    /// Swatches for each `+`-separated component of `name`, in order.
    /// Empty when the name is nil or blank.
    public static func swatches(
        forName name: String?,
        refs: [CapturePomodoroThemeRef]
    ) -> [CaptureThemeSwatch] {
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            return []
        }
        let byKey = refsByKey(refs)
        return name.split(separator: "+").map { part in
            let key = normalizeThemeKey(String(part))
            if let ref = byKey[key] {
                return CaptureThemeSwatch(ref)
            }
            return CaptureThemeSwatch(hue: nil, known: false)
        }
    }

    /// Spoken type colors for an accessibility label (`BOB, magenta`).
    /// Unknown components read as unknown; exempt types read as muted;
    /// unconfigured types read as muted and not in your types.
    public static func spokenThemeColors(
        forName name: String?,
        refs: [CapturePomodoroThemeRef]
    ) -> [String] {
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            return []
        }
        let byKey = refsByKey(refs)
        return name.split(separator: "+").compactMap { part -> String? in
            let display = String(part).trimmingCharacters(in: .whitespaces)
            guard !display.isEmpty else {
                return nil
            }
            guard let ref = byKey[normalizeThemeKey(String(part))] else {
                return "\(display), unknown type"
            }
            return CaptureUnconfiguredThemePresentation.spokenColor(
                name: display,
                hue: ref.hue,
                hueSource: ref.hueSource,
                known: ref.known,
                configured: ref.configured
            )
        }
    }

    /// First-wins map so a refs array with a repeated key (`FIX + fix`)
    /// cannot trap `Dictionary(uniqueKeysWithValues:)`.
    static func refsByKey(
        _ refs: [CapturePomodoroThemeRef]
    ) -> [String: CapturePomodoroThemeRef] {
        Dictionary(refs.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Matches Bob's `normalize_component`: whitespace collapsed,
    /// lowercased.
    public static func normalizeThemeKey(_ raw: String) -> String {
        raw.lowercased()
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
            .split(separator: "\t", omittingEmptySubsequences: true)
            .joined(separator: " ")
    }
}

/// Builds the presentation content for one completion candidate. `query` is the in-progress
/// text between the completion replacement's start and the cursor; pass an empty string when
/// there is none (an empty-query result list still renders, just without match emphasis).
/// `override` is Bob's top-level `override` object for a `=#` name field while a
/// session runs (nil when idle, or on an older Bob): under `=#` open rows read as a
/// ledger takeover and the running row teaches the restart instead of the close.
/// `routeScoped` marks a row of a Bob-scoped `@<digit>` route menu (grammar 46),
/// where `query` is Bob's decoded scope query: the row leads with its stem, the
/// only text Bob matches, and the query and `accelerator` emphasis land where
/// they begin in that stem. `routeScopeKind` is that menu's Bob `kind`; a task
/// home row (area, inbox, or project) shows Bob's parent `breadcrumb` in place
/// of its filename, its `summary` as dimmed detail, and its `role` as a pill
/// only when the role differs from the scope itself (a `root` project in
/// `Projects`, never in `Root notes`; leaves never get one).
public func completionRowContent(
    for candidate: CaptureCompletionCandidate,
    context rawContext: String?,
    query: String,
    override: CaptureCompleteOverride? = nil,
    temporarilyHiddenThemeKey: String? = nil,
    themeSuggestion: CaptureThemeSuggestion? = nil,
    routeScoped: Bool = false,
    routeScopeKind: String? = nil
) -> CompletionRowContent {
    let context = CaptureCompletionContext(rawContext: rawContext)

    let category: CaptureSemanticCategory
    let symbolName: String
    let contextLabel: String
    var primaryText: String
    var secondaryText: String?
    var badges: [String] = []
    let accessibilityHint: String
    var detailText: String?
    var pastSegmentKind: String?
    var roleBadge: String?
    var detailLineLimit: Int?
    var primaryTruncatesMiddle = false
    var spokenParts: [String]?

    switch context {
    case .route:
        category = .route
        switch candidate.kind {
        case "notebook":
            symbolName = "book.closed"
        case "prose":
            // Bob's `@3` prose rows (grammar 46): a prose note holds
            // sections, not tasks, so the row reads as a document.
            symbolName = "doc.richtext"
        default:
            symbolName = "signpost.right"
        }
        contextLabel = "Destination"
        if candidate.kind == "notebook" {
            let route = candidate.route ?? candidate.replacement
            primaryText = candidate.title ?? route
            let parents = candidate.breadcrumb?.dropLast().filter { !$0.isEmpty } ?? []
            if !parents.isEmpty {
                secondaryText = parents.joined(separator: " › ")
            } else if let label = candidate.label, label != primaryText {
                secondaryText = label
            }
            detailText = candidate.summary
            badges = ["Notebook"]
            // The route hint is assigned once below, after both route kinds
            // have selected their row details.
        } else if candidate.kind == "record",
            let albumTitle = candidate.title, !albumTitle.isEmpty
        {
            // Album-backed record route (Bob's additive capture-targets
            // fields): keep Bob's emoji/label/count line as the primary
            // and add the album title, the owner breadcrumb, and the
            // dimmed summary, as notebook rows do. Older Bob omits the
            // fields and keeps the legacy route/label layout below.
            primaryText = candidate.label ?? candidate.route ?? candidate.replacement
            var location = [albumTitle]
            let parents = candidate.breadcrumb?.dropLast().filter { !$0.isEmpty } ?? []
            location.append(contentsOf: parents)
            secondaryText = location.joined(separator: " · ")
            detailText = candidate.summary
        } else if let alias = candidate.alias, !alias.isEmpty,
           let route = candidate.route, !route.isEmpty
        {
            primaryText = "\(route) · aka \(alias)"
        } else {
            primaryText = candidate.route ?? candidate.label ?? candidate.replacement
        }
        if candidate.kind != "notebook",
           let label = candidate.label, label != primaryText
        {
            secondaryText = label
        }
        if candidate.kind == "prose" {
            badges = ["Prose"]
        } else if candidate.kind != "notebook" {
            badges = [candidate.kind, candidate.status].compactMap { $0 }.filter { !$0.isEmpty }
        }
        switch candidate.kind {
        case "notebook":
            accessibilityHint =
                candidate.summary.map { "Sets the notebook destination. \($0)" }
                ?? "Sets the notebook destination."
        case "prose":
            accessibilityHint = "Sets the prose note destination, then lists its sections."
        default:
            accessibilityHint = "Sets the capture destination."
        }
        // A scoped menu matches stems only, so the stem leads the row and
        // the title, label, and breadcrumb read as its detail.
        if routeScoped {
            let stem = routeScopeStem(for: candidate)
            if !stem.isEmpty, stem != primaryText {
                let detail = [primaryText, secondaryText ?? ""]
                    .filter { !$0.isEmpty && $0 != stem }
                secondaryText = detail.isEmpty ? nil : detail.joined(separator: " · ")
                primaryText = stem
            }
        }
        let home =
            routeScoped
            ? RouteScopeHomeRowDetail(
                candidate: candidate, stem: primaryText, scopeKind: routeScopeKind)
            : nil
        if let home {
            secondaryText = home.locationLine
            detailText = home.summary
            detailLineLimit = home.summary == nil ? nil : 1
            roleBadge = home.roleBadge
            primaryTruncatesMiddle = true
            spokenParts = home.spokenParts(
                contextLabel: contextLabel,
                stem: primaryText,
                badges: badges
            )
        }

    case .section:
        category = .section
        symbolName = "list.bullet.indent"
        contextLabel = "Section"
        primaryText = candidate.title ?? candidate.replacement
        if let level = candidate.level {
            badges = ["H\(level)"]
        }
        accessibilityHint = "Inserts this section heading."

    case .notebookSectionBullet:
        let isNew = candidate.creates || candidate.group == "new" || candidate.kind == "create"
        category = isNew ? .priority : .section
        symbolName = isNew ? "plus.square.dashed" : "list.bullet.indent"
        contextLabel = "Notebook section"
        primaryText = candidate.title ?? candidate.replacement
        secondaryText = candidate.refused ?? candidate.detail
        if isNew {
            badges = [candidate.detail ?? "New section"]
        }
        accessibilityHint = candidate.refused ?? candidate.consequence
            ?? "Files a note in this notebook section."

    case .drawer:
        // The panel paints `drawer` menus with `CapturePlaceMenuView`; this
        // row backs the generic list label and any host that falls back to it.
        // Counts and ages are Bob's `detail`, never a Swift tally.
        let isNew = candidate.group == "new"
        category = isNew ? .priority : .section
        symbolName = isNew ? "plus.square.dashed" : "tray.full"
        contextLabel = "Drawer"
        primaryText = candidate.title ?? candidate.replacement
        if let reason = candidate.refused, !reason.isEmpty {
            secondaryText = reason
        } else if let detail = candidate.detail, !detail.isEmpty {
            secondaryText = detail
        }
        if isNew {
            badges.append("New")
        }
        if let consequence = candidate.consequence, !consequence.isEmpty {
            accessibilityHint = consequence
        } else {
            accessibilityHint = "Files the capture in this drawer."
        }

    case .pomodoroBlockID, .taskBlockID, .projectTaskBlockID, .task, .taskParent:
        let needsBlockID = context == .task && candidate.requiresBlockID
        category = needsBlockID ? .priority : .blockID
        symbolName = needsBlockID ? "link.badge.plus" : "link"
        // `task_block_id` and `project_task_block_id` candidates are always
        // empty per the contract, so this branch is defensive; label them
        // honestly rather than as tasks.
        if context == .taskBlockID || context == .projectTaskBlockID {
            contextLabel = "Block ID"
        } else if context == .taskParent {
            contextLabel = "Parent Task"
        } else {
            contextLabel = context == .pomodoroBlockID ? "Pomodoro Task" : "Parent Task"
        }
        primaryText = candidate.text ?? candidate.replacement
        secondaryText = candidate.section
        if let symbol = candidate.statusSymbol, let name = candidate.statusName {
            badges.append("[\(symbol)] \(name)")
        } else if let name = candidate.statusName {
            badges.append(name)
        }
        if let blockID = candidate.blockID {
            badges.append("^\(blockID)")
        } else if needsBlockID {
            badges.append("Add ID")
        }
        accessibilityHint = needsBlockID
            ? "Adds a block ID, then selects this task."
            : "Nests the capture under this task."

    case .pomodoroName, .pomodoroPastName, .pomodoroSplitBase, .pomodoroSplitType,
        .pomodoroMergeSource, .pomodoroMergeDestination:
        if candidate.origin == "history", candidate.createsPomodoro {
            category = .pomodoroStart
            symbolName = "timer"
            contextLabel = ""
            primaryText = candidate.name ?? candidate.replacement
            secondaryText = themeHistorySummary(lastUsed: candidate.lastUsed, daysUsed: candidate.daysUsed)
            accessibilityHint = "Uses this recent Pomodoro type."
        } else if candidate.createsPomodoro {
            category = .priority
            symbolName = "timer.badge.plus"
            contextLabel = completionPomodoroContextLabel(context)
            if let name = candidate.name, !name.isEmpty {
                primaryText = name
            } else {
                primaryText = candidate.replacement
            }
            secondaryText = "New future Pomodoro"
            badges = ["Create"]
            if candidate.hidden {
                badges.append("Hidden")
            }
            accessibilityHint = "Creates this named future Pomodoro when the draft is captured."
        } else {
            let needsName = candidate.requiresName
            category = needsName ? .priority : .section
            symbolName = needsName ? "square.and.pencil" : "timer"
            contextLabel = completionPomodoroContextLabel(context)
            if let name = candidate.name, !name.isEmpty {
                primaryText = name
            } else if let timeRange = candidate.timeRange, !timeRange.isEmpty {
                primaryText = timeRange
            } else {
                primaryText = "Unnamed Pomodoro"
            }
            if let name = candidate.name, !name.isEmpty,
               let timeRange = candidate.timeRange, !timeRange.isEmpty
            {
                secondaryText = timeRange
            } else if candidate.placeholder {
                secondaryText = "Planned"
            }
            if candidate.isCurrent {
                badges.append("Current")
            }
            if let matchCount = candidate.matchCount, matchCount > 1 {
                badges.append("\(matchCount) matches")
            }
            let childCount = candidate.childCount ?? 0
            badges.append(childCount == 0 ? "Empty" : "\(childCount) links")
            if needsName {
                badges.append("Name it")
            }
            accessibilityHint = needsName
                ? "Names this Pomodoro, then selects it."
                : "Inserts this Pomodoro name."
        }

    case .pomodoroStartName:
        // Rows for the name part of a whole-item `=<X>#name` named start.
        // Bob orders them start, new, again, name-it, running; the kind is
        // read off the existing candidate fields, exactly as the contract
        // table documents. `.pomodoroName` rows are untouched.
        contextLabel = "Start"
        if candidate.requiresName {
            category = .priority
            symbolName = "square.and.pencil"
            if let timeRange = candidate.timeRange, !timeRange.isEmpty {
                primaryText = timeRange
            } else {
                primaryText = "Unnamed Pomodoro"
            }
            secondaryText = candidate.nextUp ? "Next up" : "Planned"
            badges = [startNameLinkBadge(childCount: candidate.childCount), "Name it"]
            accessibilityHint = "Names this Pomodoro, then selects it."
        } else if candidate.origin == "history", candidate.createsPomodoro {
            category = .pomodoroStart
            symbolName = "timer.badge.plus"
            primaryText = startNameDisplayName(for: candidate)
            secondaryText = themeHistorySummary(lastUsed: candidate.lastUsed, daysUsed: candidate.daysUsed)
            badges = ["New"]
            if candidate.hidden {
                badges.append("Hidden")
            }
            let name = candidate.name.flatMap { $0.isEmpty ? nil : $0 } ?? candidate.replacement
            accessibilityHint = "Starts a new \(name) session using this recent type."
        } else if candidate.createsPomodoro, candidate.state == "completed" {
            category = .pomodoroStart
            symbolName = "arrow.clockwise.circle"
            primaryText = startNameDisplayName(for: candidate)
            if let timeRange = candidate.timeRange, !timeRange.isEmpty {
                secondaryText = "Last ran \(enDashRange(timeRange))"
            } else {
                secondaryText = "Completed"
            }
            badges = ["Again"]
            let name = candidate.name.flatMap { $0.isEmpty ? nil : $0 } ?? candidate.replacement
            accessibilityHint = "Starts a new \(name) session now."
        } else if candidate.createsPomodoro {
            category = .priority
            symbolName = "timer.badge.plus"
            primaryText = startNameDisplayName(for: candidate)
            secondaryText = "New session"
            badges = ["New"]
            accessibilityHint = "Creates this Pomodoro and starts it now."
        } else if let timeRange = candidate.timeRange, !timeRange.isEmpty {
            category = .neutral
            symbolName = "timer"
            primaryText = startNameDisplayName(for: candidate)
            secondaryText = "Running \(enDashRange(timeRange))"
            badges = ["Running"]
            accessibilityHint = startNameRunningHint(override: override)
        } else {
            category = .pomodoroStart
            symbolName = "play.circle"
            primaryText = startNameDisplayName(for: candidate)
            secondaryText = startNameOpenSecondary(
                nextUp: candidate.nextUp,
                override: override
            )
            if candidate.nextUp {
                badges.append("Next")
            }
            badges.append(startNameLinkBadge(childCount: candidate.childCount))
            if let matchCount = candidate.matchCount, matchCount > 1 {
                badges.append("\(matchCount) matches")
            }
            accessibilityHint = "Starts this Pomodoro now."
        }

    case .pomodoroPastSegment:
        pastSegmentKind = candidate.kind
        category = candidate.kind == "pomodoro" ? .pomodoroStart : .pomodoroPastSegment
        symbolName = candidate.kind == "pomodoro" ? "timer" : "clock"
        contextLabel = ""
        primaryText = candidate.replacement
        let label = candidate.name
            ?? (candidate.kind == "gap" ? "gap" : candidate.kind)
            ?? candidate.label
            ?? "segment"
        let range = [candidate.start, candidate.end]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "–")
        var details = [label]
        if !range.isEmpty {
            details.append(range)
        }
        if let minutes = candidate.minutes {
            details.append("\(minutes)m")
        }
        secondaryText = details.joined(separator: " · ")
        badges = [candidate.needsRepair ? "needs !" : (candidate.kind ?? "segment")]
        accessibilityHint = "Inserts Bob's segment suffix \(candidate.replacement)."

    case .workLog:
        // Vault-derived Work Log phrases from `capture-complete` (the
        // `work_log` context). Bob ranks and filters them, so the app only
        // formats Bob's `uses` and `last_used` into the `N× · age`
        // metadata shared with the pull-in recall band. Nothing is
        // preselected: Tab takes the shown row, Return needs a selection.
        category = .neutral
        symbolName = "clock.arrow.circlepath"
        contextLabel = ""
        primaryText = candidate.text ?? candidate.replacement
        if let lastUsed = candidate.lastUsed, !lastUsed.isEmpty {
            secondaryText = LogRecallBandPresentation.meta(
                uses: candidate.uses ?? 1,
                lastUsed: lastUsed
            )
        } else if let uses = candidate.uses {
            secondaryText = "\(uses)×"
        }
        accessibilityHint = "Replaces the Work Log summary with this phrase."

    case .activeTask:
        // In Progress tasks are already being worked; Next tasks are queued but
        // untouched. The glyph and the palette tint both say which, so the row
        // needs no extra status badge to stay calm and legible.
        if candidate.statusSymbol == "/" {
            category = .schedule
            symbolName = "play.circle"
        } else {
            category = .blockID
            symbolName = "bookmark"
        }
        contextLabel = "Active Task"
        primaryText = candidate.text ?? candidate.replacement
        if let route = candidate.route, let blockID = candidate.blockID {
            var secondary = "\(route):\(blockID)"
            if let section = candidate.section, !section.isEmpty {
                secondary += " · \(section)"
            }
            secondaryText = secondary
        } else {
            secondaryText = candidate.section
        }
        badges = [activeTaskPomodoroBadge(for: candidate.pomodoro)]
        accessibilityHint = "Inserts this task's route and block ID."

    case .taskLink:
        // The `:` picker owns the card; this is only the stray inline
        // rendering, which reads as a task rather than neutral text.
        category = .blockID
        symbolName = "link"
        contextLabel = "Task"
        primaryText = candidate.text ?? candidate.replacement
        if let route = candidate.route, let blockID = candidate.blockID {
            var secondary = "\(route):\(blockID)"
            if let section = candidate.section, !section.isEmpty {
                secondary += " · \(section)"
            }
            secondaryText = secondary
        } else {
            secondaryText = candidate.section
        }
        accessibilityHint = "Inserts this task's route and block ID."

    case .taskGoto:
        category = .blockID
        symbolName = "arrow.up.forward"
        contextLabel = "Task to open"
        primaryText = candidate.text ?? candidate.replacement
        if let notePath = candidate.notePath, let line = candidate.line {
            let anchor = candidate.blockID.map { "^\($0)" } ?? "line \(line)"
            secondaryText = "\(notePath):\(anchor)"
        } else {
            secondaryText = candidate.notePath ?? candidate.route
        }
        accessibilityHint = "Opens this task in Obsidian without changing the vault."

    case .noteGoto:
        category = .blockID
        symbolName = NoteGotoPickerIndex.symbolName(for: candidate.kind ?? "note")
        contextLabel = "Note to open"
        primaryText = candidate.title ?? candidate.notePath ?? candidate.replacement
        let detail = candidate.detail.flatMap { $0.isEmpty ? nil : $0 }
        let path = candidate.notePath.flatMap { $0.isEmpty ? nil : $0 }
        secondaryText = [detail, path].compactMap { $0 }.joined(separator: " · ")
        accessibilityHint = "Opens this note in Obsidian without writing to the vault."

    case .taskDependency:
        // The `&` picker owns the card; this is only the stray inline
        // rendering, which reads as a prerequisite rather than neutral
        // text. The locator uses Bob's exact `note_path`, never a
        // lowercased route.
        category = .blockID
        symbolName = "link"
        contextLabel = "Prerequisite"
        primaryText = candidate.text ?? candidate.replacement
        let locator = candidate.locator ?? candidate.route
        if let locator, let blockID = candidate.blockID ?? candidate.blockIDSuggestions.first {
            var secondary = "\(locator):\(blockID)"
            if let section = candidate.section, !section.isEmpty {
                secondary += " · \(section)"
            }
            secondaryText = secondary
        } else {
            secondaryText = candidate.section
        }
        if candidate.alreadyDependency {
            badges = ["Already added"]
        } else if candidate.plainLink != nil {
            badges = ["Linked · & replaces the link"]
        } else if let reason = candidate.disabledReason, !reason.isEmpty {
            badges = [reason]
        } else if candidate.requiresBlockID {
            badges = ["Needs ID"]
        }
        accessibilityHint = "Inserts this prerequisite."

    case .blockedTask:
        category = .blockID
        symbolName = "link"
        contextLabel = "Task to block"
        primaryText = candidate.text ?? candidate.replacement
        let locator = candidate.locator ?? candidate.route
        if let locator, let blockID = candidate.blockID ?? candidate.blockIDSuggestions.first {
            var secondary = "\(locator):\(blockID)"
            if let section = candidate.section, !section.isEmpty {
                secondary += " · \(section)"
            }
            secondaryText = secondary
        } else {
            secondaryText = candidate.section
        }
        if candidate.alreadyBlocked {
            badges = ["Already blocked"]
        } else if candidate.plainLink != nil {
            badges = ["Linked · * replaces the link"]
        } else if let reason = candidate.disabledReason, !reason.isEmpty {
            badges = [reason]
        } else if candidate.requiresBlockID {
            badges = ["Needs ID"]
        }
        accessibilityHint = "Blocks this task until the current task is done."

    case .relationTo, .relationFrom:
        category = .relationSigil
        symbolName = "arrow.left.arrow.right"
        contextLabel = context == .relationFrom ? "Linked from" : "Links to"
        primaryText = candidate.text ?? candidate.replacement
        let locator = candidate.locator ?? candidate.route
        if let locator, let blockID = candidate.blockID ?? candidate.blockIDSuggestions.first {
            var secondary = "\(locator):\(blockID)"
            if let section = candidate.section, !section.isEmpty {
                secondary += " · \(section)"
            }
            secondaryText = secondary
        } else {
            secondaryText = candidate.section
        }
        if candidate.alreadyLinked {
            if let label = candidate.existingLabel, !label.isEmpty {
                badges = ["Already linked · \(label)"]
            } else {
                badges = ["Already linked"]
            }
        } else if candidate.dependencyTie == "prerequisite" || candidate.alsoPrerequisite {
            badges = ["Prerequisite · ~ needs a label"]
        } else if candidate.dependencyTie == "dependent" {
            badges = ["Waits on this · ~ needs a label"]
        } else if let reason = candidate.disabledReason, !reason.isEmpty {
            badges = [reason]
        } else if candidate.requiresBlockID {
            badges = ["Needs ID"]
        }
        accessibilityHint = context == .relationFrom
            ? "Inserts a relation from this task to the owner."
            : "Inserts a relation from the owner to this task."

    case .relationLabel:
        if candidate.completesSource {
            category = .relationCompleteLabel
            symbolName = "checkmark.circle"
        } else if candidate.cancelsSource {
            category = .relationCancelLabel
            symbolName = "circle.slash"
        } else if candidate.offersSource {
            category = .relationSuccessorLabel
            symbolName = "link"
        } else {
            category = .relationLabel
            symbolName = "textformat"
        }
        contextLabel = "Relation label"
        primaryText = candidate.label ?? candidate.replacement
        let labelCount = candidate.count ?? candidate.matchCount
        if let labelCount, labelCount > 0 {
            secondaryText = "\(labelCount)"
        } else {
            secondaryText = nil
        }
        var labelBadges: [String] = []
        if candidate.completesSource {
            labelBadges.append("completes")
        } else if candidate.cancelsSource {
            labelBadges.append("cancels")
        } else if candidate.offersSource {
            labelBadges.append("offers")
        }
        if candidate.movesDependents {
            labelBadges.append("moves dependents")
        }
        if candidate.typed {
            labelBadges.append("Typed")
        } else if let reason = candidate.disabledReason, !reason.isEmpty {
            labelBadges.append(reason)
        }
        badges = labelBadges
        if candidate.completesSource {
            accessibilityHint = "Inserts this complete relation label."
        } else if candidate.cancelsSource {
            accessibilityHint = "Inserts this cancel relation label."
        } else if candidate.offersSource {
            accessibilityHint = "Inserts this successor-offer relation label."
        } else {
            accessibilityHint = "Inserts this relation label."
        }

    case .taskComplete:
        // The `!` picker owns the card; this is only the stray inline
        // rendering, which reads as a completable task. The locator uses
        // Bob's exact `note_path`, never a lowercased route.
        category = .blockID
        symbolName = "checkmark.circle"
        contextLabel = "Complete"
        primaryText = candidate.text ?? candidate.replacement
        let completeLocator = candidate.locator ?? candidate.route
        if let completeLocator, let blockID = candidate.blockID ?? candidate.blockIDSuggestions.first {
            var secondary = "\(completeLocator):\(blockID)"
            if let section = candidate.section, !section.isEmpty {
                secondary += " · \(section)"
            }
            secondaryText = secondary
        } else {
            secondaryText = candidate.section
        }
        if let reason = candidate.disabledReason, !reason.isEmpty {
            badges = [reason]
        } else if candidate.requiresBlockID {
            badges = ["Needs ID"]
        }
        accessibilityHint = "Inserts this task to complete."

    case .wikilinkNote:
        category = .wikilinkTarget
        symbolName = "doc.text"
        contextLabel = "Note"
        primaryText = candidate.alias ?? candidate.name ?? candidate.replacement
        secondaryText = candidate.path
        if candidate.alias != nil {
            badges = ["Alias"]
        }
        accessibilityHint = "Inserts a link to this note."

    case .wikilinkHeading:
        category = .wikilinkHeading
        symbolName = "number"
        contextLabel = "Heading"
        primaryText = candidate.heading ?? candidate.replacement
        secondaryText = candidate.path
        if let level = candidate.level {
            badges = ["H\(level)"]
        }
        accessibilityHint = "Inserts a link to this heading."

    case .wikilinkBlock:
        category = .wikilinkBlock
        symbolName = "paragraphsign"
        contextLabel = "Block"
        primaryText = candidate.blockID.map { "^\($0)" } ?? candidate.replacement
        secondaryText = candidate.path
        if let preview = candidate.preview, !preview.isEmpty {
            badges = [preview]
        }
        accessibilityHint = "Inserts a link to this block."

    case .wikilinkTask:
        // The `((` picker owns the card; this is only the stray inline
        // rendering, which reads as a linkable task. The locator uses
        // Bob's exact `link_target` when present, never a lowercased route.
        category = .wikilinkTarget
        symbolName = "link"
        contextLabel = "Task link"
        primaryText = candidate.text ?? candidate.replacement
        let wikilinkLocator = candidate.linkTarget ?? candidate.locator ?? candidate.route
        if let wikilinkLocator, let blockID = candidate.blockID ?? candidate.blockIDSuggestions.first {
            var secondary = "\(wikilinkLocator)#^\(blockID)"
            if let section = candidate.section, !section.isEmpty {
                secondary += " · \(section)"
            }
            secondaryText = secondary
        } else {
            secondaryText = candidate.section
        }
        if let reason = candidate.disabledReason, !reason.isEmpty {
            badges = [reason]
        } else if candidate.requiresBlockID {
            badges = ["Needs ID"]
        }
        accessibilityHint = "Inserts a link to this task."

    case .projectTaskMove:
        category = .blockID
        symbolName = bookSymbolName(for: candidate, context: .projectTaskMove) ?? "link"
        contextLabel = "Move"
        primaryText = candidate.text ?? candidate.replacement
        if let route = candidate.route,
           let blockID = candidate.blockID ?? candidate.blockIDSuggestions.first
        {
            var secondary = "\(route)^\(blockID)"
            if let section = candidate.section, !section.isEmpty {
                secondary += " · \(section)"
            }
            secondaryText = secondary
        } else {
            secondaryText = candidate.section
        }
        if let reason = candidate.disabledReason, !reason.isEmpty {
            badges = [reason]
        } else if candidate.requiresBlockID {
            badges = ["Needs ID"]
        }
        if let consequence = candidate.consequence, !consequence.isEmpty {
            accessibilityHint = consequence
        } else {
            accessibilityHint = "Moves this task into the new project."
        }

    case .taskType:
        category = .taskType
        symbolName = "tag"
        contextLabel = "Task type"
        primaryText = candidate.name ?? candidate.replacement
        if isTypedTaskTypeRow(candidate) {
            secondaryText = CaptureTaskTypeMenuPresentation.similarCaption(
                similarTo: candidate.similarTo)
            badges = [CaptureUnconfiguredThemePresentation.createBadge]
            if candidate.refused != nil {
                badges.append("Unavailable")
            }
            accessibilityHint = candidate.refused == nil
                ? "Uses this typed type name."
                : "Not one of your types."
        } else {
            accessibilityHint = "Sets this task type."
        }

    case .directive:
        if candidate.kind == "task_tag" {
            // The Stage-1 Tag row inserts `%o:`, so it takes the sigil tint.
            category = .taskTagSigil
        } else if let kind = candidate.kind, !kind.isEmpty {
            category = captureSemanticCategory(forSpanKind: kind)
        } else {
            category = .directive
        }
        symbolName = "percent"
        contextLabel = CaptureCompletionMenu.directiveTitle
        let token = candidate.token ?? "%"
        let name = candidate.name ?? candidate.replacement
        primaryText = "\(token)  \(name)"
        secondaryText = candidate.summary
        detailText = candidate.detail
        if let reason = candidate.disabledReason, !reason.isEmpty {
            badges = [reason]
        }
        accessibilityHint = candidate.summary ?? "Inserts this directive."

    case .snooze:
        category = .schedule
        symbolName = "clock"
        contextLabel = "Snooze"
        primaryText = candidate.label ?? candidate.replacement
        if let label = candidate.label, label != candidate.replacement {
            secondaryText = candidate.replacement
        }
        accessibilityHint = "Inserts this snooze time."

    case .taskTag:
        category = .taskTag(candidate.hue)
        symbolName = "number"
        contextLabel = "Tag"
        primaryText = CaptureTaskTagMenuPresentation.displayTag(for: candidate)
        secondaryText = candidate.disabledReason ?? candidate.summary
        accessibilityHint = candidate.disabledReason == nil
            ? (candidate.summary ?? "Adds this tag.")
            : "Unavailable here."

    case .recordField:
        category = .recordFieldKey
        symbolName = "list.bullet"
        contextLabel = "Record field"
        primaryText = candidate.label ?? candidate.key ?? candidate.replacement
        var fieldBadges: [String] = []
        if candidate.recordRequired {
            fieldBadges.append("required")
        }
        if candidate.recordDefaulted {
            fieldBadges.append("default")
        }
        if candidate.recordList {
            fieldBadges.append("list")
        }
        badges = fieldBadges
        detailText = candidate.description
        if let description = candidate.description, !description.isEmpty {
            accessibilityHint = "Inserts this field into the record draft. \(description)"
        } else {
            accessibilityHint = "Inserts this field into the record draft."
        }

    case .recordValue:
        category = .recordFieldValue
        symbolName = "text.alignleft"
        contextLabel = "Record value"
        primaryText =
            candidate.display ?? candidate.label ?? candidate.recordValue ?? candidate.replacement
        if let detail = candidate.detail, !detail.isEmpty {
            secondaryText = detail
        }
        let ruleGloss = CaptureRuleGloss.line(for: candidate.ruleEffects)
        let recordDetailParts =
            [candidate.description, ruleGloss].compactMap { $0 }.filter { !$0.isEmpty }
        detailText = recordDetailParts.isEmpty ? nil : recordDetailParts.joined(separator: " · ")
        if let detailText, !detailText.isEmpty {
            accessibilityHint = "Sets this field value. \(detailText)"
        } else {
            accessibilityHint = "Sets this field value."
        }

    case .recordTarget:
        category = .recordRoute
        symbolName = "doc"
        contextLabel = "Existing record"
        primaryText = candidate.title ?? candidate.label ?? candidate.replacement
        var recordParts: [String] = []
        if let status = candidate.status, !status.isEmpty {
            recordParts.append(status)
        }
        for field in candidate.recordFields.prefix(2) where !field.value.isEmpty {
            recordParts.append(field.value)
        }
        secondaryText = recordParts.isEmpty ? nil : recordParts.joined(separator: " · ")
        if let route = candidate.route, !route.isEmpty, route != primaryText {
            badges = [route]
        }
        accessibilityHint =
            candidate.consequence == nil
            ? "Updates this existing record." : "Finishes the destination with this record."

    case .recordRef:
        category = .recordRef
        symbolName = "link"
        if let groupLabel = candidate.recordGroup?.label, !groupLabel.isEmpty {
            contextLabel = groupLabel
        } else {
            contextLabel = "Link record"
        }
        primaryText = candidate.title ?? candidate.label ?? candidate.replacement
        var recordParts: [String] = []
        if let status = candidate.status, !status.isEmpty {
            recordParts.append(status)
        }
        for field in candidate.recordFields.prefix(2) where !field.value.isEmpty {
            recordParts.append(field.value)
        }
        secondaryText = recordParts.isEmpty ? candidate.detail : recordParts.joined(separator: " · ")
        if candidate.alreadyLinked {
            badges.append("Linked")
        }
        let stem = candidate.stem ?? candidate.key
        if let stem, !stem.isEmpty {
            badges.append("+\(stem)")
        }
        accessibilityHint = "Link record \(primaryText)."

    case .recordTag:
        category = .directive
        symbolName = "eye.slash"
        contextLabel = "Record tag"
        primaryText = candidate.title ?? candidate.replacement
        accessibilityHint = "Hides this note and its nested bullets."

    case .recordSection:
        if candidate.kind == "record_tag" {
            category = .directive
            symbolName = "eye.slash"
            contextLabel = "Record tag"
            primaryText = candidate.title ?? candidate.replacement
            accessibilityHint = "Hides this note and its nested bullets."
        } else {
            let isNew = candidate.creates || candidate.group == "new" || candidate.kind == "create"
            category = isNew ? .priority : .section
            symbolName = isNew ? "plus.square.dashed" : "list.bullet.indent"
            contextLabel = "Record section"
            primaryText = candidate.title ?? candidate.replacement
            secondaryText = candidate.refused ?? candidate.detail
            if isNew {
                badges = [candidate.detail ?? "New section"]
            }
            accessibilityHint = candidate.refused ?? candidate.consequence
                ?? "Files a note in this record section."
        }

    case nil:
        category = .neutral
        symbolName = "text.cursor"
        contextLabel = ""
        primaryText = candidate.label ?? candidate.text ?? candidate.title ?? candidate.replacement
        accessibilityHint = "Inserts this completion."
    }

    let themeContext = context == .pomodoroName || context == .pomodoroStartName
        || context == .pomodoroSplitBase || context == .pomodoroSplitType
        || context == .pomodoroMergeSource || context == .pomodoroMergeDestination
        || context == .taskType
    let themeSwatches = themeContext || context == .pomodoroPastSegment
        ? candidate.themes.map { CaptureThemeSwatch($0) }
        : []
    if themeContext {
        if candidate.hidden, !badges.contains("Hidden") {
            badges.append("Hidden")
        }
        for theme in candidate.themes {
            if theme.hueSource == "pin", !badges.contains("Pinned") {
                badges.append("Pinned")
            }
            if theme.hueSource == "exempt", !badges.contains("Exempt") {
                badges.append("Exempt")
            }
        }
        let isCreateRow = candidate.createsPomodoro && candidate.origin != "history"
        if isCreateRow,
           candidate.themes.contains(where: { $0.configured == false }),
           !badges.contains(CaptureUnconfiguredThemePresentation.createBadge)
        {
            badges.append(CaptureUnconfiguredThemePresentation.createBadge)
        }
    }
    let isHideableTheme =
        ((context == .pomodoroName || context == .pomodoroStartName
            || context == .pomodoroSplitBase || context == .pomodoroSplitType
            || context == .pomodoroMergeSource || context == .pomodoroMergeDestination)
            && candidate.origin == "history")
        || (context == .taskType
            && (candidate.origin == "history" || candidate.origin == "configured"))
    let isHiddenThemeGhost = isHideableTheme
        && captureThemeCurrentlyHidden(
            candidate: candidate,
            temporarilyHiddenThemeKey: temporarilyHiddenThemeKey
        )
        && (candidate.themes.contains(where: { $0.key == temporarilyHiddenThemeKey })
            || candidate.key == temporarilyHiddenThemeKey)
    if isHiddenThemeGhost {
        secondaryText = "Hidden · ⌃D undo"
        badges = []
    }

    // Task-theme suggestion: in `pomodoro_name` with an empty query, the
    // row Bob preselected carries `suggested` and renders the reason in
    // the secondary slot. With a non-empty query PT7 ranking wins and the
    // row keeps the reason but never moves.
    var suggestedFromHue: PomodoroHomeHue? = nil
    var suggestedRowLabel: String? = nil
    if context == .pomodoroName, candidate.suggested, !isHiddenThemeGhost {
        if let label = candidate.suggestionLabel, !label.isEmpty {
            suggestedRowLabel = label
            secondaryText = CaptureTaskThemePresentation.suggestedSecondaryText(
                label: label, themeName: candidate.name ?? themeSuggestion?.theme.name)
        } else if let fallback = themeSuggestion, !fallback.label.isEmpty {
            suggestedRowLabel = fallback.label
            secondaryText = CaptureTaskThemePresentation.suggestedSecondaryText(
                label: fallback.label, themeName: candidate.name ?? fallback.theme.name)
        }
        // The dot hue comes from the top-level suggestion's declaring note.
        suggestedFromHue = themeSuggestion?.from?.hue
        if !badges.contains("Suggested") {
            badges.append("Suggested")
        }
    }

    // Reading tasks (`#task #ref`) draw the book symbol in the task
    // pickers (`^`, `:`, `+`, `&`, `!`). Bob already strips `#ref` from
    // the display text, so only the symbol changes.
    let resolvedSymbolName = bookSymbolName(for: candidate, context: context) ?? symbolName
    let skipCreateMatch = context == .notebookSectionBullet
        && (candidate.creates || candidate.group == "new" || candidate.kind == "create")
    let scopedRoute = routeScoped && context == .route
    let matchRange: Range<Int>?
    if skipCreateMatch {
        matchRange = nil
    } else if scopedRoute {
        let boundaryRange = routeScopeKeyRange(in: primaryText, key: query)
        matchRange = boundaryRange ?? completionMatchRange(in: primaryText, query: query)
    } else if context == .taskTag {
        matchRange = CaptureTaskTagMenuPresentation.displayMatchRange(for: candidate, query: query)
    } else {
        matchRange = completionMatchRange(in: primaryText, query: query)
    }
    let baseAccessibilityLabel: String
    if let spokenParts {
        baseAccessibilityLabel = spokenParts.joined(separator: ", ")
    } else if context == .recordRef {
        var parts = ["Link record \(primaryText)"]
        if let secondaryText, !secondaryText.isEmpty {
            parts.append(secondaryText)
        }
        parts.append(contentsOf: badges)
        baseAccessibilityLabel = parts.joined(separator: ", ")
    } else {
        baseAccessibilityLabel = completionAccessibilityLabel(
            contextLabel: contextLabel,
            primaryText: primaryText,
            secondaryText: secondaryText,
            badges: badges
        )
    }
    let themeAccessibilityDetails = themeContext
        ? candidate.themes.map { CaptureUnconfiguredThemePresentation.spokenColor(for: $0) }
        : []
    var accessibilityParts = ([baseAccessibilityLabel] + themeAccessibilityDetails)
        .filter { !$0.isEmpty }
    if context == .pomodoroName, candidate.suggested, !isHiddenThemeGhost {
        let themeName = candidate.name ?? themeSuggestion?.theme.name ?? primaryText
        let reason = suggestedRowLabel ?? candidate.suggestionLabel ?? themeSuggestion?.label ?? ""
        let suggestedLabel = CaptureTaskThemePresentation.suggestedAccessibilityLabel(
            themeName: themeName, label: reason)
        if !suggestedLabel.isEmpty, !accessibilityParts.contains(suggestedLabel) {
            accessibilityParts.append(suggestedLabel)
        }
    }
    // Bob writes these rows' `consequence` only after a `>`. Place menus and
    // the pickers show their own on the selected row instead.
    var outcomeText: String?
    if context == .route || context == .section || context == .recordTarget,
        let consequence = candidate.consequence, !consequence.isEmpty
    {
        outcomeText = consequence
        // The leading glyph is for the eye; the words after it say it all.
        accessibilityParts.append(
            String(consequence.drop { !$0.isLetter && !$0.isNumber })
                .trimmingCharacters(in: CharacterSet(charactersIn: " ›")))
    }
    let accessibilityLabel = accessibilityParts.joined(separator: ", ")

    return CompletionRowContent(
        category: category,
        symbolName: resolvedSymbolName,
        contextLabel: contextLabel,
        primaryText: primaryText,
        primaryMatchRange: matchRange,
        acceleratorRange: scopedRoute
            ? routeScopeKeyRange(in: primaryText, key: candidate.accelerator)
            : context == .taskTag
            ? CaptureTaskTagMenuPresentation.displayKeyRange(
                for: candidate, key: candidate.accelerator)
            : completionAcceleratorRange(in: primaryText, accelerator: candidate.accelerator),
        secondaryText: secondaryText,
        badges: badges,
        themeSwatches: themeSwatches,
        isHiddenThemeGhost: isHiddenThemeGhost,
        suggestedFromHue: suggestedFromHue,
        accessibilityLabel: accessibilityLabel,
        accessibilityHint: isHiddenThemeGhost
            ? "Type hidden from Recent. Press Control+D to undo."
            : accessibilityHint,
        detailText: detailText,
        pastSegmentKind: pastSegmentKind,
        isDisabled: CaptureCompletionMenu.isDisabled(candidate),
        roleBadge: roleBadge,
        primaryTruncatesMiddle: primaryTruncatesMiddle,
        detailLineLimit: detailLineLimit,
        outcomeText: outcomeText
    )
}

private func completionPomodoroContextLabel(_ context: CaptureCompletionContext?) -> String {
    switch context {
    case .pomodoroSplitBase:
        return "Split"
    case .pomodoroSplitType:
        return "Split type"
    case .pomodoroMergeSource, .pomodoroMergeDestination:
        return "Merge"
    default:
        return "Pomodoro"
    }
}

private func themeHistorySummary(lastUsed: String?, daysUsed: Int?) -> String? {
    var parts: [String] = []
    if let lastUsed {
        let fields = lastUsed.split(separator: "-")
        if fields.count == 3,
           let month = Int(fields[1]),
           let day = Int(fields[2]),
           (1...12).contains(month)
        {
            let formatter = DateFormatter()
            let availableMonths: [String]? = formatter.shortMonthSymbols
            if let months = availableMonths, month <= months.count {
                let monthName = months[month - 1]
                parts.append("\(monthName) \(day)")
            }
        } else if !lastUsed.isEmpty {
            parts.append(lastUsed)
        }
    }
    if let daysUsed, daysUsed > 0 {
        parts.append("\(daysUsed) \(daysUsed == 1 ? "day" : "days")")
    }
    return parts.isEmpty ? "your type · never used" : parts.joined(separator: " · ")
}

/// The `book` override for reading-task rows in the task pickers, or
/// nil when the row renders as before. Only `task_kind == "ref"` rows in
/// the `^` (active_task), `:` (task_link), `/` (task_goto), `+` (task_parent and scoped
/// task), `&` (task_dependency), `!` (task_complete), and `((` (wikilink_task)
/// contexts change; an older `bob` omits `task_kind` and every other context
/// is untouched.
private func bookSymbolName(
    for candidate: CaptureCompletionCandidate,
    context: CaptureCompletionContext?
) -> String? {
    guard candidate.taskKind == "ref" else {
        return nil
    }
    switch context {
    case .activeTask, .taskLink, .taskGoto, .noteGoto, .task, .taskParent, .taskDependency,
        .blockedTask, .taskComplete, .wikilinkTask, .projectTaskMove:
        return "book"
    default:
        return nil
    }
}

/// The queued-link badge for a `pomodoro_start_name` start or name-it row.
/// Unlike the `pomodoro_name` context, the singular "1 link" is used here.
private func startNameLinkBadge(childCount: Int?) -> String {
    let count = childCount ?? 0
    if count == 0 {
        return "Empty"
    }
    return count == 1 ? "1 link" : "\(count) links"
}

/// The secondary text for a `pomodoro_start_name` open row: under a
/// ledger-keeping `=#` while a session runs, the row reads as a takeover
/// of the running ledger (`Takes over 0920–0945`); otherwise it keeps the
/// `Next up` / `Planned` discovery text. A keeps-ledger response with no
/// running session (idle) has no ledger to take over, so it also keeps the
/// discovery text.
private func startNameOpenSecondary(
    nextUp: Bool,
    override: CaptureCompleteOverride?
) -> String {
    if override?.keepsLedger == true,
       let range = override?.running?.timeRange, !range.isEmpty
    {
        return "Takes over \(enDashRange(range))"
    }
    return nextUp ? "Next up" : "Planned"
}

/// The accessibility hint for a `pomodoro_start_name` running row: under
/// `=#` while a session runs the row teaches the swap (`=` restarts the
/// running session, any other pick swaps in), under `=<X>#` it restarts,
/// and when Bob reports no override object it teaches `=` before the close
/// spellings.
private func startNameRunningHint(override: CaptureCompleteOverride?) -> String {
    if override?.running != nil {
        if override?.keepsLedger == true {
            return "Already running \u{2014} = restarts it; pick another Pomodoro to swap in"
        }
        return "Restarts it now"
    }
    return "Already running. Restart it with =, or close it first with x."
}

/// The display name for a `pomodoro_start_name` start, new, again, or running
/// row: Bob's canonical name, falling back to the typed slug.
private func startNameDisplayName(for candidate: CaptureCompletionCandidate) -> String {
    if let name = candidate.name, !name.isEmpty {
        return name
    }
    return candidate.replacement
}

/// Renders a `HHMM-HHMM` range with an en dash, matching the app's session
/// typography for the "Last ran", "Running", and "New session" lines. Shared
/// with the start card, which renders the created-session body the same way.
func enDashRange(_ timeRange: String) -> String {
    timeRange.replacingOccurrences(of: "-", with: "\u{2013}")
}

/// The single Pomodoro badge for an active-task row: the current entry shows when
/// it runs, a queued entry shows its name, an unnamed placeholder shows that the
/// task is planned but not yet named, and an unqueued task says so outright.
private func activeTaskPomodoroBadge(for pomodoro: ActiveTaskPomodoro?) -> String {
    guard let pomodoro else {
        return "Not queued"
    }
    if pomodoro.isCurrent {
        let name = pomodoro.name.flatMap { $0.isEmpty ? nil : $0 } ?? "current"
        guard let timeRange = pomodoro.timeRange, !timeRange.isEmpty else {
            return "Now · \(name)"
        }
        return "Now · \(name) \(timeRange)"
    }
    if let name = pomodoro.name, !name.isEmpty {
        return name
    }
    return "Planned"
}

private func completionAccessibilityLabel(
    contextLabel: String,
    primaryText: String,
    secondaryText: String?,
    badges: [String]
) -> String {
    var parts: [String] = []
    if !contextLabel.isEmpty {
        parts.append(contextLabel)
    }
    parts.append(primaryText)
    if let secondaryText, !secondaryText.isEmpty {
        parts.append(secondaryText)
    }
    parts.append(contentsOf: badges)
    return parts.joined(separator: ", ")
}

/// Case-insensitive first-occurrence match of `query` within `text`, expressed as a
/// `Character`-offset range so callers don't need to reason about `String.Index` validity
/// across differently-sourced strings.
public func completionMatchRange(in text: String, query: String) -> Range<Int>? {
    guard !query.isEmpty else {
        return nil
    }
    guard let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) else {
        return nil
    }

    let lowerOffset = text.distance(from: text.startIndex, to: range.lowerBound)
    let upperOffset = text.distance(from: text.startIndex, to: range.upperBound)
    return lowerOffset..<upperOffset
}

/// Character-offset range of `text` that matches `accelerator` case-insensitively.
/// Prefixes keep their leading range; a one-character accelerator may match its
/// first occurrence elsewhere in the displayed name.
public func completionAcceleratorRange(in text: String, accelerator: String?) -> Range<Int>? {
    guard let accelerator, !accelerator.isEmpty else {
        return nil
    }
    let prefix = String(text.prefix(accelerator.count))
    if prefix.count == accelerator.count,
       prefix.compare(accelerator, options: .caseInsensitive) == .orderedSame {
        return 0..<accelerator.count
    }
    guard accelerator.count == 1,
          let match = text.range(of: accelerator, options: [.caseInsensitive])
    else {
        return nil
    }
    let lowerOffset = text.distance(from: text.startIndex, to: match.lowerBound)
    let upperOffset = text.distance(from: text.startIndex, to: match.upperBound)
    return lowerOffset..<upperOffset
}

/// The stem a Bob-scoped route row matches on: its route without the
/// album's trailing `/` (or, with no route, Bob's replacement without its
/// `/` or prose `#`).
public func routeScopeStem(for candidate: CaptureCompletionCandidate) -> String {
    if let route = candidate.route, !route.isEmpty {
        return route.hasSuffix("/") ? String(route.dropLast()) : route
    }
    var stem = candidate.replacement
    while let last = stem.last, last == "/" || last == "#" {
        stem.removeLast()
    }
    return stem
}

/// Display detail for one task-home row (area, inbox, or project) of a
/// Bob-scoped `@<digit>` menu. Every value is Bob's: `breadcrumb` (ancestor
/// stems, top-level area first, the row itself excluded), the one-line
/// `summary`, and `role`. Nil for album, notebook, and prose rows.
struct RouteScopeHomeRowDetail {
    static let homeRowKinds: Set<String> = ["area", "inbox", "project"]
    static let breadcrumbSeparator = " › "

    let breadcrumb: [String]
    let label: String?
    let stem: String
    let summary: String?
    let role: String?
    let roleBadge: String?

    init?(candidate: CaptureCompletionCandidate, stem: String, scopeKind: String?) {
        guard let kind = candidate.kind, Self.homeRowKinds.contains(kind) else {
            return nil
        }
        self.stem = stem
        breadcrumb = (candidate.breadcrumb ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        label = candidate.label
        let summary = candidate.summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.summary = summary?.isEmpty == false ? summary : nil
        let role = candidate.role?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.role = role?.isEmpty == false ? role : nil
        // A root pill marks the long-lived homes inside a scope that mixes
        // roles. It never restates the scope (`Root notes`), and leaves
        // carry none.
        if let role = self.role, role == "root", role != scopeKind {
            roleBadge = role
        } else {
            roleBadge = nil
        }
    }

    /// The quiet line under the stem: Bob's breadcrumb in place of the
    /// filename. A top-level home has no breadcrumb; its bare `<stem>.md`
    /// filename repeats the stem, so only a label that says more is kept.
    var locationLine: String? {
        if !breadcrumb.isEmpty {
            return breadcrumb.joined(separator: Self.breadcrumbSeparator)
        }
        guard let label, !label.isEmpty, label != stem, label != "\(stem).md" else {
            return nil
        }
        return label
    }

    /// VoiceOver reads the row's meaning: stem, where it lives, its kind and
    /// status, its role, and Bob's summary.
    func spokenParts(contextLabel: String, stem: String, badges: [String]) -> [String] {
        var parts: [String] = []
        if !contextLabel.isEmpty {
            parts.append(contextLabel)
        }
        parts.append(stem)
        if !breadcrumb.isEmpty {
            parts.append("under " + breadcrumb.joined(separator: ", "))
        } else if let line = locationLine {
            parts.append(line)
        }
        parts.append(contentsOf: badges)
        if let role {
            parts.append("\(role) role")
        }
        if let summary {
            parts.append(summary)
        }
        return parts
    }
}

/// Character-offset range where a rule-B scope key (a typed query or Bob's
/// `accelerator`) begins in `stem`, ignoring case: the stem start, or else
/// the first `_`- or `-`-delimited segment that starts with it. Nil when
/// neither holds, so no other position is ever emphasized.
public func routeScopeKeyRange(in stem: String, key: String?) -> Range<Int>? {
    guard let key, !key.isEmpty else {
        return nil
    }
    let characters = Array(stem)
    let length = key.count
    guard length <= characters.count else {
        return nil
    }
    for start in 0...(characters.count - length) {
        guard start == 0 || characters[start - 1] == "_" || characters[start - 1] == "-" else {
            continue
        }
        let window = String(characters[start..<(start + length)])
        if window.compare(key, options: .caseInsensitive) == .orderedSame {
            return start..<(start + length)
        }
    }
    return nil
}

/// Truncates `path` to at most `maxLength` characters, preserving the final path component
/// (the basename) intact and collapsing the middle of the leading directory portion with an
/// ellipsis. Falls back to plain middle truncation when there is no `/` or the basename alone
/// exceeds the budget.
public func middleTruncatedPath(_ path: String, maxLength: Int) -> String {
    guard maxLength > 0, path.count > maxLength else {
        return path
    }

    let ellipsis = "\u{2026}"
    guard let lastSlash = path.lastIndex(of: "/") else {
        return middleTruncated(path, maxLength: maxLength, ellipsis: ellipsis)
    }

    let basename = String(path[path.index(after: lastSlash)...])
    let suffix = "/\(basename)"
    if suffix.count >= maxLength {
        return middleTruncated(basename, maxLength: maxLength, ellipsis: ellipsis)
    }

    let directoryBudget = maxLength - suffix.count - ellipsis.count
    guard directoryBudget > 0 else {
        return "\(ellipsis)\(suffix)"
    }

    let directory = String(path[path.startIndex..<lastSlash])
    let headCount = (directoryBudget + 1) / 2
    let tailCount = directoryBudget - headCount
    let head = directory.prefix(headCount)
    let tail = directory.suffix(tailCount)
    return "\(head)\(ellipsis)\(tail)\(suffix)"
}

private func middleTruncated(_ text: String, maxLength: Int, ellipsis: String) -> String {
    guard text.count > maxLength else {
        return text
    }
    guard maxLength > ellipsis.count else {
        return String(ellipsis.prefix(maxLength))
    }

    let budget = maxLength - ellipsis.count
    let headCount = (budget + 1) / 2
    let tailCount = budget - headCount
    let head = text.prefix(headCount)
    let tail = text.suffix(tailCount)
    return "\(head)\(ellipsis)\(tail)"
}
