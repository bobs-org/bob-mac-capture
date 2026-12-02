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
    @Published var fileUnderActive = false {
        didSet { visibilityDidChange?() }
    }
    @Published var picker: CapturePickerState? {
        didSet { visibilityDidChange?() }
    }
    /// Recomputed only when the picker snapshot or the filter text changes.
    @Published var pickerPresentation: CapturePickerPresentation?
    @Published var pickerChip: CapturePickerChipState? {
        didSet { visibilityDidChange?() }
    }
    /// Pinned completion-list tip. Nil while the list is closed. The anchor
    /// lifecycle stays in the coordinator; it clears its anchor when this
    /// becomes nil through the forwarded setter.
    @Published var presentedAliasTip: CaptureSigilAliasTip? {
        didSet { visibilityDidChange?() }
    }

    /// Shell visibility callback. The coordinator updates only deduplicated
    /// projections here, never republishes hot values.
    var visibilityDidChange: (() -> Void)?
}
