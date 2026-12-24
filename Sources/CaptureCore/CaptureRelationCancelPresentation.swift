import Foundation

/// The one-off warning slot's cancel-label contents. Bob authors `text`;
/// Swift only chooses the ⊘ tint versus muted from the verdict or hint.
public struct CaptureRelationCancelSlot: Equatable, Sendable {
    public enum Style: Equatable, Sendable {
        /// Verdict `cancels`: ⊘ tint, never strikethrough.
        case cancels
        /// A refused cancel row, `already_closed`, or an inverse hint: muted.
        case muted
    }

    public let text: String
    public let style: Style

    public init(text: String, style: Style) {
        self.text = text
        self.style = style
    }
}

/// One preview warning that is not a duplicate of a `relation_cancels[]`
/// or `relation_completes[]` row. Hide warnings stay amber; leftover cancel
/// warnings use the ⊘ tint and leftover complete warnings the ✓ tint.
public struct CapturePreviewWarningRow: Equatable, Sendable {
    public enum Style: Equatable, Sendable {
        case amber
        case cancelled
        case completed
    }

    public let text: String
    public let style: Style
    public let accessibilityLabel: String

    public init(text: String, style: Style, accessibilityLabel: String? = nil) {
        self.text = text
        self.style = style
        self.accessibilityLabel = accessibilityLabel ?? text
    }

    /// Unknown structured warnings (for example `attachment_large`) and leftover
    /// text warnings, rendered with Bob's authored `message`. Dedicated
    /// surfaces already cover theme-not-configured, unresolved block links,
    /// undescribed relation labels, relation hide, leftover cancel, and
    /// leftover complete.
    public static func leftoverRows(
        for capture: CaptureCommandSuccess
    ) -> [CapturePreviewWarningRow] {
        capture.warnings.compactMap { warning in
            if warning.isThemeNotConfigured || warning.isUnresolvedBlockLink
                || warning.isRelationHideWarning
                || warning.isRelationCancelledSource || warning.isRelationCompletedSource
                || warning.undescribedRelationLabel != nil
            {
                return nil
            }
            return CapturePreviewWarningRow(
                text: warning.message,
                style: .amber,
                accessibilityLabel: "Warning: \(warning.message)"
            )
        }
    }

    /// Bob's `unresolved_block_link` warnings for a whole draft, once per
    /// message, for the rows above the item stack. Bob sends them on the
    /// batch and leaves them off its `captures[]`; a lone item is its own
    /// batch.
    public static func unresolvedBlockLinkRows(
        for draft: CaptureCommandSuccess
    ) -> [CapturePreviewWarningRow] {
        var seen: Set<String> = []
        return (draft.warnings + draft.captures.flatMap(\.warnings))
            .filter { $0.isUnresolvedBlockLink && seen.insert($0.message).inserted }
            .map {
                CapturePreviewWarningRow(
                    text: $0.message,
                    style: .amber,
                    accessibilityLabel: "Warning: \($0.message)"
                )
            }
    }
}

/// Thin-client helpers for Bob's cancel-label flags and strings. Swift
/// never computes a verdict: it only decides whether to show Bob's
/// `cancels_source` capsule, dim the source, and pick the slot style.
public enum CaptureRelationCancelPresentation {
    /// True when this row's key is a configured cancel label.
    public static func cancelsSource(_ candidate: CaptureCompletionCandidate) -> Bool {
        candidate.cancelsSource
    }

    /// Dim the live-sentence source only when the selected or typed label
    /// cancels and Bob's verdict is `cancels`.
    public static func dimsSource(
        candidate: CaptureCompletionCandidate?,
        cancel: CaptureCompletionRelationCancel?
    ) -> Bool {
        guard let candidate, candidate.cancelsSource, let cancel else {
            return false
        }
        return cancel.verdict == "cancels"
    }

    /// Bob's `relation_cancel.message` when the active cancel label would
    /// cancel or is refused, else the muted inverse `hint`.
    public static func slot(
        candidate: CaptureCompletionCandidate?,
        cancel: CaptureCompletionRelationCancel?
    ) -> CaptureRelationCancelSlot? {
        guard let cancel else {
            return nil
        }
        guard
            let slot = CaptureRelationCloseEffect.slot(
                effect: .cancel,
                appliesToSource: candidate?.cancelsSource == true,
                verdict: cancel.verdict,
                message: cancel.message,
                hint: cancel.hint
            )
        else {
            return nil
        }
        return CaptureRelationCancelSlot(
            text: slot.text,
            style: slot.style == .cancel ? .cancels : .muted
        )
    }

    /// VoiceOver for a dimmed source: "Cancels Sell stocks!".
    public static func sourceAccessibilityLabel(
        sourceText: String,
        dimsSource: Bool
    ) -> String {
        let trimmed = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard dimsSource, !trimmed.isEmpty else {
            return trimmed
        }
        return "Cancels \(trimmed)"
    }

    /// Hide and leftover cancel warnings for the preview stack. Skip
    /// `relation_cancelled_source` when `relation_cancels[]` already shows
    /// Bob's message, so the ⊘ row is never an orange duplicate.
    public static func previewWarningRows(
        for capture: CaptureCommandSuccess
    ) -> [CapturePreviewWarningRow] {
        let skipCancelledSource = !capture.relationCancels.isEmpty
        return capture.warnings.compactMap { warning in
            if warning.isThemeNotConfigured {
                return nil
            }
            if warning.isRelationCancelledSource {
                if skipCancelledSource {
                    return nil
                }
                return CapturePreviewWarningRow(
                    text: warning.message,
                    style: .cancelled,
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
            return nil
        }
    }

    /// Start-card warnings: every non-theme warning, with cancel-source
    /// skipped when cancel rows already show Bob's message, restyled by
    /// code otherwise.
    public static func startCardWarningRows(
        for capture: CaptureCommandSuccess
    ) -> [CapturePreviewWarningRow] {
        let skipCancelledSource = !capture.relationCancels.isEmpty
        return capture.warnings.compactMap { warning in
            if warning.isThemeNotConfigured {
                return nil
            }
            if warning.isRelationCancelledSource {
                if skipCancelledSource {
                    return nil
                }
                return CapturePreviewWarningRow(
                    text: warning.message,
                    style: .cancelled,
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
            return CapturePreviewWarningRow(
                text: warning.message,
                style: .amber,
                accessibilityLabel: "Warning: \(warning.message)"
            )
        }
    }

    public static func cancelCount(in captures: [CaptureCommandSuccess]) -> Int {
        captures.flatMap(\.normalizedCaptures).reduce(0) { $0 + $1.relationCancels.count }
    }

    public static func submitHint(cancelCount: Int, movedCount: Int = 0) -> String? {
        guard cancelCount > 0 else {
            return nil
        }
        let noun = cancelCount == 1 ? "task" : "tasks"
        return withMovedSuffix("Capture & cancel \(cancelCount) \(noun)", movedCount: movedCount)
    }

    /// Count of Bob-authored `dependents.moved[]` rows across cancel and complete.
    public static func movedDependentCount(in captures: [CaptureCommandSuccess]) -> Int {
        captures.flatMap(\.normalizedCaptures).reduce(0) { total, capture in
            let fromCancels = capture.relationCancels.reduce(0) {
                $0 + ($1.dependents?.moved.count ?? 0)
            }
            let fromCompletes = capture.relationCompletes.reduce(0) {
                $0 + ($1.dependents?.moved.count ?? 0)
            }
            return total + fromCancels + fromCompletes
        }
    }

    /// MD-P37/P38 suffix: `· move {k} dependent(s)` when moved rows exist.
    public static func movedDependentsSuffix(movedCount: Int) -> String? {
        guard movedCount > 0 else {
            return nil
        }
        let noun = movedCount == 1 ? "dependent" : "dependents"
        return "· move \(movedCount) \(noun)"
    }

    static func withMovedSuffix(_ hint: String, movedCount: Int) -> String {
        guard let suffix = movedDependentsSuffix(movedCount: movedCount) else {
            return hint
        }
        return "\(hint) \(suffix)"
    }
}
