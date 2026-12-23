import AppKit
import CaptureCore
import SwiftUI

let snippetCardTriggerAccessibilityIdentifier = "org.bobs.bob-mac-capture.snippet-card-trigger"
let snippetCardTextAccessibilityIdentifier = "org.bobs.bob-mac-capture.snippet-card-text"

/// One field's own undo history. AppKit undoes text without telling the text's delegate, and
/// the card's next redraw would then put the undone text back.
private final class CaptureSnippetFieldUndoManager: UndoManager {
    var didChangeText: (() -> Void)?

    override func undo() {
        super.undo()
        didChangeText?()
    }

    override func redo() {
        super.redo()
        didChangeText?()
    }
}

/// The shared single-line field for a text that was there first: the caret goes after it.
@available(macOS 26.0, *)
class CaptureSnippetNSTextField: CapturePickerFilterNSTextField {
    override func claimFirstResponderIfPending() {
        super.claimFirstResponderIfPending()
        // AppKit selects the whole text, and the next key would replace it.
        guard holdsFirstResponder, let editor = currentEditor() else { return }
        editor.selectedRange = NSRange(location: (stringValue as NSString).length, length: 0)
    }
}

/// The Trigger field, with an undo history of its own: Command-Z in the card must never reach
/// the draft's.
@available(macOS 26.0, *)
final class CaptureSnippetTriggerNSTextField: CaptureSnippetNSTextField {
    var onFocus: (() -> Void)?
    private lazy var fieldUndoManager: CaptureSnippetFieldUndoManager = {
        let manager = CaptureSnippetFieldUndoManager()
        manager.didChangeText = { [weak self] in
            (self?.currentEditor() as? NSTextView)?.didChangeText()
        }
        return manager
    }()

    /// Set only for text that was not typed here, which undo knows nothing about.
    override var stringValue: String {
        didSet { fieldUndoManager.removeAllActions() }
    }

    override func fieldFont(ofSize size: CGFloat) -> NSFont {
        .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        onFocus?()
        return true
    }

    override func requestFirstResponder() {
        // Asking again would move the caret.
        guard !holdsFirstResponder else { return }
        super.requestFirstResponder()
    }

    /// Shows text that was not typed here, with the caret after it.
    func replaceAll(with text: String) {
        stringValue = text
        currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
    }

    /// The field editor asks its delegate, which is this field.
    @objc(undoManagerForTextView:)
    func undoManager(for view: NSTextView) -> UndoManager? {
        fieldUndoManager
    }
}

@available(macOS 26.0, *)
final class CaptureSnippetTextNSTextView: NSTextView {
    var onFocus: (() -> Void)?
    fileprivate lazy var textUndoManager: UndoManager = {
        let manager = CaptureSnippetFieldUndoManager()
        manager.didChangeText = { [weak self] in self?.didChangeText() }
        return manager
    }()
    private var wantsFirstResponder = false

    static let bodyFont = NSFont.monospacedSystemFont(
        ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular)

    func requestFirstResponder() {
        wantsFirstResponder = true
        claimFirstResponderIfPending()
    }

    private func claimFirstResponderIfPending() {
        guard wantsFirstResponder, let window else { return }
        wantsFirstResponder = false
        _ = window.makeFirstResponder(self)
        scrollRangeToVisible(selectedRange())
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        claimFirstResponderIfPending()
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        onFocus?()
        return true
    }

    override func paste(_ sender: Any?) {
        pasteAsPlainText(sender)
    }

    /// Shows text that was not typed here, from its start until this field is asked for.
    /// It cannot be undone to what it replaced.
    func replaceAll(with text: String) {
        string = text
        textUndoManager.removeAllActions()
        setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        if window?.firstResponder === self {
            scrollRangeToVisible(selectedRange())
        }
    }
}

/// The card's Text field: plain template text, exactly as typed.
@available(macOS 26.0, *)
struct CaptureSnippetTextField: NSViewRepresentable {
    static let verticalInset: CGFloat = 5
    static let horizontalInset: CGFloat = 8

    var text: String
    /// Set while the card wants the keyboard here. A new number asks for it again.
    var focusSequence: UInt64?
    var onTextChange: (String) -> Void
    var onFocus: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false

        let view = CaptureSnippetTextNSTextView()
        view.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.lineFragmentPadding = 0
        view.textContainerInset = NSSize(width: Self.horizontalInset, height: Self.verticalInset)
        view.font = CaptureSnippetTextNSTextView.bodyFont
        view.textColor = .labelColor
        view.drawsBackground = false
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isGrammarCheckingEnabled = false
        view.smartInsertDeleteEnabled = false
        view.identifier = NSUserInterfaceItemIdentifier(snippetCardTextAccessibilityIdentifier)
        view.setAccessibilityIdentifier(snippetCardTextAccessibilityIdentifier)
        view.setAccessibilityLabel("Text")
        view.delegate = context.coordinator
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? CaptureSnippetTextNSTextView else { return }
        context.coordinator.parent = self
        view.onFocus = onFocus
        if view.string != text, !view.hasMarkedText() {
            view.replaceAll(with: text)
        }
        guard let focusSequence, focusSequence != context.coordinator.appliedFocusSequence
        else { return }
        context.coordinator.appliedFocusSequence = focusSequence
        view.requestFirstResponder()
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CaptureSnippetTextField
        var appliedFocusSequence: UInt64?

        init(parent: CaptureSnippetTextField) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.onTextChange(view.string)
        }

        /// The panel's Undo asks here, and would otherwise undo the draft.
        func undoManager(for view: NSTextView) -> UndoManager? {
            (view as? CaptureSnippetTextNSTextView)?.textUndoManager
        }
    }
}
