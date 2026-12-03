import CaptureCore
import Combine
import Foundation

/// Observable owner of the post-write Gap Note card.
///
/// `GapNoteSession` remains the portable state machine and Bob writer.
/// This owner is the only object `CaptureGapNoteCard` observes, so draft
/// and recall keystrokes never rebroadcast through `CapturePanelModel`.
/// The coordinator still owns present/dismiss, receipt teardown, focus,
/// and the deduplicated shell-visibility projection.
@MainActor
final class CaptureGapNotePresentationState: ObservableObject {
    @Published private(set) var session: GapNoteSession?

    /// Fires after every session notification so the coordinator can run
    /// receipt dismissal and shell-visibility updates without observing
    /// the session itself.
    var lifecycleDidChange: (() -> Void)?

    var isVisible: Bool {
        guard let session else { return false }
        return session.phase != .inactive
    }

    func attach(_ session: GapNoteSession) {
        detach()
        self.session = session
        session.onChange = { [weak self] in
            self?.objectWillChange.send()
            self?.lifecycleDidChange?()
        }
    }

    func detach() {
        session?.onChange = nil
        session = nil
    }
}
