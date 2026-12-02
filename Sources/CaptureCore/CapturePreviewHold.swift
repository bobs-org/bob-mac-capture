import Foundation

/// Last-good preview hold: `scheduleAnalysis` keeps the settled card on
/// screen while a newer answer computes, and a short grace hides the
/// updating cue so a fast swap never flashes. Pure so every hold path is
/// table-tested on Linux; `CapturePanelModel` owns the timer and the
/// wiring, the view owns the dim and header glyph.
public enum CapturePreviewHold {
    public enum Event: Equatable, Sendable {
        /// An edit (or other new-draft analysis) arrived while a card is
        /// still on screen.
        case holdBegan
        /// The grace elapsed and the dim/glyph may appear.
        case cueGraceElapsed
        /// The current draft's answer landed, or outputs were dropped.
        case settled
    }

    public enum State: Equatable, Sendable {
        case idle
        case holding
        case cueVisible
    }

    public static func next(state: State, event: Event) -> State {
        switch (state, event) {
        case (.idle, .holdBegan):
            return .holding
        case (.holding, .holdBegan):
            return .holding
        case (.cueVisible, .holdBegan):
            return .cueVisible
        case (.holding, .cueGraceElapsed):
            return .cueVisible
        case (.cueVisible, .cueGraceElapsed):
            return .cueVisible
        case (_, .settled):
            return .idle
        case (.idle, .cueGraceElapsed):
            return .idle
        }
    }

    /// Grace before the dim and header glyph. Fast answers swap with no
    /// visual churn; slow lanes then make staleness obvious.
    public static let cueGraceNanoseconds: UInt64 = 120_000_000

    /// Dimmed opacity of a held card and its rows once the cue is visible.
    public static let dimmedOpacity: Double = 0.55

    /// Fade length for the updating dim, skipped under Reduce Motion.
    public static let dimFadeSeconds: Double = 0.1
}
