import CaptureCore
import Combine
import Foundation

/// Observable owner of inline completion and picker presentation.
///
/// `CapturePanelModel` stays the action facade and forwards these values
/// without republishing them or forwarding the child's `objectWillChange`.
/// Inline menus, pickers, filter fields, chips, the alias-tip row, and the
/// record fallback observe this object directly so hot completion, selection,
/// and filter traffic never broadcasts through the panel shell. Lifecycle,
/// generation checks, and action authorization stay in the coordinator.
///
/// Shell visibility (whether a menu, picker, or chip owns the auxiliary
/// region) is projected back to the coordinator through `visibilityDidChange`;
/// the coordinator publishes only deduplicated booleans for the shell.
@MainActor
final class CaptureCompletionState: ObservableObject {
    @Published var completionResponse: CaptureCompletionResponse? {
        didSet { visibilityDidChange?() }
    }
    @Published var selectedCompletionIndex: Int?
    @Published var saseMenu: SaseCompletionMenuPresentation? {
        didSet { visibilityDidChange?() }
    }
    @Published var fileUnderActive = false {
        didSet { visibilityDidChange?() }
    }
    @Published var picker: CapturePickerState? {
        didSet { visibilityDidChange?() }
    }
    /// Last-good rendered picker rows. May be held across a pending
    /// filter/index; `pickerAuthorizedFilter` is what authorizes actions.
    @Published private(set) var pickerPresentation: CapturePickerPresentation?
    /// Filter the on-screen presentation was built for. Nil while held or
    /// empty, so a retained snapshot cannot authorize a newer filter.
    @Published private(set) var pickerAuthorizedFilter: String?
    /// True once the updating cue's grace has elapsed: held rows dim and
    /// the filter bar shows a progress glyph. Fast answers swap with this
    /// still false, so they never flash.
    @Published private(set) var pickerUpdatingCueVisible = false
    @Published var pickerChip: CapturePickerChipState? {
        didSet { visibilityDidChange?() }
    }
    /// Pinned completion-list tip. Nil while the list is closed. The anchor
    /// lifecycle stays in the coordinator; it clears its anchor when this
    /// becomes nil through the forwarded setter.
    @Published var presentedAliasTip: CaptureSigilAliasTip? {
        didSet { visibilityDidChange?() }
    }

    /// Cached place-menu facts so views do not rebuild Bob's grouping.
    @Published private(set) var preparedPlaceMenu: CapturePlaceMenuPresentation?
    /// Cached task-type menu facts so views do not rebuild Bob's grouping.
    @Published private(set) var preparedTaskTypeMenu: CaptureTaskTypeMenuPresentation?
    @Published private(set) var preparedDirectiveHeaderCount = 0

    /// Shell visibility callback. The coordinator updates only deduplicated
    /// projections here, never republishes hot values.
    var visibilityDidChange: (() -> Void)?

    private let cueGraceNanoseconds: UInt64
    private var hold: CapturePreviewHold.State = .idle
    private var holdTask: Task<Void, Never>?
    private var holdGeneration: UInt64 = 0

    var pickerPresentationAuthorizesActions: Bool {
        guard let pickerAuthorizedFilter, let picker else {
            return false
        }
        return pickerAuthorizedFilter == picker.filterText && pickerPresentation != nil
    }

    var holdStateForTesting: CapturePreviewHold.State { hold }

    init(cueGraceNanoseconds: UInt64 = CapturePreviewHold.cueGraceNanoseconds) {
        self.cueGraceNanoseconds = cueGraceNanoseconds
    }

    deinit {
        holdTask?.cancel()
    }

    /// Keeps the last-good rows mounted and starts the delayed dim cue.
    /// A first load with no rows is left empty so the filter bar may show
    /// its loading surface.
    func beginPickerHold() {
        guard pickerPresentation != nil else {
            return
        }
        pickerAuthorizedFilter = nil
        hold = CapturePreviewHold.next(state: hold, event: .holdBegan)
        switch hold {
        case .holding:
            pickerUpdatingCueVisible = false
            startCueTimer()
        case .cueVisible:
            pickerUpdatingCueVisible = true
        case .idle:
            break
        }
    }

    /// Publishes a finished presentation as the current authorized rows.
    func publishSettledPickerPresentation(
        _ presentation: CapturePickerPresentation,
        filter: String
    ) {
        pickerPresentation = presentation
        pickerAuthorizedFilter = filter
        settleHold()
    }

    func clearPickerPresentation() {
        pickerPresentation = nil
        pickerAuthorizedFilter = nil
        settleHold()
    }

    func publishPreparedCompletion(
        placeMenu: CapturePlaceMenuPresentation?,
        taskTypeMenu: CaptureTaskTypeMenuPresentation?,
        directiveHeaderCount: Int
    ) {
        preparedPlaceMenu = placeMenu
        preparedTaskTypeMenu = taskTypeMenu
        preparedDirectiveHeaderCount = directiveHeaderCount
        visibilityDidChange?()
    }

    func clearPreparedCompletion() {
        preparedPlaceMenu = nil
        preparedTaskTypeMenu = nil
        preparedDirectiveHeaderCount = 0
        visibilityDidChange?()
    }

    /// Selection or temporary-hide updates retarget cached menus on main
    /// without going back through the worker.
    func retargetPreparedPlaceMenu(_ menu: CapturePlaceMenuPresentation?) {
        preparedPlaceMenu = menu
    }

    func retargetPreparedTaskTypeMenu(_ menu: CaptureTaskTypeMenuPresentation?) {
        preparedTaskTypeMenu = menu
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
        pickerUpdatingCueVisible = hold == .cueVisible
    }

    private func settleHold() {
        holdTask?.cancel()
        holdTask = nil
        holdGeneration &+= 1
        hold = CapturePreviewHold.next(state: hold, event: .settled)
        pickerUpdatingCueVisible = false
    }
}
