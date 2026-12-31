import Foundation

/// Pure presentation model for a `task_toggle` capture result (`kind == "task_toggle"`,
/// `toggle_direction` present), built once from `CaptureCommandSuccess` so the
/// SwiftUI/AppKit layer never branches on toggle-specific JSON fields or spells a
/// toggle string literal itself. Works equally for a dry-run live preview and a
/// committed capture — `isDryRun` is the only thing that changes the tense of
/// `statusText`; every other field describes the same before/after transition.
///
/// Wording choices here (status text, VoiceOver announcement, notification copy) are
/// this type's own decisions, not wire contract — the only bytes that must match the
/// `bob` CLI exactly are `chips`, `addedLinkText`, and `removedLinksText`, which mirror
/// `print_human_task_toggle_success` in `src/native/capture.rs` so the panel's preview
/// and the CLI's `--dry-run` output describe the same change the same way.
public struct CaptureTogglePresentation: Equatable, Sendable {
    public enum Direction: String, Equatable, Sendable {
        case next
        case open
        case link
        case unlink
    }

    public let direction: Direction
    public let isDryRun: Bool

    /// `"cash.md \u{00b7} ^goog-exit"` — route note label plus the toggled block ID.
    public let routeDestinationLabel: String
    /// `"2026/20260910.md \u{00b7} under CODING"`, or without the `under` suffix when
    /// there is no named Pomodoro (or the direction is `open`/`unlink`, where naming is inert).
    /// `nil` only when Bob omitted `day_file`, which a toggle result never does.
    public let dayFileDestinationLabel: String?
    /// Legacy `CaptureOpenPlan` fallback signal for whether to include the daily note
    /// alongside the route note when an older Bob omits `open_notes`.
    public let dayFileChanged: Bool

    public let previousTaskLine: String
    public let taskLine: String
    /// Task body used in preview after removing the Markdown checkbox, inline fields,
    /// and trailing block ID when those can be identified from Bob's task line.
    public let taskPreviewText: String
    /// `"[ ]"`, `"[*]"`, `"[?]"` — bracket-formatted, matching `style_task_status_marker`
    /// minus the color, which is a view concern. Falls back to `"[?]"` if Bob omitted
    /// the symbol, which a toggle result never does.
    public let previousStatusMarker: String
    public let statusMarker: String
    /// `"[ ] → [*]  Finish task"` — the compact transition line shown in preview.
    public let transitionText: String

    public let blockID: String?
    public let blockLink: String?
    public let pomodoroName: String?
    /// The block link text to show on a `+` line, link direction only. Unprefixed:
    /// the view chooses the `+`/color.
    public let addedLinkText: String?
    /// `"removed N Pomodoro task links"` (unlink direction, always present, even for
    /// zero) or `"removed N later Pomodoro task links"` (link direction, present only
    /// when N > 0) — mirrors `print_removed_pomodoro_links` exactly. Unprefixed: the
    /// view chooses the `\u{2212}`/color.
    public let removedLinksText: String?
    /// Dim chips in `print_human_task_toggle_success`'s exact order and wording:
    /// "dropped dependency on …" / "dropped N dependencies", then
    /// "removed future schedule", "logged schedule change", "already linked",
    /// "#<name> not used when clearing".
    public let chips: [String]

    /// `"Set Next"` / `"Set Open"` / `"Ensure Next"` — the footer's primary action
    /// verb. Does not vary with `isDryRun`: it always names what pressing Return will
    /// do next, not what a preview already computed.
    public let primaryActionTitle: String
    /// True when Bob reported `toggle_behavior: "ensure_next"`.
    public let isEnsureNext: Bool
    /// `"Moved LATER → CURRENT"`, `"Already in CODING; no Pomodoro changes"`, or
    /// `"Moved LATER → FRESH (created FRESH)"` for Ensure Next; `nil` for the
    /// two-way toggle.
    public let relocationText: String?

    public let statusText: String
    public let voiceOverAnnouncement: String
    public let notificationTitle: String
    public let notificationBody: String
    public let previewAccessibilitySummary: String
    /// Optional task-type line, e.g. `type → FIX · sase_blog suggests WRITE`.
    public let taskThemeLine: String?
    /// Optional ledger relocation, e.g. `moved under FIX`.
    public let typeRelocationLine: String?
    /// Pre-toggle resolved drawable task-title marks in draw order.
    public let marks: [CaptureTaskMark]

    public init?(capture: CaptureCommandSuccess, now: Date? = nil) {
        guard let rawDirection = capture.toggleDirection,
              let direction = Direction(rawValue: rawDirection)
        else {
            return nil
        }

        self.direction = direction
        isDryRun = capture.dryRun

        let routeLabel = capture.routeLabel.isEmpty ? capture.relativeTarget : capture.routeLabel
        blockID = capture.blockID
        routeDestinationLabel = blockID.map { "\(routeLabel) \u{00b7} ^\($0)" } ?? routeLabel

        previousTaskLine = capture.previousTaskLine ?? capture.taskLine
        taskLine = capture.taskLine
        previousStatusMarker = Self.marker(for: capture.previousStatusSymbol)
        statusMarker = Self.marker(for: capture.statusSymbol)
        taskPreviewText = Self.taskPreviewText(
            from: capture.taskLine,
            blockID: capture.blockID
        )
        let ensureNext = capture.toggleBehavior == "ensure_next"
        let statusChanged = capture.statusChanged
            ?? (capture.previousStatusSymbol != capture.statusSymbol)
        if !statusChanged {
            transitionText = "\(statusMarker) unchanged  \(taskPreviewText)"
        } else {
            transitionText =
                "\(previousStatusMarker) \u{2192} \(statusMarker)  \(taskPreviewText)"
        }

        blockLink = capture.blockLink
        pomodoroName = capture.pomodoroName

        let removedLinks = capture.removedPomodoroLinks ?? 0
        let pomodoroAlreadyLinked = capture.pomodoroAlreadyLinked ?? false
        let pomodoroSelectorUnused = capture.pomodoroSelectorUnused ?? false
        isEnsureNext = ensureNext
        let moved = capture.pomodoroLinkAction == "moved"
        let createdPomodoro = capture.createsPomodoro ?? false

        if ensureNext {
            addedLinkText = nil
            removedLinksText = nil
        } else {
            switch direction {
            case .next, .link:
                addedLinkText = capture.blockLink
                removedLinksText = removedLinks > 0
                    ? Self.removedLinksSummary(count: removedLinks, qualifier: "later ")
                    : nil
            case .open, .unlink:
                addedLinkText = nil
                removedLinksText = Self.removedLinksSummary(count: removedLinks, qualifier: "")
            }
        }

        var chips: [String] = []
        if let dropped = CaptureDroppedDependency.chip(from: capture.droppedDependencies) {
            chips.append(dropped)
        }
        if capture.removedScheduled != nil {
            chips.append("removed future schedule")
        }
        if capture.scheduleLog != nil {
            chips.append("logged schedule change")
        }
        if !ensureNext, pomodoroAlreadyLinked {
            chips.append("already linked")
        }
        if pomodoroSelectorUnused {
            let selector = capture.pomodoroName.map { "#\($0)" } ?? "#name"
            chips.append("\(selector) not used when clearing")
        }
        self.chips = chips

        let destinationLabel = Self.endpointLabel(capture.pomodoroLinkDestination)
            ?? capture.pomodoroName
        let sourceLabel = Self.endpointLabel(capture.pomodoroLinkSource)
        if ensureNext {
            if moved {
                let destination = destinationLabel ?? "current/next"
                let source = sourceLabel ?? "source"
                if createdPomodoro {
                    relocationText =
                        "Moved \(source) \u{2192} \(destination) (created \(destination))"
                } else {
                    relocationText = "Moved \(source) \u{2192} \(destination)"
                }
            } else {
                let destination = destinationLabel ?? "current/next"
                relocationText = "Already in \(destination); no Pomodoro changes"
            }
        } else {
            relocationText = nil
        }

        if let dayFile = capture.dayFile {
            let relativeDayFile = Self.relativeDayFileLabel(
                dayFile: dayFile,
                target: capture.target,
                relativeTarget: capture.relativeTarget
            )
            let namedUnder = ensureNext
                ? destinationLabel
                : ((direction == .next || direction == .link) ? capture.pomodoroName : nil)
            let under = namedUnder.map { " \u{00b7} under \($0)" } ?? ""
            dayFileDestinationLabel = "\(relativeDayFile)\(under)"
        } else {
            dayFileDestinationLabel = nil
        }

        if ensureNext {
            dayFileChanged = moved || createdPomodoro
            primaryActionTitle = "Ensure Next"
        } else {
            switch direction {
            case .next, .link:
                dayFileChanged = !pomodoroAlreadyLinked || removedLinks > 0
            case .open, .unlink:
                dayFileChanged = removedLinks > 0
            }
            primaryActionTitle = (direction == .next || direction == .link) ? "Set Next" : "Set Open"
        }

        let fromStatusName = capture.previousStatusName ?? "Unknown"
        let toStatusName = capture.statusName ?? "Unknown"
        let statusPhrase: String
        if ensureNext, !statusChanged {
            statusPhrase = "\(toStatusName) unchanged"
        } else if direction == .unlink, !statusChanged {
            statusPhrase = "stays \(toStatusName)"
        } else {
            statusPhrase = "\(fromStatusName) \u{2192} \(toStatusName)"
        }

        let statusVerb: String
        if ensureNext {
            statusVerb = capture.dryRun ? "Would Ensure Next" : "Ensure Next"
        } else {
            switch (capture.dryRun, direction) {
            case (true, .next), (true, .link): statusVerb = "Would Set Next"
            case (true, .open), (true, .unlink): statusVerb = "Would Set Open"
            case (false, .next), (false, .link): statusVerb = "Set Next"
            case (false, .open), (false, .unlink): statusVerb = "Set Open"
            }
        }
        statusText =
            "\(statusVerb) \u{2192} \(routeDestinationLabel) (\(statusPhrase))"

        taskThemeLine = CaptureTaskThemePresentation.line(
            for: capture.taskTheme, isDryRun: capture.dryRun)
        typeRelocationLine = CaptureTaskThemePresentation.relocationLine(
            for: capture.typeRelocation)

        var announcementParts = ["\(statusVerb): \(routeLabel), \(statusPhrase)"]
        if let taskThemeLine {
            announcementParts.append(taskThemeLine)
        }
        if let typeRelocationLine {
            announcementParts.append(typeRelocationLine)
        }
        if let relocationText {
            announcementParts.append(relocationText)
        } else if (direction == .next || direction == .link), removedLinks == 0, !pomodoroAlreadyLinked {
            announcementParts.append("linked to today's Pomodoro")
        }
        if !ensureNext, removedLinks > 0 {
            let qualifier = (direction == .next || direction == .link) ? "later " : ""
            announcementParts.append(Self.removedLinksSummary(count: removedLinks, qualifier: qualifier))
        }
        announcementParts.append(contentsOf: chips)
        voiceOverAnnouncement = announcementParts.joined(separator: ". ")

        if ensureNext {
            switch (statusChanged, moved, createdPomodoro) {
            case (true, true, true): notificationTitle = "Ensured Next and created"
            case (true, true, false): notificationTitle = "Ensured Next and moved"
            case (true, false, _): notificationTitle = "Ensured Next"
            case (false, true, true): notificationTitle = "Created named Pomodoro"
            case (false, true, false): notificationTitle = "Moved Task Link"
            case (false, false, _): notificationTitle = "Already Next"
            }
        } else {
            notificationTitle = primaryActionTitle
        }
        var bodyLines = ["\(statusPhrase)  \(routeDestinationLabel)"]
        if let dayFileDestinationLabel {
            bodyLines.append(dayFileDestinationLabel)
        }
        if let relocationText {
            bodyLines.append(relocationText)
        }
        if let addedLinkText {
            bodyLines.append("+ \(addedLinkText)")
        }
        if let removedLinksText {
            bodyLines.append("\u{2212} \(removedLinksText)")
        }
        if let taskThemeLine {
            bodyLines.append(taskThemeLine)
        }
        if let typeRelocationLine {
            bodyLines.append(typeRelocationLine)
        }
        if !chips.isEmpty {
            bodyLines.append(chips.joined(separator: " \u{00b7} "))
        }
        // Selected relation/unblocked/keep-moving picks report once via the
        // shared successor line, using aggregates so item-level toggle offers
        // count. Unselected offers and explicit `none` stay silent via the
        // shared helper's empty result.
        if let pickedLine = SuccessorRows.notificationLine(
            unblocked: capture.allUnblockedRows,
            keepMoving: capture.allKeepMovingRows,
            relation: capture.allRelationSuccessors
        ) {
            // Avoid a second summary when the toggle already reported picks;
            // toggles never do today, so this is the single report.
            if !bodyLines.contains(where: { $0.contains("Pulled in") }) {
                bodyLines.append(pickedLine)
            }
        }
        bodyLines.append(contentsOf: CaptureRelationHeldPresentation.lines(for: capture))
        notificationBody = bodyLines.joined(separator: "\n")

        let resolvedMarks = CaptureTaskMark.resolveForDisplay(capture.marks, at: now)
        marks = resolvedMarks
        let spokenTransition = CaptureTaskMark.spoken(
            ensureNext
                ? "\(statusPhrase) \(taskPreviewText)"
                : "\(previousStatusMarker) to \(statusMarker) \(taskPreviewText)",
            marks: resolvedMarks,
            legacyTodo: nil
        )
        var previewParts = [
            routeDestinationLabel,
            spokenTransition,
        ]
        if let dayFileDestinationLabel {
            previewParts.append(dayFileDestinationLabel)
        }
        if let relocationText {
            previewParts.append(relocationText)
        }
        if let addedLinkText {
            previewParts.append("adds \(addedLinkText)")
        }
        if let removedLinksText {
            previewParts.append(removedLinksText)
        }
        if let taskThemeLine {
            previewParts.append(taskThemeLine)
        }
        if let typeRelocationLine {
            previewParts.append(typeRelocationLine)
        }
        previewParts.append(contentsOf: chips)
        previewAccessibilitySummary = previewParts.joined(separator: ", ")
    }

    /// The status name for a `"stays <status>"` caption. Bob reports the
    /// name as `"Unknown"` when the vault carries no status settings, so
    /// that (and a missing name) falls back to the symbol — the lane the
    /// row actually keeps — mirroring `print_human_link_toggle_summary`'s
    /// fallback in `src/native/capture/output.rs`.
    // Shared with `CapturePomodoroClosePresentation` and
    // `CapturePomodoroStartPresentation`, which caption dropped rows.
    static func staysStatusName(symbol: String?, name: String?) -> String {
        if let name, !name.isEmpty, name != "Unknown" {
            return name
        }
        switch symbol {
        case "/": return "In Progress"
        case "*": return "Next"
        case "?": return "Blocked"
        default: return "Ready"
        }
    }

    // Shared with `CapturePomodoroLinkPresentation`, which reports the same
    // pre/post-image link endpoints for a `pomodoro_link` capture.
    static func endpointLabel(_ endpoint: PomodoroLinkEndpoint?) -> String? {
        guard let endpoint else {
            return nil
        }
        if let name = endpoint.name, !name.isEmpty {
            return name
        }
        if let range = endpoint.timeRange, !range.isEmpty {
            return range
        }
        return "line \(endpoint.line)"
    }

    // Shared with `CapturePomodoroLinkPresentation` so both surfaces bracket
    // task status symbols the same way.
    static func marker(for symbol: String?) -> String {
        guard let symbol, !symbol.isEmpty else {
            return "[?]"
        }
        return "[\(symbol)]"
    }

    private static func removedLinksSummary(count: Int, qualifier: String) -> String {
        let plural = count == 1 ? "" : "s"
        return "removed \(count) \(qualifier)Pomodoro task link\(plural)"
    }

    /// Bob reports `day_file` as an absolute path (it has no `relative_day_file`
    /// counterpart the way the route note has `relative_target`). Derive a
    /// display-friendly relative path the same way `target`/`relative_target` already
    /// relate: by stripping the bob-directory prefix they share. Falls back to the
    /// absolute path if `target` doesn't end with `relativeTarget` (should not happen
    /// for a real Bob response, but a display helper must not crash on it).
    // Shared with `CapturePomodoroLinkPresentation`, which names the same daily
    // note destination for a `pomodoro_link` capture.
    static func relativeDayFileLabel(
        dayFile: String,
        target: String,
        relativeTarget: String
    ) -> String {
        guard !relativeTarget.isEmpty, target.hasSuffix(relativeTarget) else {
            return dayFile
        }
        let bobDirPrefix = String(target.dropLast(relativeTarget.count))
        guard !bobDirPrefix.isEmpty, dayFile.hasPrefix(bobDirPrefix) else {
            return dayFile
        }
        return String(dayFile.dropFirst(bobDirPrefix.count))
    }

    // Shared with `CapturePomodoroLinkPresentation`: Bob's post-image `task_line`
    // is the same full Markdown task line for both kinds.
    static func taskPreviewText(from taskLine: String, blockID: String?) -> String {
        let body = taskBody(from: taskLine)
        let withoutBlockID = removeTrailingBlockID(from: body, blockID: blockID)
        let withoutInlineFields = removeInlineFields(from: withoutBlockID)
        let normalized = normalizeWhitespace(withoutInlineFields)
        return normalized.isEmpty ? taskLine : normalized
    }

    private static func taskBody(from taskLine: String) -> String {
        let trimmed = taskLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let checkboxStart = checkboxStart(in: trimmed),
              let close = trimmed[checkboxStart...].firstIndex(of: "]")
        else {
            return trimmed
        }
        var bodyStart = trimmed.index(after: close)
        while bodyStart < trimmed.endIndex, trimmed[bodyStart].isWhitespace {
            bodyStart = trimmed.index(after: bodyStart)
        }
        return String(trimmed[bodyStart...])
    }

    private static func checkboxStart(in trimmed: String) -> String.Index? {
        guard trimmed.count >= 3 else {
            return nil
        }

        let first = trimmed[trimmed.startIndex]
        let second = trimmed.index(after: trimmed.startIndex)
        if (first == "-" || first == "*" || first == "+"),
           trimmed[second] == " "
        {
            let checkbox = trimmed.index(after: second)
            return trimmed[checkbox] == "[" ? checkbox : nil
        }

        var cursor = trimmed.startIndex
        while cursor < trimmed.endIndex, trimmed[cursor].isNumber {
            cursor = trimmed.index(after: cursor)
        }
        guard cursor > trimmed.startIndex,
              cursor < trimmed.endIndex,
              trimmed[cursor] == "." || trimmed[cursor] == ")"
        else {
            return nil
        }

        cursor = trimmed.index(after: cursor)
        var sawSpace = false
        while cursor < trimmed.endIndex, trimmed[cursor].isWhitespace {
            sawSpace = true
            cursor = trimmed.index(after: cursor)
        }
        guard sawSpace, cursor < trimmed.endIndex, trimmed[cursor] == "[" else {
            return nil
        }
        return cursor
    }

    private static func removeTrailingBlockID(from body: String, blockID: String?) -> String {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let blockID, !blockID.isEmpty else {
            return trimmed
        }
        let suffix = "^\(blockID)"
        guard trimmed.hasSuffix(suffix) else {
            return trimmed
        }
        return String(trimmed.dropLast(suffix.count))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func removeInlineFields(from text: String) -> String {
        var output = ""
        var cursor = text.startIndex
        while cursor < text.endIndex {
            if text[cursor] == "[",
               let close = text[cursor...].firstIndex(of: "]"),
               isInlineField(text[cursor...close])
            {
                output.append(" ")
                cursor = text.index(after: close)
            } else {
                output.append(text[cursor])
                cursor = text.index(after: cursor)
            }
        }
        return output
    }

    private static func isInlineField(_ candidate: Substring) -> Bool {
        guard candidate.first == "[", candidate.last == "]" else {
            return false
        }
        let inner = candidate.dropFirst().dropLast()
        guard let separator = inner.range(of: "::") else {
            return false
        }
        let key = inner[..<separator.lowerBound]
        guard let first = key.first, isInlineFieldKeyCharacter(first, isFirst: true) else {
            return false
        }
        return key.dropFirst().allSatisfy {
            isInlineFieldKeyCharacter($0, isFirst: false)
        }
    }

    private static func isInlineFieldKeyCharacter(_ character: Character, isFirst: Bool) -> Bool {
        guard character.unicodeScalars.count == 1,
              let scalar = character.unicodeScalars.first
        else {
            return false
        }
        let value = scalar.value
        let isAsciiLetter = (65 ... 90).contains(value) || (97 ... 122).contains(value)
        guard !isFirst else {
            return isAsciiLetter
        }
        return isAsciiLetter
            || (48 ... 57).contains(value)
            || value == 45
            || value == 95
    }

    private static func normalizeWhitespace(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
