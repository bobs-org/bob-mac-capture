import AppKit

/// Filters undo registrations from the capture panel's plain-text editor.
/// SwiftUI's `TextEditor` binding commits attribute-only highlight paints through
/// `NSTextView`'s undo path, so those registrations must wait until the text
/// storage reports whether its characters changed. In this editor, a step that
/// leaves the characters unchanged can never be a user edit.
@MainActor
final class CaptureDraftUndoManager: UndoManager {
    private struct HeldRegistration {
        let target: NSTextStorage
        let selector: Selector
        let object: Any?
        let characters: [UInt16]
    }

    private var heldRegistration: HeldRegistration?
    private var heldActionName: String?
    private var notificationObserver: NSObjectProtocol?

    /// The text of a whole-draft swap that SwiftUI has not put in the editor yet.
    private var awaitedSwap: String?

    private(set) var heldRegistrations = 0
    private(set) var forwardedRegistrations = 0
    private(set) var droppedRegistrations = 0
    private(set) var characterSnapshots = 0

    override init() {
        super.init()
        notificationObserver = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                self?.resolveHeldRegistration(for: notification)
            }
        }
    }

    deinit {
        if let notificationObserver {
            NotificationCenter.default.removeObserver(notificationObserver)
        }
    }

    override func registerUndo(withTarget target: Any, selector: Selector, object: Any?) {
        guard let textStorage = target as? NSTextStorage else {
            super.registerUndo(withTarget: target, selector: selector, object: object)
            return
        }

        guard isUndoRegistrationEnabled, !isUndoing, !isRedoing else {
            forwardedRegistrations += 1
            super.registerUndo(withTarget: target, selector: selector, object: object)
            return
        }

        forwardHeldRegistration()
        heldRegistration = HeldRegistration(
            target: textStorage,
            selector: selector,
            object: object,
            characters: Array(textStorage.string.utf16)
        )
        heldRegistrations += 1
        characterSnapshots += 1
    }

    override func setActionName(_ actionName: String) {
        guard heldRegistration != nil else {
            super.setActionName(actionName)
            return
        }
        heldActionName = actionName
    }

    /// Forgets every step up to and including the swap to `text`. SwiftUI replaces the
    /// editor's text a moment later and registers that as a step of its own. Until it is
    /// forgotten too, Undo and Redo do nothing, so neither can bring back the old draft.
    func forgetHistory(throughSwapTo text: String) {
        awaitedSwap = text
        removeAllActions()
        Task { @MainActor [weak self] in
            // The editor already held this text, or never showed it.
            try? await Task.sleep(nanoseconds: 500_000_000)
            self?.finishSwap(to: text)
        }
    }

    private func finishSwap(to text: String) {
        guard let awaitedSwap, awaitedSwap.utf8.elementsEqual(text.utf8) else { return }
        self.awaitedSwap = nil
        removeAllActions()
    }

    override func undo() {
        guard awaitedSwap == nil else { return }
        forwardHeldRegistration()
        super.undo()
    }

    override func redo() {
        guard awaitedSwap == nil else { return }
        forwardHeldRegistration()
        super.redo()
    }

    override func undoNestedGroup() {
        forwardHeldRegistration()
        super.undoNestedGroup()
    }

    override func endUndoGrouping() {
        forwardHeldRegistration()
        super.endUndoGrouping()
    }

    override func removeAllActions() {
        dropHeldRegistration()
        super.removeAllActions()
    }

    override func removeAllActions(withTarget target: Any) {
        if let textStorage = target as? NSTextStorage,
            heldRegistration?.target === textStorage
        {
            dropHeldRegistration()
        }
        super.removeAllActions(withTarget: target)
    }

    private func resolveHeldRegistration(for notification: Notification) {
        if let awaitedSwap, let textStorage = notification.object as? NSTextStorage,
            textStorage.string.utf8.elementsEqual(awaitedSwap.utf8)
        {
            // The edit's undo group is still open here.
            DispatchQueue.main.async { [weak self] in self?.finishSwap(to: awaitedSwap) }
        }
        guard let heldRegistration,
            let textStorage = notification.object as? NSTextStorage,
            textStorage === heldRegistration.target
        else {
            return
        }

        if textStorage.string.utf16.elementsEqual(heldRegistration.characters) {
            dropHeldRegistration()
        } else {
            forwardHeldRegistration()
        }
    }

    private func forwardHeldRegistration() {
        guard let registration = heldRegistration else {
            return
        }
        let actionName = heldActionName
        heldRegistration = nil
        heldActionName = nil
        forwardedRegistrations += 1
        super.registerUndo(
            withTarget: registration.target,
            selector: registration.selector,
            object: registration.object
        )
        if let actionName {
            super.setActionName(actionName)
        }
    }

    private func dropHeldRegistration() {
        guard heldRegistration != nil else {
            return
        }
        heldRegistration = nil
        heldActionName = nil
        droppedRegistrations += 1
    }
}
