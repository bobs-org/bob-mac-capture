import CaptureCore
import Combine
import Foundation

enum CapturePreviewState: Equatable {
    case idle
    case loading
    /// Last-good card kept on screen while a newer draft's answer computes.
    case updating(CaptureCommandSuccess)
    case ready(CaptureCommandSuccess)
    case failed(String)

    /// The on-screen card payload, whether settled or held.
    var heldSuccess: CaptureCommandSuccess? {
        switch self {
        case .ready(let success), .updating(let success):
            return success
        case .idle, .loading, .failed:
            return nil
        }
    }
}

/// Bob's refusal of one exact draft over a new, undescribed relation label.
struct CaptureUndescribedRelationRefusal: Equatable {
    let label: String
    let draft: String
}

/// Observable owner for live preview presentation and the last-good held card.
/// The panel model forwards values for its action facade but does not republish
/// them. Preview, footer, open-hint, and record-card views observe this owner.
/// The draft stored with the output is display evidence only; submit authority
/// still comes from the coordinator's freshness and generation checks.
@MainActor
final class CapturePreviewPresentationState: ObservableObject {
    @Published var state: CapturePreviewState = .idle {
        didSet {
            stateDidChange?(state)
            if case .updating = state {
                return
            }
            settleHold()
        }
    }
    @Published private(set) var updatingCueVisible = false
    /// Evaluation instant for timed task-mark transitions (`then.at`) on the
    /// active preview and pull-in choice. Nil when no live clock has been
    /// stamped (for example, static fixture renders), keeping Bob's initial
    /// marks unchanged.
    @Published var markClockNow: Date?
    @Published var result: CaptureCommandSuccess?
    @Published var results: [CaptureCommandSuccess] = []
    @Published var outputsDraft: String?
    @Published var globalDestination: CaptureGlobalDestination?
    @Published var openPlan: CaptureOpenPlan?
    @Published var closePendingText: String?
    @Published var closePendingAction = "Close"
    @Published var emptyNotePullPresentation: CaptureNotePullEmptyPresentation?
    @Published var undescribedRelationRefusal: CaptureUndescribedRelationRefusal?
    @Published var transferPendingPresentation: CaptureTransferPendingPresentation?
    @Published var transferRefusalPresentation: CaptureTransferRefusalPresentation?
    @Published var mergeInRefusalPresentation: CaptureMergeInRefusalPresentation?
    @Published var recordRefusalPresentation: CaptureRecordRefusalPresentation?

    var stateDidChange: ((CapturePreviewState) -> Void)?

    private let cueGraceNanoseconds: UInt64
    private var hold: CapturePreviewHold.State = .idle
    private var holdTask: Task<Void, Never>?
    private var holdGeneration: UInt64 = 0

    var hasContent: Bool { state != .idle }

    var holdStateForTesting: CapturePreviewHold.State { hold }

    init(cueGraceNanoseconds: UInt64 = CapturePreviewHold.cueGraceNanoseconds) {
        self.cueGraceNanoseconds = cueGraceNanoseconds
    }

    deinit {
        holdTask?.cancel()
    }

    /// Keeps the last good card visible and starts the delayed dim cue.
    func beginHold(holding success: CaptureCommandSuccess) {
        if case .updating(let current) = state, current == success {
            // Same payload is already held; still refresh the hold machine
            // so a later keystroke during grace restarts the cue timer.
        } else {
            state = .updating(success)
        }
        hold = CapturePreviewHold.next(state: hold, event: .holdBegan)
        switch hold {
        case .holding:
            updatingCueVisible = false
            startCueTimer()
        case .cueVisible:
            updatingCueVisible = true
        case .idle:
            break
        }
    }

    private func startCueTimer() {
        holdTask?.cancel()
        holdGeneration &+= 1
        let generation = holdGeneration
        let delay = cueGraceNanoseconds
        holdTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else {
                return
            }
            self?.revealCue(generation: generation)
        }
    }

    private func revealCue(generation: UInt64) {
        guard generation == holdGeneration else {
            return
        }
        hold = CapturePreviewHold.next(state: hold, event: .cueGraceElapsed)
        updatingCueVisible = hold == .cueVisible
    }

    private func settleHold() {
        holdTask?.cancel()
        holdTask = nil
        holdGeneration &+= 1
        hold = CapturePreviewHold.next(state: hold, event: .settled)
        updatingCueVisible = false
    }
}
