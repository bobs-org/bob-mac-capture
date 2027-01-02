import AppKit
import CaptureCore
import Combine
import SwiftUI

/// Direction of a bullet-indentation edit across even ASCII-space authored-child
/// prefixes. Increase is capped at the previous row's depth plus two spaces; decrease
/// steps any depth of two or more spaces back by two. Bob's parse remains the authority
/// for whether the resulting hierarchy is valid.
enum CaptureBulletIndentationDirection {
    case increase
    case decrease
}

/// Which edge of a physical line Ctrl-A / Ctrl-E targets.
enum CaptureLineEdge {
    case beginning
    case end
}

/// Which adjacent physical line Ctrl-Shift-J / Ctrl-Shift-K targets.
enum CaptureVerticalDirection {
    case next
    case previous
}

/// Where a Ctrl-Shift-J / Ctrl-Shift-K move lands, plus the goal column to carry into the next
/// consecutive vertical move so a short line in between does not lose the column.
struct CaptureVerticalMove: Equatable {
    var location: Int
    var goalColumn: Int
}

/// A deterministic single-line source edit that indents or outdents one continuation
/// bullet row, plus the selection that keeps the caret/selection at the same logical
/// position in the bullet body after the edit is applied.
struct CaptureBulletIndentationEdit: Equatable {
    let replacementRange: NSRange
    let replacementText: String
    let resultingSelection: NSRange
}

struct CaptureBulletNewlineEdit: Equatable {
    let replacementRange: NSRange
    let replacementText: String
    let selectedRange: NSRange
}

struct CaptureLineAboveEdit: Equatable {
    let replacementRange: NSRange
    let replacementText: String
    let resultingSelection: NSRange
}

/// One native `NSTextView` replacement covering Bob's rewrite edits. Ranges
/// are UTF-16; `expectedDraft` is the visible post-key buffer, and
/// `resultingDraft` is the corrected text.
struct CaptureNativeRewriteEdit: Equatable {
    let replacementRange: NSRange
    let replacementText: String
    var resultingSelection: NSRange
    let expectedDraft: String
    let resultingDraft: String
    var expectedSelection: NSRange? = nil
    /// End the current `groupsByEvent` group after this insert so a later
    /// synchronous `insertText` in the same event is its own ⌘Z. Used only
    /// between a type-lead marker and its lead; closing after the last edit
    /// of an event leaves an empty group that eats the next undo.
    var closeUndoGroupAfter: Bool = false
    /// ⌘Z also puts the caret or selection back where it was. AppKit alone
    /// keeps the caret's distance from the undone text, which is off when the
    /// edit is not at the caret or left it past text it did not insert.
    var restoresCaretOnUndo: Bool = false
    /// Selection to restore on ⌘Z when the editor's live selection changed
    /// temporarily before the edit ran (for example, when `menu(for:)`
    /// selected a right-clicked word).
    var undoSelection: NSRange? = nil
}

/// One-key Backspace peel for an untouched type lead. Ranges are UTF-16.
struct TypeLeadPeel: Equatable {
    let draft: String
    let caretUTF16: Int
    let range: NSRange
}

/// One-key Backspace peel for a type lead, including the caret Bob parked
/// after the accepted marker when an automatic expansion owns that state.
struct TypeLeadBackspaceEdit: Equatable {
    let range: NSRange
    let caretUTF16: Int
}

/// Armed after Bob's unique-prefix `auto_apply` lands (a type field or a
/// scoped `@<digit>` route row). Ranges and carets
/// are UTF-16, like `TypeLeadPeel`. `draft`/`caretUTF16` are the expanded
/// state; `peelRange` is the applied span of `draft` that one Backspace
/// replaces with `peelText`, leaving `peeledDraft` with the caret at
/// `peelCaretUTF16`. `literalDraft` is the typed text the expansion
/// replaced (⌘Z lands there). `lead`, `overtype`, `context`, and
/// `appliedAt` (`ProcessInfo.systemUptime`, the `NSEvent.timestamp` clock)
/// carry Bob's row data for keys pressed on the armed state.
struct TypeExpansionArm: Equatable {
    let draft: String
    let caretUTF16: Int
    let literalDraft: String
    let peelRange: NSRange
    let peelText: String
    let peeledDraft: String
    let peelCaretUTF16: Int
    var lead: CaptureTaskTypeLead?
    /// The state after the expansion's own lead edit. The marker-only
    /// draft remains parked so Backspace or Undo can return to it.
    var leadAppliedDraft: String?
    var leadAppliedCaretUTF16: Int?
    var leadApplied = false
    /// One immediate Space on the untouched lead, which already ends in one.
    var absorbLeadSpace = false
    /// A landed lead retires the Return grace: once Backspace or ⌘Z peels
    /// the lead, Return on the marker-only draft submits as usual.
    var returnGraceSpent = false
    let overtype: String?
    /// Remaining slug letters to absorb on `=`/`x=` only; empty on `#`.
    var remainingOvertype: String
    /// One immediate Space on `#` when the expansion appended a trailing space.
    var absorbTrailingSpace: Bool
    /// Bob's ` %sase:` after an expanded `%o:agent`. Present while it may
    /// still land or sits untouched; nil once taken back. Shares the lead
    /// state above, but its Return and Tab belong to the MACHINE menu.
    var expansionLead: CaptureExpansionLeadPlan? = nil
    let context: String
    /// A scoped route row whose Bob continuation opens the next menu (an
    /// album's records, a prose note's sections). Route scopes have no lead.
    var continuesIntoMenu = false
    let generation: UInt64
    let appliedAt: TimeInterval

    func returnGraceIsActive(
        now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Bool {
        !returnGraceSpent && now - appliedAt < TypeExpansionTiming.returnGrace
    }

    /// Records the expansion's lead edit as the arm's live state.
    mutating func landLead(draft: String, caretUTF16: Int) {
        leadAppliedDraft = draft
        leadAppliedCaretUTF16 = caretUTF16
        leadApplied = true
        absorbLeadSpace = true
        returnGraceSpent = true
    }
}

/// The native Backspace edit that peels an armed expansion. UTF-16.
struct TypeExpansionPeelEdit: Equatable {
    let range: NSRange
    let text: String
    let caretUTF16: Int
}

/// One native `NSTextView` insert of a saved template block. Ranges are
/// UTF-16; `cursorUTF8Offset` is bob's caret after the insert.
struct CaptureTemplateInsertEdit: Equatable {
    let replacementRange: NSRange
    let replacementText: String
    let resultingSelection: NSRange
    let resultingDraft: String
    let cursorUTF8Offset: Int
}

private func preferredCaptureLineTerminator(in text: String) -> String {
    if text.contains("\r\n") {
        return "\r\n"
    }
    if text.contains("\r") {
        return "\r"
    }
    return "\n"
}

enum CaptureBulletNewlineEditResolver {
    /// Template drafts (as reported by bob's parse) never auto-insert a dash:
    /// Ctrl-J replaces the selection with exactly one `\n` and puts the caret
    /// after it. Pure and unit-testable; the controller passes
    /// `model.parsedTemplate != nil`.
    static func resolvePlainNewline(
        in text: String,
        selectedRange: NSRange
    ) -> CaptureBulletNewlineEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.length >= 0,
              selectedRange.location + selectedRange.length <= nsText.length
        else {
            return nil
        }
        let finalLocation = selectedRange.location + 1
        return CaptureBulletNewlineEdit(
            replacementRange: selectedRange,
            replacementText: "\n",
            selectedRange: NSRange(location: finalLocation, length: 0)
        )
    }

    static func resolve(in text: String, selectedRange: NSRange) -> CaptureBulletNewlineEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.length >= 0,
              selectedRange.location + selectedRange.length <= nsText.length
        else {
            return nil
        }

        var lineStart = 0
        var lineEnd = 0
        var contentsEnd = 0
        nsText.getLineStart(
            &lineStart,
            end: &lineEnd,
            contentsEnd: &contentsEnd,
            for: NSRange(location: selectedRange.location, length: 0)
        )

        let contentRange = NSRange(location: lineStart, length: contentsEnd - lineStart)
        let lineContent = nsText.substring(with: contentRange)

        if selectedRange.length == 0,
           isPlaceholderLine(lineContent)
        {
            let terminatorRange = NSRange(location: contentsEnd, length: lineEnd - contentsEnd)
            let replacementRange: NSRange
            let replacementText: String
            if terminatorRange.length > 0 {
                replacementRange = NSRange(location: lineStart, length: lineEnd - lineStart)
                replacementText = nsText.substring(with: terminatorRange)
            } else {
                replacementRange = contentRange
                replacementText = preferredCaptureLineTerminator(in: text)
            }
            let finalLocation = replacementRange.location + (replacementText as NSString).length
            return CaptureBulletNewlineEdit(
                replacementRange: replacementRange,
                replacementText: replacementText,
                selectedRange: NSRange(location: finalLocation, length: 0)
            )
        }

        if selectedRange.length == 0,
           let prefixRange = removableDashBulletPrefixRange(
               in: lineContent,
               lineStart: lineStart,
               caretLocation: selectedRange.location
           )
        {
            let replacementText = preferredCaptureLineTerminator(in: text)
            let finalLocation = prefixRange.location + (replacementText as NSString).length
            return CaptureBulletNewlineEdit(
                replacementRange: prefixRange,
                replacementText: replacementText,
                selectedRange: NSRange(location: finalLocation, length: 0)
            )
        }

        // A blank line ends a capture item, so a `- ` row started there would be
        // read as a separate item instead of a bullet of the item above.
        if selectedRange.length == 0,
            lineContent.allSatisfy(\.isWhitespace)
        {
            let replacementText = preferredCaptureLineTerminator(in: text)
            let finalLocation = selectedRange.location + (replacementText as NSString).length
            return CaptureBulletNewlineEdit(
                replacementRange: selectedRange,
                replacementText: replacementText,
                selectedRange: NSRange(location: finalLocation, length: 0)
            )
        }

        let indent = supportedAuthoredIndent(in: lineContent)
        let replacementText = "\(preferredCaptureLineTerminator(in: text))\(indent)- "
        let finalLocation = selectedRange.location + (replacementText as NSString).length
        return CaptureBulletNewlineEdit(
            replacementRange: selectedRange,
            replacementText: replacementText,
            selectedRange: NSRange(location: finalLocation, length: 0)
        )
    }

    private static func isPlaceholderLine(_ line: String) -> Bool {
        line.range(of: #"^\s*[-*+]\s*$"#, options: .regularExpression) != nil
    }

    /// Returns the range of a populated dash row's leading whitespace plus `- ` when the
    /// caret sits anywhere from the line start through the first body character. Only that
    /// prefix is removed; the body and any extra whitespace after the first space stay.
    private static func removableDashBulletPrefixRange(
        in line: String,
        lineStart: Int,
        caretLocation: Int
    ) -> NSRange? {
        let nsLine = line as NSString
        var hyphenOffset = 0
        while hyphenOffset < nsLine.length {
            let character = nsLine.character(at: hyphenOffset)
            guard character == 0x20 || character == 0x09 else {
                break
            }
            hyphenOffset += 1
        }

        guard hyphenOffset + 1 < nsLine.length,
              nsLine.character(at: hyphenOffset) == 0x2D,
              nsLine.character(at: hyphenOffset + 1) == 0x20
        else {
            return nil
        }

        var bodyOffset = hyphenOffset + 2
        while bodyOffset < nsLine.length {
            let character = nsLine.character(at: bodyOffset)
            guard character == 0x20 || character == 0x09 else {
                break
            }
            bodyOffset += 1
        }

        guard caretLocation <= lineStart + bodyOffset else {
            return nil
        }

        return NSRange(location: lineStart, length: hyphenOffset + 2)
    }

    /// Even ASCII-space prefix of an authored `-`/`*`/`+` row. Odd spaces, tabs, and
    /// non-bullet lines with text return `""` so Ctrl-J still inserts a column-zero `- `.
    /// A collapsed caret on a blank line never gets here: it takes a plain newline.
    private static func supportedAuthoredIndent(in line: String) -> String {
        let leadingSpaces = line.prefix(while: { $0 == " " }).count
        guard leadingSpaces % 2 == 0 else {
            return ""
        }
        let remainder = line.dropFirst(leadingSpaces)
        guard let marker = remainder.first,
              marker == "-" || marker == "*" || marker == "+"
        else {
            return ""
        }
        let suffix = remainder.dropFirst()
        if suffix.isEmpty || suffix.first?.isWhitespace == true {
            return String(repeating: " ", count: leadingSpaces)
        }
        return ""
    }
}

enum CaptureLineAboveEditResolver {
    static func resolve(in text: String, selectedRange: NSRange) -> CaptureLineAboveEdit? {
        let nsText = text as NSString
        guard selectedRange.location >= 0,
              selectedRange.length == 0,
              selectedRange.location <= nsText.length
        else {
            return nil
        }

        var lineStart = 0
        nsText.getLineStart(
            &lineStart,
            end: nil,
            contentsEnd: nil,
            for: NSRange(location: selectedRange.location, length: 0)
        )

        let target = NSRange(location: lineStart, length: 0)
        return CaptureLineAboveEdit(
            replacementRange: target,
            replacementText: preferredCaptureLineTerminator(in: text),
            resultingSelection: target
        )
    }
}

@MainActor
private final class CapturePanelWindow: NSPanel {
    private let captureDraftUndoManager = CaptureDraftUndoManager()

    var willChangeFirstResponder: ((NSResponder?, NSResponder?) -> Void)?

    override var undoManager: UndoManager? {
        captureDraftUndoManager
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        if firstResponder !== responder {
            willChangeFirstResponder?(firstResponder, responder)
        }
        return super.makeFirstResponder(responder)
    }
}

@MainActor
final class CapturePanelController: NSObject, NSWindowDelegate {
    private let model: CapturePanelModel
    let eventNotes: GcalNotePanelModel
    let meetingNotes: MeetingNotesPanelModel
    let peek: CapturePanelPeek
    private var submitPeekCancellable: AnyCancellable?
    private var deferredPaintCancellable: AnyCancellable?
    private let keyRouter = CaptureKeyCommandRouter()
    private var panel: NSPanel?
    private var localMonitor: Any?
    private var typeAheadHold = CaptureTypeAheadHold<NSEvent>()
    private var typeAheadDeadlineTask: Task<Void, Never>?
    private var isDispatchingReplayedKey = false
    private var typeAheadReplayQueue: [NSEvent] = []
    private var typeAheadReplayTask: Task<Void, Never>?
    private var typeAheadReplayGeneration: UInt64 = 0
    private var isReplayingTypeAheadKeys = false
    private var isFlushingTypeAhead = false
    private var typeAheadReplayDroppedSubmit = false
    private weak var typeAheadOriginalEditor: NSTextView?
    /// Test seam: schedule the next delayed replay key. The default waits
    /// 16 ms then for comma-assist parse. Tests replace this to pause
    /// between keys without sleeping.
    var scheduleTypeAheadReplay: ((@escaping @MainActor () -> Void) -> Void)?
    var typeAheadNow: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// Hosted editor tests use the same key routing, then simulate AppKit's
    /// native insertion without depending on an active GUI application.
    var replayedKeyForTesting: ((NSEvent) -> Void)?
#if DEBUG
    var replayedKeyRouteCountForTesting = 0
    var replayedKeyTimestampsForTesting: [TimeInterval] = []
    private var isRoutingReplayedKeyForTesting = false
#endif

    /// Deferred Ctrl+Tab hop, wired by the app delegate to the panel
    /// coordinator. Fired on the next main-queue turn so the other
    /// panel's local monitor never sees the same key event.
    var panelSwitcher: () -> Void = {}
    /// Goal column for consecutive Ctrl-Shift-J/Ctrl-Shift-K moves, paired with the exact collapsed
    /// caret this controller last left behind. Any other edit, click, or caret move
    /// changes the text view's selection away from `caret`, so the pairing invalidates
    /// itself without this controller having to observe every other input path.
    private var verticalMovementGoal: (column: Int, caret: NSRange)?
    private var editorLeaderAnchor: (selection: NSRange, text: String)?
    /// The split that the last Control-G asked for, while the key after it is routed.
    private var takenOneItem: CaptureOneItemRequest?
    /// A key that already did its work here. Its repeats are dropped until another key-down.
    private var heldKeyToSwallow: UInt16?
    var beep: () -> Void = { NSSound.beep() }
    /// Test seam: builds the text view's own context menu for a click.
    var spellingContextMenuProvider: (NSTextView, NSEvent) -> NSMenu? = { textView, event in
        textView.menu(for: event)
    }
    /// Test seam: shows a context menu. Tests capture it instead of running AppKit's modal loop.
    var popUpSpellingContextMenu: (NSMenu, NSEvent, NSTextView) -> Void = { menu, event, view in
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }
    private var latestContentMetrics: CapturePanelContentMetrics?
    /// Hosted title tests compare this across version states to prove the
    /// overlay never changes layout or the eye line.
    var latestContentMetricsForTests: CapturePanelContentMetrics? {
        latestContentMetrics
    }
    private var appliedContentHeight: CGFloat?
    private var pendingRecenter = false
    private var isApplyingContentHeight = false
    private var metricsArrivedDuringApplication = false
    private var panelPlacement = CapturePanelPlacement()
    private var cachedEditor = CaptureEditorTextConfiguration.CachedEditorTextView()
    private weak var eventNoteReturnResponder: NSResponder?
    private var bobVersionTitleCancellable: AnyCancellable?

    init(
        model: CapturePanelModel,
        eventNotes: GcalNotePanelModel? = nil,
        meetingNotes: MeetingNotesPanelModel? = nil,
        reduceMotion: @escaping () -> Bool = {
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
    ) {
        self.model = model
        self.peek = CapturePanelPeek(reduceMotion: reduceMotion)
        let eventNotes = eventNotes ?? GcalNotePanelModel()
        self.eventNotes = eventNotes
        self.meetingNotes = meetingNotes ?? MeetingNotesPanelModel()
        super.init()
        peek.hasMarkedText = { [weak self] in
            guard let self else { return false }
            return (self.panel?.firstResponder as? NSTextView)?.hasMarkedText() == true
                || self.cachedEditor.textView?.hasMarkedText() == true
        }
        // A queued submit can start after its key was released, so the key alone is not enough.
        submitPeekCancellable = model.$isSubmitting
            .filter { $0 }
            .sink { [weak self] _ in self?.peek.send(.submit) }
        // A paint that waited for a composition or a selection catches up here.
        // SwiftUI reports neither the end of a composition that kept its text nor
        // a selection it has not mirrored. The hop leaves the editor's own change
        // first, because a paint inside one echoes back into it.
        let notifications = NotificationCenter.default
        deferredPaintCancellable = notifications.publisher(for: NSText.didChangeNotification)
            .merge(
                with: notifications.publisher(
                    for: NSTextView.didChangeSelectionNotification)
            )
            .filter { [weak self] change in
                guard let self, self.model.hasDeferredHighlighting else { return false }
                return (change.object as? NSTextView)?.window === self.panel
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.model.paintDeferredHighlighting() }
        eventNotes.onPresentationChange = { [weak self] isPresented in
            guard let self else { return }
            if isPresented {
                if self.meetingNotes.isWriting {
                    self.eventNotes.leave()
                    return
                }
                self.meetingNotes.leave()
                self.eventNoteReturnResponder = self.panel?.firstResponder
            } else if self.panel?.isVisible == true,
                      let responder = self.eventNoteReturnResponder
            {
                self.eventNoteReturnResponder = nil
                DispatchQueue.main.async { [weak self, weak responder] in
                    guard let self, let responder, self.panel?.isVisible == true else { return }
                    _ = self.panel?.makeFirstResponder(responder)
                }
            } else {
                self.eventNoteReturnResponder = nil
            }
        }
        self.meetingNotes.onPresentationChange = { [weak self] isPresented in
            guard let self else { return }
            if isPresented {
                if self.eventNotes.session?.navigationDeferred == true {
                    self.meetingNotes.leave()
                    return
                }
                self.eventNotes.leave()
                self.eventNoteReturnResponder = self.panel?.firstResponder
            } else if self.panel?.isVisible == true,
                      let responder = self.eventNoteReturnResponder
            {
                self.eventNoteReturnResponder = nil
                DispatchQueue.main.async { [weak self, weak responder] in
                    guard let self, let responder, self.panel?.isVisible == true else { return }
                    _ = self.panel?.makeFirstResponder(responder)
                }
            } else {
                self.eventNoteReturnResponder = nil
            }
        }
        self.meetingNotes.entryGate = { [weak self] in
            guard let self else { return false }
            if self.model.isSubmitting { return false }
            if self.eventNotes.session?.navigationDeferred == true { return false }
            return true
        }
        model.panelDismisser = { [weak self] in self?.hidePanel() }
        // Settles the layout while the panel is hidden: when a new
        // agenda plan publishes offscreen, the next show replays it in
        // one frame.
        model.agendaPlanDidChange = { [weak self] in
            self?.settleAgendaWhileHidden()
        }
        model.applyNativeRewriteEdit = { [weak self] edit in
            guard let self else {
                return false
            }
            if Self.applySeparatorToggleInEditableTextView(
                edit,
                firstResponder: self.panel?.firstResponder
            ) {
                return true
            }
            // A block-ID accept runs while the picker filter has focus, so
            // the first responder is not the draft editor. Fall back to the
            // cached editor (or a content-view search) so the splice still
            // lands as one native undoable edit; the picker close restores
            // editor focus afterwards.
            return Self.applyNativeRewriteToDraftEditor(
                edit,
                panel: self.panel,
                cachedEditor: self.cachedEditor.textView
            )
        }
        model.applyTemplateInsert = { [weak self] edit in
            guard let self else {
                return false
            }
            return Self.insertSavedTemplateInEditableTextView(
                edit,
                firstResponder: self.panel?.firstResponder,
                model: self.model
            )
        }
        model.draftWasSwapped = { [weak self] text in
            (self?.panel?.undoManager as? CaptureDraftUndoManager)?
                .forgetHistory(throughSwapTo: text)
        }
        model.readSaseEditor = { [weak self] in
            guard let self,
                let textView = Self.draftEditorTextView(
                    panel: self.panel,
                    cachedEditor: self.cachedEditor.textView,
                    expectedText: self.model.plainDraft
                )
            else {
                return nil
            }
            return .init(
                text: textView.string, selection: textView.selectedRange(),
                hasMarkedText: textView.hasMarkedText())
        }
        model.applySnippetPickerInsert = { [weak self] edit in
            guard let self,
                let textView = Self.draftEditorTextView(
                    panel: self.panel,
                    cachedEditor: self.cachedEditor.textView,
                    expectedText: self.model.plainDraft
                ),
                !textView.hasMarkedText()
            else {
                return false
            }
            let nsLength = (textView.string as NSString).length
            guard edit.replacementRange.location >= 0,
                NSMaxRange(edit.replacementRange) <= nsLength
            else {
                return false
            }
            _ = self.panel?.makeFirstResponder(textView)
            textView.breakUndoCoalescing()
            textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
            textView.setSelectedRange(edit.resultingSelection)
            textView.scrollRangeToVisible(edit.resultingSelection)
            textView.breakUndoCoalescing()
            self.verticalMovementGoal = nil
            self.model.adoptEditorPlainTextIfChanged(textView.string)
            return true
        }
        model.restoreDraftEditorFocus = { [weak self] savedAnchor in
            guard let self,
                let textView = Self.draftEditorTextView(
                    panel: self.panel,
                    cachedEditor: self.cachedEditor.textView,
                    expectedText: self.model.plainDraft
                )
            else {
                return false
            }
            _ = self.panel?.makeFirstResponder(textView)
            let nsLength = (textView.string as NSString).length
            let start = min(max(savedAnchor.location, 0), nsLength)
            let length = min(max(savedAnchor.length, 0), nsLength - start)
            let clamped = NSRange(location: start, length: length)
            textView.setSelectedRange(clamped)
            textView.scrollRangeToVisible(clamped)
            return true
        }
        model.applyDraftEditorEdit = { [weak self] edit in
            guard let self,
                let textView = self.cachedEditor.textView.flatMap({
                    $0.window === self.panel && !$0.isFieldEditor ? $0 : nil
                })
                    ?? Self.draftEditorTextView(
                        panel: self.panel, cachedEditor: nil, expectedText: edit.expectedDraft),
                !textView.isFieldEditor,
                textView.string.utf8.elementsEqual(edit.expectedDraft.utf8)
            else {
                return false
            }
            // The card dims the editor behind it, which must still take this edit.
            let wasEditable = textView.isEditable
            textView.isEditable = true
            guard Self.applyNativeRewrite(edit, in: textView) else {
                // Text that AppKit changed on the way in must not stay behind.
                if !textView.string.utf8.elementsEqual(edit.expectedDraft.utf8) {
                    textView.undoManager?.undo()
                }
                textView.isEditable = wasEditable
                return false
            }
            self.verticalMovementGoal = nil
            self.panel?.makeFirstResponder(textView)
            textView.setSelectedRange(edit.resultingSelection)
            return true
        }
        model.meaningChangingRewriteHoldDidStart = { [weak self] generation, deadline in
            self?.beginTypeAheadHold(generation: generation, deadline: deadline) ?? false
        }
        model.meaningChangingRewriteHoldDidEnd = { [weak self] generation, didReceiveReply in
            self?.endTypeAheadHold(
                generation: generation,
                didReceiveReply: didReceiveReply
            )
        }
        model.processClientDidReplace = { [weak self] in
            self?.flushTypeAheadHoldBeforeFocusOrDismissal()
        }
        model.applyPullInLinkEdit = { [weak self] edit in
            self?.applyPullInLinkEdit(edit) ?? false
        }
    }

    deinit {
        typeAheadDeadlineTask?.cancel()
        typeAheadReplayTask?.cancel()
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
        }
    }

    func setPeekEnabled(_ enabled: Bool) {
        peek.send(.setEnabled(enabled))
    }

    func prewarm() {
        _ = makePanelIfNeeded()
    }

    /// Any text view that is the draft's, and not a note's or the New snippet card's.
    static func canBeDraftEditor(_ textView: NSTextView) -> Bool {
        textView.isEditable && !textView.isFieldEditor
            && textView.identifier?.rawValue != gcalNoteEditorAccessibilityIdentifier
            && !(textView is CaptureSnippetTextNSTextView)
    }

    /// The live draft editor. The one with the keyboard wins.
    private var liveDraftEditor: NSTextView? {
        Self.editableTextView(panel?.firstResponder).flatMap {
            Self.canBeDraftEditor($0) ? $0 : nil
        }
            ?? Self.draftEditorTextView(
                panel: panel,
                cachedEditor: cachedEditor.textView,
                expectedText: model.plainDraft
            )
    }

    /// Ends a composition and adopts the live editor's text, so a keystroke SwiftUI has not
    /// delivered yet is part of the draft a card floats over. Returns the exact selection.
    private func settleDraftEditor() -> NSRange? {
        guard let editor = liveDraftEditor else { return nil }
        if editor.hasMarkedText() {
            editor.unmarkText()
            model.adoptEditorPlainTextIfChanged(editor.string)
        } else if editor.string != model.plainDraft {
            model.adoptEditorPlainTextIfChanged(editor.string)
        }
        return editor.selectedRange()
    }

    func openSnippetCard() {
        guard !eventNotes.isPresented, !meetingNotes.isPresented else { return }
        guard model.canOpenSnippetPicker else {
            // The model refocuses an open card, and says why a running capture blocks it.
            model.openSnippetCard()
            return
        }
        model.openSnippetCard(anchorSelection: settleDraftEditor())
    }

    func openSnippetPicker() {
        guard !model.isSubmitting,
            !model.editorInputLocked,
            !model.inlinePromptVisible,
            !model.pickerVisible,
            !model.gapNoteCardVisible,
            !model.snippetCardVisible,
            !eventNotes.isPresented,
            !meetingNotes.isPresented
        else {
            return
        }
        if model.isSnippetPickerPresented {
            model.requestFocus(.snippetPickerFilter)
            return
        }
        model.openSnippetPicker(anchorSelection: settleDraftEditor())
    }

    /// Whether Control-G Return would send the item at the caret, for the Edit menu.
    var canCaptureItemAtCaret: Bool {
        guard isVisible, !eventNotes.isPresented, !meetingNotes.isPresented,
            model.canCaptureItemAtCaret, let editor = liveDraftEditor
        else { return false }
        return model.heldDraft != nil || editor.selectedRange().length == 0
    }

    /// Edit → Capture This Item. The same request as Control-G Return, without the wait.
    func captureItemAtCaret() {
        flushTypeAheadHoldBeforeFocusOrDismissal()
        guard canCaptureItemAtCaret, let selection = settleDraftEditor() else {
            beep()
            return
        }
        let draft = liveDraftEditor?.string ?? model.plainDraft
        model.captureItemAtCaret(
            model.requestOneItem(draft: draft, selection: selection), draft: draft,
            selection: selection)
    }

    /// Control-Shift-F, or Control-F in the card and over an empty draft.
    /// Opening adopts the live editor's text first, so a keystroke SwiftUI has
    /// not delivered yet is part of the draft the card floats over and Escape
    /// can restore the exact selection.
    private func openOrSwitchGoto(duplicates: Bool = false) {
        guard !model.gotoCardIsOpen else {
            model.openOrSwitchGoto(duplicates: duplicates)
            return
        }
        let editor = liveDraftEditor
        if let editor, editor.string != model.plainDraft {
            model.adoptEditorPlainTextIfChanged(editor.string)
        }
        model.openOrSwitchGoto(
            anchorSelection: editor?.selectedRange(), duplicates: duplicates)
    }

    /// Command-D and Edit → Duplicate Task…: the Go To card with its other verb.
    func openTaskDuplicate() {
        openOrSwitchGoto(duplicates: true)
    }

    /// Command-D is a menu key too, so it must not act for another window that
    /// has the keyboard, or end a composition.
    var takesDuplicateFromMenu: Bool {
        (NSApp.keyWindow == nil || NSApp.keyWindow === panel) && !isComposingText
    }

    /// Text that an input method is still composing keeps its keys.
    private var isComposingText: Bool {
        (panel?.firstResponder as? NSTextView)?.hasMarkedText() == true
    }

    /// Cards that route their own keys. Command-D does nothing over them.
    private var cardOwnsEveryKey: Bool {
        model.gapNoteCardVisible || eventNotes.isPresented || meetingNotes.isPresented
            || model.tookCardVisible || model.snippetCardVisible || model.oneItemIsBusy
    }

    /// Whether the capture panel is currently visible. The panel
    /// coordinator reads this to retain the draft before showing Refs.
    var isVisible: Bool {
        panel?.isVisible == true
    }

    /// Fired after the panel orders in or out, so the Highlights
    /// takeover can re-sync the Control-Return registration.
    var onVisibilityChange: () -> Void = {}

    func show() {
        let token = CaptureSignpost.begin("panel-order")
        let prepareToken = CaptureSignpost.begin(CaptureSignpost.capturePrepare)
        model.prepareForPresentation()
        CaptureSignpost.end(prepareToken)
        // Stale-while-revalidate: the cached agenda paints first, then one
        // background refresh checks it. This replaces the old per-show
        // `capture-pomodoros` spawn, so a show costs at most one agenda
        // fetch however it is entered.
        model.agendaStore?.refresh(reason: .show)
        model.savedTemplateShelf.refresh(reason: .show)
        let panel = makePanelIfNeeded()
        replayLatestContentMetricsForPresentation()
        peek.panelWillShow()
        panel.makeKeyAndOrderFront(nil)
        // The SwiftUI TextEditor's backing NSTextView lets macOS rewrite the
        // draft before Bob ever sees it: smart dashes turn `--3` into `–3`, and
        // autocorrect and text replacements change words. Turn those off;
        // smart quotes and the app's own Tab `--` → `—` snippet stay enabled.
        CaptureEditorTextConfiguration.configureEditorTextViews(
            in: panel.contentView,
            panel: panel,
            cache: &cachedEditor
        )
        installKeyMonitorIfNeeded()
        model.requestFocus(.editor)
        CaptureSignpost.end(token)
        CaptureSignpost.event("editor-focus-requested")
        onVisibilityChange()
    }

    func showEventNotes(url: String? = nil) {
        if meetingNotes.isWriting { return }
        if !isVisible {
            show()
        }
        meetingNotes.leave()
        eventNotes.present(url: url)
    }

    func showMeetingNotes(eventRef: String? = nil) {
        if meetingNotes.isWriting { return }
        if eventNotes.session?.navigationDeferred == true { return }
        if model.isSubmitting { return }
        if meetingNotes.entryShouldBeHidden { return }
        if !isVisible {
            show()
        }
        eventNotes.leave()
        meetingNotes.present(eventRef: eventRef)
    }

    /// Builds the event Carbon consumed for Command-\ so tests and the alias path
    /// route the same key code, modifiers, and characters as the physical chord.
    static func captureAliasKeyEvent(windowNumber: Int) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: windowNumber,
            context: nil,
            characters: "\\",
            charactersIgnoringModifiers: "\\",
            isARepeat: false,
            keyCode: 42
        )
    }

    /// Routes Carbon's Command-\ press through the normal key path while this
    /// panel is key. Carbon swallows the registered alias before the local monitor
    /// can see it; the synthetic event must not be sent back through AppKit.
    func routeCaptureAliasPress() -> Bool {
        guard let panel, panel.isVisible, panel.isKeyWindow,
              let event = Self.captureAliasKeyEvent(windowNumber: panel.windowNumber)
        else {
            return false
        }
        _ = routeKeyDown(event)
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        flushTypeAheadHoldBeforeFocusOrDismissal()
        model.prepareForRetainedClose()
        return true
    }

    func windowWillClose(_: Notification) {
        peek.send(.hide)
        onVisibilityChange()
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        // While a geometry transaction (metrics apply, eye-line probe,
        // budget refresh) owns the panel, never clamp a resize to the
        // stale applied target: the probe's compact sizing must reach
        // AppKit unclamped, and temporary geometry must not be treated
        // as final.
        guard !isApplyingContentHeight else {
            return frameSize
        }
        guard let panel, let appliedContentHeight else {
            return frameSize
        }
        return NSSize(width: frameSize.width, height: appliedContentHeight + Self.chromeHeight(for: panel))
    }

    func windowDidChangeScreen(_: Notification) {
        updateAvailableScreenHeight()
        updateTitlebarSafeAreaInset()
        updateAgendaBudget()
        applyLatestContentMetricsIfPossible()
    }

    func windowDidResignKey(_: Notification) {
        peek.send(.resignKey)
        flushTypeAheadHoldBeforeFocusOrDismissal()
        model.clearEditorLeader()
        eventNotes.clearCalendarFocus()
        if model.gapNoteCardVisible {
            model.skipGapNoteCard()
        }
        editorLeaderAnchor = nil
        // Focus loss stops the pasteboard-counter poll; the counter is only
        // observed while the panel is key.
        model.notePanelKeyActive(false)
    }

    func windowDidBecomeKey(_: Notification) {
        peek.panelWillShow()
        // Activation refreshes the live preview through the model's normal
        // debounced analysis; a `%c` draft also re-arms counter polling.
        model.notePanelKeyActive(true)
    }

    /// Receives rendered SwiftUI metrics and caches them before trying to apply them to
    /// the live panel. Reports can arrive during prewarm or a reentrant resize; neither
    /// case should lose the newest measurement.
    func receiveContentMetrics(_ metrics: CapturePanelContentMetrics) {
        guard metrics.isValid else {
            return
        }
        latestContentMetrics = metrics
        applyLatestContentMetricsIfPossible()
    }

    /// Replays the cached report for first presentation and re-show paths. This is
    /// intentionally explicit because unchanged SwiftUI geometry does not emit a second
    /// change notification.
    func replayLatestContentMetricsForPresentation() {
        guard let panel else {
            return
        }

        pendingRecenter = true
        updateAvailableScreenHeight()
        updateTitlebarSafeAreaInset()
        panel.contentView?.layoutSubtreeIfNeeded()
        if latestContentMetrics == nil {
            applyFallbackContentHeight(force: true)
        } else {
            applyLatestContentMetricsIfPossible(force: true)
        }
    }

    /// Resolves SwiftUI-measured content metrics to a target size, then applies them to
    /// the live panel: anchored at the top edge, clamped inside the screen, and guarded
    /// against feedback loops from resizing itself.
    private func applyContentMetrics(
        _ metrics: CapturePanelContentMetrics,
        force: Bool = false
    ) {
        guard metrics.isValid else {
            return
        }
        guard let panel else {
            return
        }
        guard !isApplyingContentHeight else {
            metricsArrivedDuringApplication = true
            return
        }
        // Own the complete geometry transaction before anything that can
        // publish model state or change AppKit geometry: the screen,
        // inset, and budget refreshes below re-plan synchronously, and
        // the eye-line probe resizes the panel. Metrics arriving
        // mid-transaction are preserved in `latestContentMetrics` and
        // applied once below, so no update is lost and re-application
        // stays bounded by actual model changes.
        isApplyingContentHeight = true
        defer {
            isApplyingContentHeight = false
            if metricsArrivedDuringApplication {
                metricsArrivedDuringApplication = false
                applyLatestContentMetricsIfPossible()
            }
        }

        let visibleFrame = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        updateAvailableScreenHeight(visibleFrame?.height)
        updateTitlebarSafeAreaInset()
        // The budget derives the eye line from the titlebar inset,
        // so refresh the inset first (mirroring `makePanelIfNeeded`):
        // deriving from the pre-layout inset centres a different
        // height and the tops disagree by half the gap.
        updateAgendaBudget()
        let sizer = CapturePanelWindowSizer(
            maximumContentHeight: visibleFrame == nil ? CapturePanelLayout.panelMaximumContentHeight : nil,
            displayScale: panel.screen?.backingScaleFactor ?? 1
        )
        let target = sizer.contentHeight(
            for: metrics,
            availableScreenHeight: visibleFrame?.height
        )

        let chrome = Self.chromeHeight(for: panel)
        let cachedChanged = appliedContentHeight.map { abs($0 - target) >= 0.5 } ?? true
        // A stale cache must not prevent repairing a mismatched frame:
        // the eye-line probe or a screen/inset change can leave the real
        // frame different from the cached target while the metrics are
        // equal. Compare the actual applied geometry as well.
        let frameMismatched: Bool = {
            let actual = panel.frame.height - chrome
            guard actual.isFinite else {
                return true
            }
            return abs(actual - target) >= 0.5
        }()
        guard force || cachedChanged || frameMismatched || pendingRecenter else {
            return
        }

        panel.contentMinSize = NSSize(width: CapturePanelLayout.panelMinimumContentWidth, height: target)
        panel.contentMaxSize = NSSize(width: .greatestFiniteMagnitude, height: target)
        appliedContentHeight = target

        if pendingRecenter {
            panel.setContentSize(NSSize(width: panel.frame.width, height: target))
            placePanelAtEyeLine(
                panel,
                targetContentHeight: target,
                visibleFrame: visibleFrame ?? Self.unlimitedVisibleFrame
            )
            pendingRecenter = false
        }

        let frame = sizer.frame(
            forCurrentFrame: panel.frame,
            contentHeight: target,
            chromeHeight: chrome,
            visibleFrame: visibleFrame ?? Self.unlimitedVisibleFrame
        )
        // A show can force a replay to recenter the panel even when its
        // measured height is unchanged. Avoid forcing AppKit to redraw the
        // frame in that case; display only when geometry actually changed.
        panel.setFrame(frame, display: cachedChanged || frameMismatched, animate: false)
    }

    private func applyLatestContentMetricsIfPossible(force: Bool = false) {
        guard let latestContentMetrics else {
            return
        }
        applyContentMetrics(latestContentMetrics, force: force)
    }

    /// Settles a hidden panel's layout after an offscreen agenda plan
    /// publishes, so `latestContentMetrics` already holds the agenda
    /// height when the next show replays it.
    private func settleAgendaWhileHidden() {
        guard let panel, !panel.isVisible else {
            return
        }
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    /// Places the panel at the fixed eye line with the target height:
    /// the compact panel's centred top, cached per visible frame, so
    /// every show puts the input line in the same place. The existing
    /// screen clamp below still slides the panel up only when it would
    /// cross an edge, which is how typed previews keep growing
    /// downward. This runs before the panel is ordered front, so
    /// nothing flickers.
    private func placePanelAtEyeLine(
        _ panel: NSPanel,
        targetContentHeight: CGFloat,
        visibleFrame: NSRect
    ) {
        let key = CapturePanelPlacement.VisibleFrame(
            minX: Double(visibleFrame.minX),
            minY: Double(visibleFrame.minY),
            width: Double(visibleFrame.width),
            height: Double(visibleFrame.height)
        )
        let top = eyeLineTop(panel: panel, key: key)
        panel.setContentSize(
            NSSize(width: panel.frame.width, height: targetContentHeight)
        )
        let originX = visibleFrame.midX - panel.frame.width / 2
        let originY = CGFloat(top) - panel.frame.height
        panel.setFrameOrigin(NSPoint(x: originX, y: originY))
    }

    /// The fixed eye-line top, read back from AppKit itself: on a
    /// cache miss the hidden panel is sized to the compact content
    /// height, centred, and its top (`frame.maxY`) is cached per
    /// visible frame. Until the footer measures, the line is derived
    /// without caching so the first measured show still sets it.
    private func eyeLineTop(
        panel: NSPanel,
        key: CapturePanelPlacement.VisibleFrame
    ) -> Double {
        if model.footerHeight > 1, let cached = panelPlacement.cachedTop(for: key) {
            return cached
        }
        // `applyContentMetrics` pins the panel's content min/max to the
        // last applied target; without lifting them first this measuring
        // resize is clamped to that stale height and `center()` caches
        // the wrong top (CI: compact top 607 vs re-centred 611).
        // The probe reuses the live panel, so it must be non-destructive:
        // the visible panel keeps its frame and sizing constraints on
        // every exit, and the probe holds the geometry-transaction guard
        // itself (`windowWillResize` bypasses its clamp there) so
        // observers never treat this temporary geometry as final. The
        // panel must not flash at the probe size. Callers inside
        // `applyContentMetrics` already hold the guard; the `wasApplying`
        // handoff keeps it held and lets the outer transaction drain.
        let compact = compactContentHeight()
        let wasApplying = isApplyingContentHeight
        isApplyingContentHeight = true
        let savedFrame = panel.frame
        let savedMin = panel.contentMinSize
        let savedMax = panel.contentMaxSize
        defer {
            panel.contentMinSize = savedMin
            panel.contentMaxSize = savedMax
            panel.setFrame(savedFrame, display: false)
            isApplyingContentHeight = wasApplying
            if !wasApplying, metricsArrivedDuringApplication {
                metricsArrivedDuringApplication = false
                applyLatestContentMetricsIfPossible()
            }
        }
        panel.contentMinSize = NSSize(
            width: savedMin.width,
            height: min(savedMin.height, compact)
        )
        panel.contentMaxSize = NSSize(
            width: savedMax.width,
            height: max(savedMax.height, compact)
        )
        panel.setContentSize(
            NSSize(width: panel.frame.width, height: compact)
        )
        panel.center()
        let top = Double(panel.frame.maxY)
        if model.footerHeight > 1 {
            panelPlacement.noteCompactTop(top, visibleFrame: key)
        }
        return top
    }

    /// The compact panel's content height: the one-line editor plus
    /// the measured footer, with no auxiliary region.
    private func compactContentHeight() -> CGFloat {
        let policy = CapturePanelContentHeightPolicy(
            safeAreaTopInset: model.titlebarSafeAreaInset,
            displayScale: panel?.screen?.backingScaleFactor ?? 1
        )
        let editorMinimum = CaptureEditorHeightPolicy().minimumHeight
        // The footer measures around 40 pt; until SwiftUI reports it,
        // the fallback keeps the first eye line close to the real one.
        let footer = model.footerHeight > 1 ? model.footerHeight : 40
        return policy.metrics(
            editorHeight: editorMinimum,
            auxiliary: nil,
            footerHeight: footer
        ).idealContentHeight
    }

    /// Republishes the below-eye-line agenda budget. Planning is
    /// arithmetic on cached heights, so this never measures on the
    /// show path: the model's `didSet` only re-plans when the value
    /// actually changes.
    private func updateAgendaBudget() {
        guard let panel else {
            return
        }
        let visibleFrame = panel.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? Self.unlimitedVisibleFrame
        let chrome = Self.chromeHeight(for: panel)
        let key = CapturePanelPlacement.VisibleFrame(
            minX: Double(visibleFrame.minX),
            minY: Double(visibleFrame.minY),
            width: Double(visibleFrame.width),
            height: Double(visibleFrame.height)
        )
        let top = eyeLineTop(panel: panel, key: key)
        let budget = CaptureAgendaBudget(
            eyeLineTop: top,
            visibleMinY: Double(visibleFrame.minY),
            frameChrome: Double(chrome),
            titlebarDragInset: Double(
                CapturePanelLayout.titlebarDragInset + model.titlebarSafeAreaInset
            ),
            compactEditorHeight: Double(CaptureEditorHeightPolicy().minimumHeight),
            footerHeight: Double(
                model.footerHeight > 1 ? model.footerHeight : 40
            ),
            rootBottomPadding: Double(CapturePanelLayout.rootPadding),
            previewPaneInsets: Double(CaptureAgendaLayoutMetrics.panePadding),
            slackRowHeight: Double(CaptureAgendaLayoutMetrics.defaultRowHeight),
            sectionSpacing: Double(CapturePanelLayout.sectionSpacing)
        )
        let value = agendaBudgetLimit.map { min($0, budget.value) } ?? budget.value
        if model.agendaBudget != value {
            model.agendaBudget = value
        }
    }

    /// Test seam: an upper bound on the published below-eye-line budget,
    /// so hosted tests can model a screen with little room below the eye
    /// line. Production leaves it nil and the screen alone decides.
    var agendaBudgetLimit: Double? {
        didSet {
            updateAgendaBudget()
        }
    }

    private func applyFallbackContentHeight(force: Bool = false) {
        applyContentMetrics(
            CapturePanelContentMetrics(
                idealContentHeight: CapturePanelLayout.panelFallbackContentHeight,
                minimumVisibleContentHeight: CapturePanelLayout.panelFallbackContentHeight
            ),
            force: force
        )
    }

    func makePanelIfNeeded() -> NSPanel {
        if let panel {
            return panel
        }

        let created = Self.makePanel()
        created.delegate = self
        panel = created
        peek.panel = created
        (created as? CapturePanelWindow)?.willChangeFirstResponder = { [weak self] old, new in
            guard let self,
                self.isDraftEditorResponder(old),
                !self.isDraftEditorResponder(new)
            else {
                return
            }
            self.flushTypeAheadHoldBeforeFocusOrDismissal()
        }
        updateAvailableScreenHeight()
        let hostingView = NSHostingView(
            rootView: CapturePanelView(
                model: model,
                eventNotes: eventNotes,
                meetingNotes: meetingNotes
            ) { [weak self] metrics in
                self?.receiveContentMetrics(metrics)
            }
        )
        // Track the SwiftUI fitting size instead of fixing the host: with
        // `[]` oversized SwiftUI content centres inside the smaller host
        // and both the editor and the footer are lost, exactly the idle-
        // agenda screenshot. The controller still pins the window's content
        // min/max to each applied target, and the root view top-anchors,
        // so transient overshoot clips at the bottom with the editor kept.
        hostingView.sizingOptions = [.minSize, .maxSize]
        created.contentView = hostingView
        updateAvailableScreenHeight()
        updateTitlebarSafeAreaInset()
        subscribeToBobVersionStore()
        created.contentView?.layoutSubtreeIfNeeded()
        CaptureEditorTextConfiguration.configureEditorTextViews(
            in: created.contentView,
            panel: created,
            cache: &cachedEditor
        )
        updateAgendaBudget()
        applyLatestContentMetricsIfPossible()
        return created
    }

    /// Publishes the hosting screen's visible height to the model so SwiftUI can budget
    /// the editor against it. Assigns only on an actual change to avoid a metrics
    /// feedback loop; the budget depends on the screen, never on the applied window
    /// height.
    private func updateAvailableScreenHeight(_ height: CGFloat? = nil) {
        let resolved = height
            ?? panel?.screen?.visibleFrame.height
            ?? NSScreen.main?.visibleFrame.height
        guard model.availableScreenHeight != resolved else {
            return
        }
        model.availableScreenHeight = resolved
    }

    /// Publishes the full-size-content panel's titlebar safe-area inset to the
    /// model so measured heights describe the whole content view. Reads the top
    /// safe-area inset the hosting view actually imposes on SwiftUI
    /// (equivalently, the part of the content rect above `contentLayoutRect`).
    /// Assigns only on an actual change to avoid a metrics feedback loop; the
    /// value depends only on the window's style and screen, never on the
    /// applied height, so it cannot oscillate.
    private func updateTitlebarSafeAreaInset() {
        let raw = panel?.contentView?.safeAreaInsets.top ?? 0
        let resolved: CGFloat = raw.isFinite ? max(0, raw) : 0
        if model.titlebarSafeAreaInset != resolved {
            model.titlebarSafeAreaInset = resolved
            // The cached eye line was derived from the old inset: the
            // footer can arrive (via SwiftUI or the test) before the inset
            // settles, so a first derivation with the pre-layout inset
            // would pin every later show to the wrong top (CI: 607 vs 611).
            // Drop it; the next placement re-derives from the fresh inset.
            panelPlacement.invalidate()
        }
        updateTitlebarControlsCenterY()
    }

    /// Publishes the close button's center measured from the content
    /// view's top so the title overlay shares the traffic-lights line.
    /// Assigns only on a change. When the button is absent, falls back
    /// to half of `titlebarSafeAreaInset`.
    private func updateTitlebarControlsCenterY() {
        let resolved: CGFloat
        if let panel,
            let closeButton = panel.standardWindowButton(.closeButton),
            let contentView = panel.contentView
        {
            let buttonInWindow = closeButton.convert(closeButton.bounds, to: nil)
            let contentInWindow = contentView.convert(contentView.bounds, to: nil)
            let fromTop = contentInWindow.maxY - buttonInWindow.midY
            resolved = fromTop.isFinite ? max(0, fromTop) : 0
        } else {
            let inset = model.titlebarSafeAreaInset
            resolved = inset.isFinite && inset > 0 ? inset / 2 : 0
        }
        guard model.titlebarControlsCenterY != resolved else {
            return
        }
        model.titlebarControlsCenterY = resolved
    }

    private func subscribeToBobVersionStore() {
        let store = model.bobVersionStore
        panel?.title = store?.presentation.windowTitle ?? "Bob"
        bobVersionTitleCancellable = store?.$presentation
            .sink { [weak self] presentation in
                self?.panel?.title = presentation.windowTitle
            }
    }

    private static func chromeHeight(for panel: NSPanel) -> CGFloat {
        let referenceContentRect = NSRect(x: 0, y: 0, width: panel.frame.width, height: 100)
        let referenceFrameRect = panel.frameRect(forContentRect: referenceContentRect)
        return referenceFrameRect.height - referenceContentRect.height
    }

    private static let unlimitedVisibleFrame = NSRect(x: -1_000_000, y: -1_000_000, width: 2_000_000, height: 2_000_000)

    static func makePanel() -> NSPanel {
        let panel = CapturePanelWindow(
            contentRect: NSRect(
                origin: .zero,
                size: CapturePanelLayout.panelInitialContentSize
            ),
            styleMask: [
                .nonactivatingPanel,
                .titled,
                .fullSizeContentView,
                .resizable,
            ],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.title = "Bob"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.contentMinSize = CapturePanelLayout.panelMinimumContentSize
        return panel
    }

    static func insertNewlineInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder) else {
            return false
        }

        let menuWasVisible = model.completionResponse != nil || model.picker != nil
        model.dismissCompletion()
        let selection = textView.selectedRange()
        // Inside a sase payload Shift-Return never delegates: a non-empty
        // `%sase:` tail promotes into a child fence split at the caret, and
        // a fence payload takes one plain newline with no bullet assist.
        if selection.length == 0, !textView.hasMarkedText(),
            let edit = model.saseShiftReturnEdit(
                draft: textView.string, caretUTF16: selection.location)
        {
            return applySaseDraftEdit(edit, textView: textView, model: model)
        }
        // A caret that ends a lone `@file` header Bob says still needs its
        // first bullet starts that bullet instead of a bare newline.
        if selection.length == 0,
           !textView.hasMarkedText(),
           let caret = utf8Offset(in: textView.string, utf16Offset: selection.location),
           let insertion = model.listHeaderNewlineInsertion(caretUTF8: caret)
        {
            textView.insertText(insertion, replacementRange: selection)
            return true
        }
        if !menuWasVisible,
            selection.length == 0,
            !textView.hasMarkedText(),
            let caret = utf8Offset(in: textView.string, utf16Offset: selection.location),
            let edit = model.drawerTitleNewlineEdit(in: textView.string, caretUTF8: caret)
        {
            textView.breakUndoCoalescing()
            textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
            textView.breakUndoCoalescing()
            textView.setSelectedRange(
                NSRange(
                    location: edit.replacementRange.location
                        + (edit.replacementText as NSString).length,
                    length: 0
                )
            )
            textView.scrollRangeToVisible(textView.selectedRange())
            model.cancelDrawerTitleExpansionSession()
            return true
        }
        textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        return true
    }

    /// Apply one sase preload or promotion rewrite through `NSTextView` as
    /// a single undoable edit, then adopt the new draft and selection the
    /// way snippet expansion does.
    static func applySaseDraftEdit(
        _ edit: SaseDraftEdit,
        textView: NSTextView,
        model: CapturePanelModel
    ) -> Bool {
        model.dismissCompletion()
        textView.breakUndoCoalescing()
        textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
        textView.setSelectedRange(edit.resultingSelection)
        textView.scrollRangeToVisible(edit.resultingSelection)
        textView.breakUndoCoalescing()
        model.adoptEditorPlainTextIfChanged(textView.string)
        model.syncEditorSelection(utf16Range: edit.resultingSelection, in: textView.string)
        return true
    }

    /// Ctrl-J: resolve a deterministic native text edit, then apply it through
    /// `NSTextView` so undo, IME, and accessibility stay AppKit-owned.
    static func insertBulletNewlineInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder) else {
            return false
        }
        // Template drafts (bob's parse only; ~50ms stale at most) get a plain
        // newline everywhere in the draft: header, template block, and rows.
        // Never decide template syntax locally.
        if model.parsedTemplate != nil {
            guard let edit = CaptureBulletNewlineEditResolver.resolvePlainNewline(
                in: textView.string,
                selectedRange: textView.selectedRange()
            ) else {
                return false
            }
            model.dismissCompletion()
            textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
            textView.setSelectedRange(edit.selectedRange)
            return true
        }
        let selection = textView.selectedRange()
        if selection.length == 0,
            !textView.hasMarkedText(),
            let caret = utf8Offset(in: textView.string, utf16Offset: selection.location),
            let edit = model.drawerTitleNewlineEdit(in: textView.string, caretUTF8: caret)
        {
            textView.breakUndoCoalescing()
            textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
            textView.breakUndoCoalescing()
            textView.setSelectedRange(
                NSRange(
                    location: edit.replacementRange.location
                        + (edit.replacementText as NSString).length,
                    length: 0
                )
            )
            textView.scrollRangeToVisible(textView.selectedRange())
            model.cancelDrawerTitleExpansionSession()
            return true
        }
        if selection.length == 0,
            !textView.hasMarkedText(),
            let caret = utf8Offset(in: textView.string, utf16Offset: selection.location),
            let edit = model.inlineLogNewlineEdit(in: textView.string, caretUTF8: caret)
        {
            model.dismissCompletion()
            textView.breakUndoCoalescing()
            textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
            textView.breakUndoCoalescing()
            textView.setSelectedRange(edit.resultingSelection)
            textView.scrollRangeToVisible(edit.resultingSelection)
            return true
        }
        guard let edit = CaptureBulletNewlineEditResolver.resolve(
            in: textView.string,
                selectedRange: selection
            )
        else {
            return false
        }

        model.dismissCompletion()
        textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
        textView.setSelectedRange(edit.selectedRange)
        return true
    }

    /// Control-T pick: insert the template as one native, undoable
    /// `NSTextView` edit. Empty drafts take bob's `cursor`; a draft that
    /// already has rows keeps the caret, shifted by the insertion.
    static func insertSavedTemplateInEditableTextView(
        _ edit: CaptureTemplateInsertEdit,
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder) else {
            return false
        }
        model.dismissCompletion()
        textView.breakUndoCoalescing()
        textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
        textView.setSelectedRange(edit.resultingSelection)
        textView.scrollRangeToVisible(edit.resultingSelection)
        return true
    }

    /// Ctrl-G U: toggle the case of the physical line(s) the selection touches
    /// through `NSTextView` so undo, IME, and accessibility stay AppKit-owned.
    /// Returns `true` whenever an editable text view holds focus, including a
    /// no-op, so `u` never types.
    static func toggleLineCaseInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder) else {
            return false
        }
        guard !textView.hasMarkedText(),
            let edit = CaptureLineCaseToggle.edit(
                in: textView.string,
                selectedRange: textView.selectedRange()
            )
        else {
            return true
        }

        model.dismissCompletion()
        textView.breakUndoCoalescing()
        textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
        textView.setSelectedRange(edit.resultingSelection)
        textView.scrollRangeToVisible(edit.resultingSelection)
        textView.breakUndoCoalescing()
        return true
    }

    /// Ctrl-Shift-O: insert one blank physical line above the current caret line through
    /// `NSTextView` so undo, IME, and accessibility stay AppKit-owned.
    static func insertLineAboveInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder),
              let edit = CaptureLineAboveEditResolver.resolve(
                in: textView.string,
                selectedRange: textView.selectedRange()
              )
        else {
            return false
        }

        model.dismissCompletion()
        textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
        textView.setSelectedRange(edit.resultingSelection)
        textView.scrollRangeToVisible(edit.resultingSelection)
        return true
    }

    /// Plain Tab, first assist: expand an immediately preceding snippet trigger (`--` ->
    /// em dash today) at a collapsed caret. Returns `false` without changing state
    /// whenever `CaptureSnippetResolver.resolve` declines, so the caller can fall
    /// through to bullet indentation and then to AppKit's normal focus traversal.
    static func applySnippetExpansion(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder),
            !textView.hasMarkedText()
        else {
            return false
        }
        let accepted = model.acceptedSnippetDraft(insteadOf: textView.string)
        let text = accepted?.text ?? textView.string
        let selection = accepted?.selection ?? textView.selectedRange()
        let parse = model.latestParse.flatMap { $0.input == text ? $0 : nil }
        let payload = parse.flatMap { parse in
            SasePayload.at(caretUTF16: selection.location, in: parse)
        }
        let snapshot =
            payload == nil
            ? model.snippetCatalogSnapshot : model.saseSnippetCatalogSnapshot
        let edit = CaptureSnippetResolver.resolve(
            in: text,
            selectedRange: selection,
            snapshot: snapshot,
            parse: parse,
            projectLabelForEntry: { entry in
                guard let payload else { return nil }
                return model.saseLspStore?.boundProject(
                    for: entry,
                    payload: payload,
                    caretUTF16: selection.location,
                    draft: text
                )
            }
        )
        guard let edit else {
            return false
        }

        model.dismissCompletion()
        model.beginProgrammaticSnippetEdit()
        let expandedDraft: String
        if accepted == nil {
            textView.breakUndoCoalescing()
            textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
            expandedDraft = textView.string
        } else {
            expandedDraft = (text as NSString).replacingCharacters(
                in: edit.replacementRange, with: edit.replacementText)
        }
        let paintToken = CaptureSignpost.begin(CaptureSignpost.snippetPaint)
        if accepted == nil {
            textView.setSelectedRange(edit.resultingSelection)
            textView.scrollRangeToVisible(edit.resultingSelection)
            textView.breakUndoCoalescing()
        }
        model.adoptEditorPlainTextIfChanged(expandedDraft)
        model.syncEditorSelection(utf16Range: edit.resultingSelection, in: expandedDraft)
        model.finishProgrammaticSnippetEdit(
            edit,
            previousDraft: text,
            expandedDraft: expandedDraft
        )
        CaptureSignpost.end(paintToken)
        return true
    }

    /// Brings a live snippet up to what the draft editor shows before a key
    /// uses its fields. True when the key meets a live snippet, which then
    /// keeps the key from leaving the editor. Other text views have no say.
    private static func settleSnippet(
        in textView: NSTextView, model: CapturePanelModel
    ) -> Bool {
        guard canBeDraftEditor(textView), !textView.hasMarkedText() else {
            return false
        }
        let hadSnippet = model.isSnippetSessionActive
        let selection = textView.selectedRange()
        model.settleSnippet(
            text: textView.string,
            caretUTF16: selection.length == 0 ? selection.location : nil)
        return hadSnippet
    }

    /// What a snippet key starts from: the live selection, or the accepted
    /// draft's while the editor still shows the text from before that edit.
    private static func snippetSelection(
        in textView: NSTextView, model: CapturePanelModel
    ) -> NSRange {
        model.acceptedSnippetDraft(insteadOf: textView.string)?.selection
            ?? textView.selectedRange()
    }

    private static func selectSnippetField(
        _ selection: NSRange, in textView: NSTextView, model: CapturePanelModel
    ) {
        model.dismissCompletion()
        if let accepted = model.acceptedSnippetDraft(insteadOf: textView.string) {
            model.syncEditorSelection(utf16Range: selection, in: accepted.text)
            return
        }
        textView.setSelectedRange(selection)
        textView.scrollRangeToVisible(selection)
        model.syncEditorSelection(utf16Range: selection, in: textView.string)
    }

    /// Tab to the next field that would move the selection. False when none is
    /// left, so Tab can go on to its next assist.
    static func applySnippetAdvance(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard model.isSnippetSessionActive,
            let textView = editableTextView(firstResponder), canBeDraftEditor(textView),
            let field = model.advanceSnippetSession(
                from: snippetSelection(in: textView, model: model))
        else { return false }
        selectSnippetField(field, in: textView, model: model)
        return true
    }

    /// Shift-Tab: the previous field, else one outdent. A live snippet keeps
    /// the key in the editor even when neither applies.
    static func applySnippetRetreat(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        let token = CaptureSignpost.begin(CaptureSignpost.snippetTab)
        defer { CaptureSignpost.end(token) }
        guard let textView = editableTextView(firstResponder) else {
            return model.isSnippetSessionActive
        }
        let hadSnippet = settleSnippet(in: textView, model: model)
        if model.isSnippetSessionActive, canBeDraftEditor(textView),
            let field = model.retreatSnippetSession(
                from: snippetSelection(in: textView, model: model))
        {
            selectSnippetField(field, in: textView, model: model)
            return true
        }
        return applyBulletIndentation(.decrease, firstResponder: firstResponder, model: model)
            || hadSnippet
    }

    /// Close-list auto-comma: insert `,` before a digit typed right after
    /// a close task number. Returns `false` without changing state whenever
    /// the model declines, so the key event falls through to AppKit and the
    /// digit types natively. Goes through `NSTextView` to keep undo, IME,
    /// and accessibility native.
    static func insertCloseTaskNumberInEditableTextView(
        _ digit: String,
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        model.requestCloseListAssistParse()
        guard let textView = editableTextView(firstResponder),
              !textView.hasMarkedText(),
              let edit = model.closeTaskCommaEdit(
                typed: digit,
                text: textView.string,
                selectedRange: textView.selectedRange()
              )
        else {
            return false
        }

        let commaLocation = edit.replacementRange.location
        textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
        textView.setSelectedRange(edit.resultingSelection)
        model.recordCloseTaskCommaInsertion(
            commaLocation: commaLocation,
            digit: digit,
            resultingText: textView.string
        )
        return true
    }

    /// Returns true only when Bob's current parse marks a complete relation
    /// token as ending at this caret. The spans are a send filter; the Mac
    /// never recognizes or edits relation syntax itself.
    static func relationTokenEndsAtCaret(
        text: String,
        caretUTF8: Int,
        parse: CaptureParseResponse?
    ) -> Bool {
        guard let parse,
              parse.input == text,
              caretUTF8 >= 0,
              caretUTF8 <= text.utf8.count
        else {
            return false
        }
        let bytes = Array(text.utf8)
        return parse.spans.contains { span in
            guard span.start >= 0, span.end >= span.start, span.end <= bytes.count else {
                return false
            }
            if span.kind == "relation_block_id" {
                return span.end == caretUTF8
            }
            guard span.kind == "relation_label" else {
                return false
            }
            // Bob's label span excludes surrounding quotes. A quoted label
            // ends one byte after that span; an open quote is not complete.
            if span.start > 0, bytes[span.start - 1] == 0x22 {
                return span.end < bytes.count
                    && bytes[span.end] == 0x22
                    && span.end + 1 == caretUTF8
            }
            return span.end == caretUTF8
        }
    }

    /// Lexical send filter for close-outcome `x`/`s`, including sized prefixes:
    /// a strict superset of Bob's slots. Bob still decides every alias.
    static func closeAliasPrefilterAllows(text: String, caretUTF8: Int) -> Bool {
        guard caretUTF8 > 0, caretUTF8 <= text.utf8.count else {
            return false
        }
        let bytes = Array(text.utf8)
        let previous = bytes[caretUTF8 - 1]
        let previousIsAliasAdjacent = previous == 0x78
            || (previous >= 0x30 && previous <= 0x39)
            || previous == 0x3D
            || previous == 0x21
            || previous == 0x2A
            || previous == 0x7E
        guard previousIsAliasAdjacent else {
            return false
        }
        guard let caretIndex = String.Index(
            text.utf8.index(text.utf8.startIndex, offsetBy: caretUTF8),
            within: text
        ) else {
            return false
        }
        let prefix = String(text[..<caretIndex])
        let lineBeforeCaret = prefix.components(separatedBy: CharacterSet.newlines).last ?? ""
        if lineBeforeCaret.hasPrefix("x") {
            return true
        }
        return lineBeforeCaret.contains(" x")
            || lineBeforeCaret.contains("\tx")
            || lineBeforeCaret.contains("=x")
            || lineBeforeCaret.range(
                of: "(^|[ \\t=])[0-9]{1,2}x",
                options: .regularExpression
            ) != nil
    }

    /// Records a one-shot rewrite-lane separator gesture or sigil alias
    /// (`:`, `^`, `+`, `|`, `,`, `.`, `;`, `\\`, `/`, segment `-`, relation `=`,
    /// a glued relation `~`, or close-outcome `x` / `s`) when
    /// the focused main draft editor can insert that character natively.
    /// The key event still reaches AppKit; the model consumes the
    /// intent from the resulting text change.
    /// Modal fields, shortcuts, IME, and non-collapsed selections leave the
    /// event alone.
    static func noteSeparatorToggleIntentIfEligible(
        event: NSEvent,
        firstResponder: NSResponder?,
        model: CapturePanelModel,
        modalFieldActive: Bool
    ) {
        guard !modalFieldActive,
              let characters = event.characters,
              let textView = editableTextView(firstResponder),
              !textView.hasMarkedText()
        else {
            return
        }
        if characters == "\\" {
            guard CaptureKeyCommandRouter.isTypedBackslash(
                event: event,
                modifiers: event.modifierFlags.intersection(
                    .deviceIndependentFlagsMask
                )
            ) else {
                return
            }
        } else if characters == "/" {
            guard CaptureKeyCommandRouter.isTypedSlash(
                event: event,
                modifiers: event.modifierFlags.intersection(
                    .deviceIndependentFlagsMask
                )
            ) else {
                return
            }
        } else if characters == "x" || characters == "s" {
            guard !event.isARepeat,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty
            else {
                return
            }
        } else {
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                characters == ":" || characters == "^" || characters == "+"
                    || characters == "|" || characters == "," || characters == "."
                    || characters == ";" || characters == "-" || characters == "="
                    || characters == "~"
            else {
                return
            }
        }
        let selection = textView.selectedRange()
        guard selection.length == 0 else {
            return
        }
        guard let caretUTF8 = utf8Offset(
            in: textView.string,
            utf16Offset: selection.location
        ) else {
            return
        }
        if characters == "x" || characters == "s" {
            guard Self.closeAliasPrefilterAllows(text: textView.string, caretUTF8: caretUTF8) else {
                return
            }
            guard model.closeAliasForwardingAllowed() else {
                model.noteCloseAliasBlocked()
                return
            }
        }
        let relationTokenEndsHere = relationTokenEndsAtCaret(
            text: textView.string,
            caretUTF8: caretUTF8,
            parse: model.latestParse
        )
        if characters == "=" {
            let nsText = textView.string as NSString
            let previous: unichar? = selection.location > 0 && selection.location <= nsText.length
                ? nsText.character(at: selection.location - 1)
                : nil
            let followsAliasPosition = previous == 0x20 || previous == 0x09 || previous == 0x7E
            guard followsAliasPosition || relationTokenEndsHere else {
                return
            }
        } else if characters == "~", !relationTokenEndsHere {
            return
        }
        model.noteSeparatorToggleIntent(
            typed: characters,
            text: textView.string,
            selectedRange: selection,
            timestamp: event.timestamp,
            expectsRelationDirectionToggle: (characters == "=" || characters == "~")
                && relationTokenEndsHere
        )
    }

    /// Applies Bob's one covering native replacement through `NSTextView` so
    /// undo, IME, and accessibility stay AppKit-owned. Returns false without
    /// changing state when the focused editor is missing, composing, or no
    /// longer showing the draft Bob rewrote.
    static func applySeparatorToggleInEditableTextView(
        _ edit: CaptureNativeRewriteEdit,
        firstResponder: NSResponder?
    ) -> Bool {
        guard let textView = editableTextView(firstResponder) else {
            return false
        }
        return applyNativeRewrite(edit, in: textView)
    }

    private static func applyNativeRewrite(
        _ edit: CaptureNativeRewriteEdit,
        in textView: NSTextView
    ) -> Bool {
        guard !textView.hasMarkedText(),
            textView.string == edit.expectedDraft
        else {
            return false
        }
        let selection = textView.selectedRange()
        guard selection.length == 0 || edit.restoresCaretOnUndo else {
            return false
        }
        if let expectedSelection = edit.expectedSelection,
            selection != expectedSelection
        {
            return false
        }
        // End the typed key's coalesced typing run first, so the swap is
        // its own undo step: Undo restores the literal post-key draft and
        // Redo replays exactly this replacement.
        textView.breakUndoCoalescing()
        if edit.restoresCaretOnUndo {
            registerCaret(onUndo: edit.undoSelection ?? selection, onRedo: nil, in: textView)
        }
        textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
        if edit.restoresCaretOnUndo {
            registerCaret(onUndo: nil, onRedo: edit.resultingSelection, in: textView)
        }
        textView.setSelectedRange(edit.resultingSelection)
        textView.scrollRangeToVisible(edit.resultingSelection)
        guard textView.string == edit.resultingDraft else {
            return false
        }
        finishNativeRewrite(textView, closeUndoGroupAfter: edit.closeUndoGroupAfter)
        return true
    }

    /// Joins the current undo group. Undo runs a group backwards, so an entry
    /// made before the text edit runs last on ⌘Z, and one made after it runs
    /// last on redo. Each entry registers its mirror to keep that order.
    private static func registerCaret(
        onUndo: NSRange?, onRedo: NSRange?, in textView: NSTextView
    ) {
        textView.undoManager?.registerUndo(withTarget: textView) { textView in
            MainActor.assumeIsolated {
                registerCaret(onUndo: onRedo, onRedo: onUndo, in: textView)
                if let onUndo { textView.setSelectedRange(onUndo) }
            }
        }
    }

    /// Close the current `groupsByEvent` undo group so the native insert just
    /// registered is one ⌘Z, then open a fresh group for the next edit in this
    /// event. `breakUndoCoalescing` only splits NSTextView typing coalescing;
    /// two synchronous `insertText` calls still share one run-loop group.
    /// Call this *between* two inserts, never after the last edit of an event.
    static func closeUndoGroupForNextEdit(_ textView: NSTextView) {
        textView.breakUndoCoalescing()
        guard let undoManager = textView.undoManager, undoManager.groupingLevel > 0 else {
            return
        }
        undoManager.endUndoGrouping()
        undoManager.beginUndoGrouping()
    }

    private static func finishNativeRewrite(
        _ textView: NSTextView,
        closeUndoGroupAfter: Bool
    ) {
        if closeUndoGroupAfter {
            closeUndoGroupForNextEdit(textView)
        } else {
            textView.breakUndoCoalescing()
        }
    }

    /// Applies a block-ID splice to the draft editor even when the picker
    /// filter has focus. Finds the cached editor first, then searches the
    /// panel content for an editable text view showing the expected draft.
    /// Returns false without changing state when no editor matches, the
    /// editor is composing, or the draft moved under the picker.
    static func applyNativeRewriteToDraftEditor(
        _ edit: CaptureNativeRewriteEdit,
        panel: NSPanel?,
        cachedEditor: NSTextView?
    ) -> Bool {
        if let cached = cachedEditor,
            cached.window === panel,
            applyNativeRewrite(edit, in: cached)
        {
            panel?.makeFirstResponder(cached)
            return true
        }
        guard let content = panel?.contentView,
            let editor = findDraftEditor(
                matching: edit.expectedDraft,
                in: content
            ),
            applyNativeRewrite(edit, in: editor)
        else {
            return false
        }
        panel?.makeFirstResponder(editor)
        return true
    }

    static func draftEditorTextView(
        panel: NSPanel?,
        cachedEditor: NSTextView?,
        expectedText: String
    ) -> NSTextView? {
        if let cached = cachedEditor,
            cached.window === panel,
            cached.isEditable,
            !cached.isFieldEditor
        {
            return cached
        }
        if let direct = panel?.contentView as? NSTextView,
            direct.isEditable,
            !direct.isFieldEditor
        {
            return direct
        }
        if let found = findDraftEditor(matching: expectedText, in: panel?.contentView) {
            return found
        }
        return findFirstDraftEditor(in: panel?.contentView)
    }

    /// Depth-first search for an editable text view showing `expected`.
    private static func findDraftEditor(matching expected: String, in view: NSView?) -> NSTextView? {
        guard let view else {
            return nil
        }
        if let textView = view as? NSTextView,
           canBeDraftEditor(textView),
           !textView.hasMarkedText(),
           textView.string == expected
        {
            return textView
        }
        for subview in view.subviews {
            if let found = findDraftEditor(matching: expected, in: subview) {
                return found
            }
        }
        return nil
    }

    private static func findFirstDraftEditor(in view: NSView?) -> NSTextView? {
        guard let view else {
            return nil
        }
        if let textView = view as? NSTextView, canBeDraftEditor(textView) {
            return textView
        }
        for subview in view.subviews {
            if let found = findFirstDraftEditor(in: subview) {
                return found
            }
        }
        return nil
    }

    /// Backspace for an assist-generated `,<digit>` pair: with an editable
    /// text view, no marked text, and a collapsed caret immediately after an
    /// intact recorded pair, deletes both characters as one native edit and
    /// consumes its provenance. Returns `false` otherwise so empty-bullet
    /// deletion and then AppKit own the key.
    static func deleteCloseTaskCommaInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder),
              !textView.hasMarkedText()
        else {
            return false
        }
        let selection = textView.selectedRange()
        guard selection.length == 0 else {
            return false
        }
        let text = textView.string
        guard let deletionRange = model.closeTaskCommaBackspaceDeletionRange(
            caretLocation: selection.location,
            text: text
        ) else {
            return false
        }
        model.dismissCompletion()
        guard model.consumeCloseTaskCommaBackspace(
            caretLocation: selection.location,
            text: text
        ) != nil else {
            return false
        }
        textView.insertText("", replacementRange: deletionRange)
        textView.setSelectedRange(NSRange(location: deletionRange.location, length: 0))
        textView.scrollRangeToVisible(NSRange(location: deletionRange.location, length: 0))
        return true
    }

    /// Plain Tab's full ordered editor-assist chain, the same inside and
    /// outside a recipe: expand a trigger, go to the next snippet field, load a
    /// saved recipe into an empty tail, then indent the continuation bullet.
    /// Expansion comes first so a trigger typed in a field nests. Returns
    /// `false` when nothing acted and no snippet was live, so the key falls
    /// through to AppKit's normal focus traversal.
    static func applyTabEditorAssist(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        let token = CaptureSignpost.begin(CaptureSignpost.snippetTab)
        defer { CaptureSignpost.end(token) }
        if model.saseCompletionVisible {
            return false
        }
        guard let textView = editableTextView(firstResponder) else {
            return model.isSnippetSessionActive
        }
        let hadSnippet = settleSnippet(in: textView, model: model)
        if model.isSnippetSessionActive, canBeDraftEditor(textView) {
            model.leaveSnippetSession(outside: snippetSelection(in: textView, model: model))
        }
        if applySnippetExpansion(firstResponder: firstResponder, model: model)
            || applySnippetAdvance(firstResponder: firstResponder, model: model)
        {
            return true
        }
        if model.isCaretInSasePayload,
            !textView.hasMarkedText(),
            textView.selectedRange().length == 0,
            let edit = model.saseEmptyTailPreloadEdit(
                draft: textView.string,
                caretUTF16: textView.selectedRange().location)
        {
            return applySaseDraftEdit(edit, textView: textView, model: model)
        }
        return applyBulletIndentation(.increase, firstResponder: firstResponder, model: model)
            || hadSnippet
    }

    /// Tab/Shift-Tab: indent or outdent the continuation bullet row the caret sits on
    /// in two-space steps, increasing only up to the previous row's depth plus two
    /// spaces and decreasing from any even depth of two or more. Returns `false`
    /// without changing state whenever
    /// `bulletIndentationEdit(direction:in:selectedRange:)` declines, so the key
    /// event falls through to AppKit's normal focus traversal.
    static func applyBulletIndentation(
        _ direction: CaptureBulletIndentationDirection,
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder) else {
            return false
        }
        let accepted = model.acceptedSnippetDraft(insteadOf: textView.string)
        guard
            let edit = bulletIndentationEdit(
                direction: direction,
                in: (accepted?.text ?? textView.string) as NSString,
                selectedRange: accepted?.selection ?? textView.selectedRange()
            )
        else {
            return false
        }

        model.dismissCompletion()
        if accepted != nil {
            model.editAcceptedSnippetDraft(
                replacing: edit.replacementRange, with: edit.replacementText,
                selecting: edit.resultingSelection)
            return true
        }
        textView.insertText(edit.replacementText, replacementRange: edit.replacementRange)
        textView.setSelectedRange(edit.resultingSelection)
        return true
    }

    /// Resolves the bounded source edit for one continuation bullet row, or `nil` when
    /// the selection or line is out of scope. This is a pure, deterministic helper: it
    /// only recognizes even ASCII-space authored prefixes and never inspects route
    /// markers, parses JSON, or infers capture output. Bob's own parse remains
    /// authoritative for contextual validity.
    nonisolated static func bulletIndentationEdit(
        direction: CaptureBulletIndentationDirection,
        in text: NSString,
        selectedRange: NSRange
    ) -> CaptureBulletIndentationEdit? {
        var lineStart = 0
        var contentsEnd = 0
        text.getLineStart(
            &lineStart,
            end: nil,
            contentsEnd: &contentsEnd,
            for: NSRange(location: selectedRange.location, length: 0)
        )

        // Never transform physical line 1 (the captured parent), and decline a
        // selection that spans more than one physical line or includes a delimiter.
        guard lineStart > 0, NSMaxRange(selectedRange) <= contentsEnd else {
            return nil
        }

        let lineRange = NSRange(location: lineStart, length: contentsEnd - lineStart)
        let lineText = text.substring(with: lineRange) as NSString
        guard let currentSpaces = authoredBulletLeadingSpaces(lineText) else {
            return nil
        }

        switch direction {
        case .increase:
            let previousSpaces = previousAuthoredBulletLeadingSpaces(in: text, lineStart: lineStart)
            let maxSpaces = previousSpaces + 2
            guard currentSpaces + 2 <= maxSpaces else {
                return nil
            }
            return CaptureBulletIndentationEdit(
                replacementRange: NSRange(location: lineStart, length: 0),
                replacementText: "  ",
                resultingSelection: NSRange(
                    location: selectedRange.location + 2,
                    length: selectedRange.length
                )
            )
        case .decrease:
            guard currentSpaces >= 2 else {
                return nil
            }
            let deletionRange = NSRange(location: lineStart, length: 2)
            let newLocation = clampedOffset(selectedRange.location, removing: deletionRange)
            let newEnd = clampedOffset(NSMaxRange(selectedRange), removing: deletionRange)
            return CaptureBulletIndentationEdit(
                replacementRange: deletionRange,
                replacementText: "",
                resultingSelection: NSRange(location: newLocation, length: newEnd - newLocation)
            )
        }
    }

    // Transforms a selection endpoint through a two-character prefix deletion, clamping
    // an endpoint that sat inside the removed prefix to the new line start.
    private nonisolated static func clampedOffset(_ offset: Int, removing range: NSRange) -> Int {
        if offset <= range.location {
            return offset
        }
        if offset >= NSMaxRange(range) {
            return offset - range.length
        }
        return range.location
    }

    /// Even ASCII-space count of an authored `-`/`*`/`+` row, or `nil` for prose,
    /// `-body`, blank rows, leading tabs, and odd-space indents.
    private nonisolated static func authoredBulletLeadingSpaces(_ lineText: NSString) -> Int? {
        var leadingSpaces = 0
        while leadingSpaces < lineText.length,
              lineText.character(at: leadingSpaces) == Self.asciiSpace
        {
            leadingSpaces += 1
        }
        guard leadingSpaces % 2 == 0, leadingSpaces < lineText.length else {
            return nil
        }
        guard Self.isBulletMarkerCharacter(lineText.character(at: leadingSpaces)) else {
            return nil
        }

        let afterMarker = leadingSpaces + 1
        guard afterMarker < lineText.length else {
            return leadingSpaces
        }
        let nextCharacter = lineText.character(at: afterMarker)
        guard nextCharacter == Self.asciiSpace || nextCharacter == Self.asciiTab else {
            return nil
        }
        return leadingSpaces
    }

    /// Leading spaces of the preceding physical line when it is an authored bullet;
    /// non-bullet previous rows, including the captured parent, count as depth 0.
    private nonisolated static func previousAuthoredBulletLeadingSpaces(
        in text: NSString,
        lineStart: Int
    ) -> Int {
        guard lineStart > 0 else {
            return 0
        }
        var previousStart = 0
        var previousContentsEnd = 0
        text.getLineStart(
            &previousStart,
            end: nil,
            contentsEnd: &previousContentsEnd,
            for: NSRange(location: lineStart - 1, length: 0)
        )
        let previousRange = NSRange(
            location: previousStart,
            length: previousContentsEnd - previousStart
        )
        let previousLine = text.substring(with: previousRange) as NSString
        return authoredBulletLeadingSpaces(previousLine) ?? 0
    }

    private nonisolated static func isBulletMarkerCharacter(_ character: unichar) -> Bool {
        character == Self.hyphen || character == Self.asterisk || character == Self.plus
    }

    private nonisolated static let asciiSpace: unichar = 0x20
    private nonisolated static let asciiTab: unichar = 0x09
    private nonisolated static let hyphen: unichar = 0x2D
    private nonisolated static let asterisk: unichar = 0x2A
    private nonisolated static let plus: unichar = 0x2B

    /// Ctrl-A / Ctrl-E target for a collapsed caret. A caret already on the requested edge
    /// steps to the adjacent line, and wraps around the draft: `.beginning` from the first
    /// physical line to the last, `.end` from the last to the first. Returns the new caret
    /// location, or `nil` when the key should fall through to AppKit: a non-collapsed
    /// selection, an out-of-bounds selection, or a caret already on the requested edge of
    /// a draft with a single line, where there is no other line to go to.
    ///
    /// "Line" means a physical line as `NSString.getLineStart(_:end:contentsEnd:for:)`
    /// defines it, matching Ctrl-U, Ctrl-J, and Tab bullet indentation. Working from
    /// `lineStart` / `contentsEnd` / `lineEnd` rather than from raw offsets keeps this
    /// correct for CRLF terminators and for a draft that ends in a newline.
    nonisolated static func lineEdgeCyclingLocation(
        _ edge: CaptureLineEdge,
        in text: NSString,
        selectedRange: NSRange
    ) -> Int? {
        guard selectedRange.location >= 0,
              selectedRange.length == 0,
              selectedRange.location <= text.length
        else {
            return nil
        }

        var lineStart = 0
        var lineEnd = 0
        var contentsEnd = 0
        text.getLineStart(
            &lineStart,
            end: &lineEnd,
            contentsEnd: &contentsEnd,
            for: NSRange(location: selectedRange.location, length: 0)
        )

        switch edge {
        case .beginning:
            if selectedRange.location > lineStart {
                return lineStart
            }
            // A previous line exists exactly when this one does not start the draft. The
            // first line wraps to the last. `text.length` is always on the last line, even
            // when a trailing newline leaves that line empty.
            guard lineStart > 0 else {
                var lastLineStart = 0
                text.getLineStart(
                    &lastLineStart,
                    end: nil,
                    contentsEnd: nil,
                    for: NSRange(location: text.length, length: 0)
                )
                return lastLineStart > 0 ? lastLineStart : nil
            }
            var previousLineStart = 0
            text.getLineStart(
                &previousLineStart,
                end: nil,
                contentsEnd: nil,
                for: NSRange(location: lineStart - 1, length: 0)
            )
            return previousLineStart
        case .end:
            if selectedRange.location < contentsEnd {
                return contentsEnd
            }
            // A next line exists exactly when this one carries a terminator; the draft's
            // final line has `contentsEnd == lineEnd`. That last line wraps to the first,
            // unless it is the only line.
            guard contentsEnd < lineEnd else {
                guard lineStart > 0 else {
                    return nil
                }
                var firstContentsEnd = 0
                text.getLineStart(
                    nil,
                    end: nil,
                    contentsEnd: &firstContentsEnd,
                    for: NSRange(location: 0, length: 0)
                )
                return firstContentsEnd
            }
            let nextLineStart = lineEnd
            // A draft ending in a newline has an empty final line whose start, contents
            // end, and end all equal the length.
            guard nextLineStart < text.length else {
                return nextLineStart
            }
            var nextContentsEnd = 0
            text.getLineStart(
                nil,
                end: nil,
                contentsEnd: &nextContentsEnd,
                for: NSRange(location: nextLineStart, length: 0)
            )
            return nextContentsEnd
        }
    }

    /// Ctrl-Shift-J / Ctrl-Shift-K target. Returns the new collapsed caret location and the goal
    /// column to carry forward, or `nil` when there is no adjacent physical line -- the
    /// last line for `.next`, the first line for `.previous` -- or when the selection is
    /// out of bounds. Unlike `lineEdgeCyclingLocation`, `nil` does **not** mean "fall
    /// through to AppKit": see `moveVertically(_:firstResponder:)`.
    ///
    /// A non-collapsed selection collapses toward the direction of travel first, so
    /// `.next` measures its column from the selection's end and `.previous` from its
    /// start.
    ///
    /// The column is the UTF-16 offset from the physical line's start, and it is clamped
    /// to the target line's `contentsEnd` so the caret never lands on or past a line
    /// terminator. A clamped target that would split a surrogate pair or a combining
    /// sequence snaps back to that sequence's start.
    ///
    /// "Line" means a physical line as `NSString.getLineStart(_:end:contentsEnd:for:)`
    /// defines it, matching Ctrl-J, Ctrl-U, and Ctrl-A/Ctrl-E. Working from `lineStart` /
    /// `contentsEnd` / `lineEnd` rather than from raw offsets keeps this correct for CRLF
    /// terminators and for a draft that ends in a newline.
    nonisolated static func verticalMovementTarget(
        _ direction: CaptureVerticalDirection,
        in text: NSString,
        selectedRange: NSRange,
        goalColumn: Int?
    ) -> CaptureVerticalMove? {
        guard selectedRange.location >= 0,
              selectedRange.length >= 0,
              selectedRange.location + selectedRange.length <= text.length
        else {
            return nil
        }

        let anchor = direction == .next ? NSMaxRange(selectedRange) : selectedRange.location

        var lineStart = 0
        var lineEnd = 0
        var contentsEnd = 0
        text.getLineStart(
            &lineStart,
            end: &lineEnd,
            contentsEnd: &contentsEnd,
            for: NSRange(location: anchor, length: 0)
        )

        let column = goalColumn ?? (anchor - lineStart)

        var targetStart = 0
        var targetContentsEnd = 0
        switch direction {
        case .previous:
            // A previous line exists exactly when this one does not start the draft.
            guard lineStart > 0 else {
                return nil
            }
            text.getLineStart(
                &targetStart,
                end: nil,
                contentsEnd: &targetContentsEnd,
                for: NSRange(location: lineStart - 1, length: 0)
            )
        case .next:
            // A next line exists exactly when this one carries a terminator; the draft's
            // final line has `contentsEnd == lineEnd`.
            guard contentsEnd < lineEnd else {
                return nil
            }
            targetStart = lineEnd
            if targetStart >= text.length {
                // A draft ending in a newline has an empty final line whose start,
                // contents end, and end all equal the length.
                targetContentsEnd = targetStart
            } else {
                text.getLineStart(
                    nil,
                    end: nil,
                    contentsEnd: &targetContentsEnd,
                    for: NSRange(location: targetStart, length: 0)
                )
            }
        }

        var location = min(targetStart + column, targetContentsEnd)
        if location > targetStart, location < targetContentsEnd {
            let composed = text.rangeOfComposedCharacterSequence(at: location)
            if composed.location < location {
                location = composed.location
            }
        }
        return CaptureVerticalMove(location: location, goalColumn: column)
    }

    /// Ctrl-U fallback: the range of the previous physical line, including its terminator,
    /// for a collapsed caret that already sits at the start of its own physical line --
    /// the state where deleting to the beginning of the line would remove nothing.
    ///
    /// Returns `nil` whenever the ordinary deletion still has work to do or there is no
    /// line above, so the caller falls through to AppKit's native
    /// `deleteToBeginningOfLine:`: a non-collapsed selection, an out-of-bounds selection, a
    /// caret past column zero, or a caret on the draft's first line.
    ///
    /// "Line" means a physical line as `NSString.getLineStart(_:end:contentsEnd:for:)`
    /// defines it, matching Ctrl-J, Ctrl-A/Ctrl-E, and Tab bullet indentation. Taking the
    /// previous line as `[previousLineStart, lineStart)` rather than as raw offset
    /// arithmetic keeps this correct for CRLF terminators, for blank lines, and for a draft
    /// that ends in a newline.
    nonisolated static func previousLineDeletionRange(
        in text: NSString,
        selectedRange: NSRange
    ) -> NSRange? {
        guard selectedRange.length == 0,
              selectedRange.location > 0,
              selectedRange.location <= text.length
        else {
            return nil
        }

        var lineStart = 0
        text.getLineStart(
            &lineStart,
            end: nil,
            contentsEnd: nil,
            for: NSRange(location: selectedRange.location, length: 0)
        )
        // Anything left before the caret on this line is the ordinary Ctrl-U deletion.
        guard selectedRange.location == lineStart else {
            return nil
        }

        // `location > 0` already guarantees `lineStart > 0`, so a previous line exists.
        var previousLineStart = 0
        text.getLineStart(
            &previousLineStart,
            end: nil,
            contentsEnd: nil,
            for: NSRange(location: lineStart - 1, length: 0)
        )
        return NSRange(location: previousLineStart, length: lineStart - previousLineStart)
    }

    /// Ctrl-U: delete from the caret to the beginning of the current physical line. When
    /// the caret is already at that line's start -- where the ordinary deletion would
    /// remove nothing -- delete the whole previous physical line instead, so repeated
    /// presses walk up the draft line by line and stop on the first line. The ordinary
    /// branch stays AppKit's native deletion so line boundaries, undo, IME, and
    /// accessibility remain owned by the text system.
    static func deleteToBeginningOfLineInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder) else {
            return false
        }

        model.dismissCompletion()

        if let deletionRange = previousLineDeletionRange(
            in: textView.string as NSString,
            selectedRange: textView.selectedRange()
        ) {
            textView.insertText("", replacementRange: deletionRange)
            textView.scrollRangeToVisible(NSRange(location: deletionRange.location, length: 0))
            return true
        }

        textView.doCommand(by: Selector(("deleteToBeginningOfLine:")))
        return true
    }

    /// Ctrl-A / Ctrl-E: move the caret to a physical-line edge, stepping to the adjacent
    /// line when it is already there and wrapping between the draft's first and last lines.
    /// Returns `false` without changing state whenever `lineEdgeCyclingLocation` declines
    /// -- at an edge, only when the draft has a single line -- so the key event falls
    /// through to AppKit's native paragraph movement. This never dismisses completion: a
    /// caret move is not an edit, and `editorSelectionDidChange` re-anchors the completion
    /// list at the new caret on its own.
    static func moveLineEdge(
        _ edge: CaptureLineEdge,
        firstResponder: NSResponder?
    ) -> Bool {
        guard let textView = editableTextView(firstResponder),
              let location = lineEdgeCyclingLocation(
                edge,
                in: textView.string as NSString,
                selectedRange: textView.selectedRange()
              )
        else {
            return false
        }

        let target = NSRange(location: location, length: 0)
        textView.setSelectedRange(target)
        textView.scrollRangeToVisible(target)
        return true
    }

    /// Ctrl-Shift-J / Ctrl-Shift-K: move the caret to the next / previous physical line,
    /// keeping the column across consecutive presses. Returns `true` whenever the draft's
    /// text view holds focus, **including** when the move declines at the first or last
    /// line: Ctrl-Shift-K is consumed at the first line so the binding stays symmetric
    /// with Ctrl-Shift-J and a declined upward move cannot reach an unexpected native
    /// command. Exact Ctrl-K is not claimed by this keymap. Returns `false` only when
    /// there is no editable text view to move in, where falling through is harmless.
    /// Like Ctrl-A/Ctrl-E this never dismisses completion: a caret move is not an edit,
    /// and `editorSelectionDidChange` re-anchors the completion list at the new caret on
    /// its own.
    func moveVertically(
        _ direction: CaptureVerticalDirection,
        firstResponder: NSResponder?
    ) -> Bool {
        guard let textView = Self.editableTextView(firstResponder) else {
            verticalMovementGoal = nil
            return false
        }

        let selection = textView.selectedRange()
        let carriedColumn = verticalMovementGoal.flatMap {
            $0.caret == selection ? $0.column : nil
        }

        guard let move = Self.verticalMovementTarget(
            direction,
            in: textView.string as NSString,
            selectedRange: selection,
            goalColumn: carriedColumn
        ) else {
            // The caret did not move, so any carried goal stays valid and a press back the
            // other way still restores the column.
            return true
        }

        let target = NSRange(location: move.location, length: 0)
        textView.setSelectedRange(target)
        textView.scrollRangeToVisible(target)
        verticalMovementGoal = (column: move.goalColumn, caret: target)
        return true
    }

    /// Ctrl-L / Ctrl-H / Ctrl-Shift-L / Ctrl-Shift-H: move the caret by one vim-style
    /// word (`W` / `B` / `w` / `b`). Returns `true` whenever the draft's text view holds
    /// focus, **including** when the move declines at the start or end of the draft or
    /// the target is invalid: a declined motion must never reach AppKit's Ctrl-H
    /// `deleteBackward:` or Ctrl-L binding. Returns `false` only when there is no
    /// editable text view to move in, where falling through is harmless. Like Ctrl-A /
    /// Ctrl-E this never dismisses completion: a caret move is not an edit, and
    /// `editorSelectionDidChange` re-anchors the completion list at the new caret on
    /// its own.
    static func moveByWord(
        _ direction: CaptureWordMotion.Direction,
        _ unit: CaptureWordMotion.Unit,
        firstResponder: NSResponder?
    ) -> Bool {
        guard let textView = editableTextView(firstResponder) else {
            return false
        }
        let selection = textView.selectedRange()
        guard
            let target = CaptureWordMotion.targetLocation(
                direction,
                unit,
                in: textView.string,
                selectedRange: selection
            )
        else {
            return true
        }
        let collapsed = NSRange(location: target, length: 0)
        if collapsed != selection {
            // Motions must not leave an undo step even if AppKit treats the
            // selection change as an edit.
            let undoManager = textView.undoManager
            undoManager?.disableUndoRegistration()
            textView.setSelectedRange(collapsed)
            textView.scrollRangeToVisible(collapsed)
            undoManager?.enableUndoRegistration()
        }
        return true
    }

    /// Backspace: remove an unused `- ` placeholder row in one action. Returns `false`
    /// whenever `emptyBulletRowDeletionRange(in:)` declines, so ordinary Backspace
    /// behavior stays AppKit's.
    static func deleteEmptyBulletRowInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder),
              let deletionRange = emptyBulletRowDeletionRange(in: textView)
        else {
            return false
        }

        model.dismissCompletion()
        textView.insertText("", replacementRange: deletionRange)
        return true
    }

    /// Backspace: delete an empty `****` drawer skeleton in one native edit,
    /// preserving the bullet prefix and one-step undo.
    static func deleteDrawerMarkerInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder),
              !textView.hasMarkedText()
        else {
            return false
        }
        let selection = textView.selectedRange()
        guard selection.length == 0,
              let deletionRange = model.consumeDrawerMarkerBackspace(
                  caretLocation: selection.location,
                  text: textView.string
              )
        else {
            return false
        }

        model.dismissCompletion()
        textView.breakUndoCoalescing()
        textView.insertText("", replacementRange: deletionRange)
        textView.breakUndoCoalescing()
        return true
    }

    /// Backspace: peel an untouched unique-prefix expansion back to Bob's
    /// `peel` text in one undoable native edit. First in the
    /// `.deleteBackward` chain; the edit's own analysis reopens the menu.
    static func peelTypeExpansionInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder),
              textView.isEditable,
              !textView.hasMarkedText()
        else {
            return false
        }
        let selection = textView.selectedRange()
        guard selection.length == 0,
              let peel = model.consumeTypeExpansionBackspace(
                  caretLocation: selection.location,
                  text: textView.string
              )
        else {
            return false
        }

        model.dismissCompletion()
        textView.breakUndoCoalescing()
        textView.insertText(peel.text, replacementRange: peel.range)
        let caret = NSRange(location: peel.caretUTF16, length: 0)
        textView.setSelectedRange(caret)
        textView.scrollRangeToVisible(caret)
        textView.breakUndoCoalescing()
        return true
    }

    /// Backspace: delete an untouched type lead in one native edit so Undo
    /// restores the lead. Runs right after the expansion peel.
    static func deleteTypeLeadInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder),
              textView.isEditable,
              !textView.hasMarkedText()
        else {
            return false
        }
        let selection = textView.selectedRange()
        guard selection.length == 0,
              let deletion = model.consumeTypeLeadBackspace(
                  caretLocation: selection.location,
                  text: textView.string
              )
        else {
            return false
        }

        model.dismissCompletion()
        textView.breakUndoCoalescing()
        textView.insertText("", replacementRange: deletion.range)
        let caret = NSRange(location: deletion.caretUTF16, length: 0)
        textView.setSelectedRange(caret)
        textView.scrollRangeToVisible(caret)
        textView.breakUndoCoalescing()
        return true
    }

    /// Backspace: delete Bob's four-byte `[ ] ` requirement marker in one
    /// native edit, preserving the bullet prefix and one-step undo.
    static func deleteRequirementMarkerInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder),
              !textView.hasMarkedText()
        else {
            return false
        }
        let selection = textView.selectedRange()
        guard selection.length == 0,
              let deletionRange = model.consumeRequirementMarkerBackspace(
                  caretLocation: selection.location,
                  text: textView.string
              )
        else {
            return false
        }

        model.dismissCompletion()
        textView.breakUndoCoalescing()
        textView.insertText("", replacementRange: deletionRange)
        textView.breakUndoCoalescing()
        return true
    }

    /// Backspace: delete Bob's auto-inserted task-tag colon in one native
    /// edit, restoring `%o` without reinserting the colon. Runs before the
    /// empty-bullet cleanup so the untouched colon is removed as one step.
    static func deleteTaskTagColonInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder),
              !textView.hasMarkedText()
        else {
            return false
        }
        let selection = textView.selectedRange()
        guard selection.length == 0,
              let deletionRange = model.consumeTaskTagColonBackspace(
                  caretLocation: selection.location,
                  text: textView.string
              )
        else {
            return false
        }

        model.dismissCompletion()
        textView.breakUndoCoalescing()
        textView.insertText("", replacementRange: deletionRange)
        textView.breakUndoCoalescing()
        return true
    }

    /// Backspace on Bob's untouched `%sa` expansion restores its literal
    /// trigger in one native edit, so ⌘Z also restores the original text.
    static func deleteSaseDirectiveExpansionInEditableTextView(
        firstResponder: NSResponder?,
        model: CapturePanelModel
    ) -> Bool {
        guard let textView = editableTextView(firstResponder),
              !textView.hasMarkedText()
        else {
            return false
        }
        let selection = textView.selectedRange()
        guard selection.length == 0,
              let edit = model.consumeSaseDirectiveExpansionBackspace(
                  caretLocation: selection.location,
                  text: textView.string
              )
        else {
            return false
        }

        return applySaseDirectiveEdit(edit, in: textView, model: model)
    }

    /// One native edit, so one ⌘Z, with the caret where the edit says.
    private static func applySaseDirectiveEdit(
        _ edit: SaseDirectiveExpansion.Edit,
        in textView: NSTextView,
        model: CapturePanelModel
    ) -> Bool {
        guard let range = utf16Range(in: textView.string, byteRange: edit.range),
            let caret = utf16Range(in: edit.draft, start: edit.caretUTF8, end: edit.caretUTF8)
        else {
            return false
        }
        model.dismissCompletion()
        textView.breakUndoCoalescing()
        textView.insertText(edit.replacement, replacementRange: range)
        textView.setSelectedRange(caret)
        textView.scrollRangeToVisible(caret)
        textView.breakUndoCoalescing()
        return true
    }

    /// Applies a routed key command. Returns `true` when the key event is consumed.
    @discardableResult
    func perform(_ command: CaptureKeyCommand, pressedAt: TimeInterval? = nil) -> Bool {
        switch command {
        case .submit:
            if isDispatchingReplayedKey {
                model.submitAfterTypeAheadReplay(openAfterCapture: false)
            } else {
                model.submit(openAfterCapture: false, pressedAt: pressedAt)
            }
            return true
        case .submitAndOpen:
            if isDispatchingReplayedKey {
                model.submitAfterTypeAheadReplay(openAfterCapture: true)
            } else {
                model.submit(openAfterCapture: true, pressedAt: pressedAt)
            }
            return true
        case .submitAndCopy:
            if isDispatchingReplayedKey {
                model.submitAfterTypeAheadReplay(openAfterCapture: false, copyTaskText: true)
            } else {
                model.submit(
                    openAfterCapture: false, copyTaskText: true, pressedAt: pressedAt)
            }
            return true
        case .recordReturn(let openAfterCapture):
            model.recordReturn(openAfterCapture: openAfterCapture)
            return true
        case .recordTab:
            model.recordTab()
            return true
        case .recordShiftTab:
            model.recordShiftTab()
            return true
        case .acceptCompletionThenSubmitAndOpen:
            model.acceptSelectedCompletionThenSubmitAndOpen()
            return true
        case .acceptCompletionThenSubmitAndCopy:
            model.acceptSelectedCompletionThenSubmitAndCopy()
            return true
        case .insertNewline:
            return Self.insertNewlineInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            )
        case .insertBulletNewline:
            return Self.insertBulletNewlineInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            )
        case .insertLineAbove:
            let inserted = Self.insertLineAboveInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            )
            if inserted {
                verticalMovementGoal = nil
            }
            return inserted
        case .armEditorLeader:
            guard let textView = Self.editableTextView(panel?.firstResponder),
                !model.isSubmitting,
                !model.editorInputLocked
            else {
                return false
            }
            editorLeaderAnchor = (selection: textView.selectedRange(), text: textView.string)
            model.armEditorLeader(
                draft: textView.string, selection: textView.selectedRange(),
                reusing: takenOneItem)
            takenOneItem = nil
            return true
        case .declineQuestionRecord:
            model.declineQuestionRecord(pressedAt: pressedAt)
            return true
        case .captureItemAtCaret:
            let request = takenOneItem
            takenOneItem = nil
            guard let selection = settleDraftEditor() else {
                request?.cancel()
                beep()
                return true
            }
            model.captureItemAtCaret(
                request, draft: liveDraftEditor?.string ?? model.plainDraft,
                selection: selection)
            return true
        case .cancelEditorLeader:
            return true
        case .rejectEditorLeaderKey:
            beep()
            return true
        case .toggleLineCase:
            let textView = Self.editableTextView(panel?.firstResponder)
            let before = textView?.string
            let consumed = Self.toggleLineCaseInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            )
            if consumed, textView?.string != before {
                verticalMovementGoal = nil
            }
            return consumed
        case .openSnippetPicker:
            openSnippetPicker()
            return true
        case .openSnippetCard:
            openSnippetCard()
            return true
        case .snippetCardKey(let action):
            return performSnippetCardKey(action)
        case .dismissSnippetPicker:
            model.dismissSnippetPicker()
            return true
        case .nextSnippetPickerRow:
            model.selectNextSnippetPickerRow()
            return true
        case .previousSnippetPickerRow:
            model.selectPreviousSnippetPickerRow()
            return true
        case .acceptSnippetPickerRow:
            model.acceptSnippetPickerRow()
            return true
        case .deleteToBeginningOfLineOrPreviousLine:
            return Self.deleteToBeginningOfLineInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            )
        case .moveToBeginningOfLineOrPreviousLine:
            return Self.moveLineEdge(.beginning, firstResponder: panel?.firstResponder)
        case .moveToEndOfLineOrNextLine:
            return Self.moveLineEdge(.end, firstResponder: panel?.firstResponder)
        case .moveToNextLineKeepingColumn:
            return moveVertically(.next, firstResponder: panel?.firstResponder)
        case .moveToPreviousLineKeepingColumn:
            return moveVertically(.previous, firstResponder: panel?.firstResponder)
        case .moveByWord(let direction, let unit):
            if model.isSimilarRowFocused {
                model.unfocusSimilarRow()
            }
            verticalMovementGoal = nil
            return Self.moveByWord(direction, unit, firstResponder: panel?.firstResponder)
        case .deleteBackward:
            if model.takeBackSaseAutoFill() {
                return true
            }
            if model.removeExpansionLead() {
                return true
            }
            if Self.peelTypeExpansionInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            ) {
                return true
            }
            if Self.deleteTypeLeadInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            ) {
                return true
            }
            if Self.deleteRequirementMarkerInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            ) {
                return true
            }
            if Self.deleteDrawerMarkerInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            ) {
                return true
            }
            if Self.deleteTaskTagColonInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            ) {
                return true
            }
            if Self.deleteSaseDirectiveExpansionInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            ) {
                return true
            }
            if Self.deleteCloseTaskCommaInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            ) {
                return true
            }
            return Self.deleteEmptyBulletRowInEditableTextView(
                firstResponder: panel?.firstResponder,
                model: model
            )
        case .tabEditorAssist:
            return Self.applyTabEditorAssist(
                firstResponder: panel?.firstResponder,
                model: model
            )
        case .snippetRetreat:
            return Self.applySnippetRetreat(
                firstResponder: panel?.firstResponder,
                model: model
            )
        case .typeExpansionTab:
            return model.applyTypeExpansionTab()
        case .decreaseBulletIndentation:
            return Self.applyBulletIndentation(
                .decrease,
                firstResponder: panel?.firstResponder,
                model: model
            )
        case .escape:
            if model.isSimilarRowFocused {
                model.unfocusSimilarRow()
            } else if model.removeExpansionLead() {
                return true
            } else if model.saseCompletionVisible {
                model.dismissSaseCompletion()
            } else if model.completionVisible {
                model.dismissCompletion()
            } else if model.pickerChipVisible {
                model.dismissPickerChip()
            } else if model.recordCardActive {
                model.dismissRecordCard()
            } else if model.heldDraft != nil || model.oneItemIsBusy {
                model.escapeOneItem()
            } else {
                model.closeRetainingDraft()
            }
            return true
        case .focusSimilarRow(let number):
            model.focusSimilarRow(number: number)
            return true
        case .similarNextRow:
            model.similarSelectNextRow()
            return true
        case .similarPreviousRow:
            model.similarSelectPreviousRow()
            return true
        case .similarNextAction:
            model.similarSelectNextAction()
            return true
        case .similarPreviousAction:
            model.similarSelectPreviousAction()
            return true
        case .similarApplyDefault:
            model.similarApplyDefault()
            return true
        case .similarApply(let action):
            model.similarApply(action)
            return true
        case .similarUnfocus:
            model.unfocusSimilarRow()
            return true
        case .openSpelling:
            model.openSpellingStrip()
            return true
        case .acceptPickerRow:
            model.acceptSelectedPickerRow(submitAfterInsert: false)
            return true
        case .acceptPickerRowAndStart:
            model.acceptSelectedPickerRowAndStart()
            return true
        case .acceptPickerRowAndContinue:
            model.acceptSelectedPickerRowAndContinue()
            return true
        case .acceptPickerRowAndSubmit:
            model.acceptSelectedPickerRow(submitAfterInsert: true)
            return true
        case .acceptPickerRowAndSubmitAndOpen:
            model.acceptSelectedPickerRowAndSubmitAndOpen()
            return true
        case .acceptPickerRowAndSubmitAndCopy:
            model.acceptSelectedPickerRowAndSubmitAndCopy()
            return true
        case .completeBlockIDGotoRow:
            model.completeSelectedBlockIDGotoRow()
            return true
        case .togglePickerClosedTasks:
            model.togglePickerClosedTasks()
            return true
        case .toggleGotoArchivedNotes:
            model.toggleGotoArchivedNotes()
            return true
        case .openOrSwitchGoto:
            openOrSwitchGoto()
            return true
        case .openTaskDuplicate:
            openTaskDuplicate()
            return true
        case .cancelTaskDuplicate:
            model.cancelTaskDuplicate()
            return true
        case .cycleTaskLinkSuggestionForward:
            model.cycleTaskLinkSuggestion(forward: true)
            return true
        case .cycleTaskLinkSuggestionBackward:
            model.cycleTaskLinkSuggestion(forward: false)
            return true
        case .nextPickerRow:
            model.selectNextPickerRow()
            return true
        case .previousPickerRow:
            model.selectPreviousPickerRow()
            return true
        case .pagePickerRowsDown:
            model.pagePickerRowsDown()
            return true
        case .pagePickerRowsUp:
            model.pagePickerRowsUp()
            return true
        case .firstPickerRow:
            model.selectFirstPickerRow()
            return true
        case .lastPickerRow:
            model.selectLastPickerRow()
            return true
        case .escapePicker:
            model.escapePicker()
            return true
        case .removePickerTrigger:
            model.removePickerTrigger()
            return true
        case .openPickerFromChip:
            model.openPickerFromChip()
            return true
        case .discardAndClose:
            model.discardDraftAndClose()
            return true
        case .stashDraftAndClose:
            model.stashDraftAndClose()
            return true
        case .toggleStashPicker:
            model.toggleStashPicker()
            return true
        case .dismissStashPicker:
            model.dismissStashPicker()
            return true
        case .clearCanceledDraftStash:
            model.clearCanceledDraftStashFromPicker()
            return true
        case .nextStashEntry:
            model.selectNextStashEntry()
            return true
        case .previousStashEntry:
            model.selectPreviousStashEntry()
            return true
        case .restoreSelectedStashEntry:
            model.restoreSelectedStashEntry()
            return true
        case .restoreStashEntry(let index):
            model.restoreStashEntry(at: index)
            return true
        case .toggleTemplateShelf:
            model.toggleTemplateShelf()
            return true
        case .dismissTemplateShelf:
            model.escapeTemplateShelf()
            return true
        case .nextTemplateEntry:
            model.selectNextTemplateEntry()
            return true
        case .previousTemplateEntry:
            model.selectPreviousTemplateEntry()
            return true
        case .useSelectedTemplate:
            model.useSelectedTemplate()
            return true
        case .useTemplate(let index):
            model.useTemplate(at: index)
            return true
        case .armOrConfirmTemplateDelete:
            model.armOrConfirmTemplateDelete()
            return true
        case .switchTemplateShelfToStash:
            model.switchTemplateShelfToStash()
            return true
        case .saveTemplate:
            model.saveTemplateFromKeyboard()
            return true
        case .openTodayPomodoro:
            model.dismissCompletion()
            model.openTodayPomodoroInObsidian()
            return true
        case .reviewConflicts:
            model.dismissCompletion()
            model.reviewConflicts()
            return true
        case .typeLiteralForHashAlias:
            return false
        case .restoreRelationEqualsOpener:
            return false
        case .restoreHashItemStartOpener:
            return false
        case .typeKeyBeforeHashAliasReply:
            return false
        case .typeKeyBeforeEqualsReply:
            return false
        case .undoEqualsGestureAndTypeLiteral:
            return false
        case .joinCalendarEvent:
            model.dismissCompletion()
            model.joinFocusCalendarEvent()
            return true
        case .openGcalNote(let url):
            showEventNotes(url: url)
            return true
        case .preloadSaseBlock:
            // The Go To filter holds the keyboard; the draft stays untouched.
            guard !model.gotoCardIsOpen else { return true }
            guard let textView = Self.editableTextView(panel?.firstResponder),
                !textView.hasMarkedText(),
                textView.selectedRange().length == 0
            else { return false }
            guard let edit = model.sasePreloadEdit(draft: textView.string) else {
                beep()
                return true
            }
            verticalMovementGoal = nil
            return Self.applySaseDraftEdit(edit, textView: textView, model: model)
        case .gcalNoteEscape:
            eventNotes.handleEscape()
            return true
        case .gcalNoteMoveNext:
            eventNotes.moveSelection(1)
            return true
        case .gcalNoteMovePrevious:
            eventNotes.moveSelection(-1)
            return true
        case .gcalNoteOpenSelected:
            eventNotes.openSelectedEvent()
            return true
        case .gcalNoteSave:
            eventNotes.save()
            return true
        case .gcalNoteClear:
            eventNotes.clear()
            return true
        case .gcalNoteToggleScope:
            eventNotes.toggleScope()
            return true
        case .gcalNoteUndo:
            return eventNotes.undoLastMutation()
        case .gcalNotePassThrough:
            return false
        case .openMeetingNotes(let eventRef):
            showMeetingNotes(eventRef: eventRef)
            return true
        case .meetingNotesEscape:
            meetingNotes.handleEscape()
            return true
        case .meetingNotesMoveNext:
            meetingNotes.moveSelection(1)
            return true
        case .meetingNotesMovePrevious:
            meetingNotes.moveSelection(-1)
            return true
        case .meetingNotesOpenSelected:
            meetingNotes.openSelectedMeeting()
            return true
        case .meetingNotesFile:
            meetingNotes.file()
            return true
        case .meetingNotesRetry:
            meetingNotes.retryPreview()
            return true
        case .meetingNotesPassThrough:
            return false
        case .switchPanel:
            requestPanelSwitch()
            return true
        case .consumeKey:
            model.disarmTemplateDeleteIfNeeded()
            return true
        case .acceptCompletion:
            if model.saseMachineMenuAwaitsChoice {
                // Tab edits the stored recipe instead of choosing a machine
                // the user has not picked.
                _ = Self.applyTabEditorAssist(
                    firstResponder: panel?.firstResponder, model: model)
                return true
            }
            model.acceptSelectedCompletion()
            return true
        case .openSaseCompletion:
            model.openSaseCompletion()
            return true
        case .toggleCompletionThemeVisibility:
            model.toggleSelectedCompletionThemeVisibility()
            return true
        case .nextCompletion:
            model.selectNextCompletion()
            return true
        case .previousCompletion:
            model.selectPreviousCompletion()
            return true
        case .submitTaskIDPrompt:
            model.submitTaskIDPrompt()
            return true
        case .cancelTaskIDPrompt:
            model.cancelTaskIDPrompt()
            return true
        case .submitPomodoroNamePrompt:
            model.submitPomodoroNamePrompt()
            return true
        case .cancelPomodoroNamePrompt:
            model.cancelPomodoroNamePrompt()
            return true
        case .openRelationLabelPrompt:
            if let id = model.picker?.selectedRowID {
                model.openRelationLabelPromptFromPickerRow(id: id)
            }
            return true
        case .submitRelationLabelPrompt:
            model.submitRelationLabelPrompt()
            return true
        case .cancelRelationLabelPrompt:
            model.cancelRelationLabelPrompt()
            return true
        case .cycleRelationLabelSuggestionForward:
            model.cycleRelationLabelSuggestionForward()
            return true
        case .cycleRelationLabelSuggestionBackward:
            model.cycleRelationLabelSuggestionBackward()
            return true
        case .acceptRelationLabelSuggestion:
            model.acceptRelationLabelSuggestion()
            return true
        case .toggleRelationLabelVisibility:
            model.toggleRelationLabelVisibility()
            return true
        case .toggleRelationLabelHiddenSection:
            model.toggleRelationLabelHiddenSection()
            return true
        case .openRelationLabelRename:
            model.openRelationLabelRename()
            return true
        case .useRelationLabelSuggestion:
            model.useRelationLabelSuggestion()
            return true
        case .useRelationLabelOnce:
            model.useRelationLabelOnce()
            return true
        case .relationLabelPromptBackspace:
            return model.relationLabelPromptBackspace()
        case .confirmMoveChoice:
            model.confirmMoveChoice()
            return true
        case .confirmMoveChoiceAndOpen:
            model.confirmMoveChoice(openAfterCapture: true)
            return true
        case .confirmMoveChoiceAndCopy:
            model.confirmMoveChoice(copyTaskText: true)
            return true
        case .chooseNoMoves:
            model.confirmMoveChoice(none: true)
            return true
        case .cancelMoveChoice:
            model.cancelMoveChoice()
            return true
        case .tookKey(let key, let isRepeat):
            model.handleTookKey(key, isRepeat: isRepeat)
            return true
        case .confirmMailClose:
            model.confirmMailClose()
            return true
        case .confirmMailCloseAndCopy:
            model.confirmMailClose(copyTaskText: true)
            return true
        case .cancelMailClose:
            model.cancelMailClose()
            return true
        case .hintMailClose:
            model.hintMailClose()
            return true
        case .openMailCloseGmail:
            model.openMailCloseInGmail()
            return true
        case .confirmAgentTodo:
            model.confirmAgentTodo()
            return true
        case .cancelAgentTodo:
            model.cancelAgentTodo()
            return true
        case .hintAgentTodo:
            model.hintAgentTodo()
            return true
        case .nextMoveChoice:
            model.moveMoveChoiceHighlight(by: 1)
            return true
        case .previousMoveChoice:
            model.moveMoveChoiceHighlight(by: -1)
            return true
        case .setMoveChoice(let answer):
            model.setMoveChoiceAnswer(answer)
            return true
        case .toggleMoveChoice:
            model.toggleMoveChoice()
            return true
        case .selectAllMoveChoices:
            model.selectAllMoveChoices()
            return true
        case .editMoveChoiceFilter(let text):
            model.editMoveChoiceFilter(text)
            return true
        case .deleteMoveChoiceFilter:
            model.editMoveChoiceFilter(nil)
            return true
        case .confirmPullInChoice:
            model.confirmPullInChoice()
            return true
        case .confirmPullInChoiceAndOpen:
            model.confirmPullInChoice(openAfterCapture: true)
            return true
        case .confirmPullInChoiceAndCopy:
            model.confirmPullInChoice(openAfterCapture: false, copyTaskText: true)
            return true
        case .chooseNoPullInOffers:
            model.chooseNoPullInOffers()
            return true
        case .cancelPullInChoice:
            model.cancelPullInChoiceFromKeyboard()
            return true
        case .nextPullInOffer:
            resignPullInFilterIfFocused()
            model.movePullInChoiceHighlight(by: 1)
            return true
        case .previousPullInOffer:
            resignPullInFilterIfFocused()
            model.movePullInChoiceHighlight(by: -1)
            return true
        case .togglePullInOffer:
            model.toggleHighlightedPullInOffer()
            return true
        case .togglePullInJump:
            model.toggleJumpForHighlight()
            return true
        case .togglePullInOfferAndAdvance(let keepFilterFocus):
            model.toggleHighlightedPullInOfferAndAdvance(keepFilterFocus: keepFilterFocus)
            return true
        case .previousPullInOfferFromTab(let keepFilterFocus):
            model.movePullInChoiceHighlight(by: -1, keepFilterFocus: keepFilterFocus)
            return true
        case .togglePullInOfferAt(let key):
            resignPullInFilterIfFocused()
            model.togglePullInOffer(key)
            return true
        case .markAllPullInOffers:
            model.markAllPullInOffers()
            return true
        case .stagePullInDone:
            resignPullInFilterIfFocused()
            model.stagePullInDoneForHighlight()
            return true
        case .beginPullInCancel:
            resignPullInFilterIfFocused()
            model.beginPullInCancelForHighlight()
            return true
        case .stageRequirementCarry:
            resignPullInFilterIfFocused()
            model.stageRequirementCarryForHighlight()
            return true
        case .confirmPullInReason:
            model.confirmPullInReason()
            return true
        case .restorePullInReason:
            model.restorePullInReasonFromKeyboard()
            syncPullInReasonCaretAfterProgrammaticFill()
            return true
        case .recallNextPullInReason:
            model.recallNextPullInReason()
            syncPullInReasonCaretAfterProgrammaticFill()
            return true
        case .recallPreviousPullInReason:
            model.recallPreviousPullInReason()
            syncPullInReasonCaretAfterProgrammaticFill()
            return true
        case .movePullInLinkNext:
            return model.movePullInLinkSelection(by: 1)
        case .movePullInLinkPrevious:
            return model.movePullInLinkSelection(by: -1)
        case .acceptPullInLink:
            return acceptPullInLinkFromKeyboard(onFailure: .stop)
        case .acceptPullInLinkFromTab:
            return acceptPullInLinkFromKeyboard(onFailure: .passThrough)
        case .closePullInLinkBand:
            model.closePullInLinkBand()
            return true
        case .togglePullInClosedTasks:
            model.togglePullInClosedTasks()
            return true
        case .commitPullInLinkName:
            model.commitPullInLinkName()
            return true
        case .cancelPullInLinkName:
            model.cancelPullInLinkName()
            return true
        case .cyclePullInLinkNameForward:
            model.cyclePullInLinkNameSuggestion(forward: true)
            return true
        case .cyclePullInLinkNameBackward:
            model.cyclePullInLinkNameSuggestion(forward: false)
            return true
        case .confirmInboxRouteChoice:
            model.confirmInboxRouteChoice()
            return true
        case .confirmInboxRouteChoiceAndOpen:
            model.confirmInboxRouteChoice(openAfterCapture: true)
            return true
        case .confirmInboxRouteChoiceAndCopy:
            model.confirmInboxRouteChoice(copyTaskText: true)
            return true
        case .keepInboxRouteCandidate:
            model.keepInboxRouteCandidate()
            return true
        case .cancelInboxRouteChoice:
            model.backInboxRouteChoice()
            return true
        case .nextInboxRouteDestination:
            resignInboxRouteFilterIfFocused()
            model.moveInboxRouteDestinationHighlight(by: 1)
            return true
        case .previousInboxRouteDestination:
            resignInboxRouteFilterIfFocused()
            model.moveInboxRouteDestinationHighlight(by: -1)
            return true
        case .confirmRefParentPicker:
            model.confirmRefParentPicker()
            return true
        case .confirmRefParentPickerAndOpen:
            model.confirmRefParentPicker(openAfterCapture: true)
            return true
        case .confirmRefParentPickerAndCopy:
            model.confirmRefParentPicker(copyTaskText: true)
            return true
        case .confirmRefParentPickerRemaining:
            model.confirmRefParentPicker(applyRemaining: true)
            return true
        case .cancelRefParentPicker:
            model.cancelRefParentPicker()
            return true
        case .nextRefParentRoute:
            if model.refParentPicker?.isAgent != true { resignRefParentFilterIfFocused() }
            model.moveRefParentPickerHighlight(by: 1)
            return true
        case .previousRefParentRoute:
            if model.refParentPicker?.isAgent != true { resignRefParentFilterIfFocused() }
            model.moveRefParentPickerHighlight(by: -1)
            return true
        case .nextAgentCardName:
            model.cycleAgentCardName(by: 1)
            return true
        case .previousAgentCardName:
            model.cycleAgentCardName(by: -1)
            return true
        case .continuePickerOperator(let key):
            model.continuePickerOperator(key)
            return true
        case .flipRelationDirection:
            model.flipRelationDirection()
            return true
        case .flipRelationLabelDirection:
            return true
        case .insertCloseTaskNumber(let digit):
            return Self.insertCloseTaskNumberInEditableTextView(
                digit,
                firstResponder: panel?.firstResponder,
                model: model
            )
        }
    }

    private func hidePanel() {
        peek.send(.hide)
        if meetingNotes.isWriting { return }
        if eventNotes.session?.navigationDeferred == true { return }
        if model.gapNoteSession?.isWriting == true { return }
        let token = CaptureSignpost.begin(CaptureSignpost.captureDismiss)
        defer { CaptureSignpost.end(token) }
        CaptureSignpost.event("panel-dismiss")
        flushTypeAheadHoldBeforeFocusOrDismissal()
        eventNotes.leave()
        meetingNotes.leave()
        model.prepareForDismissal()
        editorLeaderAnchor = nil
        panel?.orderOut(nil)
        onVisibilityChange()
    }

    private func installKeyMonitorIfNeeded() {
        guard localMonitor == nil else {
            return
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible else {
                return event
            }
            if panel.isKeyWindow {
                return self.handleMonitoredEvent(event)
            }
            if event.windowNumber == panel.windowNumber,
                CaptureSpellingContextMenu.isContextMenuClick(event)
            {
                return self.handleMonitoredEvent(event)
            }
            return event
        }
    }

    /// The local monitor's body once the panel is known to be key. Hosted tests call it directly.
    func handleMonitoredEvent(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            peek.send(.pointerDown)
            noteMouseDownInPanel(windowNumber: event.windowNumber)
            if handleSpellingContextMenu(event) {
                return nil
            }
            return event
        case .flagsChanged:
            peek.modifierFlagsChanged(event.modifierFlags)
            model.noteModifierFlagsChanged(event.modifierFlags)
            return event
        default:
            // Restore first, so every key acts on a readable panel.
            peek.send(.keyDown)
            return routeKeyDown(event)
        }
    }

    /// Shows the draft editor's own context menu with any missing spelling fixes and
    /// Learn Spelling at the top when `event` right-clicks or Control-clicks a marked
    /// word. Leaves unmarked words and every other click untouched.
    private func handleSpellingContextMenu(_ event: NSEvent) -> Bool {
        guard CaptureSpellingContextMenu.isContextMenuClick(event),
            let panel,
            event.windowNumber == panel.windowNumber,
            !eventNotes.isPresented,
            !meetingNotes.isPresented,
            let contentView = panel.contentView,
            let hitView = contentView.hitTest(event.locationInWindow),
            let textView = Self.draftEditorContaining(hitView),
            !textView.hasMarkedText()
        else {
            return false
        }
        let pointInTextView = textView.convert(event.locationInWindow, from: nil)
        guard
            let offset = CaptureSpellingContextMenu.characterOffset(
                at: pointInTextView, in: textView)
        else {
            return false
        }
        let draft = textView.string
        guard let word = model.markedSpellingWord(atUTF16Offset: offset, in: draft) else {
            return false
        }
        let originalSelection = textView.selectedRange()
        guard let menu = spellingContextMenuProvider(textView, event) else {
            return false
        }
        let menuSelection = textView.selectedRange()
        let fixes = model.spellingMenuFixes(for: word)
        CaptureSpellingContextMenu.augment(
            menu,
            fixes: fixes,
            onFix: { [weak self] fix in
                self?.model.applySpellingMenuFix(
                    fix, for: word, in: draft, restoringSelection: originalSelection)
            },
            onLearn: { [weak self, weak textView] in
                self?.model.learnSpellingFromMenu(
                    word, in: draft, restoringSelection: originalSelection
                ) {
                    guard let textView,
                        textView.string.utf8.elementsEqual(draft.utf8),
                        textView.selectedRange() == menuSelection
                    else {
                        return false
                    }
                    if textView.selectedRange() != originalSelection {
                        textView.setSelectedRange(originalSelection)
                    }
                    return true
                }
            }
        )
        popUpSpellingContextMenu(menu, event, textView)
        return true
    }

    private static func draftEditorContaining(_ view: NSView) -> NSTextView? {
        var current: NSView? = view
        while let candidate = current {
            if let textView = candidate as? NSTextView {
                return canBeDraftEditor(textView) ? textView : nil
            }
            current = candidate.superview
        }
        return nil
    }

    /// Hops on the next main-queue turn so the other panel's monitor never sees this key.
    private func requestPanelSwitch() {
        peek.send(.panelSwitch)
        let switcher = panelSwitcher
        DispatchQueue.main.async { switcher() }
    }

    private enum TypeAheadKeyKind: Equatable {
        case edit
        case submit
    }

    func noteMouseDownInPanel(windowNumber: Int) {
        guard windowNumber == panel?.windowNumber else {
            return
        }
        flushTypeAheadHoldBeforeFocusOrDismissal()
        if !model.oneItemIsBusy { model.dropStillPicture() }
    }

    private func beginTypeAheadHold(generation: UInt64, deadline: TimeInterval) -> Bool {
        guard !isFlushingTypeAhead,
            isDraftEditorResponder(panel?.firstResponder),
            let textView = Self.editableTextView(panel?.firstResponder),
            !textView.hasMarkedText(),
            !isModalCaptureFieldActive,
            typeAheadHold.begin(
                generation: generation, at: typeAheadNow(), deadline: deadline)
        else {
            return false
        }

        typeAheadOriginalEditor = textView
        scheduleTypeAheadDeadline(generation: generation)
        return true
    }

    private func scheduleTypeAheadDeadline(generation: UInt64) {
        guard let remaining = typeAheadHold.timeRemaining(at: typeAheadNow()) else {
            return
        }
        typeAheadDeadlineTask?.cancel()
        let nanoseconds = UInt64(remaining * 1_000_000_000)
        typeAheadDeadlineTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: nanoseconds)
            } catch {
                return
            }
            guard let self,
                !Task.isCancelled,
                self.typeAheadHold.generation == generation
            else {
                return
            }
            self.expireTypeAheadHold(generation: generation)
            if self.typeAheadHold.generation == generation {
                self.scheduleTypeAheadDeadline(generation: generation)
            }
        }
    }

    private var isModalCaptureFieldActive: Bool {
        model.inlinePromptVisible
            || model.pickerVisible
            || model.isStashPickerPresented
            || model.isTemplateShelfPresented
            || model.snippetModalVisible
            || model.editorInputLocked
    }

    /// The caret is at the end of a line in the draft editor, which shows the
    /// very draft the model holds.
    private var caretEndsLineOfDraft: Bool {
        guard isDraftEditorResponder(panel?.firstResponder),
            let editor = Self.editableTextView(panel?.firstResponder),
            !editor.hasMarkedText(), editor.string == model.plainDraft
        else {
            return false
        }
        let selection = editor.selectedRange()
        let text = editor.string as NSString
        guard selection.length == 0, selection.location <= text.length else { return false }
        return selection.location == text.length
            || text.character(at: selection.location) == 0x0A
    }

    private func isDraftEditorResponder(_ responder: NSResponder?) -> Bool {
        guard let textView = Self.editableTextView(responder) else {
            return false
        }
        if let cached = cachedEditor.textView,
            cached.window === panel
        {
            return textView === cached
        }
        return textView === panel?.contentView
    }

    /// Returns true when the active hold consumed this event. Non-bufferable
    /// commands flush ahead of routing so no editor arm sees a stale rewrite.
    private func holdOrFlushTypeAheadKey(_ event: NSEvent) -> Bool {
        guard typeAheadHold.isActive else {
            return false
        }
        guard Self.typeAheadKeyKind(for: event) != nil else {
            flushTypeAheadHoldBeforeFocusOrDismissal()
            return false
        }

        switch typeAheadHold.append(event, at: typeAheadNow()) {
        case .inactive:
            return false
        case .buffered:
            return true
        case .expired(let snapshot), .overflow(let snapshot):
            finishFlushedTypeAheadHold(snapshot, cancelRewrite: true, ranOut: true)
            return true
        }
    }

    private static func typeAheadKeyKind(for event: NSEvent) -> TypeAheadKeyKind? {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 36 || event.keyCode == 76 {
            guard !modifiers.contains(.control), !modifiers.contains(.option) else {
                return nil
            }
            return .submit
        }
        guard !modifiers.contains(.command), !modifiers.contains(.control) else {
            return nil
        }
        if event.keyCode == 51 || event.keyCode == 117 {
            return .edit
        }
        guard let characters = event.characters, !characters.isEmpty else {
            return nil
        }
        let hasText = characters.unicodeScalars.contains { scalar in
            !CharacterSet.controlCharacters.contains(scalar)
                && !(0xF700...0xF8FF).contains(scalar.value)
        }
        return hasText ? .edit : nil
    }

    private func endTypeAheadHold(generation: UInt64, didReceiveReply: Bool) {
        guard
            let snapshot = typeAheadHold.finish(
                generation: generation,
                at: typeAheadNow()
            )
        else {
            return
        }
        if typeAheadOriginalEditor == nil {
            typeAheadOriginalEditor = Self.editableTextView(panel?.firstResponder)
        }
        typeAheadDeadlineTask?.cancel()
        typeAheadDeadlineTask = nil
        recordTypeAheadHold(snapshot)
        replayTypeAheadKeys(
            snapshot.keys,
            dropSubmitKeys: !didReceiveReply,
            acrossTurns: didReceiveReply
        )
    }

    private func expireTypeAheadHold(generation: UInt64) {
        guard
            let snapshot = typeAheadHold.expire(
                generation: generation,
                at: typeAheadNow()
            )
        else {
            return
        }
        finishFlushedTypeAheadHold(
            snapshot,
            cancelRewrite: !snapshot.keys.isEmpty,
            ranOut: true
        )
    }

    /// Test seam: advance `typeAheadNow`, then fire the same expiry path as the
    /// deadline task without sleeping in an async test.
    func expireTypeAheadHoldForTesting() {
        guard let generation = typeAheadHold.generation else {
            return
        }
        expireTypeAheadHold(generation: generation)
    }

    private func flushTypeAheadHoldBeforeFocusOrDismissal() {
        guard !isFlushingTypeAhead else {
            return
        }
        isFlushingTypeAhead = true
        defer { isFlushingTypeAhead = false }
        invalidateScheduledTypeAheadReplay()
        while let snapshot = typeAheadHold.end(at: typeAheadNow()) {
            finishFlushedTypeAheadHold(
                snapshot,
                cancelRewrite: !snapshot.keys.isEmpty
            )
        }
        // A clip expansion can also be running without a hold.
        model.cancelClipExpansion()
        drainTypeAheadReplayQueue()
        clearTypeAheadOriginalEditorIfIdle()
    }

    private func invalidateScheduledTypeAheadReplay() {
        typeAheadReplayGeneration &+= 1
        typeAheadReplayTask?.cancel()
        typeAheadReplayTask = nil
    }

    /// A clip expansion ends with its hold even when no key waited: its edit is
    /// large, and must not land on someone who has moved on. `ranOut` means Bob
    /// was too slow, rather than the user leaving.
    private func finishFlushedTypeAheadHold(
        _ snapshot: CaptureTypeAheadHold<NSEvent>.Snapshot,
        cancelRewrite: Bool,
        ranOut: Bool = false
    ) {
        typeAheadDeadlineTask?.cancel()
        typeAheadDeadlineTask = nil
        recordTypeAheadHold(snapshot)
        let wasExpandingClip = model.isExpandingClip(generation: snapshot.generation)
        if cancelRewrite || wasExpandingClip {
            model.cancelMeaningChangingRewrite(generation: snapshot.generation)
        }
        replayTypeAheadKeys(snapshot.keys, dropSubmitKeys: true)
        if wasExpandingClip, ranOut {
            model.announceClipExpansionTimedOut()
        }
    }

    private func recordTypeAheadHold(_ snapshot: CaptureTypeAheadHold<NSEvent>.Snapshot) {
        CaptureSignpost.typeAheadHoldEnded(
            duration: snapshot.duration,
            keyCount: snapshot.keys.count
        )
    }

    private func replayTypeAheadKeys(
        _ keys: [NSEvent],
        dropSubmitKeys: Bool,
        acrossTurns: Bool = false
    ) {
        guard acrossTurns else {
            replayTypeAheadKeysImmediately(keys, dropSubmitKeys: dropSubmitKeys)
            return
        }

        var replayable: [NSEvent] = []
        for event in keys {
            if dropSubmitKeys, Self.typeAheadKeyKind(for: event) == .submit {
                typeAheadReplayDroppedSubmit = true
            } else {
                replayable.append(event)
            }
        }
        if isReplayingTypeAheadKeys {
            typeAheadReplayQueue.insert(contentsOf: replayable, at: 0)
        } else {
            typeAheadReplayQueue.append(contentsOf: replayable)
        }
        guard !typeAheadReplayQueue.isEmpty || isReplayingTypeAheadKeys else {
            announceDroppedTypeAheadSubmitIfNeeded()
            return
        }
        isReplayingTypeAheadKeys = true
        scheduleNextTypeAheadReplayKey()
    }

    private func replayTypeAheadKeysImmediately(_ keys: [NSEvent], dropSubmitKeys: Bool) {
        var droppedSubmit = false
        for event in keys {
            if dropSubmitKeys, Self.typeAheadKeyKind(for: event) == .submit {
                droppedSubmit = true
                continue
            }
            if !holdOrFlushTypeAheadKey(event) {
                dispatchReplayedKey(event)
            }
        }
        if droppedSubmit {
            model.announceTypeAheadSubmitDropped()
        }
    }

    private func scheduleNextTypeAheadReplayKey() {
        guard typeAheadReplayTask == nil else {
            return
        }
        let dispatch: @MainActor () -> Void = { [weak self] in
            self?.dispatchNextTypeAheadReplayKey()
        }
        if let scheduleTypeAheadReplay {
            scheduleTypeAheadReplay(dispatch)
            return
        }
        let generation = typeAheadReplayGeneration
        typeAheadReplayTask = Task { @MainActor [weak self] in
            // Let AppKit and SwiftUI finish the preceding editor transaction
            // before routing a later key such as Return against the updated
            // draft. A cooperative task yield can run before that transaction.
            do {
                try await Task.sleep(nanoseconds: 16_000_000)
                await self?.model.waitForCloseListAssistBeforeTypeAheadReplay()
                try Task.checkCancellation()
            } catch {
                return
            }
            guard let self, self.typeAheadReplayGeneration == generation else {
                return
            }
            self.typeAheadReplayTask = nil
            dispatch()
        }
    }

    private func dispatchNextTypeAheadReplayKey() {
        guard !typeAheadReplayQueue.isEmpty else {
            isReplayingTypeAheadKeys = false
            announceDroppedTypeAheadSubmitIfNeeded()
            clearTypeAheadOriginalEditorIfIdle()
            return
        }
        let event = typeAheadReplayQueue.removeFirst()
        dispatchReplayedKey(event)
        if typeAheadHold.isActive {
            // A replayed alias started a new request. Transfer the tail without
            // routing it yet, so every key runs once and timeout/flush still
            // sees (and drops) any Return waiting behind this second alias.
            let remaining = typeAheadReplayQueue
            typeAheadReplayQueue.removeAll()
            isReplayingTypeAheadKeys = false
            replayTypeAheadKeysImmediately(remaining, dropSubmitKeys: false)
            return
        }
        if typeAheadReplayQueue.isEmpty {
            isReplayingTypeAheadKeys = false
            announceDroppedTypeAheadSubmitIfNeeded()
            clearTypeAheadOriginalEditorIfIdle()
        } else {
            scheduleNextTypeAheadReplayKey()
        }
    }

    private func announceDroppedTypeAheadSubmitIfNeeded() {
        guard typeAheadReplayDroppedSubmit else {
            return
        }
        typeAheadReplayDroppedSubmit = false
        model.announceTypeAheadSubmitDropped()
    }

    private func drainTypeAheadReplayQueue() {
        let keys = typeAheadReplayQueue
        typeAheadReplayQueue.removeAll()
        isReplayingTypeAheadKeys = false
        var droppedSubmit = typeAheadReplayDroppedSubmit
        typeAheadReplayDroppedSubmit = false
        for event in keys {
            if Self.typeAheadKeyKind(for: event) == .submit {
                droppedSubmit = true
                continue
            }
            applyFlushedReplayEdit(event)
        }
        if droppedSubmit {
            model.announceTypeAheadSubmitDropped()
        }
    }

    /// Inserts a flushed edit into the original draft without routing through
    /// the current first responder, so a focus or client change cannot deliver
    /// the tail into another field.
    private func applyFlushedReplayEdit(_ event: NSEvent) {
        guard Self.typeAheadKeyKind(for: event) == .edit else {
            return
        }
        let original = typeAheadOriginalEditor
            ?? Self.editableTextView(panel?.firstResponder)
        guard let original, original.window === panel else {
            return
        }
        if let replayedKeyForTesting {
            replayedKeyForTesting(event)
            return
        }
        original.insertText(
            event.characters ?? "",
            replacementRange: original.selectedRange()
        )
        model.attributedDraft = AttributedString(original.string)
        model.editorTextDidChange(
            cursorUTF8Offset: utf8Offset(
                in: original.string,
                utf16Offset: original.selectedRange().location
            )
        )
    }

    private func clearTypeAheadOriginalEditorIfIdle() {
        if !typeAheadHold.isActive,
            !isReplayingTypeAheadKeys,
            typeAheadReplayQueue.isEmpty
        {
            typeAheadOriginalEditor = nil
        }
    }

    private func dispatchReplayedKey(_ event: NSEvent) {
        let original = typeAheadOriginalEditor
            ?? (isDraftEditorResponder(panel?.firstResponder)
                ? Self.editableTextView(panel?.firstResponder)
                : nil)
        guard let original, panel?.firstResponder === original else {
            return
        }
        isDispatchingReplayedKey = true
        #if DEBUG
            isRoutingReplayedKeyForTesting = true
        #endif
        let routedEvent = routeKeyDown(event)
        isDispatchingReplayedKey = false
        #if DEBUG
            isRoutingReplayedKeyForTesting = false
        #endif
        guard let routed = routedEvent else {
            return
        }
        if let replayedKeyForTesting {
            replayedKeyForTesting(routed)
            return
        }
        guard let panel else {
            return
        }
        // Route once above, then send directly to the window. This bypasses
        // NSApplication's local-monitor boundary and keeps aliases from
        // receiving the same replay twice.
        panel.sendEvent(routed)
    }

    private func invalidateHashItemStartRestoreArmBeforeRouting(_ event: NSEvent) {
        guard let arm = model.hashItemStartRestoreArm else {
            return
        }
        guard !eventNotes.isPresented,
              !meetingNotes.isPresented,
              model.hashItemStartOpenerRestorable,
              let textView = Self.editableTextView(panel?.firstResponder),
              !textView.hasMarkedText(),
              textView.string == arm.draft,
              textView.selectedRange() == NSRange(location: arm.caretUTF16, length: 0)
        else {
            model.clearHashItemStartRestoreArm()
            return
        }
        let modifiers = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting(.capsLock)
        let isRestoreKey =
            (event.keyCode == 53 && modifiers.isEmpty)
            || (event.keyCode == 33 && modifiers == .control)
            || (event.characters == " " && modifiers.isEmpty)
        let isMenuNavigation =
            ((event.keyCode == 125 || event.keyCode == 126) && modifiers.isEmpty)
            || ((event.keyCode == 45 || event.keyCode == 35) && modifiers == .control)
        if !isRestoreKey && !isMenuNavigation {
            model.clearHashItemStartRestoreArm()
        }
    }

    func routeKeyDown(_ event: NSEvent) -> NSEvent? {
        guard model.saseLspStore != nil, isDraftEditorResponder(panel?.firstResponder) else {
            return routeCaptureKeyDown(event)
        }
        // Read what the last key did before deciding what this one means.
        model.syncSaseInput()
        if isEscapeKey(event) { model.cancelHiddenSaseCompletion() }
        guard let routed = routeCaptureKeyDown(event) else {
            return nil
        }
        noteSaseKeystroke(routed)
        return routed
    }

    private func isEscapeKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting(.capsLock)
        return event.keyCode == 53 || (event.keyCode == 33 && modifiers == .control)
    }

    /// Records a key AppKit is about to handle in the draft editor. Only its
    /// exact edit counts as typing or deleting in a recipe.
    private func noteSaseKeystroke(_ event: NSEvent) {
        guard isDraftEditorResponder(panel?.firstResponder) else {
            return
        }
        model.releaseSaseAccept()
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting(.capsLock)
        // Delete, Forward Delete, and AppKit's Control-H and Control-D.
        if event.keyCode == 51 || event.keyCode == 117
            || (modifiers == .control && (event.keyCode == 4 || event.keyCode == 2))
        {
            model.noteSaseKeystroke(typed: nil)
            return
        }
        guard modifiers.isDisjoint(with: [.command, .control]),
            let typed = event.characters, !typed.isEmpty,
            typed.unicodeScalars.allSatisfy({
                // AppKit names arrows and function keys in this private range.
                $0.properties.generalCategory != .control && !(0xF700...0xF8FF).contains($0.value)
            })
        else {
            return
        }
        model.noteSaseKeystroke(typed: typed)
    }

    /// A snippet ends at the first editor key pressed outside it. Tab and
    /// Shift-Tab check for themselves, and a key that hides the panel keeps the
    /// fields for the next show. Nothing is read without a live snippet.
    private func leaveSnippetIfCaretIsOutside(before event: NSEvent) {
        guard model.snippetFollowsEditor, event.keyCode != 48, !Self.hidesPanel(event),
            !model.pickerVisible, !model.inlinePromptVisible,
            isDraftEditorResponder(panel?.firstResponder),
            let textView = Self.editableTextView(panel?.firstResponder),
            !textView.hasMarkedText()
        else { return }
        let selection = textView.selectedRange()
        guard
            model.settleSnippet(
                text: textView.string,
                caretUTF16: selection.length == 0 ? selection.location : nil)
        else { return }
        model.leaveSnippetSession(outside: selection)
    }

    /// Escape, Control-[, and Command with H, M, Q, or W.
    private static func hidesPanel(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting(.capsLock)
        return event.keyCode == 53
            || (event.keyCode == 33 && modifiers == .control)
            || (modifiers == .command && [4, 46, 12, 13].contains(event.keyCode))
    }

    private func routeCaptureKeyDown(_ event: NSEvent) -> NSEvent? {
        if let heldKey = heldKeyToSwallow {
            guard !event.isARepeat || event.keyCode != heldKey else { return nil }
            heldKeyToSwallow = nil
        }
        // Whoever acts already wants to see the live panel.
        if !model.oneItemIsBusy { model.dropStillPicture() }
        if CaptureKeyCommandRouter.isDuplicateChord(event), cardOwnsEveryKey {
            return isComposingText ? event : nil
        }
        if !CaptureKeyCommandRouter.isSpellingChord(event) { model.endSpellingAnswer() }
        model.snippetPublisher.noteKeystroke()
        invalidateHashItemStartRestoreArmBeforeRouting(event)
        #if DEBUG
            if isRoutingReplayedKeyForTesting {
                replayedKeyRouteCountForTesting += 1
                replayedKeyTimestampsForTesting.append(event.timestamp)
            }
        #endif
        if model.gapNoteCardVisible {
            return routeGapNoteKeyDown(event)
        }
        if eventNotes.isPresented {
            return routeEventNoteKeyDown(event)
        }
        if meetingNotes.isPresented {
            return routeMeetingNotesKeyDown(event)
        }
        if model.tookCardVisible {
            return routeTookKeyDown(event)
        }
        if model.snippetCardVisible {
            return routeSnippetCardKeyDown(event)
        }
        if model.oneItemIsBusy, !model.inlinePromptVisible, !model.pickerVisible {
            return routeOneItemKeyDown(event)
        }
        if isReplayingTypeAheadKeys, !isDispatchingReplayedKey {
            if Self.typeAheadKeyKind(for: event) != nil {
                // Keep physical edit/submit keys behind the already-buffered
                // replay sequence.
                typeAheadReplayQueue.append(event)
                scheduleNextTypeAheadReplayKey()
                return nil
            }
            // Non-bufferable commands flush the pending tail first, then
            // fall through to route against the drained draft.
            flushTypeAheadHoldBeforeFocusOrDismissal()
        }
        if holdOrFlushTypeAheadKey(event) {
            return nil
        }
        leaveSnippetIfCaretIsOutside(before: event)
        let spellingStripWasOpen = model.spellingStrip != nil
        if spellingStripTakes(event) {
            return nil
        }
        if absorbRequirementMarkerOvertypeIfNeeded(event) {
            return nil
        }
        if absorbTypeExpansionOvertypeIfNeeded(event) {
            return nil
        }
        if absorbDrawerMarkerOvertypeIfNeeded(event) {
            return nil
        }
        if absorbTaskTagColonOvertypeIfNeeded(event) {
            return nil
        }
        if absorbSaseDirectiveExpansionOvertypeIfNeeded(event) {
            return nil
        }
        if event.keyCode == 14 || event.keyCode == 46 {
            let editor = panel?.firstResponder as? NSTextView
            let command = keyRouter.command(
                for: event,
                context: CaptureKeyRoutingContext(
                    keyIsRepeat: event.isARepeat,
                    editorHasMarkedText: editor?.hasMarkedText() ?? false,
                    calendarNoteActionIsFocused: eventNotes.calendarNoteActionIsFocused,
                    focusedCalendarNoteURL: eventNotes.focusedCalendarURL,
                    meetingNotesActionIsFocused: meetingNotes.hasMeetingActionFocus,
                    focusedMeetingRef: meetingNotes.focusedMeetingRef,
                    captureSubmitInFlight: model.isSubmitting,
                    meetingNotesKnownUnsupported: meetingNotes.entryShouldBeHidden
                )
            )
            if case .openGcalNote(let url)? = command {
                showEventNotes(url: url)
                return nil
            }
            if case .openMeetingNotes(let eventRef)? = command {
                showMeetingNotes(eventRef: eventRef)
                return nil
            }
            if command == .consumeKey {
                return nil
            }
        }
        model.clearOpenHintReveal()
        repairPromptFieldFocusIfOrphaned()
        repairPickerFilterFocusIfNeeded()
        let editorLeader = takeEditorLeader()
        defer {
            takenOneItem?.cancel()
            takenOneItem = nil
            model.refreshOneItemAim()
        }
        // Return takes its picture of the lit draft first, and a held Control-G stays lit.
        if ![5, 36, 76].contains(event.keyCode) { model.refreshOneItemAim() }
        if editorLeader != .none, event.keyCode == 36 || event.keyCode == 76 {
            // Held down, the Return after Control-G must never send the whole draft.
            heldKeyToSwallow = event.keyCode
            if editorLeader == .stale,
                (panel?.firstResponder as? NSTextView)?.hasMarkedText() != true
            {
                beep()
                return nil
            }
        }
        let takenHashArm = model.takeHashAliasLiteralArm()
        model.clearRelationFlipAliasOpen()
        // The alias arm is judged against the live editor, not the SwiftUI
        // mirror: SwiftUI can report the caret one edit behind, and right
        // after Bob's replacement sigil lands `applyNativeRewrite` reassigns
        // the mirror.
        // The action takes the arm passed here and never re-reads the
        // property just cleared. The equals record is read live instead:
        // Space/Escape restores and fast-`==` undos re-validate inside the
        // model, and the record survives across key-downs until consumed.
        let deviceIndependentModifiers = event.modifierFlags.intersection(
            .deviceIndependentFlagsMask
        )
        let typedHashAliasKey = CaptureKeyCommandRouter.typedHashAliasKey(
            event: event,
            modifiers: deviceIndependentModifiers
        )
        let hashAliasLiteralKey: String? = {
            guard let arm = takenHashArm,
                  let textView = Self.editableTextView(panel?.firstResponder),
                  !textView.hasMarkedText(),
                  textView.string == arm.draft
            else {
                return nil
            }
            guard textView.selectedRange() == NSRange(location: arm.caretUTF16, length: 0) else {
                return nil
            }
            return arm.key
        }()
        // The opener arm is judged against the live editor when no picker
        // is open: SwiftUI can report the caret one edit behind, and the
        // model mirror may not have caught a just-typed key. While a picker
        // is open, typing lands in its filter field, so the model state is
        // exact.
        var relationEqualsOpenerArmed: Bool = {
            guard model.relationEqualsOpenerRestorable,
                  let arm = model.equalsGestureArm
            else {
                return false
            }
            if model.picker != nil {
                return true
            }
            guard let textView = Self.editableTextView(panel?.firstResponder),
                  !textView.hasMarkedText(),
                  textView.string == arm.postDraft,
                  textView.selectedRange().length == 0,
                  let caretUTF8 = utf8Offset(
                      in: textView.string,
                      utf16Offset: textView.selectedRange().location
                  ),
                  caretUTF8 == arm.postCaretUTF8
            else {
                return false
            }
            return true
        }()
        let hashItemStartRestoreArmed: Bool = {
            guard model.hashItemStartOpenerRestorable,
                  let arm = model.hashItemStartRestoreArm,
                  let textView = Self.editableTextView(panel?.firstResponder),
                  !textView.hasMarkedText(),
                  textView.string == arm.draft,
                  textView.selectedRange() == NSRange(location: arm.caretUTF16, length: 0)
            else {
                model.clearHashItemStartRestoreArm()
                return false
            }
            return true
        }()
        var equalsGestureFastSecond: Bool = {
            guard let surface = model.equalsGestureSecondEqualsSurface(
                timestamp: event.timestamp,
                isRepeat: event.isARepeat,
                markedText: (panel?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
            ) else {
                return false
            }
            // With no picker open the key lands in the editor, so judge it
            // against the live editor for the same mirror-lag reason.
            if surface == .editor, model.picker == nil {
                guard let arm = model.equalsGestureArm,
                      let textView = Self.editableTextView(panel?.firstResponder),
                      textView.string == arm.postDraft,
                      textView.selectedRange().length == 0,
                      let caretUTF8 = utf8Offset(
                          in: textView.string,
                          utf16Offset: textView.selectedRange().location
                      ),
                      caretUTF8 == arm.postCaretUTF8
                else {
                    return false
                }
            }
            return true
        }()
        let hashAliasReplyPendingKey: String? = {
            guard hashAliasLiteralKey == nil,
                  let typedKey = typedHashAliasKey,
                  let textView = Self.editableTextView(panel?.firstResponder),
                  !textView.hasMarkedText()
            else {
                return nil
            }
            let selection = textView.selectedRange()
            guard selection.length == 0 else {
                return nil
            }
            return model.hashAliasReplyPending(
                liveString: textView.string,
                liveCaretUTF16: selection.location,
                hasMarkedText: false,
                typedKey: typedKey
            ) ? typedKey : nil
        }()
        let typedEqualsProbeKey = CaptureKeyCommandRouter.typedEqualsProbeKey(
            event: event,
            modifiers: deviceIndependentModifiers,
            pendingFirstKey: model.pendingEqualsFirstKey?.key
        )
        let equalsProbeReplyPendingKey: String? = {
            guard let typedKey = typedEqualsProbeKey,
                  let textView = Self.editableTextView(panel?.firstResponder),
                  !textView.hasMarkedText()
            else {
                return nil
            }
            let selection = textView.selectedRange()
            guard selection.length == 0 else {
                return nil
            }
            return model.equalsProbeReplyPending(
                liveString: textView.string,
                liveCaretUTF16: selection.location,
                hasMarkedText: false,
                typedKey: typedKey,
                timestamp: event.timestamp
            ) ? typedKey : nil
        }()
        let equalsGestureFastSecondKey = model.equalsGestureArm?.key ?? "="
        // Dot and semicolon arms clear on every key-down that is neither
        // their fast second key nor a Space/Escape restore. Also consume a
        // pending first key so navigation cannot leave a probe or late Bob
        // reply eligible to recreate stale gesture state.
        let modifierAliasKeys: Set<String> = [".", ";"]
        let hasModifierAliasArm = model.equalsGestureArm.map {
            modifierAliasKeys.contains($0.key)
        } == true
        let hasPendingModifierAlias = model.pendingEqualsFirstKey.map {
            modifierAliasKeys.contains($0.key)
        } == true
        if hasModifierAliasArm || hasPendingModifierAlias {
            let markedText = (panel?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
            let modifiersClear = deviceIndependentModifiers
                .intersection([.command, .control, .option]).isEmpty
            let isNotRepeat = !event.isARepeat
            let pendingAliasKey = model.pendingEqualsFirstKey?.key
            let armedAliasKey = model.equalsGestureArm?.key
            let isAliasFastSecond = equalsGestureFastSecond
                && event.characters == armedAliasKey
                && modifiersClear
                && !markedText
                && isNotRepeat
            let isAliasProbeSecond = pendingAliasKey != nil
                && equalsProbeReplyPendingKey == pendingAliasKey
                && typedEqualsProbeKey == pendingAliasKey
                && modifiersClear
                && !markedText
                && isNotRepeat
            let isCtrlBracketRestore =
                event.keyCode == 33
                && deviceIndependentModifiers.subtracting(.capsLock) == .control
            let isAliasRestore = hasModifierAliasArm
                && relationEqualsOpenerArmed
                && !markedText
                && isNotRepeat
                && (
                    (modifiersClear && (event.characters == " " || event.keyCode == 53))
                        || isCtrlBracketRestore
                )
            if !isAliasFastSecond && !isAliasProbeSecond && !isAliasRestore {
                model.clearModifierAliasArmForInterveningKey()
                relationEqualsOpenerArmed = false
                equalsGestureFastSecond = false
            }
        }
        if editorLeader == .none, holdSubmitKeyForTypeExpansionIfNeeded(event) {
            return nil
        }
        // Judged against the live editor for the same mirror-lag reason: just
        // after the first letter is typed or the last one is deleted, the model
        // still holds the old draft. Only Control-F asks, so no other key pays
        // for finding the editor.
        let draftIsEmpty =
            !model.pickerVisible
            && CaptureKeyCommandRouter.isControlF(
                event: event, modifiers: deviceIndependentModifiers)
            && (liveDraftEditor?.string ?? model.plainDraft).isEmpty
        let canDeclineQuestion =
            CaptureKeyCommandRouter.isControlD(
                event: event, modifiers: deviceIndependentModifiers)
            && !spellingStripWasOpen && caretEndsLineOfDraft && model.canDeclineQuestionRecord
        guard let command = keyRouter.command(
            for: event,
            context: CaptureKeyRoutingContext(
                similarRowsVisible: model.similarRowsVisibleForKeys,
                similarRowFocused: model.isSimilarRowFocused,
                completionVisible: model.completionVisible,
                recordCardActive: model.recordCardActive,
                recordAssistAvailable: model.recordAssistAvailable,
                recordCompletionListVisible: model.recordCompletionListVisible,
                recordEditorListVisible: model.recordEditorListVisible,
                recordShowsGenericCompletionFallback: model.recordShowsGenericCompletionFallback,
                completionHasSelection: model.selectedCompletionIndex != nil,
                completionHasSelectedHistoryTheme: model.completionHasSelectedHistoryTheme,
                completionThemeVisibilityWriteInFlight: model.completionThemeVisibilityWriteInFlight,
                stashPickerVisible: model.isStashPickerPresented,
                stashEntryCount: model.stashCount,
                templateShelfVisible: model.isTemplateShelfPresented,
                templateShelfKeys: model.isTemplateShelfPresented
                    ? model.templateShelfKeys : [],
                snippetPickerVisible: model.isSnippetPickerPresented,
                taskIDPromptVisible: model.taskIDPromptVisible,
                taskIDPromptIsTaskLink: model.taskIDPromptIsTaskLink,
                taskIDPromptIsDependency: model.taskIDPromptIsDependency,
                taskIDPromptIsTaskComplete: model.taskIDPromptIsTaskComplete,
                taskIDPromptIsWikilinkTask: model.taskIDPromptIsWikilinkTask,
                pomodoroNamePromptVisible: model.pomodoroNamePromptVisible,
                relationLabelPromptVisible: model.relationLabelPromptVisible,
                relationLabelPromptFieldIsEmpty: model.relationLabelFieldText.isEmpty,
                relationLabelPromptOneOff: model.relationLabelPrompt?.oneOff ?? false,
                relationLabelRenameActive: model.relationLabelRenameIsActive,
                relationLabelDescribeActive: model.relationLabelDescribeIsActive,
                relationLabelFieldHasMarkedText:
                    model.relationLabelPromptVisible
                    && ((panel?.firstResponder as? NSTextView)?.hasMarkedText() ?? false),
                    pickerSourceIsRelation: model.pickerSourceIsRelation,
                    moveChoiceVisible: model.moveChoiceVisible,
                    moveChoiceFilterFocused: model.moveChoiceVisible
                        && (Self.findPickerFilterField(
                            in: panel?.contentView,
                            identifier: moveChoiceFilterFieldAccessibilityIdentifier,
                            firstResponder: panel?.firstResponder
                        )?.holdsFirstResponder ?? false),
                    moveChoiceFilterIsEmpty: model.moveChoice?.filterText.isEmpty ?? true,
                    tookCardVisible: model.tookCardVisible,
                    tookCardRawEditing: model.tookCardRawEditing,
                    tookRawFieldFocused: model.tookCardRawEditing
                        && (Self.findPickerFilterField(
                            in: panel?.contentView,
                            identifier: tookRawFieldAccessibilityIdentifier,
                            firstResponder: panel?.firstResponder
                        )?.holdsFirstResponder ?? false),
                    mailCloseVisible: model.mailCloseVisible,
                    agentTodoVisible: model.agentTodoVisible,
                    heldReturnStops: model.heldReturnStops,
                    canDeclineQuestion: canDeclineQuestion,
                    pullInChoiceVisible: model.pullInChoiceVisible,
                    pullInFilterFocused: model.pullInChoiceVisible
                        && (Self.findPickerFilterField(
                            in: panel?.contentView,
                            identifier: pullInFilterFieldAccessibilityIdentifier,
                            firstResponder: panel?.firstResponder
                        )?.holdsFirstResponder ?? false),
                    pullInFilterIsEmpty: model.pullInChoice?.filterText.isEmpty ?? true,
                    pullInReasonFocused: model.pullInChoiceVisible
                        && (Self.findPickerFilterField(
                            in: panel?.contentView,
                            identifier: pullInReasonFieldAccessibilityIdentifier,
                            firstResponder: panel?.firstResponder
                        )?.holdsFirstResponder ?? false),
                    pullInLinkOpen: model.pullInLinkBandVisible,
                    pullInLinkCanToggleScope: model.pullInLink.canToggleTaskScope,
                    pullInLinkCanAccept: model.pullInLinkBandVisible
                        && model.pullInLink.selectionCanAccept,
                    pullInLinkNaming: model.pullInLinkNaming,
                    inboxRouteChoiceVisible: model.inboxRouteChoiceVisible,
                    refParentPickerVisible: model.refParentPickerVisible,
                    refParentPickerFilterFocused: model.refParentPickerVisible
                        && ((Self.findPickerFilterField(
                            in: panel?.contentView,
                            identifier: refParentPickerFilterFieldAccessibilityIdentifier,
                            firstResponder: panel?.firstResponder
                        )?.holdsFirstResponder ?? false)
                            || agentCardNameHoldsFocus),
                    refParentPickerIsAgent: model.refParentPicker?.isAgent == true,
                keyIsRepeat: event.isARepeat,
                pickerHasSelection: model.picker?.selectedRowID != nil,
                pickerVisible: model.pickerVisible,
                pickerSourceIsTaskLink: model.pickerSourceIsTaskLink,
                pickerSourceIsTaskComplete: model.pickerSourceIsTaskComplete,
                pickerSourceIsTaskGoto: model.pickerSourceIsTaskGoto,
                pickerSourceIsTaskDuplicate: model.pickerSourceIsTaskDuplicate,
                taskDuplicateInFlight: model.taskDuplicateInFlight,
                taskDuplicateEscapesOnQ: model.taskDuplicateInFlight
                    && !(panel?.firstResponder is NSTextView),
                pickerSourceIsWikilinkTask: model.pickerSourceIsWikilinkTask,
                pickerSourceIsBlockIDGoto: model.pickerSourceIsBlockIDGoto,
                pickerSourceIsNoteGoto: model.pickerSourceIsNoteGoto,
                pickerSourceIsParentTask: model.pickerSourceIsParentTask,
                pickerParentContinuationAvailable: model.pickerParentContinuationAvailable,
                pickerSourceIsProjectTaskMove: model.pickerSourceIsProjectTaskMove,
                pickerDispatchInFlight: model.taskGotoDispatchInFlight,
                pickerFilterIsEmpty: model.pickerFilterIsEmpty,
                pickerChipVisible: model.pickerChipVisible,
                pickerOperatorContinuationKeys: model.pickerOperatorContinuationKeys,
                pickerOperatorContinuationAliases: model.pickerOperatorContinuationAliases,
                taskIDPromptCyclesSuggestions: model.taskIDPromptCyclesSuggestions,
                closeTaskCommaArmed: model.closeTaskCommaArmed,
                draftIsBlank: !model.hasDraft,
                draftIsEmpty: draftIsEmpty,
                hashAliasLiteralKey: hashAliasLiteralKey,
                hashAliasReplyPendingKey: hashAliasReplyPendingKey,
                hashItemStartRestoreArmed: hashItemStartRestoreArmed,
                relationEqualsOpenerArmed: relationEqualsOpenerArmed,
                modifierAliasOpenerOwnPickerIsEmpty: model.modifierAliasOpenerOwnPickerIsEmpty,
                equalsGestureFastSecond: equalsGestureFastSecond,
                equalsGestureFastSecondKey: equalsGestureFastSecondKey,
                equalsProbeFirstKey: model.pendingEqualsFirstKey?.key,
                equalsProbeReplyPendingKey: equalsProbeReplyPendingKey,
                editorHasMarkedText: (panel?.firstResponder as? NSTextView)?.hasMarkedText() ?? false,
                editorSelectionIsCollapsed: Self.filterFieldSelectionIsCollapsed(
                    firstResponder: panel?.firstResponder
                ),
                editorLeaderPending: editorLeader == .live,
                oneItemEscapesOnQ: model.heldDraft != nil
                    && !(panel?.firstResponder is NSTextView),
                snippetSessionActive: model.isSnippetSessionActive,
                typeExpansionArmed: model.typeExpansionArmedForKeys,
                typeExpansionReturnGraceActive: model.typeExpansionReturnGraceActive,
                typeExpansionLeadApplied: model.typeExpansionLeadAppliedForKeys,
                saseCompletionVisible: model.saseCompletionVisible,
                saseSelectionIsFinished: model.saseSelectionIsFinished,
                sasePayloadCaret: model.sasePayloadCaret
                    || isSasePayloadInputContextOfCurrentEditor
            )
        ) else {
            // A focused similar-task row owns its strip keys. Any other
            // key unfocuses and passes through unchanged (⌘Z and ⌘↩
            // included) so typing stays native.
            if model.isSimilarRowFocused {
                model.unfocusSimilarRow()
            }
            // Any native key while the Pull-In discard warning is armed
            // disarms it, including filter typing and Cut.
            if model.pullInChoiceVisible {
                model.disarmPullInDiscardForNativeKey()
            }
            if !isSasePayloadInputContextOfCurrentEditor,
                !noteSaseRecipeSpacingIntentFromEvent(event)
            {
                noteRequirementMarkerExpansionIntentFromEvent(event)
                noteDrawerMarkerExpansionIntentFromEvent(event)
                noteTaskTagColonInsertionIntentFromEvent(event)
                noteSaseDirectiveExpansionIntentFromEvent(event)
                noteClipExpansionIntentFromEvent(event)
                noteSeparatorToggleIntentFromEvent(event)
                noteTypedSigilIntentFromEvent(event)
                noteTypedCharacterIntentFromEvent(event)
            }
            return event
        }

        if command == .escape, model.heldDraft != nil {
            // Held down, it must not close the panel once the other captures are back.
            heldKeyToSwallow = event.keyCode
        }
        if command == .cancelTaskDuplicate
            || (model.pickerSourceIsTaskDuplicate && [36, 76, 48].contains(event.keyCode))
        {
            // Held down past the copy, Return must not capture, Tab must not
            // type, and Escape must not close the card it just freed.
            heldKeyToSwallow = event.keyCode
        }
        if command == .armOrConfirmTemplateDelete {
            // Held down, repeats must neither disarm the row nor delete forward
            // in the editor after the last row closes the shelf.
            heldKeyToSwallow = event.keyCode
        }
        if command == .declineQuestionRecord {
            // Held down, it must not delete forward from Bob's new bullet.
            heldKeyToSwallow = event.keyCode
        }
        if command == .openSpelling {
            // Held down, it must not step through the typos.
            heldKeyToSwallow = event.keyCode
        }
        if command == .openSnippetCard {
            // Held down, T must not type into the card.
            heldKeyToSwallow = event.keyCode
        }
        if command == .consumeKey,
           let arm = takenHashArm,
           let literalKey = hashAliasLiteralKey,
           event.isARepeat,
           CaptureKeyCommandRouter.typedHashAliasKey(
               event: event,
               modifiers: deviceIndependentModifiers
           ) == literalKey
        {
            model.restoreHashAliasLiteralArm(arm)
        }
        if command == .typeLiteralForHashAlias,
           let arm = takenHashArm,
           hashAliasLiteralKey != nil
        {
            return model.replaceHashAliasWithLiteralKey(arm) ? nil : event
        }
        if case .restoreRelationEqualsOpener(let key) = command,
           relationEqualsOpenerArmed
        {
            return model.restoreRelationEqualsOpener(key: key) ? nil : event
        }
        if case .restoreHashItemStartOpener(let key) = command,
           hashItemStartRestoreArmed
        {
            let restored = model.restoreHashItemStartOpener(key: key)
            if !restored {
                model.clearHashItemStartRestoreArm()
            }
            return restored ? nil : event
        }
        if command == .undoEqualsGestureAndTypeLiteral {
            if model.undoEqualsGestureAndTypeLiteral() {
                return nil
            }
            noteSeparatorToggleIntentFromEvent(event)
            noteTypedSigilIntentFromEvent(event)
            return event
        }
        if command == .typeKeyBeforeEqualsReply {
            // The probe stores the one-shot re-ask; AppKit types the second
            // key natively. No separator intent is recorded for this key.
            guard let typedKey = typedEqualsProbeKey else {
                return event
            }
            Self.noteEqualsProbeIfEligible(
                firstResponder: panel?.firstResponder,
                model: model,
                typedKey: typedKey,
                timestamp: event.timestamp
            )
            return event
        }
        if command == .flipRelationDirection {
            model.flipRelationDirection(
                key: event.characters ?? "",
                timestamp: event.timestamp
            )
            return nil
        }
        if command == .flipRelationLabelDirection {
            model.flipRelationLabelDirection(
                key: event.characters ?? "",
                timestamp: event.timestamp,
                isRepeat: event.isARepeat
            )
            return nil
        }
        if command == .typeKeyBeforeHashAliasReply {
            // The probe stores the one-shot re-ask; AppKit types the second
            // key natively. No separator intent is recorded for this key.
            guard let typedKey = typedHashAliasKey else {
                return event
            }
            Self.noteHashAliasProbeIfEligible(
                firstResponder: panel?.firstResponder,
                model: model,
                typedKey: typedKey
            )
            return event
        }
        // A key another app synthesized can have no time.
        let pressedAt = event.timestamp > 0 ? event.timestamp : nil
        return perform(command, pressedAt: pressedAt) ? nil : event
    }

    /// Keys while one item is on its way. The editor is locked, so only the ways out and
    /// the app's own menu keys do anything, and nothing typed now lands in what comes next.
    private func routeOneItemKeyDown(_ event: NSEvent) -> NSEvent? {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        // Command with Comma, H, M, Q, or W.
        if modifiers.contains(.command), [43, 4, 46, 12, 13].contains(event.keyCode) {
            return event
        }
        heldKeyToSwallow = event.keyCode
        guard !event.isARepeat else { return nil }
        let isQ =
            event.keyCode == 12 && modifiers.subtracting(.shift).isEmpty
            && !(panel?.firstResponder is NSTextView)
        if isEscapeKey(event) || isQ {
            model.escapeOneItem()
        } else if event.keyCode == 8, modifiers == .control {
            model.stashDraftAndClose()
        } else if event.keyCode == 48, modifiers == .control {
            requestPanelSwitch()
        }
        return nil
    }

    /// Whether the open spelling strip used this key. Any other key closes it.
    private func spellingStripTakes(_ event: NSEvent) -> Bool {
        guard let strip = model.spellingStrip else { return false }
        guard model.visibleSpellingStrip != nil,
            (panel?.firstResponder as? NSTextView)?.hasMarkedText() != true,
            let key = keyRouter.spellingStripKey(for: event, isLearned: strip.isLearned)
        else {
            model.closeSpellingStrip()
            return false
        }
        if key != .nextFix, key != .previousFix {
            // Held down, a key that fixed a word must not then capture.
            heldKeyToSwallow = event.keyCode
        }
        model.performSpellingStripKey(key)
        return true
    }

    private func routeTookKeyDown(_ event: NSEvent) -> NSEvent? {
        if model.tookCardRawEditing,
            (panel?.firstResponder as? NSTextView)?.hasMarkedText() == true
        {
            return event
        }
        let rawFieldFocused = model.tookCardRawEditing
            && (Self.findPickerFilterField(
                in: panel?.contentView,
                identifier: tookRawFieldAccessibilityIdentifier,
                firstResponder: panel?.firstResponder
            )?.holdsFirstResponder ?? false)
        let context = CaptureKeyRoutingContext(
            tookCardVisible: true,
            tookCardRawEditing: model.tookCardRawEditing,
            tookRawFieldFocused: rawFieldFocused,
            keyIsRepeat: event.isARepeat
        )
        guard let command = keyRouter.command(for: event, context: context) else {
            return event
        }
        return perform(command) ? nil : event
    }

    private func routeSnippetCardKeyDown(_ event: NSEvent) -> NSEvent? {
        let focus = settleSnippetCardFocus()
        let context = CaptureKeyRoutingContext(
            snippetCardVisible: true,
            snippetCardFocus: focus,
            snippetCardFocusIsPending: model.snippetCard.isFocusPending,
            keyIsRepeat: event.isARepeat,
            editorHasMarkedText: (panel?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
        )
        guard let command = keyRouter.command(for: event, context: context) else {
            return event
        }
        switch command {
        case .snippetCardKey(.native), .snippetCardKey(.typeAhead), .snippetCardKey(.deleteAhead),
            .snippetCardKey(.newLine):
            break
        default:
            // Held down, this key must not reach what the card uncovers when it closes.
            heldKeyToSwallow = event.keyCode
        }
        return perform(command) ? nil : event
    }

    /// Gives the field the card wants the keyboard if it is on screen, and reports which
    /// field has it. A field can be one redraw behind the card, so it gets the card's text
    /// first: the next key must add to what was typed, never replace it.
    private func settleSnippetCardFocus() -> CaptureSnippetCardState.Field? {
        guard let panel, let card = model.snippetCard.card else { return nil }
        if model.snippetCard.isFocusPending {
            switch card.focus {
            case .trigger:
                Self.firstSubview(CaptureSnippetTriggerNSTextField.self, in: panel.contentView)?
                    .requestFirstResponder()
            case .text:
                Self.firstSubview(CaptureSnippetTextNSTextView.self, in: panel.contentView)?
                    .requestFirstResponder()
            }
        }
        if let text = panel.firstResponder as? CaptureSnippetTextNSTextView {
            if text.string != card.text, !text.hasMarkedText() {
                text.replaceAll(with: card.text)
            }
            return .text
        }
        let trigger =
            panel.firstResponder as? CaptureSnippetTriggerNSTextField
            ?? (panel.firstResponder as? NSTextView)?.delegate as? CaptureSnippetTriggerNSTextField
        guard let trigger else { return nil }
        if trigger.currentEditor().map({ !(($0 as? NSTextView)?.hasMarkedText() ?? false) }) ?? true,
            trigger.stringValue != card.trigger
        {
            trigger.replaceAll(with: card.trigger)
        }
        return .trigger
    }

    private static func firstSubview<Match: NSView>(
        _ type: Match.Type, in view: NSView?
    ) -> Match? {
        guard let view else { return nil }
        if let match = view as? Match { return match }
        for subview in view.subviews {
            if let match = firstSubview(type, in: subview) { return match }
        }
        return nil
    }

    private func performSnippetCardKey(_ action: CaptureSnippetCardKeyAction) -> Bool {
        let card = model.snippetCard
        switch action {
        case .native: return false
        case .consume: break
        case .pressReturn: card.pressReturn()
        case .newLine:
            let view = panel?.firstResponder as? CaptureSnippetTextNSTextView
            view?.insertText("\n", replacementRange: view?.selectedRange() ?? NSRange())
        case .pressTab: card.pressTab()
        case .flipScope: card.flipScope()
        case .edit: card.pressEdit()
        case .escape: card.pressEscape()
        case .typeAhead(let characters): card.typeAhead(characters)
        case .deleteAhead: card.deleteAhead()
        }
        return true
    }

    private func routeGapNoteKeyDown(_ event: NSEvent) -> NSEvent? {
        if (panel?.firstResponder as? NSTextView)?.hasMarkedText() == true {
            return event
        }
        let modifiers = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting(.capsLock)
        let repeated = event.isARepeat
        let textFocused = Self.gapNoteTextFieldIsFocused(
            firstResponder: panel?.firstResponder,
            in: panel?.contentView
        )

        if event.keyCode == 53, modifiers.isEmpty {
            if !repeated { model.escapeGapNoteCard() }
            return nil
        }
        if event.keyCode == 33, modifiers == .control {
            if !repeated { model.escapeGapNoteCard() }
            return nil
        }
        if event.keyCode == 3, modifiers == .command {
            if !repeated { model.fillInsteadOfGapNote() }
            return nil
        }
        if event.keyCode == 45, modifiers == .control {
            model.moveGapNoteRecallNext()
            return nil
        }
        if event.keyCode == 35, modifiers == .control {
            model.moveGapNoteRecallPrevious()
            return nil
        }
        if event.keyCode == 36 || event.keyCode == 76 {
            if repeated { return nil }
            model.commitGapNoteOrSkip()
            return nil
        }
        if !textFocused, modifiers.isEmpty,
           event.characters == "q" || event.characters == "Q"
        {
            if !repeated { model.escapeGapNoteCard() }
            return nil
        }
        if model.gapNoteSession?.isWriting == true {
            return nil
        }
        return event
    }

    static func gapNoteTextFieldIsFocused(
        firstResponder: NSResponder?,
        in view: NSView?
    ) -> Bool {
        if let field = firstResponder as? NSTextField,
           field.accessibilityIdentifier() == gapNoteTextFieldAccessibilityIdentifier
        {
            return true
        }
        if let editor = firstResponder as? NSTextView,
           editor.isFieldEditor,
           let field = editor.delegate as? NSTextField,
           field.accessibilityIdentifier() == gapNoteTextFieldAccessibilityIdentifier
        {
            return true
        }
        // SwiftUI may not make the field the delegate's direct owner during
        // the first focus transition. Once found, the field's current editor
        // is the authoritative focus check.
        guard let field = findAnyTextField(
            in: view,
            identifier: gapNoteTextFieldAccessibilityIdentifier
        ) else {
            return false
        }
        return field === firstResponder || field.currentEditor() === firstResponder
    }

    private static func findAnyTextField(
        in view: NSView?,
        identifier: String
    ) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField,
           field.accessibilityIdentifier() == identifier
        {
            return field
        }
        for subview in view.subviews {
            if let field = findAnyTextField(in: subview, identifier: identifier) {
                return field
            }
        }
        return nil
    }

    private func routeEventNoteKeyDown(_ event: NSEvent) -> NSEvent? {
        let editor = panel?.firstResponder as? NSTextView
        let command = keyRouter.command(
            for: event,
            context: CaptureKeyRoutingContext(
                keyIsRepeat: event.isARepeat,
                editorHasMarkedText: editor?.hasMarkedText() ?? false,
                gcalNoteModeVisible: true,
                gcalNoteEditing: eventNotes.isEditorKeySurface,
                gcalNoteCanUndoMutation: eventNotes.session?.canUndoMutation == true
            )
        )
        guard let command else { return event }
        switch command {
        case .switchPanel:
            requestPanelSwitch()
            return nil
        case .gcalNoteEscape:
            eventNotes.handleEscape()
            return nil
        case .gcalNoteMoveNext:
            eventNotes.moveSelection(1)
            return nil
        case .gcalNoteMovePrevious:
            eventNotes.moveSelection(-1)
            return nil
        case .gcalNoteOpenSelected:
            eventNotes.openSelectedEvent()
            return nil
        case .gcalNoteSave:
            eventNotes.save()
            return nil
        case .gcalNoteClear:
            eventNotes.clear()
            return nil
        case .gcalNoteToggleScope:
            eventNotes.toggleScope()
            return nil
        case .gcalNoteUndo:
            return eventNotes.undoLastMutation() ? nil : event
        case .consumeKey:
            return nil
        case .gcalNotePassThrough:
            return event
        default:
            return event
        }
    }

    private func routeMeetingNotesKeyDown(_ event: NSEvent) -> NSEvent? {
        let firstResponder = panel?.firstResponder
        let filterFocused = Self.meetingNotesFilterIsFocused(
            firstResponder: firstResponder,
            choosingMeeting: meetingNotes.session?.state == .choosingMeeting
        )
        let markedText = Self.meetingNotesSheetHasMarkedText(
            firstResponder: firstResponder,
            filterFocused: filterFocused
        )
        let command = keyRouter.command(
            for: event,
            context: CaptureKeyRoutingContext(
                keyIsRepeat: event.isARepeat,
                editorHasMarkedText: markedText,
                meetingNotesModeVisible: true,
                meetingNotesIsWriting: meetingNotes.isWriting,
                meetingNotesCanFile: meetingNotes.session?.canFile == true,
                meetingNotesFilterFocused: filterFocused,
                meetingNotesKnownUnsupported: meetingNotes.entryShouldBeHidden,
                meetingNotesSurface: meetingNotes.keySurface
            )
        )
        guard let command else { return event }
        switch command {
        case .switchPanel:
            if meetingNotes.isWriting { return nil }
            requestPanelSwitch()
            return nil
        case .meetingNotesEscape:
            meetingNotes.handleEscape()
            return nil
        case .meetingNotesMoveNext:
            meetingNotes.moveSelection(1)
            return nil
        case .meetingNotesMovePrevious:
            meetingNotes.moveSelection(-1)
            return nil
        case .meetingNotesOpenSelected:
            meetingNotes.openSelectedMeeting()
            return nil
        case .meetingNotesFile:
            meetingNotes.file()
            return nil
        case .meetingNotesRetry:
            meetingNotes.retryPreview()
            return nil
        case .consumeKey:
            return nil
        case .meetingNotesPassThrough:
            return event
        default:
            return nil
        }
    }

    /// The sheet's filter is an NSTextField or its field editor. The covered
    /// capture NSTextView is never a field editor, so q and IME stay on the
    /// sheet.
    static func meetingNotesFilterIsFocused(
        firstResponder: NSResponder?,
        choosingMeeting: Bool
    ) -> Bool {
        guard choosingMeeting else { return false }
        if firstResponder is NSTextField { return true }
        if let textView = firstResponder as? NSTextView, textView.isFieldEditor {
            return true
        }
        return false
    }

    static func meetingNotesSheetHasMarkedText(
        firstResponder: NSResponder?,
        filterFocused: Bool
    ) -> Bool {
        guard let textView = firstResponder as? NSTextView, textView.hasMarkedText() else {
            return false
        }
        return textView.isFieldEditor || filterFocused
    }

    /// Records the one-shot fast double-tap probe for a second alias key
    /// typed before Bob answers the first. Computes the post-key buffer from
    /// the live editor at key-down time, so nothing depends on when SwiftUI
    /// delivers the text change.
    static func noteHashAliasProbeIfEligible(
        firstResponder: NSResponder?,
        model: CapturePanelModel,
        typedKey: String
    ) {
        guard let textView = editableTextView(firstResponder),
              !textView.hasMarkedText()
        else {
            return
        }
        let selection = textView.selectedRange()
        guard selection.length == 0,
              selection.location >= 0
        else {
            return
        }
        let nsString = textView.string as NSString
        guard selection.location <= nsString.length else {
            return
        }
        let secondDraft = nsString.replacingCharacters(in: selection, with: typedKey)
        let secondUTF16 = selection.location + (typedKey as NSString).length
        guard let secondCaretUTF8 = utf8Offset(in: secondDraft, utf16Offset: secondUTF16)
        else {
            return
        }
        model.noteHashAliasBeforeReply(
            secondDraft: secondDraft,
            secondCaretUTF8: secondCaretUTF8
        )
    }

    /// Records the one-shot fast double-tap probe for a second `=`/`~`
    /// typed before Bob answers the first `=`. Computes the post-key buffer
    /// from the live editor at key-down time, so nothing depends on when
    /// SwiftUI delivers the text change.
    static func noteEqualsProbeIfEligible(
        firstResponder: NSResponder?,
        model: CapturePanelModel,
        typedKey: String,
        timestamp: TimeInterval
    ) {
        guard let textView = editableTextView(firstResponder),
              !textView.hasMarkedText()
        else {
            return
        }
        let selection = textView.selectedRange()
        guard selection.length == 0,
              selection.location >= 0
        else {
            return
        }
        let nsString = textView.string as NSString
        guard selection.location <= nsString.length else {
            return
        }
        let secondDraft = nsString.replacingCharacters(in: selection, with: typedKey)
        let secondUTF16 = selection.location + (typedKey as NSString).length
        guard let secondCaretUTF8 = utf8Offset(in: secondDraft, utf16Offset: secondUTF16)
        else {
            return
        }
        model.noteEqualsBeforeReply(
            secondDraft: secondDraft,
            secondCaretUTF8: secondCaretUTF8,
            secondKey: typedKey,
            secondTimestamp: timestamp
        )
    }

    private enum EditorLeader {
        case none
        /// Control-G was pressed, but the draft, the caret, or the focus moved since.
        case stale
        case live
    }

    private func takeEditorLeader() -> EditorLeader {
        let pending = model.editorLeaderPending
        let anchor = editorLeaderAnchor
        takenOneItem = model.takeEditorLeader()
        editorLeaderAnchor = nil
        guard pending else { return .none }
        guard let anchor,
            let textView = Self.editableTextView(panel?.firstResponder),
            textView.selectedRange() == anchor.selection,
            textView.string == anchor.text
        else {
            return .stale
        }
        return .live
    }

    /// What a LINK-band Return/Tab does when there is nothing to insert
    /// (stale caret, edited text, lost selection, zero rows, missing
    /// editor): the band closes and the key is consumed. Return never
    /// confirms the Pull-In while the band is open, so the documented
    /// "Return closes the band without confirming" holds on every failure
    /// path. Tab passes through to the host so focus traversal keeps
    /// working.
    private enum PullInLinkAcceptFailure {
        case stop
        case passThrough
    }

    /// Return/Tab with the LINK band open: splice bob's replacement through
    /// the reason field's editor (one undo step) and park the caret at
    /// `cursor_after`. An ID-less `((` row opens the NAME stage instead, and
    /// a guarded row (or the prompt's own task) inserts nothing and stays
    /// put. A ranged selection, a missing editor, or a stale caret closes
    /// the band instead of splicing a stale range.
    private func acceptPullInLinkFromKeyboard(
        onFailure: PullInLinkAcceptFailure
    ) -> Bool {
        func fail() -> Bool {
            model.closePullInLinkBand()
            switch onFailure {
            case .stop:
                return true
            case .passThrough:
                return false
            }
        }
        if case .disabled? = model.pullInLink.selectedAction {
            // A guarded row (or the prompt's own task) inserts nothing and
            // the band stays put: Return is answered, Tab goes to the host.
            switch onFailure {
            case .stop:
                model.rejectPullInLinkRow()
                return true
            case .passThrough:
                return false
            }
        }
        guard let panel,
            let field = Self.findPickerFilterField(
                in: panel.contentView,
                identifier: pullInReasonFieldAccessibilityIdentifier,
                firstResponder: panel.firstResponder
            ),
            let editor = field.currentEditor() as? NSTextView
        else {
            return fail()
        }
        let selection = editor.selectedRange()
        guard selection.length == 0 else {
            return fail()
        }
        if case .name? = model.pullInLink.selectedAction {
            guard model.beginPullInLinkName(
                fieldText: editor.string, caretUTF16: selection.location)
            else {
                return fail()
            }
            return true
        }
        guard let edit = model.pullInReasonLinkEdit(
            fieldText: editor.string, caretUTF16: selection.location)
        else {
            return fail()
        }
        // End the typed key's coalesced typing run first, so the splice is
        // its own undo step: Undo restores the literal pre-accept draft and
        // Redo replays exactly this replacement.
        editor.breakUndoCoalescing()
        editor.insertText(edit.insertion, replacementRange: edit.range)
        editor.breakUndoCoalescing()
        editor.setSelectedRange(NSRange(location: edit.caretUTF16, length: 0))
        editor.scrollRangeToVisible(NSRange(location: edit.caretUTF16, length: 0))
        model.didAcceptPullInLink(edit)
        return true
    }

    /// The NAME stage success splice. Its block ID field held focus while
    /// the write ran, so hand focus back to the reason field first, then
    /// insert bob's link over bob's `((` range as one native undo step.
    private func applyPullInLinkEdit(_ edit: PullInReasonLinkEdit) -> Bool {
        guard let panel,
            let field = Self.findPickerFilterField(
                in: panel.contentView,
                identifier: pullInReasonFieldAccessibilityIdentifier,
                firstResponder: panel.firstResponder
            )
        else {
            return false
        }
        if !field.holdsFirstResponder {
            _ = panel.makeFirstResponder(field)
        }
        guard let editor = field.currentEditor() as? NSTextView,
            NSMaxRange(edit.range) <= (editor.string as NSString).length
        else {
            return false
        }
        editor.breakUndoCoalescing()
        editor.insertText(edit.insertion, replacementRange: edit.range)
        editor.breakUndoCoalescing()
        editor.setSelectedRange(NSRange(location: edit.caretUTF16, length: 0))
        editor.scrollRangeToVisible(NSRange(location: edit.caretUTF16, length: 0))
        return true
    }

    /// Recall fills and Esc-restores rewrite the reason text model-side; the
    /// SwiftUI binding syncs the field on the next runloop, so read the live
    /// caret after that sync and refetch the LINK band there.
    private func syncPullInReasonCaretAfterProgrammaticFill() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let panel = self.panel,
                let field = Self.findPickerFilterField(
                    in: panel.contentView,
                    identifier: pullInReasonFieldAccessibilityIdentifier,
                    firstResponder: panel.firstResponder
                ),
                field.holdsFirstResponder,
                let editor = field.currentEditor() as? NSTextView
            else {
                return
            }
            let selection = editor.selectedRange()
            guard selection.length == 0 else { return }
            self.model.updatePullInReasonCaret(selection.location)
        }
    }

    private func resignPullInFilterIfFocused() {
        guard let panel,
              let field = Self.findPickerFilterField(
                in: panel.contentView,
                identifier: pullInFilterFieldAccessibilityIdentifier,
                firstResponder: panel.firstResponder
              ),
              field.holdsFirstResponder
        else {
            return
        }
        _ = panel.makeFirstResponder(nil)
    }

    private func resignInboxRouteFilterIfFocused() {
        guard let panel,
              let field = Self.findPickerFilterField(
                in: panel.contentView,
                identifier: inboxRouteFilterFieldAccessibilityIdentifier,
                firstResponder: panel.firstResponder
              ),
              field.holdsFirstResponder
        else {
            return
        }
        _ = panel.makeFirstResponder(nil)
    }

    /// The agent card's name is a text field too, so `q` types there.
    private var agentCardNameHoldsFocus: Bool {
        model.refParentPicker?.isAgent == true
            && Self.findBlockIDField(in: panel?.contentView)?.holdsFirstResponder == true
    }

    private func resignRefParentFilterIfFocused() {
        guard let panel,
              let field = Self.findPickerFilterField(
                in: panel.contentView,
                identifier: refParentPickerFilterFieldAccessibilityIdentifier,
                firstResponder: panel.firstResponder
              ),
              field.holdsFirstResponder
        else {
            return
        }
        _ = panel.makeFirstResponder(nil)
    }

    private func noteSeparatorToggleIntentFromEvent(_ event: NSEvent) {
        Self.noteSeparatorToggleIntentIfEligible(
            event: event,
            firstResponder: panel?.firstResponder,
            model: model,
            modalFieldActive: model.pickerVisible
                || model.taskIDPromptVisible
                || model.pomodoroNamePromptVisible
                || model.isStashPickerPresented
                || model.isTemplateShelfPresented
                || model.snippetModalVisible
                || model.editorInputLocked
        )
    }

    private func noteRequirementMarkerExpansionIntentFromEvent(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let eligibleKey = event.characters == " "
            && !event.isARepeat
            && modifiers.intersection([.command, .control, .option]).isEmpty
        guard let textView = Self.editableTextView(panel?.firstResponder),
              isDraftEditorResponder(textView),
              !textView.hasMarkedText()
        else {
            model.noteRequirementMarkerExpansionIntent(
                typed: "",
                text: "",
                selectedRange: NSRange(location: 0, length: 0),
                hasMarkedText: true
            )
            return
        }
        model.noteRequirementMarkerExpansionIntent(
            typed: eligibleKey ? " " : "",
            text: textView.string,
            selectedRange: textView.selectedRange(),
            hasMarkedText: textView.hasMarkedText()
        )
    }

    /// Records a physical `*` for the drawer-star rewrite lane. Shift is
    /// allowed (a US keyboard needs it for `*`); Command, Control, and Option
    /// stay native, as do repeats, marked text, and selections.
    private func noteDrawerMarkerExpansionIntentFromEvent(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let eligibleKey = event.characters == "*"
            && !event.isARepeat
            && modifiers.intersection([.command, .control, .option]).isEmpty
        guard let textView = Self.editableTextView(panel?.firstResponder),
              isDraftEditorResponder(textView),
              !textView.hasMarkedText()
        else {
            model.noteDrawerMarkerExpansionIntent(
                typed: "",
                text: "",
                selectedRange: NSRange(location: 0, length: 0),
                hasMarkedText: true
            )
            model.cancelDrawerTitleExpansionSession()
            return
        }
        model.noteDrawerMarkerExpansionIntent(
            typed: eligibleKey ? "*" : "",
            text: textView.string,
            selectedRange: textView.selectedRange(),
            hasMarkedText: textView.hasMarkedText()
        )
        let typed = event.characters ?? ""
        let canExtendTitle =
            !event.isARepeat
            && modifiers.intersection([.command, .control, .option]).isEmpty
            && !typed.isEmpty
            && typed.rangeOfCharacter(from: .controlCharacters) == nil
        model.noteDrawerTitleTypingIntent(
            typed: canExtendTitle ? typed : "",
            text: textView.string,
            selectedRange: textView.selectedRange(),
            hasMarkedText: textView.hasMarkedText()
        )
    }

    /// Records a physical lowercase `o` for the task-tag colon rewrite lane.
    /// Shift, Command, Control, and Option stay native, as do repeats, marked
    /// text, and selections. Bob decides eligibility; this only avoids asking
    /// on paste or unrelated edits.
    private func noteTaskTagColonInsertionIntentFromEvent(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let eligibleKey = event.characters == "o"
            && !event.isARepeat
            && modifiers.intersection([.command, .control, .option, .shift]).isEmpty
        guard let textView = Self.editableTextView(panel?.firstResponder),
              isDraftEditorResponder(textView),
              !textView.hasMarkedText()
        else {
            model.noteTaskTagColonInsertionIntent(
                typed: "",
                text: "",
                selectedRange: NSRange(location: 0, length: 0),
                hasMarkedText: true
            )
            return
        }
        model.noteTaskTagColonInsertionIntent(
            typed: eligibleKey ? "o" : "",
            text: textView.string,
            selectedRange: textView.selectedRange(),
            hasMarkedText: textView.hasMarkedText()
        )
    }

    /// Records only a live lowercase `a` directly after `%s`. Bob alone
    /// decides whether the current task line admits the recipe shortcut.
    private func noteSaseDirectiveExpansionIntentFromEvent(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let eligibleKey = event.characters == "a"
            && !event.isARepeat
            && modifiers.intersection([.command, .control, .option, .shift]).isEmpty
        guard let textView = Self.editableTextView(panel?.firstResponder),
              isDraftEditorResponder(textView),
              !textView.hasMarkedText()
        else {
            model.noteSaseDirectiveExpansionIntent(
                typed: "",
                text: "",
                selectedRange: NSRange(location: 0, length: 0),
                hasMarkedText: true
            )
            return
        }
        model.noteSaseDirectiveExpansionIntent(
            typed: eligibleKey ? "a" : "",
            text: textView.string,
            selectedRange: textView.selectedRange(),
            hasMarkedText: textView.hasMarkedText()
        )
    }

    /// Records only a live `*` that finishes a `%c*`. Shift is allowed, since a
    /// US keyboard needs it for the star.
    private func noteClipExpansionIntentFromEvent(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let textView = Self.editableTextView(panel?.firstResponder)
        let eligible =
            event.characters == "*" && !event.isARepeat
            && modifiers.isDisjoint(with: [.command, .control, .option])
            && isDraftEditorResponder(textView)
        model.noteClipExpansionIntent(
            typed: eligible ? "*" : "",
            text: textView?.string ?? "",
            selectedRange: textView?.selectedRange() ?? NSRange(location: 0, length: 0),
            hasMarkedText: textView?.hasMarkedText() ?? false
        )
    }

    /// Records only a live recipe sigil typed straight after `%sase:`. Bob
    /// alone decides whether a Space keeps the default machine there.
    private func noteSaseRecipeSpacingIntentFromEvent(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !event.isARepeat,
            modifiers.intersection([.command, .control, .option]).isEmpty,
            let textView = Self.editableTextView(panel?.firstResponder),
            isDraftEditorResponder(textView)
        else {
            return false
        }
        return model.noteSaseRecipeSpacingIntent(
            typed: event.characters ?? "",
            text: textView.string,
            selectedRange: textView.selectedRange(),
            hasMarkedText: textView.hasMarkedText()
        )
    }

    /// Absorbs the one `*` that may already be queued when Bob's drawer
    /// expansion reply lands. Grammar and eligibility stay in Bob; the Mac
    /// only keeps the caret between Bob's returned pairs.
    private func absorbDrawerMarkerOvertypeIfNeeded(_ event: NSEvent) -> Bool {
        // Backspace has its own marker-aware path below, which can use the
        // just-expanded skeleton even before capture-parse returns.
        guard event.keyCode != 51 else {
            return false
        }
        guard let textView = Self.editableTextView(panel?.firstResponder),
              isDraftEditorResponder(textView)
        else {
            model.cancelDrawerMarkerOvertype()
            return false
        }
        let selection = textView.selectedRange()
        let caretUTF8 = selection.length == 0
            ? utf8Offset(in: textView.string, utf16Offset: selection.location)
            : nil
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let canAbsorb = !event.isARepeat
            && !textView.hasMarkedText()
            && selection.length == 0
            && modifiers.intersection([.command, .control, .option]).isEmpty
        if canAbsorb,
            event.characters == "*",
            let caretUTF8,
            let targetUTF8 = model.drawerTitleOvertypeCaretUTF8(
                in: textView.string,
                caretUTF8: caretUTF8
            ),
            let targetUTF16 = utf16Range(
                in: textView.string,
                start: targetUTF8,
                end: targetUTF8
            )?.location
        {
            let collapsed = NSRange(location: targetUTF16, length: 0)
            let undoManager = textView.undoManager
            undoManager?.disableUndoRegistration()
            textView.setSelectedRange(collapsed)
            textView.scrollRangeToVisible(collapsed)
            undoManager?.enableUndoRegistration()
            model.cancelDrawerMarkerOvertype()
            return true
        }
        return model.absorbDrawerMarkerOvertype(
            typed: canAbsorb ? event.characters : nil,
            text: textView.string,
            caretUTF8: caretUTF8,
            canAbsorb: canAbsorb
        )
    }

    /// Absorbs exactly one `:` or `;` already queued at the untouched
    /// auto-inserted task-tag colon. Grammar and eligibility stay in Bob;
    /// the Mac only keeps the caret after Bob's colon.
    private func absorbTaskTagColonOvertypeIfNeeded(_ event: NSEvent) -> Bool {
        guard event.keyCode != 51 else {
            return false
        }
        guard let textView = Self.editableTextView(panel?.firstResponder),
              isDraftEditorResponder(textView)
        else {
            model.cancelTaskTagColonOvertype()
            return false
        }
        let selection = textView.selectedRange()
        let caretUTF8 = selection.length == 0
            ? utf8Offset(in: textView.string, utf16Offset: selection.location)
            : nil
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let canAbsorb = !event.isARepeat
            && !textView.hasMarkedText()
            && selection.length == 0
            && modifiers.intersection([.command, .control, .option, .shift]).isEmpty
        return model.absorbTaskTagColonOvertype(
            typed: canAbsorb ? event.characters : nil,
            text: textView.string,
            caretUTF8: caretUTF8,
            canAbsorb: canAbsorb
        )
    }

    /// Reconciles only Bob's untouched `%sa` expansion with an uninterrupted
    /// full spelling. Syntax and eligibility stay with Bob's rewrite/parser.
    private func absorbSaseDirectiveExpansionOvertypeIfNeeded(_ event: NSEvent) -> Bool {
        guard event.keyCode != 51 else {
            return false
        }
        guard let textView = Self.editableTextView(panel?.firstResponder),
              isDraftEditorResponder(textView)
        else {
            model.cancelSaseDirectiveExpansion()
            return false
        }
        let selection = textView.selectedRange()
        let caretUTF8 = selection.length == 0
            ? utf8Offset(in: textView.string, utf16Offset: selection.location)
            : nil
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let canAbsorb = !event.isARepeat
            && !textView.hasMarkedText()
            && selection.length == 0
            && modifiers.intersection([.command, .control, .option]).isEmpty
        switch model.saseAutoFillKeyAction(
            typed: canAbsorb ? event.characters : nil,
            text: textView.string,
            caretUTF8: caretUTF8
        ) {
        case .passThrough:
            break
        case .extendSpelling:
            return false
        case .consume, .finishTag, .chooseMachine, .clearRecipe:
            return true
        case .insertPayload:
            insertSasePayload(event, in: textView)
            return true
        }
        switch model.saseDirectiveExpansionKeyAction(
            typed: canAbsorb ? event.characters : nil,
            text: textView.string,
            caretUTF8: caretUTF8
        ) {
        case .passThrough, .extendSpelling:
            return false
        case .consume:
            return true
        case .moveCaret(let target):
            guard let caret = utf16Range(in: textView.string, start: target, end: target) else {
                return false
            }
            let undoManager = textView.undoManager
            undoManager?.disableUndoRegistration()
            textView.setSelectedRange(caret)
            textView.scrollRangeToVisible(caret)
            undoManager?.enableUndoRegistration()
            return true
        case .insertPayload:
            insertSasePayload(event, in: textView)
            return true
        case .reconcile(let edit, _):
            return Self.applySaseDirectiveEdit(edit, in: textView, model: model)
        }
    }

    /// Recipe text goes in here, past the capture alias lanes.
    private func insertSasePayload(_ event: NSEvent, in textView: NSTextView) {
        model.noteSaseKeystroke(typed: event.characters ?? "")
        textView.insertText(
            event.characters ?? "", replacementRange: textView.selectedRange())
        model.adoptInsertedSasePayload(
            textView.string,
            caretUTF8: utf8Offset(
                in: textView.string, utf16Offset: textView.selectedRange().location))
    }

    private var isSasePayloadInputContextOfCurrentEditor: Bool {
        guard let textView = Self.editableTextView(panel?.firstResponder),
              isDraftEditorResponder(textView),
              textView.selectedRange().length == 0,
              let caretUTF8 = utf8Offset(
                  in: textView.string,
                  utf16Offset: textView.selectedRange().location
              )
        else {
            return false
        }
        return model.isSasePayloadInputContext(text: textView.string, caretUTF8: caretUTF8)
    }

    /// Absorbs the two keys that may already be queued to complete the
    /// requirement marker Bob just inserted. Grammar and eligibility stay in
    /// Bob; the Mac only keeps the caret at the returned rewrite position.
    private func absorbRequirementMarkerOvertypeIfNeeded(_ event: NSEvent) -> Bool {
        // Backspace has its own marker-aware path below, which can use the
        // just-expanded marker even before capture-parse returns.
        guard event.keyCode != 51 else {
            return false
        }
        guard let textView = Self.editableTextView(panel?.firstResponder),
              isDraftEditorResponder(textView)
        else {
            model.cancelRequirementMarkerOvertype()
            return false
        }
        let selection = textView.selectedRange()
        let caretUTF8 = selection.length == 0
            ? utf8Offset(in: textView.string, utf16Offset: selection.location)
            : nil
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let canAbsorb = !event.isARepeat
            && !textView.hasMarkedText()
            && selection.length == 0
            && modifiers.intersection([.command, .control, .option]).isEmpty
        return model.absorbRequirementMarkerOvertype(
            typed: canAbsorb ? event.characters : nil,
            text: textView.string,
            caretUTF8: caretUTF8,
            canAbsorb: canAbsorb
        )
    }

    /// Absorbs remaining unique-prefix name letters on `=`/`x=`, or one
    /// trailing Space on `#`, while Bob's expansion arm is live.
    private func absorbTypeExpansionOvertypeIfNeeded(_ event: NSEvent) -> Bool {
        guard event.keyCode != 51, event.keyCode != 48,
              event.keyCode != 36, event.keyCode != 76
        else {
            return false
        }
        guard let textView = Self.editableTextView(panel?.firstResponder),
              isDraftEditorResponder(textView)
        else {
            return false
        }
        let selection = textView.selectedRange()
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let canAbsorb = !event.isARepeat
            && !textView.hasMarkedText()
            && selection.length == 0
            && modifiers.intersection([.command, .control, .option]).isEmpty
        return model.absorbTypeExpansionOvertype(
            typed: canAbsorb ? event.characters : nil,
            text: textView.string,
            caretUTF16: selection.length == 0 ? selection.location : nil,
            canAbsorb: canAbsorb
        )
    }

    /// Records a physically Shift- or Option-typed capture sigil for the
    /// alias-tip lane. Separate from the rewrite-lane separator intent.
    static func noteTypedSigilIntentIfEligible(
        event: NSEvent,
        firstResponder: NSResponder?,
        model: CapturePanelModel,
        modalFieldActive: Bool
    ) {
        guard !modalFieldActive,
            model.typingTipsEnabled,
            let characters = event.characters,
            CapturePanelModel.typedSigilTriggers.contains(characters),
            let textView = editableTextView(firstResponder),
            !textView.hasMarkedText(),
            !event.isARepeat
        else {
            return
        }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers.contains(.shift) || modifiers.contains(.option) else {
            return
        }
        guard modifiers.intersection([.command, .control]).isEmpty else {
            return
        }
        let selection = textView.selectedRange()
        guard selection.length == 0 else {
            return
        }
        model.noteTypedSigilIntent(
            sigil: characters,
            text: textView.string,
            selectedRange: selection
        )
    }

    private func noteTypedSigilIntentFromEvent(_ event: NSEvent) {
        Self.noteTypedSigilIntentIfEligible(
            event: event,
            firstResponder: panel?.firstResponder,
            model: model,
            modalFieldActive: model.pickerVisible
                || model.taskIDPromptVisible
                || model.pomodoroNamePromptVisible
                || model.isStashPickerPresented
                || model.isTemplateShelfPresented
                || model.snippetModalVisible
                || model.editorInputLocked
        )
    }

    /// Records one physical character typed live into the draft editor at a
    /// collapsed caret, the only edit that may let Bob's `auto_apply`
    /// expand the draft. Repeats, Command/Control chords, marked text,
    /// selections, and modal fields record nothing (and clear any record).
    private func noteTypedCharacterIntentFromEvent(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let modalFieldActive = model.pickerVisible
            || model.taskIDPromptVisible
            || model.pomodoroNamePromptVisible
            || model.isStashPickerPresented
            || model.isTemplateShelfPresented
            || model.snippetModalVisible
            || model.editorInputLocked
        guard !modalFieldActive,
              !event.isARepeat,
              modifiers.intersection([.command, .control]).isEmpty,
              let typed = event.characters,
              let textView = Self.editableTextView(panel?.firstResponder),
              isDraftEditorResponder(textView)
        else {
            model.noteTypedCharacterIntent(
                typed: "",
                text: "",
                selectedRange: NSRange(location: 0, length: 0),
                hasMarkedText: true
            )
            return
        }
        model.noteTypedCharacterIntent(
            typed: typed,
            text: textView.string,
            selectedRange: textView.selectedRange(),
            hasMarkedText: textView.hasMarkedText()
        )
    }

    /// Return (plain, Command, or Control; never Shift/Option newlines)
    /// pressed while a live typed key's analysis is still in flight waits
    /// for it, so the unexpanded draft never submits under Bob's expansion.
    /// The model replays the key against the resulting state.
    private func holdSubmitKeyForTypeExpansionIfNeeded(_ event: NSEvent) -> Bool {
        // A type-ahead Return already waits for its replayed edits' analysis.
        guard event.keyCode == 36 || event.keyCode == 76,
              !isDispatchingReplayedKey,
              !isReplayingTypeAheadKeys
        else {
            return false
        }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers.intersection([.shift, .option]).isEmpty,
              !model.recordCardActive,
              !model.pickerVisible,
              !model.inlinePromptVisible,
              !model.isStashPickerPresented,
              !model.isTemplateShelfPresented,
              !model.snippetModalVisible,
              let textView = Self.editableTextView(panel?.firstResponder),
              isDraftEditorResponder(textView),
              !textView.hasMarkedText()
        else {
            return false
        }
        let openAfterCapture = !modifiers.intersection([.command, .control]).isEmpty
        return model.holdSubmitKeyForTypeExpansion(
            openAfterCapture: openAfterCapture
        ) { [weak self] in
            _ = self?.routeKeyDown(event)
        }
    }

    /// While an inline naming prompt is open, a key event with no control holding first
    /// responder would be dropped. Re-claim only that orphaned state, leaving focused
    /// controls such as buttons alone.
    private func repairPromptFieldFocusIfOrphaned() {
        guard let panel, Self.blockIDFocusIsOrphaned(in: panel) else {
            return
        }

        if model.taskIDPromptVisible,
           model.taskIDPrompt?.isSaving != true,
           let field = Self.findBlockIDField(in: panel.contentView)
        {
            field.requestFirstResponder()
            CaptureSignpost.event("block-id-focus-repaired")
            return
        }

        if model.pullInLinkNaming,
           model.pullInLink.name?.isSaving != true,
           let field = Self.findBlockIDField(in: panel.contentView)
        {
            field.requestFirstResponder()
            CaptureSignpost.event("block-id-focus-repaired")
            return
        }

        if model.refParentPicker?.agent?.field == .name,
           let field = Self.findBlockIDField(in: panel.contentView)
        {
            field.requestFirstResponder()
            CaptureSignpost.event("block-id-focus-repaired")
            return
        }

        if model.pomodoroNamePromptVisible,
           model.pomodoroNamePrompt?.isSaving != true,
           let field = Self.findPomodoroNameField(in: panel.contentView)
        {
            field.requestFirstResponder()
            CaptureSignpost.event("pomodoro-name-focus-repaired")
            return
        }

        if model.relationLabelPromptVisible,
           model.relationLabelPrompt?.isSaving != true,
           let field = Self.findRelationLabelField(in: panel.contentView)
        {
            field.requestFirstResponder()
            CaptureSignpost.event("relation-label-focus-repaired")
        }
    }

    static func blockIDFocusIsOrphaned(in window: NSWindow) -> Bool {
        guard let responder = window.firstResponder as? NSView else {
            return true
        }
        return responder === window.contentView
    }

    static func findBlockIDField(in view: NSView?) -> BlockIDNSTextField? {
        findTextField(
            in: view,
            identifier: blockIDFieldAccessibilityIdentifier
        )
    }

    static func findPomodoroNameField(in view: NSView?) -> PomodoroNameNSTextField? {
        findTextField(
            in: view,
            identifier: pomodoroNameFieldAccessibilityIdentifier
        )
    }

    static func findRelationLabelField(in view: NSView?) -> RelationLabelNSTextField? {
        findTextField(
            in: view,
            identifier: relationLabelFieldAccessibilityIdentifier
        )
    }

    static func findPickerFilterField(
        in view: NSView?,
        identifier: String = pickerFilterFieldAccessibilityIdentifier,
        firstResponder: NSResponder? = nil
    ) -> CapturePickerFilterNSTextField? {
        let responder = firstResponder ?? view?.window?.firstResponder
        if let field = pickerFilterField(
            fromFirstResponder: responder,
            identifier: identifier
        ) {
            return field
        }
        return findTextField(
            in: view,
            identifier: identifier
        )
    }

    /// Cheap path: the filter field itself, or its field editor whose
    /// delegate is that field. Misses fall back to the view-tree walk.
    static func pickerFilterField(
        fromFirstResponder firstResponder: NSResponder?,
        identifier: String
    ) -> CapturePickerFilterNSTextField? {
        if let field = firstResponder as? CapturePickerFilterNSTextField,
           field.accessibilityIdentifier() == identifier
        {
            return field
        }
        if let textView = firstResponder as? NSTextView,
           let field = textView.delegate as? CapturePickerFilterNSTextField,
           field.accessibilityIdentifier() == identifier
        {
            return field
        }
        return nil
    }

    /// While the picker is visible the filter field owns keystrokes. A key
    /// that raced the open lands in the disabled editor's view otherwise, so
    /// claim the filter field before routing, like `findBlockIDField`.
    private func repairPickerFilterFocusIfNeeded() {
        guard let panel else { return }
        if model.pickerVisible,
           let field = Self.findPickerFilterField(
            in: panel.contentView,
            firstResponder: panel.firstResponder
           ),
           !field.holdsFirstResponder
        {
            field.requestFirstResponder()
            CaptureSignpost.event("picker-filter-focus-repaired")
            return
        }
        if model.pullInChoiceVisible,
           model.focusRequest.target == .pullInFilter,
           let field = Self.findPickerFilterField(
               in: panel.contentView,
               identifier: pullInFilterFieldAccessibilityIdentifier,
               firstResponder: panel.firstResponder
           ),
           !field.holdsFirstResponder
        {
            field.requestFirstResponder()
            CaptureSignpost.event("pull-in-filter-focus-repaired")
            return
        }
        if model.pullInChoiceVisible,
            model.focusRequest.target == .pullInReasonField,
            model.pullInChoice?.activeReasonKey != nil,
            let field = Self.findPickerFilterField(
                in: panel.contentView,
                identifier: pullInReasonFieldAccessibilityIdentifier,
                firstResponder: panel.firstResponder
            ),
            !field.holdsFirstResponder
        {
            field.requestFirstResponder()
            CaptureSignpost.event("pull-in-reason-focus-repaired")
            return
        }
        if model.inboxRouteChoiceVisible,
           model.focusRequest.target == .inboxRouteFilter,
           let field = Self.findPickerFilterField(
               in: panel.contentView,
               identifier: inboxRouteFilterFieldAccessibilityIdentifier,
               firstResponder: panel.firstResponder
           ),
           !field.holdsFirstResponder
        {
            field.requestFirstResponder()
            CaptureSignpost.event("inbox-route-filter-focus-repaired")
            return
        }
        if model.refParentPickerVisible,
           model.focusRequest.target == .refParentFilter,
           let field = Self.findPickerFilterField(
               in: panel.contentView,
               identifier: refParentPickerFilterFieldAccessibilityIdentifier,
               firstResponder: panel.firstResponder
           ),
           !field.holdsFirstResponder
        {
            field.requestFirstResponder()
            CaptureSignpost.event("ref-parent-filter-focus-repaired")
            return
        }
        if model.isSnippetPickerPresented,
            model.focusRequest.target == .snippetPickerFilter,
            let field = Self.findPickerFilterField(
                in: panel.contentView,
                identifier: snippetPickerFilterFieldAccessibilityIdentifier,
                firstResponder: panel.firstResponder
            ),
            !field.holdsFirstResponder
        {
            field.requestFirstResponder()
            CaptureSignpost.event("snippet-picker-filter-focus-repaired")
        }
    }

    private static func findTextField<Field: NSTextField>(
        in view: NSView?,
        identifier: String
    ) -> Field? {
        guard let view else {
            return nil
        }
        if let field = view as? Field,
           field.accessibilityIdentifier() == identifier
        {
            return field
        }
        for subview in view.subviews {
            if let field: Field = findTextField(in: subview, identifier: identifier) {
                return field
            }
        }
        return nil
    }

    // Ctrl-J, Ctrl-Shift-O, Ctrl-U, the placeholder-row Backspace, and Tab/Shift-Tab bullet
    // indentation all act directly on the draft's backing `NSTextView` (found via the
    // first responder) so undo, IME, and accessibility stay native instead of routing
    // through `CapturePanelModel`.
    static func editableTextView(_ responder: NSResponder?) -> NSTextView? {
        guard let textView = responder as? NSTextView, textView.isEditable else {
            return nil
        }
        return textView
    }

    /// True when the focused editor holds no selected range, so Command-X
    /// toggles the task scope instead of cutting. A non-text first responder
    /// (the picker list itself) counts as collapsed.
    static func filterFieldSelectionIsCollapsed(firstResponder: NSResponder?) -> Bool {
        ((firstResponder as? NSTextView)?.selectedRange().length ?? 0) == 0
    }

    // Intervenes only when the caret's collapsed selection sits on a physical line whose
    // complete content is an even-space empty-bullet placeholder (`- `, `  - `, …) that
    // Ctrl-J inserts. Every other selection, line, or content passes back `nil` so
    // AppKit's ordinary Backspace behavior is untouched.
    static func emptyBulletRowDeletionRange(in textView: NSTextView) -> NSRange? {
        let selection = textView.selectedRange()
        guard selection.length == 0 else {
            return nil
        }

        let text = textView.string as NSString
        var lineStart = 0
        var contentsEnd = 0
        text.getLineStart(
            &lineStart,
            end: nil,
            contentsEnd: &contentsEnd,
            for: NSRange(location: selection.location, length: 0)
        )
        let contentRange = NSRange(location: lineStart, length: contentsEnd - lineStart)
        guard isEmptyAuthoredDashPlaceholder(text, contentRange: contentRange) else {
            return nil
        }

        if lineStart == 0 {
            return contentRange
        }
        return NSRange(location: lineStart - 1, length: contentRange.length + 1)
    }

    /// True when `contentRange` is exactly even ASCII spaces followed by `- `.
    private static func isEmptyAuthoredDashPlaceholder(
        _ text: NSString,
        contentRange: NSRange
    ) -> Bool {
        guard contentRange.length >= 2 else {
            return false
        }
        var leadingSpaces = 0
        while leadingSpaces < contentRange.length,
              text.character(at: contentRange.location + leadingSpaces) == asciiSpace
        {
            leadingSpaces += 1
        }
        guard leadingSpaces % 2 == 0,
              contentRange.length == leadingSpaces + 2,
              text.character(at: contentRange.location + leadingSpaces) == hyphen,
              text.character(at: contentRange.location + leadingSpaces + 1) == asciiSpace
        else {
            return false
        }
        return true
    }
}
