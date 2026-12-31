import Foundation

/// Pure presentation model for a whole-item `!note:block-id` completion
/// (`kind == "task_complete"` with a `task_complete` object), built once from
/// `CaptureCommandSuccess` so the SwiftUI/AppKit layer never branches on
/// completion-specific JSON fields or spells a completion string literal
/// itself. Works equally for a dry-run live preview and a committed capture —
/// `isDryRun` is the only thing that changes the tense of `headline`,
/// `ledgerText`, and `statusText`; every other field describes the same
/// before/after transition.
///
/// Wording mirrors `print_human_task_complete_success` in
/// `src/native/capture/output.rs` so the panel's preview and the CLI's
/// `--dry-run` output describe the same change the same way.
public struct CaptureTaskCompletePresentation: Equatable, Sendable {
    /// One embedded subtask the completion closed.
    public struct SubtaskRow: Equatable, Sendable {
        /// `"[/] → [x]  Write the regression test"`.
        public let transitionText: String
        /// `"sase.md ^write-test"`.
        public let locatorText: String
        /// Pre-complete resolved drawable task-title marks in draw order.
        public let marks: [CaptureTaskMark]

        public init(
            transitionText: String,
            locatorText: String,
            marks: [CaptureTaskMark] = []
        ) {
            self.transitionText = transitionText
            self.locatorText = locatorText
            self.marks = marks
        }
    }

    /// One descendant the completion left open.
    public struct LeftOpenRow: Equatable, Sendable {
        /// `"left Blocked [?] Ask infra"`.
        public let displayText: String
        /// `"sase.md ^ask-infra"`.
        public let locatorText: String
        /// Pre-complete resolved drawable task-title marks in draw order.
        public let marks: [CaptureTaskMark]

        public init(
            displayText: String,
            locatorText: String,
            marks: [CaptureTaskMark] = []
        ) {
            self.displayText = displayText
            self.locatorText = locatorText
            self.marks = marks
        }
    }

    /// One dependent the completion unblocked: linked (with a
    /// destination capsule and an optional minted-ID caption) or recovered
    /// (with a reason caption). Shared with the close card's Unblocked
    /// section so both cards word the same JSON the same way.
    public typealias UnblockedRow = SuccessorUnblockedRow
    /// One open dependent the completion left blocked.
    public typealias StillBlockedRow = SuccessorStillBlockedRow

    /// Took's batch-selected preview for this completion, or the actual
    /// receipt returned after a successful write.
    public struct TookSummary: Equatable, Sendable {
        public let text: String
        public let accessibilityText: String
        public let ribbonInput: CaptureTookRibbonInput?

        public init(
            text: String,
            accessibilityText: String,
            ribbonInput: CaptureTookRibbonInput? = nil
        ) {
            self.text = text
            self.accessibilityText = accessibilityText
            self.ribbonInput = ribbonInput
        }
    }

    public let isDryRun: Bool
    public let isAlreadyDone: Bool
    /// `"Complete"`, `"Would complete"`, or `"Already done"`.
    public let headline: String
    /// `"sase.md · ^fix-flaky"`.
    public let destinationLabel: String
    /// `"[*] → [x]  Fix flaky gkeep test"`, or `"[x]  Fix flaky gkeep test"`
    /// when already done.
    public let transitionText: String
    /// Task body without checkbox, inline fields, or trailing block ID.
    public let previewText: String
    /// Pre-complete resolved drawable task-title marks for the root task.
    public let marks: [CaptureTaskMark]
    public let tookSummary: TookSummary?
    public let subtaskRows: [SubtaskRow]
    public let leftOpenRows: [LeftOpenRow]
    /// Tense-aware ledger sentence, or nil when the ledger was untouched
    /// (or the task was already done).
    public let ledgerText: String?
    public let unblockedRows: [UnblockedRow]
    public let stillBlockedRows: [StillBlockedRow]
    public let chips: [String]
    /// Always `"Complete"`: it names what pressing Return will do next,
    /// not what a preview already computed.
    public let primaryActionTitle: String
    public let statusText: String
    public let notificationTitle: String
    public let notificationBody: String
    public let previewAccessibilitySummary: String

    public init?(
        capture: CaptureCommandSuccess,
        tookBinding: CaptureTookOfferBinding? = nil,
        itemIndex: Int? = nil,
        now: Date? = nil
    ) {
        guard normalizedKind(capture.kind) == "task_complete",
              let summary = capture.taskComplete
        else {
            return nil
        }

        isDryRun = capture.dryRun
        isAlreadyDone = summary.action == "already_done"

        let routeLabel = capture.routeLabel.isEmpty ? capture.relativeTarget : capture.routeLabel
        let blockID = capture.blockID ?? (summary.blockID.isEmpty ? nil : summary.blockID)
        if let blockID {
            destinationLabel = "\(routeLabel) · ^\(blockID)"
        } else {
            destinationLabel = routeLabel
        }

        // Bob's clean task text when present; fall back to the local
        // task-line parse so older bob still previews.
        let fallbackPreview = CaptureTogglePresentation.taskPreviewText(
            from: capture.taskLine,
            blockID: capture.blockID ?? (summary.blockID.isEmpty ? nil : summary.blockID)
        )
        previewText = summary.text.isEmpty ? fallbackPreview : summary.text
        let previousMarker = CaptureTogglePresentation.marker(for: capture.previousStatusSymbol)
        let currentMarker = CaptureTogglePresentation.marker(for: capture.statusSymbol)
        if isAlreadyDone {
            transitionText = "\(currentMarker)  \(previewText)"
        } else {
            transitionText = "\(previousMarker) → \(currentMarker)  \(previewText)"
        }
        let resolvedMarks = CaptureTaskMark.resolveForDisplay(summary.marks, at: now)
        marks = resolvedMarks
        tookSummary = Self.tookSummary(
            capture: capture, binding: tookBinding, itemIndex: itemIndex)

        subtaskRows = summary.subtasks.map { subtask in
            let from = CaptureTogglePresentation.marker(for: subtask.previousStatusSymbol)
            let to = CaptureTogglePresentation.marker(for: subtask.statusSymbol)
            let locator = Self.locator(notePath: subtask.notePath, blockID: subtask.blockID)
            let rowMarks = CaptureTaskMark.resolveForDisplay(subtask.marks, at: now)
            if subtask.text.isEmpty {
                return SubtaskRow(
                    transitionText: "\(from) → \(to)",
                    locatorText: locator,
                    marks: rowMarks
                )
            }
            return SubtaskRow(
                transitionText: "\(from) → \(to)  \(subtask.text)",
                locatorText: locator,
                marks: rowMarks
            )
        }

        leftOpenRows = summary.subtasksLeftOpen.map { left in
            let marker = CaptureTogglePresentation.marker(for: left.statusSymbol)
            let locator = Self.locator(notePath: left.notePath, blockID: left.blockID)
            let rowMarks = CaptureTaskMark.resolveForDisplay(left.marks, at: now)
            if left.text.isEmpty {
                return LeftOpenRow(
                    displayText: "left \(left.statusName) \(marker)",
                    locatorText: locator,
                    marks: rowMarks
                )
            }
            return LeftOpenRow(
                displayText: "left \(left.statusName) \(marker) \(left.text)",
                locatorText: locator,
                marks: rowMarks
            )
        }

        unblockedRows = SuccessorRows.unblockedRows(
            from: summary.unblocked,
            transition: { item in
                let from = CaptureTogglePresentation.marker(for: item.previousStatusSymbol)
                let to = CaptureTogglePresentation.marker(for: item.statusSymbol)
                if item.text.isEmpty {
                    return "\(from) → \(to)"
                }
                return "\(from) → \(to)  \(item.text)"
            },
            locator: { item in
                Self.locator(notePath: item.notePath, blockID: item.blockID)
            },
            now: now
        )
        stillBlockedRows = SuccessorRows.stillBlockedRows(
            from: summary.stillBlocked,
            locator: { item in
                Self.locator(notePath: item.notePath, blockID: item.blockID)
            },
            now: now
        )

        if isAlreadyDone || tookSummary != nil {
            ledgerText = nil
        } else if let ledger = summary.ledger {
            ledgerText = Self.ledgerText(ledger: ledger, isDryRun: capture.dryRun)
        } else {
            ledgerText = nil
        }

        chips = []

        primaryActionTitle = "Complete"

        if isAlreadyDone {
            headline = "Already done"
        } else if capture.dryRun {
            headline = "Would complete"
        } else {
            headline = "Complete"
        }

        let fromName = capture.previousStatusName ?? "Unknown"
        let toName = capture.statusName ?? "Unknown"
        let completionStatus = isAlreadyDone
            ? "Already done — nothing to change"
            : "\(headline) → \(destinationLabel) (\(fromName) → \(toName))"
        statusText = tookSummary.map { "\(completionStatus) · \($0.text)" } ?? completionStatus

        let taskName = previewText.isEmpty ? (blockID.map { "^\($0)" } ?? routeLabel) : previewText
        if isAlreadyDone {
            notificationTitle = "Already done: \(taskName)"
        } else {
            notificationTitle = "Completed: \(taskName)"
        }
        let notePath = summary.notePath.isEmpty ? routeLabel : summary.notePath
        var body = notePath
        // One extra notification line when anything was linked or the
        // breaker fired; with only recovered rows the body keeps today's
        // `· unblocked A, B` form. Uses aggregates so nested relation
        // completes count once alongside the whole-item rows.
        if let line = SuccessorRows.notificationLine(
            unblocked: capture.allUnblockedRows,
            keepMoving: capture.allKeepMovingRows,
            relation: capture.allRelationSuccessors
        ) {
            body += "\n\(line)"
        } else {
            let unblockedNames = summary.unblocked.map(\.text).filter { !$0.isEmpty }
            if !unblockedNames.isEmpty {
                body += " · unblocked \(unblockedNames.joined(separator: ", "))"
            }
        }
        for heldLine in CaptureRelationHeldPresentation.lines(for: capture) {
            body += "\n\(heldLine)"
        }
        if isAlreadyDone {
            body += " · nothing to change"
        }
        if let tookSummary {
            body += "\n\(tookSummary.text)"
        }
        notificationBody = body

        var parts = [
            "\(headline): \(destinationLabel)",
            CaptureTaskMark.spoken(transitionText, marks: resolvedMarks, legacyTodo: nil),
        ]
        if let tookSummary {
            parts.append(tookSummary.accessibilityText)
        }
        for row in subtaskRows {
            parts.append(
                CaptureTaskMark.spoken(
                    "closes \(row.transitionText) \(row.locatorText)",
                    marks: row.marks,
                    legacyTodo: nil
                )
            )
        }
        for row in leftOpenRows {
            parts.append(
                CaptureTaskMark.spoken(
                    "\(row.displayText) \(row.locatorText)",
                    marks: row.marks,
                    legacyTodo: nil
                )
            )
        }
        if let ledgerText {
            parts.append(ledgerText)
        }
        for row in unblockedRows {
            var detail = "unblocks \(row.transitionText) \(row.locatorText)"
            if let destination = row.destinationText {
                detail += " \(destination)"
            }
            if let caption = row.captionText {
                detail += " · \(caption)"
            }
            parts.append(
                CaptureTaskMark.spoken(detail, marks: row.marks, legacyTodo: nil)
            )
        }
        for row in stillBlockedRows {
            parts.append(
                CaptureTaskMark.spoken(
                    "still blocked \(row.text) \(row.locatorText) · \(row.captionText)",
                    marks: row.marks,
                    legacyTodo: nil
                )
            )
        }
        previewAccessibilitySummary = parts.joined(separator: ", ")
    }

    private static func tookSummary(
        capture: CaptureCommandSuccess,
        binding: CaptureTookOfferBinding?,
        itemIndex: Int?
    ) -> TookSummary? {
        if let receipt = capture.took {
            if receipt.outcome == "recorded", let row = receipt.row {
                let clock = row.clock == "off" ? "Off-clock" : "Worked"
                let window = CaptureTookHHMM.spokenWindow(row.window)
                let text = "Recorded \(clock) · \(row.minutes)m · \(window)"
                return TookSummary(
                    text: text,
                    accessibilityText: text,
                    ribbonInput: CaptureTookRibbonInput(
                        window: row.window, clock: row.clock, hue: capture.pastRecord?.hue)
                )
            }
            if receipt.outcome == "skipped" {
                let text = "No Pomodoro recorded"
                return TookSummary(text: text, accessibilityText: text)
            }
            return nil
        }

        if capture.dryRun,
            let binding,
            let itemIndex,
            binding.itemIndex == itemIndex
        {
            let name = binding.offer.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let typeName = name.isEmpty ? (binding.offer.hue?.name ?? "Pomodoro") : name
            let selection = CaptureTookSelectionState(offer: binding.offer)
            let text = "Asks how long it took · \(typeName) planned"
            let ribbon =
                CaptureTookRibbonLayout.plan(input: selection.ribbonInput, width: 240) != nil
                ? selection.ribbonInput : nil
            if let option = selection.currentOption,
                CaptureTookSelectionState.canSubmit(option),
                let window = option.window
            {
                return TookSummary(
                    text: text,
                    accessibilityText: "\(text), \(option.minutes) minutes, "
                        + CaptureTookHHMM.spokenWindow(window),
                    ribbonInput: ribbon
                )
            }
            return TookSummary(
                text: text,
                accessibilityText: text,
                ribbonInput: ribbon
            )
        }

        return nil
    }

    /// Human locator for a row: the note path plus ` ^block-id`, or just
    /// the note path when the row has no block ID.
    private static func locator(notePath: String, blockID: String) -> String {
        if blockID.isEmpty {
            return notePath
        }
        return "\(notePath) ^\(blockID)"
    }

    /// Ledger entry label mirroring Bob's human line: the short entry name,
    /// or `line N` when the entry has no name.
    private static func entryLabel(name: String, line: Int) -> String {
        if name.isEmpty {
            return "line \(line)"
        }
        return name
    }

    private static func ledgerText(ledger: TaskCompleteLedger, isDryRun: Bool) -> String? {
        // New Bob always sends both arrays (possibly empty) whenever ledger
        // is present; older Bob omits them, so keep the count-based wording
        // as the fallback.
        if let struckIn = ledger.struckIn, let dropped = ledger.dropped {
            var parts: [String] = []
            for struck in struckIn {
                let label = entryLabel(name: struck.name, line: struck.line)
                let completed = struck.status == "completed" ? " (completed)" : ""
                if isDryRun {
                    parts.append("Strikes its Task Link in \(label)\(completed)")
                } else {
                    parts.append("Struck its Task Link in \(label)\(completed)")
                }
            }
            for item in ledger.moved {
                let from = entryLabel(name: item.from.name, line: item.from.line)
                let to = entryLabel(name: item.to.name, line: item.to.line)
                if isDryRun {
                    parts.append("Moves its Task Link \(from) → \(to), struck")
                } else {
                    parts.append("Moved its Task Link \(from) → \(to), struck")
                }
            }
            for item in dropped {
                let from = entryLabel(name: item.from.name, line: item.from.line)
                let to = entryLabel(name: item.to.name, line: item.to.line)
                if isDryRun {
                    parts.append("Task Link already in \(to); drops the \(from) copy")
                } else {
                    parts.append("Task Link already in \(to); dropped the \(from) copy")
                }
            }
            for removed in ledger.removedPlaceholders {
                if isDryRun {
                    parts.append("removes empty \(removed.name)")
                } else {
                    parts.append("removed empty \(removed.name)")
                }
            }
            guard !parts.isEmpty else {
                return nil
            }
            return parts.joined(separator: " · ")
        }
        var parts: [String] = []
        if !ledger.moved.isEmpty {
            let moves = ledger.moved.map {
                "\(entryLabel(name: $0.from.name, line: $0.from.line)) → \(entryLabel(name: $0.to.name, line: $0.to.line))"
            }
            .joined(separator: ", ")
            let verb = isDryRun ? "Moves" : "Moved"
            parts.append("\(verb) its Task Link \(moves), struck")
        } else if ledger.struck > 0, ledger.deduplicated == 0 {
            parts.append(isDryRun ? "Strikes its Task Link" : "Struck its Task Link")
        }
        if ledger.deduplicated > 0 {
            let noun = ledger.deduplicated == 1 ? "duplicate" : "duplicates"
            parts.append("dropped \(ledger.deduplicated) \(noun) already linked at the destination")
        }
        if !ledger.removedPlaceholders.isEmpty {
            let verb = isDryRun ? "removes" : "removed"
            let names = ledger.removedPlaceholders.map(\.name).joined(separator: ", ")
            parts.append("\(verb) empty \(names)")
        }
        guard !parts.isEmpty else {
            return nil
        }
        return parts.joined(separator: " · ")
    }
}

private func normalizedKind(_ value: String) -> String {
    value
        .lowercased()
        .replacingOccurrences(of: "-", with: "_")
        .replacingOccurrences(of: " ", with: "_")
}
