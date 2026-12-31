import Foundation

/// The two scopes of the Go To card. Raw values are Bob's
/// `capture-complete --goto` scopes and the `picker.scope_token` it echoes.
///
/// Go To is an app gesture, not draft grammar: every request sends an empty
/// query with one of these scopes, and Bob answers with its whole pool.
public enum CaptureGotoScope: String, CaseIterable, Hashable, Sendable {
    case tasks
    case notes

    public var other: CaptureGotoScope {
        switch self {
        case .tasks: .notes
        case .notes: .tasks
        }
    }

    /// Completion context Bob answers this scope with. `picker.kind` matches.
    public var context: String {
        switch self {
        case .tasks: "task_goto"
        case .notes: "note_goto"
        }
    }

    /// What this scope shows with the Go To verb.
    public var pickerSource: CapturePickerSource {
        switch self {
        case .tasks: .taskGoto
        case .notes: .noteGoto
        }
    }

    /// Status and card title when the resolved Bob rejects `--goto`.
    public var unsupportedText: String {
        "Update bob to search \(rawValue)"
    }

    /// True when `response` really answers this scope: the context, the picker
    /// descriptor, and the scope token all agree. Replacement ranges are not
    /// checked because a `--goto` response ranges over the query it was sent,
    /// never over the draft.
    public func matches(_ response: CaptureCompletionResponse) -> Bool {
        guard response.context == context,
            let descriptor = response.picker,
            descriptor.kind == context,
            descriptor.scopeToken == rawValue
        else {
            return false
        }
        return self == .tasks || response.noteGoto != nil
    }
}

extension CapturePickerSource {
    /// The Go To scope this source shows; nil for every capture picker.
    public var gotoScope: CaptureGotoScope? {
        switch self {
        case .taskGoto, .taskDuplicate: .tasks
        case .noteGoto: .notes
        default: nil
        }
    }

    /// True for the Go To card, which floats over the draft. Its Go To verb
    /// never edits the draft; only `taskDuplicate` may add a copy to it.
    public var isGoto: Bool { gotoScope != nil }
}
