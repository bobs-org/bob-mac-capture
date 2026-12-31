import Foundation

/// Pure presentation model for a Pomodoro start (`pomodoro_start` present on a
/// `bob capture --format json` success), built once from `CaptureCommandSuccess` so the
/// SwiftUI layer never branches on start-specific JSON fields or recomputes clock math.
/// The preview's only source of truth is Bob's resolved `pomodoro_start` object — which
/// itself comes from `bob capture --dry-run [--no-clip] --format json` for live preview
/// (`--no-clip` is omitted only for a `%c` draft) and the same command resolving the
/// clipboard for submission — so there is no
/// Swift-side clock or ledger logic here, only wording.
///
/// Wording mirrors `print_human_pomodoro_start_success` in `src/native/capture.rs`
/// (`would start` / `started`, the session line, queued-task rows in the close's row
/// style, `nothing queued`) so the panel and the CLI describe the same session the same
/// way. Works for dry-run previews and committed captures alike; `isDryRun` is the only
/// thing that changes the verb. Link and task starts (`^route:id=`, `Text @route:id=3`)
/// carry no `tasks` array and keep their existing row/suffix rendering; the start card,
/// `Start` footer action, and start notification apply to whole-item `=`/`=<X>` starts
/// (`kind == "pomodoro_start"` — see `isSessionStart`).
///
/// A `=` override keeps the same kind and card: the presentation only rewords it.
/// `variant` drives the title (`Restart CAPTURE` / `Restarted CAPTURE`,
/// `Swap in BUGS` / `Swapped in BUGS`), the status line, the `Takes over` badge
/// for kept-ledger swaps, the override warning banner, the `Restart` / `Swap`
/// footer action, and the notification title/body, so the SwiftUI layer never
/// branches on override JSON fields.
public struct CapturePomodoroStartPresentation: Equatable, Sendable {
    /// Which session story this card tells: a plain `=` start, a `=<X>`
    /// restart of the running session, or a `=[<X>]#name` swap. Decoded once
    /// from `pomodoro_start.override`; an older Bob without it, an unknown
    /// action, or a leftover `"start"` action is a plain start.
    public enum Variant: Equatable, Sendable {
        case start
        case restart
        case swap
    }

    /// The orange override banner on a restart or swap card. Copy is built
    /// only from Bob's `override` object: the app never computes clocks or
    /// composes tokens.
    public struct OverrideWarning: Equatable, Sendable {
        public let headline: String
        public let rangeText: String
        public let detail: String
        public let closeFirst: String?
        public let accessibilityText: String
    }
    /// The leading glyph for a queued-task row. Resolved rows map the task's
    /// current status symbol; unresolved rows always warn. Dropped rows leave
    /// today entirely and render the close card's `minus.circle` glyph.
    public enum TaskGlyph: Equatable, Sendable {
        case ready
        case next
        case inProgress
        case other
        case unresolved
        case dropped
    }

    /// One segment of the teaching hint: example tokens carry the editor span
    /// category whose color they share, and prose carries `.neutral`.
    public struct HintToken: Equatable, Sendable {
        public let text: String
        public let category: CaptureSemanticCategory

        public init(text: String, category: CaptureSemanticCategory) {
            self.text = text
            self.category = category
        }
    }

    /// The teaching hint shown under the destination before a drop is typed:
    /// structured `tokens` for tinted rendering plus the joined `text`.
    public struct TeachingHint: Equatable, Sendable {
        public let tokens: [HintToken]
        public let text: String

        public init(tokens: [HintToken]) {
            self.tokens = tokens
            self.text = tokens.map(\.text).joined()
        }
    }

    public struct TaskRow: Equatable, Sendable {
        public let glyph: TaskGlyph
        public let blockLink: String
        public let taskText: String
        /// `"bob ^capture-stop"`, or the raw block link when Bob omitted the
        /// resolved target parts.
        public let locatorText: String
        /// Unresolved rows carry the warning the card renders as help text.
        public let warning: String?
        /// The 1-based lineup number Bob assigned this row, or nil for
        /// unnumbered rows (older Bob), which render exactly like today's
        /// card: no badge, still capped under `+N more`.
        public let index: Int?
        /// True for rows removed by the typed `~<K>` list. They render
        /// struck and dimmed with the `minus.circle` gray glyph, in place in
        /// lineup order.
        public let isDropped: Bool
        /// `"\(n).circle"`, or `"\(n).circle.fill"` for dropped (listed)
        /// rows; nil for unnumbered rows and for `n > 50`, which render a
        /// monospaced-digit capsule instead (`usesNumericBadgeFallback`).
        public let badgeSymbolName: String?
        /// True for `n > 50`, which fall back to a monospaced-digit `Text` in
        /// a `Capsule` because no such SF Symbol exists.
        public let usesNumericBadgeFallback: Bool
        /// Dropped rows always dim: they leave today entirely.
        public let isDimmed: Bool
        /// Dropped rows render their text with strikethrough in the card.
        public let isStruck: Bool
        /// `"stays <status>"` and/or `"with N nested line(s)"` on dropped
        /// rows, else nil.
        public let caption: String?
        /// `"Task 1, <text>, queued"` for numbered kept rows;
        /// `"Task 2, <text>, drops from today"` for numbered dropped rows;
        /// the task text for unnumbered rows.
        public let accessibilityLabel: String
        /// Resolved drawable task-title marks in draw order.
        public let marks: [CaptureTaskMark]
        /// Wikilink display text for the card title (`[[path|Alias]]` reads
        /// `Alias`), matching the pickers. Computed, so `Equatable` and the
        /// memberwise init are unchanged.
        public var displayTitle: TaskDisplayText { TaskDisplayText(parsing: taskText) }

        public init(
            glyph: TaskGlyph,
            blockLink: String,
            taskText: String,
            locatorText: String,
            warning: String?,
            index: Int?,
            isDropped: Bool,
            badgeSymbolName: String?,
            usesNumericBadgeFallback: Bool,
            isDimmed: Bool,
            isStruck: Bool,
            caption: String?,
            accessibilityLabel: String,
            marks: [CaptureTaskMark] = []
        ) {
            self.glyph = glyph
            self.blockLink = blockLink
            self.taskText = taskText
            self.locatorText = locatorText
            self.warning = warning
            self.index = index
            self.isDropped = isDropped
            self.badgeSymbolName = badgeSymbolName
            self.usesNumericBadgeFallback = usesNumericBadgeFallback
            self.isDimmed = isDimmed
            self.isStruck = isStruck
            self.caption = caption
            self.accessibilityLabel = accessibilityLabel
            self.marks = marks
        }
    }

    /// At most this many task rows render in the card before a "+N more" line —
    /// the same cap as the close card. Numbered rows never hide under it: the
    /// cap only hides unnumbered rows beyond `max(0, 6 − numbered)`, so a
    /// number is never hidden.
    public static var maxVisibleTaskRows: Int {
        CapturePomodoroClosePresentation.maxVisibleTaskRows
    }

    /// True for a whole-item `=`/`=<X>` start: the only shape that gets the
    /// start card, the `Start` footer action, and the start notification.
    /// Link and task starts share the `pomodoro_start` object but keep their
    /// own presentations.
    public static func isSessionStart(_ capture: CaptureCommandSuccess) -> Bool {
        capture.kind.lowercased().replacingOccurrences(of: "-", with: "_")
            == "pomodoro_start" && capture.pomodoroStart != nil
    }

    public let isDryRun: Bool
    public let pomodoroName: String
    public let start: String
    public let end: String
    public let durationMinutes: Int
    public let offsetUnits: Int
    public let pomodoroLine: Int
    public let createdPomodoro: Bool
    public let timeRange: String
    /// Compact, Bob-authored calendar context for a MEET event run.
    public let eventRunText: String?
    public let eventConflict: CaptureEventConflictPresentation?
    /// Calm fit notice for a default-length start Bob shortened before the
    /// next event. Nil on every non-fitting start and on older Bob builds.
    public let defaultFit: CaptureDefaultFitPresentation?
    /// Bob's structured explanation when the kept Task Links mix clocks.
    public let pomodoroClockMixedWarning: String?
    /// Bob's mid-meeting start warning, without a leading `⚠ ` — the
    /// banner draws its own triangle.
    public let startsDuringEventWarning: String?

    /// `"Start CAPTURE"` (dry run) or `"Started CAPTURE"`.
    public let title: String
    /// `"Would start CAPTURE 0940-1005 (25m) at line 13"` (dry run) or
    /// `"Started … at line 13"` (committed), plus `" · drops 2"` (dry run)
    /// or `" · dropped 2"` (committed) once a drop is typed.
    public let statusText: String
    /// `"0940-1005 (25m)"` — the calm, legible session line shown in preview.
    public let sessionText: String
    /// `"2026/20260928.md · line 13"` — the day file and `pomodoro_line`.
    public let destinationText: String
    /// Kept and dropped rows merged in lineup order (`index` ascending; rows
    /// without `index` keep ledger order after the numbered rows).
    public let taskRows: [TaskRow]
    public let visibleTaskRows: [TaskRow]
    public let overflowTaskCount: Int
    /// `"Nothing queued"`, shown when `taskRows` is empty.
    public let emptyText: String
    public let accessibilitySummary: String
    public let notificationDetail: String
    /// `"Started CAPTURE"`, the single-capture notification title.
    public let notificationTitle: String
    /// `"0940-1005 (25m) · 2 queued tasks"` (`"1 queued task"` for one,
    /// `"Nothing queued"` for none), plus `" · dropped 2"` once a drop is
    /// typed. The queued count counts `tasks` only, so a drop leaves the
    /// count truthful. A created session instead reads
    /// `"0940–1005 (25m) · New session"`.
    public let notificationBody: String
    /// `"New"` on a dry run that creates the session, `"Created"` once
    /// committed, nil for starts of an existing entry. Rendered as a small
    /// pink capsule next to the card title.
    public let createdBadgeText: String?
    /// The teaching hint, present while no drop is typed and the lineup is
    /// non-empty — or, for a bare start with an empty lineup, today's
    /// `#name` hint. Nil once a drop is typed (the summary shows instead)
    /// and for named starts with an empty lineup. Rendered as a quiet
    /// caption in the close card's teaching-hint style.
    public let teachingHint: TeachingHint?
    /// `"Dropped 2, 4"` once a drop is typed, plus `" · nothing left
    /// queued"` when no kept rows remain. Nil before that.
    public let dropSummary: String?
    /// `" (started CAPTURE 0940-1005)"`, appended to batch lines for starts
    /// (` (restarted CAPTURE 0935-1000)` for restarts,
    /// ` (swapped in BUGS 0920-0945)` for swaps).
    public let batchSuffix: String
    public let primaryActionTitle: String
    /// The session story this card tells (see `Variant`).
    public let variant: Variant
    /// True for a restart or swap: the card shows the override banner and
    /// the footer Return tints orange.
    public var isOverride: Bool {
        variant == .restart || variant == .swap
    }
    /// True for a swap that took over the running ledger byte-for-byte.
    public let takesOverLedger: Bool
    /// `"Takes over"` on a kept-ledger swap, nil otherwise. Rendered as a
    /// small pink capsule next to the title, alongside New/Created.
    public let takesOverBadgeText: String?
    /// The override banner for a restart or swap, nil on a plain start.
    public let overrideWarning: OverrideWarning?
    /// `"was 0920–0945"` (the pre-image range) on a restart, nil otherwise.
    /// Rendered as a dim caption under the title.
    public let restartWasText: String?
    /// `"CAPTURE → first future · keeps 2 Task Links"` (plus
    /// `" and its notes"`) on a swap, nil otherwise. Rendered as the
    /// demoted row under the title.
    public let demotedText: String?

    public init?(capture: CaptureCommandSuccess) {
        self.init(capture: capture, now: nil)
    }

    public init?(capture: CaptureCommandSuccess, now: Date?) {
        guard let summary = capture.pomodoroStart else {
            return nil
        }
        self.init(
            summary: summary,
            dryRun: capture.dryRun,
            relativeTarget: capture.relativeTarget,
            captureText: capture.text,
            pomodoroClockMixedWarning: capture.warnings.first(
                where: \.isPomodoroClockMixed
            )?.message,
            startsDuringEventWarning: Self.bannerWarningText(
                capture.warnings.first(
                    where: \.isPomodoroStartsDuringEvent
                )?.message
            ),
            now: now
        )
    }

    public init(
        summary: PomodoroStartSummary,
        dryRun: Bool,
        relativeTarget: String = "",
        captureText: String = "",
        pomodoroClockMixedWarning: String? = nil,
        startsDuringEventWarning: String? = nil,
        now: Date? = nil
    ) {
        isDryRun = dryRun
        let override = summary.overrideOutcome
        let authoredName = summary.pomodoroName.flatMap { $0.isEmpty ? nil : $0 }
        let restartName = override?.action == "restart"
            ? overrideHomesDisplayName(override?.previous?.homes)
            : nil
        let resolvedName = authoredName ?? restartName ?? "next session"
        pomodoroName = resolvedName
        start = summary.start
        end = summary.end
        durationMinutes = summary.durationMinutes
        offsetUnits = summary.offsetUnits
        pomodoroLine = summary.pomodoroLine
        createdPomodoro = summary.createdPomodoro
        timeRange = summary.timeRange
        eventRunText = Self.eventRunText(summary.eventRun, name: resolvedName)
        eventConflict = summary.eventConflict.map {
            CaptureEventConflictPresentation($0, sessionName: resolvedName)
        }
        defaultFit = summary.defaultFit.map {
            CaptureDefaultFitPresentation($0, sessionName: resolvedName)
        }
        self.pomodoroClockMixedWarning = pomodoroClockMixedWarning
        self.startsDuringEventWarning = startsDuringEventWarning

        switch override?.action {
        case "restart":
            variant = .restart
        case "swap":
            variant = .swap
        default:
            variant = .start
        }
        takesOverLedger = override?.ledger == "kept" && variant == .swap
        takesOverBadgeText = takesOverLedger ? "Takes over" : nil
        overrideWarning = Self.makeOverrideWarning(
            variant: variant,
            pomodoroName: pomodoroName,
            takesOverLedger: takesOverLedger,
            previous: override?.previous,
            closeFirst: override?.closeFirst
        )
        let previousRange = override?.previous?.timeRange ?? ""
        if variant == .restart, !previousRange.isEmpty {
            restartWasText = "was \(enDashRange(previousRange))"
        } else {
            restartWasText = nil
        }
        if variant == .swap, let demoted = override?.demoted {
            let demotedName = demotedNameText(demoted.pomodoroName, homes: demoted.homes)
            let links = demoted.taskLinks == 1
                ? "keeps 1 Task Link"
                : "keeps \(demoted.taskLinks) Task Links"
            let notes = demoted.hasNotes ? " and its notes" : ""
            demotedText = "\(demotedName) → first future · \(links)\(notes)"
        } else {
            demotedText = nil
        }

        let dropList = summary.drop
        let hasDrop = !dropList.isEmpty
        let dropNumbers = dropList.map(String.init).joined(separator: ", ")

        sessionText = "\(start)-\(end) (\(durationMinutes)m)"
        destinationText = "\(relativeTarget) · line \(pomodoroLine)"

        let created = summary.createdPomodoro ? " (created)" : ""
        let dropSuffix = hasDrop ? (dryRun ? " · drops \(dropNumbers)" : " · dropped \(dropNumbers)") : ""
        let fitsStatusSuffix = defaultFit.map { " · fits before \($0.eventTarget)" } ?? ""
        switch variant {
        case .restart:
            title = "\(dryRun ? "Restart" : "Restarted") \(pomodoroName)"
            statusText =
                "\(dryRun ? "Would restart" : "Restarted") \(pomodoroName) \(previousRange) → \(start)-\(end) (\(durationMinutes)m)\(created) at line \(pomodoroLine)\(dropSuffix)\(fitsStatusSuffix)"
        case .swap:
            title = "\(dryRun ? "Swap in" : "Swapped in") \(pomodoroName)"
            if takesOverLedger {
                let previousName = demotedNameText(
                  override?.previous?.pomodoroName, homes: override?.previous?.homes)
                statusText =
                    "\(dryRun ? "Would swap in" : "Swapped in") \(pomodoroName) \(previousRange) (takes over \(previousName))\(created) at line \(pomodoroLine)\(dropSuffix)\(fitsStatusSuffix)"
            } else {
                statusText =
                    "\(dryRun ? "Would swap in" : "Swapped in") \(pomodoroName) \(start)-\(end) (\(durationMinutes)m)\(created) at line \(pomodoroLine)\(dropSuffix)\(fitsStatusSuffix)"
            }
        case .start:
            title = "\(dryRun ? "Start" : "Started") \(pomodoroName)"
            let verb = dryRun ? "Would start" : "Started"
            statusText =
                "\(verb) \(pomodoroName) \(start)-\(end) (\(durationMinutes)m)\(created) at line \(pomodoroLine)\(dropSuffix)\(fitsStatusSuffix)"
        }

        // The start card only renders for whole-item starts. A `#` in the
        // capture text means a named `=<X>#name` start.
        createdBadgeText = summary.createdPomodoro ? (dryRun ? "New" : "Created") : nil
        let isNamed = captureText.contains("#")

        taskRows = Self.mergedRows(summary: summary, now: now)
        let numberedCount = taskRows.filter { $0.index != nil }.count
        let unnumberedAllowance = max(0, Self.maxVisibleTaskRows - numberedCount)
        var visible: [TaskRow] = []
        visible.reserveCapacity(min(taskRows.count, Self.maxVisibleTaskRows))
        var unnumberedShown = 0
        for row in taskRows {
            if row.index != nil {
                visible.append(row)
            } else if unnumberedShown < unnumberedAllowance {
                visible.append(row)
                unnumberedShown += 1
            }
        }
        visibleTaskRows = visible
        overflowTaskCount = taskRows.count - visible.count
        emptyText = "Nothing queued"

        if hasDrop {
            teachingHint = nil
            var summaryText = "Dropped \(dropNumbers)"
            if (summary.tasks ?? []).isEmpty {
                summaryText += " · nothing left queued"
            }
            dropSummary = summaryText
        } else if taskRows.isEmpty {
            dropSummary = nil
            teachingHint = isNamed
                ? nil
                : TeachingHint(
                    tokens: [HintToken(text: "Type ", category: .neutral)]
                        + Self.nameExampleTokens
                )
        } else {
            dropSummary = nil
            teachingHint = TeachingHint(
                tokens: Self.dropHintTokens(rowCount: taskRows.count)
                    + (isNamed
                        ? []
                        : [HintToken(text: " · ", category: .neutral)] + Self.nameExampleTokens)
            )
        }

        var spoken: String
        switch variant {
        case .restart:
            let was = override?.previous.map { "was \($0.start) to \($0.end)" }
            spoken =
                "Restarts \(pomodoroName), \(start) to \(end), \(durationMinutes) minutes, line \(pomodoroLine)"
            if let was {
                spoken += ", \(was)"
            }
        case .swap:
            let previousName = demotedNameText(
              override?.previous?.pomodoroName, homes: override?.previous?.homes)
            let taken = previousRange.isEmpty ? "" : ", takes over \(previousRange) from \(previousName)"
            let demotedName = demotedNameText(
              override?.demoted?.pomodoroName, homes: override?.demoted?.homes)
            spoken =
                "Swaps in \(pomodoroName)\(taken), \(demotedName) returns to first future, line \(pomodoroLine)"
            if summary.createdPomodoro {
                spoken += ", created new entry"
            }
        case .start:
            let createdPhrase = summary.createdPomodoro ? ", created new entry" : ", uses existing entry"
            spoken =
                "Starts \(pomodoroName), \(start) to \(end), \(durationMinutes) minutes, line \(pomodoroLine)\(createdPhrase)"
            if summary.createdPomodoro {
                spoken += ", new session"
            }
        }
        if let tasks = summary.tasks {
            spoken += tasks.isEmpty
                ? ", nothing queued"
                : ", \(tasks.count) queued task\(tasks.count == 1 ? "" : "s")"
        }
        spoken += taskRows.compactMap {
            ($0.index != nil || !$0.marks.isEmpty) ? ", \($0.accessibilityLabel)" : nil
        }.joined()
        if let teachingHint {
            spoken += ". \(teachingHint.text)"
        }
        if let dropSummary {
            spoken += ". \(dropSummary)"
        }
        if let overrideWarning {
            spoken = "\(overrideWarning.accessibilityText). \(spoken)"
        }
        if let eventRunText {
            spoken += ". \(eventRunText)"
        }
        if let eventConflict {
            spoken += ". \(eventConflict.accessibilityText)"
        }
        if let defaultFit {
            spoken += ". \(defaultFit.accessibilityText)"
        }
        if let startsDuringEventWarning {
            spoken += ". Warning: \(startsDuringEventWarning)"
        }
        if let pomodoroClockMixedWarning {
            spoken += ". Warning: \(pomodoroClockMixedWarning)"
        }
        accessibilitySummary = spoken
        notificationDetail = statusText

        let notificationDropSuffix = hasDrop ? " · dropped \(dropNumbers)" : ""
        let fitsBodySuffix = defaultFit.map { " · fits before \($0.eventTarget)" } ?? ""
        switch variant {
        case .restart:
            notificationTitle = "Restarted \(pomodoroName)"
            let wasSuffix = restartWasText.map { " · \($0)" } ?? ""
            if let tasks = summary.tasks, !tasks.isEmpty {
                notificationBody =
                    "\(enDashRange(sessionText))\(fitsBodySuffix) · \(tasks.count) queued\(notificationDropSuffix)\(wasSuffix)"
            } else {
                notificationBody =
                    "\(enDashRange(sessionText))\(fitsBodySuffix) · Nothing queued\(notificationDropSuffix)\(wasSuffix)"
            }
        case .swap:
            notificationTitle = "Swapped in \(pomodoroName)"
            let takenRange = takesOverLedger ? previousRange : "\(start)-\(end)"
            let demotedName = demotedNameText(
              override?.demoted?.pomodoroName, homes: override?.demoted?.homes)
            notificationBody =
                "\(enDashRange(takenRange))\(fitsBodySuffix) · \(demotedName) back to first future\(notificationDropSuffix)"
        case .start:
            notificationTitle = "Started \(pomodoroName)"
            if summary.createdPomodoro {
                let fittedSession = "\(enDashRange(sessionText))\(fitsBodySuffix)"
                notificationBody = "\(fittedSession) · New session\(notificationDropSuffix)"
            } else if let tasks = summary.tasks, !tasks.isEmpty {
                notificationBody =
                    "\(sessionText)\(fitsBodySuffix) · \(tasks.count) queued task\(tasks.count == 1 ? "" : "s")\(notificationDropSuffix)"
            } else {
                let fittedSession = "\(sessionText)\(fitsBodySuffix)"
                notificationBody = "\(fittedSession) · Nothing queued\(notificationDropSuffix)"
            }
        }
        switch variant {
        case .restart:
            batchSuffix = " (restarted \(pomodoroName) \(start)-\(end))"
        case .swap:
            let takenRange = takesOverLedger ? previousRange : "\(start)-\(end)"
            batchSuffix = " (swapped in \(pomodoroName) \(takenRange))"
        case .start:
            batchSuffix = " (started \(pomodoroName) \(start)-\(end))"
        }
        switch variant {
        case .restart:
            primaryActionTitle = "Restart"
        case .swap:
            primaryActionTitle = "Swap"
        case .start:
            primaryActionTitle = "Start"
        }
    }

    /// Banner copy for a restart or swap, built only from Bob's override
    /// object. Nil on a plain start. An older Bob without `overdue` or
    /// `close_first` still gets a banner, minus the close-first line.
    static func makeOverrideWarning(
        variant: Variant,
        pomodoroName: String,
        takesOverLedger: Bool,
        previous: PomodoroStartPrevious?,
        closeFirst: String?
    ) -> OverrideWarning? {
        guard variant == .restart || variant == .swap else {
            return nil
        }
        // Unnamed running sessions show their derived homes label (R7
        // display-only); named sessions keep today's text, and unlinked or
        // label-less sessions fall back to today's text.
        let named = previous?.pomodoroName.flatMap { $0.isEmpty ? nil : $0 }
        let derived = overrideHomesDisplayName(previous?.homes)
        let display = named ?? derived
        let overdue = previous?.overdue ?? false
        let headline: String
        if overdue {
            headline = display.map { "Overrides \($0), still open past its end" }
                ?? "Overrides the session, still open past its end"
        } else {
            headline = named.map { "Overrides the running \($0)" }
                ?? derived.map { "Overrides the running \($0)" }
                ?? "Overrides the running session"
        }
        let rangeText = enDashRange(previous?.timeRange ?? "")
        let detail: String
        switch variant {
        case .restart:
            detail = "Its clock restarts without closing it"
        case .swap:
            detail = takesOverLedger
                ? "\(pomodoroName) takes over its clock without closing it"
                : "It steps aside without closing it"
        case .start:
            return nil
        }
        let close = closeFirst.flatMap { $0.isEmpty ? nil : $0 }
        var spoken = "Warning: \(headline.prefix(1).lowercased())\(headline.dropFirst())"
        if let start = previous?.start, let end = previous?.end, !start.isEmpty, !end.isEmpty {
            spoken += ", \(start) to \(end)"
        }
        spoken += ". \(detail)"
        if let close {
            spoken += ". Type \(close) to close it first."
        }
        return OverrideWarning(
            headline: headline,
            rangeText: rangeText,
            detail: detail,
            closeFirst: close,
            accessibilityText: spoken
        )
    }

    /// Strip a leading `⚠ ` so the orange banner's triangle is the only mark.
    private static func bannerWarningText(_ message: String?) -> String? {
        guard let message, !message.isEmpty else {
            return nil
        }
        if message.hasPrefix("⚠ ") {
            return String(message.dropFirst(2))
        }
        return message
    }

    private static func eventRunText(_ run: PomodoroEventRun?, name: String) -> String? {
        guard let run else {
            return nil
        }
        let titles = run.events.map { event -> String in
            if let label = event.buffer?.label() {
                return "\(event.title) \(label)"
            }
            return event.title
        }.filter { !$0.isEmpty }.joined(separator: " · ")
        var parts = [name, eventClockRange(run.timeRange)]
        if !run.source.isEmpty {
            parts.append(run.source == "calendar" ? "from your calendar" : "calendar run")
        }
        if !titles.isEmpty {
            parts.append(titles)
        }
        if run.offClock {
            parts.append("off-clock")
        }
        return parts.joined(separator: " · ")
    }

    /// Kept (`tasks`) and dropped (`dropped`) rows merged in lineup order:
    /// `index` ascending, with unnumbered rows (older Bob) keeping ledger
    /// order after the numbered rows so they render exactly like today's
    /// card.
    private static func mergedRows(summary: PomodoroStartSummary, now: Date?) -> [TaskRow] {
        let kept = (summary.tasks ?? []).map { ($0, false) }
        let dropped = summary.dropped.map { ($0, true) }
        let ordered = (kept + dropped).enumerated().sorted { lhs, rhs in
            switch (lhs.element.0.index, rhs.element.0.index) {
            case let (a?, b?):
                if a != b {
                    return a < b
                }
                return lhs.offset < rhs.offset
            case (nil, nil):
                return lhs.offset < rhs.offset
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            }
        }
        return ordered.map { taskRow(for: $0.element.0, dropped: $0.element.1, now: now) }
    }

    /// The `Type ~N to drop task N` example tokens. The `~N` token shares the
    /// editor `pomodoro_start_drop` span color; prose stays neutral. A lone
    /// row reads `Type ~1 to drop it`.
    static func dropHintTokens(rowCount: Int) -> [HintToken] {
        if rowCount < 2 {
            return [
                HintToken(text: "Type ", category: .neutral),
                HintToken(text: "~1", category: .pomodoroStartDrop),
                HintToken(text: " to drop it", category: .neutral),
            ]
        }
        return [
            HintToken(text: "Type ", category: .neutral),
            HintToken(text: "~2", category: .pomodoroStartDrop),
            HintToken(text: " to drop task 2", category: .neutral),
        ]
    }

    /// The `#name to start a specific Pomodoro` example shared by the bare
    /// hints: the `#name` example shares the editor `pomodoro_name` span
    /// color, prose stays neutral. Callers prepend `"Type "` (empty lineup)
    /// or `" · "` (after the drop hint).
    static var nameExampleTokens: [HintToken] {
        [
            HintToken(text: "#name", category: .section),
            HintToken(text: " to start a specific Pomodoro", category: .neutral),
        ]
    }

    private static func taskRow(
        for task: PomodoroStartTask,
        dropped: Bool,
        now: Date?
    ) -> TaskRow {
        let glyph: TaskGlyph
        if dropped {
            glyph = .dropped
        } else if !task.resolved {
            glyph = .unresolved
        } else {
            switch task.statusSymbol {
            case " ":
                glyph = .ready
            case "*":
                glyph = .next
            case "/":
                glyph = .inProgress
            default:
                glyph = .other
            }
        }
        let locator: String
        if let relativeTarget = task.relativeTarget, !task.blockID.isEmpty {
            let stem = relativeTarget.hasSuffix(".md")
                ? String(relativeTarget.dropLast(3)) : relativeTarget
            locator = "\(stem) ^\(task.blockID)"
        } else {
            locator = task.blockLink
        }
        let taskText = task.text ?? task.blockLink
        let badgeSymbolName: String?
        let usesNumericBadgeFallback: Bool
        if let index = task.index {
            if index > 50 {
                badgeSymbolName = nil
                usesNumericBadgeFallback = true
            } else {
                badgeSymbolName = "\(index).circle\(dropped ? ".fill" : "")"
                usesNumericBadgeFallback = false
            }
        } else {
            badgeSymbolName = nil
            usesNumericBadgeFallback = false
        }
        let caption: String?
        if dropped {
            var parts = [
                "stays \(CaptureTogglePresentation.staysStatusName(symbol: task.statusSymbol, name: task.statusName))"
            ]
            if task.nestedLines > 0 {
                parts.append(
                    "with \(task.nestedLines) nested line\(task.nestedLines == 1 ? "" : "s")"
                )
            }
            caption = parts.joined(separator: " · ")
        } else {
            caption = nil
        }
        let resolvedMarks = CaptureTaskMark.resolveForDisplay(task.marks, at: now)
        let baseAccessibilityLabel: String
        if let index = task.index {
            let state = dropped ? "drops from today" : "queued"
            baseAccessibilityLabel = "Task \(index), \(taskText), \(state)"
        } else {
            baseAccessibilityLabel = taskText
        }
        let accessibilityLabel = CaptureTaskMark.spoken(
            baseAccessibilityLabel,
            marks: resolvedMarks,
            legacyTodo: nil
        )
        return TaskRow(
            glyph: glyph,
            blockLink: task.blockLink,
            taskText: taskText,
            locatorText: locator,
            warning: task.warning,
            index: task.index,
            isDropped: dropped,
            badgeSymbolName: badgeSymbolName,
            usesNumericBadgeFallback: usesNumericBadgeFallback,
            isDimmed: dropped,
            isStruck: dropped,
            caption: caption,
            accessibilityLabel: accessibilityLabel,
            marks: resolvedMarks
        )
    }
}

/// Event collision details shown on start, adjust, and shift previews.
public struct CaptureEventConflictPresentation: Equatable, Sendable {
    public let headline: String
    public let detail: String
    public let fit: String?
    public let accessibilityText: String

    public init(_ conflict: PomodoroEventConflict, sessionName: String) {
        let event = conflict.event
        if let part = conflict.bufferPart,
            let side = event.buffer?.partLabel(part)
        {
            headline =
                "\(sessionName) runs \(conflict.overlapMinutes)m into \(event.title)'s \(side) buffer"
        } else {
            headline = "\(sessionName) runs \(conflict.overlapMinutes)m into \(event.title)"
        }
        var details = [eventClockRange(event.timeRange)]
        if conflict.more > 0 {
            details.append("and \(conflict.more) more")
        }
        detail = details.filter { !$0.isEmpty }.joined(separator: " · ")
        fit = conflict.fit
        if let fit {
            accessibilityText = "\(headline), \(detail), \(fit) ends at event start"
        } else {
            accessibilityText = "\(headline), \(detail)"
        }
    }
}

/// Calm fit notice for a default-length start Bob shortened to end before the
/// next open event. Presentation-only: every clock and token comes from Bob's
/// `default_fit` object, the app only words it.
public struct CaptureDefaultFitPresentation: Equatable, Sendable {
    /// `"FIX fits before Swings!"`, or `"BOB fits before Lunch's −30m buffer"`
    /// when the fit ends at the event's buffered start.
    public let headline: String
    /// `"20m, not 25m · Swings! 09:30–09:45"`; a buffered event appends its
    /// buffer label (`"Lunch 12:00–13:00 −30m"`).
    public let detail: String
    /// `"Full 25m"`, the calm chip label for the one-token escape hatch.
    public let fullLabel: String
    /// Bob's full-length token (`"=fix5"`, `"=5"`): what to type for 25m.
    public let fullToken: String
    /// The event half of the headline (`"Swings!"`, `"Lunch's −30m buffer"`),
    /// reused for the status and notification suffix (`" · fits before …"`).
    public let eventTarget: String
    public let accessibilityText: String

    public init(_ fit: PomodoroDefaultFit, sessionName: String) {
        let event = fit.event
        if event.buffer?.beforeMinutes ?? 0 > 0,
            let side = event.buffer?.partLabel(.before)
        {
            eventTarget = "\(event.title)'s \(side) buffer"
        } else {
            eventTarget = event.title
        }
        headline = "\(sessionName) fits before \(eventTarget)"
        var clock = "\(event.title) \(eventClockRange(event.timeRange))"
        if let label = event.buffer?.label(), !label.isEmpty {
            clock += " \(label)"
        }
        detail = "\(fit.minutes)m, not \(fit.defaultMinutes)m · \(clock)"
        fullLabel = "Full \(fit.defaultMinutes)m"
        fullToken = fit.full
        let spokenStart = Self.spokenEventStart(event.timeRange)
        let minuteNoun = fit.minutes == 1 ? "minute" : "minutes"
        let defaultNoun = fit.defaultMinutes == 1 ? "minute" : "minutes"
        accessibilityText =
            "\(headline) at \(spokenStart), \(fit.minutes) \(minuteNoun) instead of \(fit.defaultMinutes). Type \(fit.full) for the full \(fit.defaultMinutes) \(defaultNoun)."
    }

    /// `"0930"` becomes `"9:30"` for speech; anything else stays raw.
    private static func spokenEventStart(_ timeRange: String) -> String {
        let start = timeRange.split(separator: "-").first.map(String.init) ?? timeRange
        guard start.count == 4, start.allSatisfy(\.isNumber) else {
            return start
        }
        let hour = Int(start.prefix(2)) ?? 0
        return "\(hour):\(start.suffix(2))"
    }
}

extension CapturePomodoroStartPresentation {
    /// Start-card warning rows in one pass: cancel styling and complete
    /// styling both apply, each warning appears at most once, and a warning
    /// whose dedicated banner already shows on this card is skipped. Warnings
    /// from other items still list on their own cards.
    public static func startCardWarningRows(
        for capture: CaptureCommandSuccess,
        start: CapturePomodoroStartPresentation
    ) -> [CapturePreviewWarningRow] {
        let hasEventRunLater = capture.warnings.contains { $0.isPomodoroEventRunLater }
        return capture.warnings.compactMap { warning in
            if warning.isThemeNotConfigured || warning.isUnresolvedBlockLink {
                return nil
            }
            if warning.isRelationCancelledSource {
                if !capture.relationCancels.isEmpty {
                    return nil
                }
                return CapturePreviewWarningRow(
                    text: warning.message,
                    style: .cancelled,
                    accessibilityLabel: warning.message
                )
            }
            if warning.isRelationCompletedSource {
                if !capture.relationCompletes.isEmpty {
                    return nil
                }
                return CapturePreviewWarningRow(
                    text: warning.message,
                    style: .completed,
                    accessibilityLabel: warning.message
                )
            }
            if warning.isRelationHideWarning {
                return CapturePreviewWarningRow(
                    text: warning.message,
                    style: .amber,
                    accessibilityLabel: "Warning: \(warning.message)"
                )
            }
            if warning.isPomodoroFitsBeforeEvent, start.defaultFit != nil {
                return nil
            }
            if warning.isPomodoroRunsPastEvent, start.eventConflict != nil {
                return nil
            }
            if warning.isPomodoroStartsDuringEvent, start.startsDuringEventWarning != nil {
                return nil
            }
            if warning.isPomodoroClockMixed, start.pomodoroClockMixedWarning != nil {
                return nil
            }
            if warning.isPomodoroEventRunLater, hasEventRunLater {
                return nil
            }
            return CapturePreviewWarningRow(
                text: warning.message,
                style: .amber,
                accessibilityLabel: "Warning: \(warning.message)"
            )
        }
    }
}

private func eventClockRange(_ raw: String) -> String {
    guard let separator = raw.firstIndex(of: "-") else {
        return raw
    }
    let start = String(raw[..<separator])
    let end = String(raw[raw.index(after: separator)...])
    func clock(_ value: String) -> String {
        let digits = Array(value)
        guard digits.count == 4, digits.allSatisfy(\.isNumber) else {
            return value
        }
        return "\(digits[0])\(digits[1]):\(digits[2])\(digits[3])"
    }
    return "\(clock(start))–\(clock(end))"
}

/// Display name for an override previous/demoted session: Bob's canonical
/// name, else the derived homes label for an unnamed session (R7
/// display-only), falling back to `"session"` when both are absent.
private func demotedNameText(_ name: String?, homes: CaptureAgendaHomes? = nil) -> String {
    if let name, !name.isEmpty {
        return name
    }
    if let label = overrideHomesDisplayName(homes) {
        return label
    }
    return "session"
}

/// An override may display the derived label only when Bob's homes object
/// says the chip is visible. The authored `label` alone does not override a
/// null chip (for example, a suppressed display).
private func overrideHomesDisplayName(_ homes: CaptureAgendaHomes?) -> String? {
    guard let homes,
          let chip = homes.chip, !chip.isEmpty,
          !homes.label.isEmpty else {
        return nil
    }
    return homes.label
}
