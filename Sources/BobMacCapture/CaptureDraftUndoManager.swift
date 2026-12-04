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

    override func undo() {
        forwardHeldRegistration()
        super.undo()
    }

    override func redo() {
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
