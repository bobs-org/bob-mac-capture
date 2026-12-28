import Foundation
import os

// Metadata-only instrumentation: signpost names and durations, never captured text.
// `CaptureCore` may only import Foundation, so this lives here rather than alongside
// `BobProcessClient` even though most intervals wrap its calls.
enum CaptureSignpost {
    private static let signposter = OSSignposter(
        subsystem: "org.bobs.bob-mac-capture",
        category: "capture"
    )

    // Wraps `OSSignpostIntervalState` so synchronous call sites (AppKit delegate methods,
    // window lifecycle) don't need their own `import os` just to hold the begin/end token.
    struct IntervalToken {
        fileprivate let name: StaticString
        fileprivate let state: OSSignpostIntervalState
    }

    static func event(_ name: StaticString) {
        signposter.emitEvent(name)
    }

    /// Highlights ⌘S skipped a scan. Reason is `outside` or `unknown`.
    static func refsSaveScanSkipped(reason: String) {
        signposter.emitEvent(
            "refs-save-scan-skipped",
            "reason=\(reason, privacy: .public)"
        )
    }

    /// Typed key to applied unique-prefix expansion, metadata only.
    static func typeExpansionApplied(latency: TimeInterval) {
        signposter.emitEvent(
            "capture-type-expansion",
            "latency=\(latency, format: .fixed(precision: 3))"
        )
    }

    static func typeAheadHoldEnded(duration: TimeInterval, keyCount: Int) {
        signposter.emitEvent(
            "capture-type-ahead-hold",
            "duration=\(duration, format: .fixed(precision: 3)) keys=\(keyCount)"
        )
    }

    /// Metadata-only snooze event: wake ID, hold or drop reason, task
    /// count, and channel. Never task titles. Empty strings and 0 fill
    /// unused fields so `log show --signpost` always has the same keys.
    static func snooze(
        _ name: StaticString,
        wakeID: String? = nil,
        reason: String? = nil,
        count: Int? = nil,
        channel: String? = nil
    ) {
        let wake = wakeID ?? ""
        let why = reason ?? ""
        let n = count ?? 0
        let ch = channel ?? ""
        signposter.emitEvent(
            name,
            "wake_id=\(wake, privacy: .public) reason=\(why, privacy: .public) count=\(n) channel=\(ch, privacy: .public)"
        )
    }

    /// Each interval has an ID of its own: an async one can end on another thread, beside
    /// others of the same name.
    static func begin(_ name: StaticString) -> IntervalToken {
        IntervalToken(
            name: name,
            state: signposter.beginInterval(name, id: signposter.makeSignpostID()))
    }

    static func end(_ token: IntervalToken) {
        signposter.endInterval(token.name, token.state)
    }

    static func measure<T>(_ name: StaticString, operation: () async throws -> T) async rethrows
        -> T
    {
        let token = begin(name)
        defer { end(token) }
        return try await operation()
    }

    // Idle-agenda intervals and events (plan §10). Metadata only:
    // refresh reasons, counts, and durations, never titles or paths.
    static let agendaRefresh: StaticString = "agenda-refresh"
    static let agendaMeasure: StaticString = "agenda-measure"
    static let agendaPlan: StaticString = "agenda-plan"
    static let agendaUnchanged: StaticString = "agenda-unchanged"
    static let agendaPublished: StaticString = "agenda-published"
    static let agendaHoldReleased: StaticString = "agenda-hold-released"
    static let capturePrepare: StaticString = "capture-prepare"
    static let captureDismiss: StaticString = "capture-dismiss"
    static let templatesRefresh: StaticString = "templates-refresh"
    static let taskTemplatesRefresh: StaticString = "task-templates-refresh"
    static let related: StaticString = "capture-related"
    static let relatedUnsupported: StaticString = "capture-related-unsupported"
    static let relatedFailed: StaticString = "capture-related-failed"
    static let relatedPublish: StaticString = "capture-related-publish"
    static let relatedEmpty: StaticString = "capture-related-empty"

    // Spelling marks (intervals, durations only, never a word).
    static let spellingWords: StaticString = "spelling-words"
    static let spellingCheck: StaticString = "spelling-check"
    static let spellingPaint: StaticString = "spelling-paint"

    // Snooze wake-notice lifecycle (metadata only: IDs, counts, reasons,
    // never task text). Receipt read, hold/return, verification, presentation,
    // action, and withdrawal each emit one bounded event. Record posts use
    // `snooze-record` so one presentation is one `snooze-present`.
    static let snoozeReceiptRead: StaticString = "snooze-receipt-read"
    static let snoozeHold: StaticString = "snooze-hold"
    static let snoozeReturn: StaticString = "snooze-return"
    static let snoozeVerify: StaticString = "snooze-verify"
    static let snoozePresent: StaticString = "snooze-present"
    static let snoozeRecord: StaticString = "snooze-record"
    static let snoozeAction: StaticString = "snooze-action"
    static let snoozeWithdraw: StaticString = "snooze-withdraw"

    // Snooze HUD wake-path stages (intervals, metadata only: no task text).
    // The panel is on screen before the chime and announcement run.
    static let snoozeHudBuild: StaticString = "snooze-hud-build"
    static let snoozeHudLayout: StaticString = "snooze-hud-layout"
    static let snoozeHudOrder: StaticString = "snooze-hud-order"
    static let snoozeHudChime: StaticString = "snooze-hud-chime"
    static let snoozeHudAnnounce: StaticString = "snooze-hud-announce"
    static let snoozeHudSave: StaticString = "snooze-hud-save"

    // Keystroke-lane spans (intervals and generation-tagged events; metadata
    // only: contexts, kinds, generations, never captured text). The report
    // script `Scripts/capture-perf-report` pairs interval begin/end rows and
    // matches each generation's `keystroke` event to its first
    // `keystroke-painted` event and its `preview-settled` event; see
    // `docs/diagnostics.md` §Signposts.
    static let completionRefetch: StaticString = "completion-refetch"
    static let applyParseUI: StaticString = "apply-parse-ui"
    static let saseLspStart: StaticString = "sase-lsp-start"
    static let saseLspTokens: StaticString = "sase-lsp-tokens"
    static let saseLspPaint: StaticString = "sase-lsp-paint"
    static let saseLspCompletion: StaticString = "sase-lsp-completion"
    static let pickerIndex: StaticString = "picker-index"
    static let completionPrepare: StaticString = "completion-prepare"
    static let postSubmitFirstParse: StaticString = "post-submit-first-parse"
    static let keystroke: StaticString = "keystroke"
    static let keystrokePainted: StaticString = "keystroke-painted"
    static let previewSettled: StaticString = "preview-settled"

    // Snippet intervals (metadata only: durations, never trigger names, bodies,
    // or captured text). `Scripts/capture-perf-report` pairs begin/end rows;
    // see `docs/diagnostics.md` §Signposts.
    static let snippetTab: StaticString = "snippet-tab"
    static let snippetPaint: StaticString = "snippet-paint"
    static let snippetPickerOpen: StaticString = "snippet-picker-open"
    static let snippetCatalogRefresh: StaticString = "snippet-catalog-refresh"
    static let snippetCardOpen: StaticString = "snippet-card-open"
    static let snippetCardCheck: StaticString = "snippet-card-check"
    static let snippetCardSave: StaticString = "snippet-card-save"
    static let snippetPublish: StaticString = "snippet-publish"

    /// Tags one `completion` (or `completion-refetch`) run with the context
    /// bob reported and the lane that ran it (`"analysis"` or `"refetch"`).
    /// Metadata only: context names, never queries or candidates.
    static func completionContext(_ context: String?, origin: String) {
        signposter.emitEvent(
            "completion-context",
            "context=\(context ?? "", privacy: .public) origin=\(origin, privacy: .public)"
        )
    }

    static func keystrokeScheduled(generation: UInt64) {
        signposter.emitEvent(keystroke, "generation=\(generation)")
    }

    static func keystrokePainted(generation: UInt64, kind: String) {
        signposter.emitEvent(
            keystrokePainted,
            "generation=\(generation) kind=\(kind, privacy: .public)"
        )
    }

    static func previewSettled(generation: UInt64) {
        signposter.emitEvent(previewSettled, "generation=\(generation)")
    }
}
