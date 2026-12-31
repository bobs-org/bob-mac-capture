import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Finishing a question from the capture panel: Return adds what Bob says is
/// missing, as one undo step, and submits once nothing is. Replies are real
/// Bob output from `Scripts/generate-question-fixtures.sh`.
@MainActor
final class CaptureQuestionPanelTests: XCTestCase {
    private let draft = "!dev:port"
    private let filled = "!dev:port\n- answer:: "
    private let answered = "!dev:port\n- answer:: Port 8080.\n- Only on the tailnet."
    /// An agent answered this one, so the draft files it with no bullets.
    private let bare = "!dev:pair"
    /// The same draft beside a new task.
    private let mixed = "Buy milk\n\n!dev:pair"
    private let readFirst = "Read the answer, then press Return"
    private let noPreview = "Bob couldn't show this draft, so nothing was captured"
    /// A dry run that died before it answered.
    private static let broken = "no answer"
    /// What No record adds.
    private let bullet = "\n- record:: no"
    private var answerField: Int { "!dev:port\n- answer:: ".utf8.count }

    func testEveryReturnAddsTheMissingBulletsInsteadOfSubmitting() async throws {
        for (openAfterCapture, copyTaskText) in [(false, false), (true, false), (false, true)] {
            let bob = try await previewedBob("question-missing", draft: draft)
            let model = bob.model
            XCTAssertEqual(model.primaryActionTitle, "Fill In")
            XCTAssertFalse(model.draftIsJustFilledIn)

            model.submit(openAfterCapture: openAfterCapture, copyTaskText: copyTaskText)
            XCTAssertEqual(model.plainDraft, filled)
            XCTAssertEqual(model.collapsedSelectionUTF8Offset(), answerField)
            XCTAssertEqual(model.statusText, "Write the answer, then press Return")
            XCTAssertTrue(model.draftIsJustFilledIn)
            XCTAssertFalse(model.isSubmitting)
            XCTAssertNil(model.errorMessage)
            XCTAssertEqual(try bob.writes(), [])
        }
    }

    func testReturnSubmitsOnceNothingIsMissing() async throws {
        let bob = try await previewedBob("question-ready", draft: answered)
        let model = bob.model
        XCTAssertNil(model.questionClosePresentation)
        XCTAssertNotEqual(model.primaryActionTitle, "Fill In")
        try bob.replies(fixture("question-written"))

        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting && model.plainDraft.isEmpty }
        let writes = try bob.writes()
        XCTAssertEqual(writes.count, 1)
        XCTAssertTrue(writes[0].contains("-- \(answered)"), writes[0])
    }

    func testReturnOnABlankFieldOnlyMovesTheCaret() async throws {
        let bob = try await previewedBob("question-blank", draft: filled)
        let model = bob.model
        var edits = 0
        model.applyNativeRewriteEdit = { _ in
            edits += 1
            return true
        }
        model.submit(openAfterCapture: false)
        XCTAssertEqual(model.plainDraft, filled)
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), answerField)
        XCTAssertEqual(edits, 0, "nothing for Undo to take back")
        XCTAssertFalse(model.isSubmitting)
        XCTAssertEqual(try bob.writes(), [])
    }

    func testReturnBeforeThePreviewUsesTheRefusalsEdit() async throws {
        let bob = try FakeBob(preview: fixture("question-missing"))
        let model = bob.model
        try bob.replies(fixture("question-required"))
        model.plainDraft = draft
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, filled)
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), answerField)
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.errorCode)
        XCTAssertEqual(try bob.writes().count, 1)
    }

    func testAStaleReplyNeverChangesANewerDraft() async throws {
        // A preview of the old draft gives Return nothing to apply.
        let previewed = try await previewedBob("question-missing", draft: draft)
        try previewed.replies(fixture("question-written"))
        previewed.model.plainDraft = "Buy milk"
        XCTAssertNil(previewed.model.questionClosePresentation)
        XCTAssertNotEqual(previewed.model.primaryActionTitle, "Fill In")
        previewed.model.installCompatibleCaptureGrammarForTests()
        previewed.model.submit(openAfterCapture: false)
        try await waitUntil { !previewed.model.isSubmitting }
        let writes = try previewed.writes()
        XCTAssertEqual(writes.count, 1)
        XCTAssertTrue(writes[0].contains("-- Buy milk"), writes[0])

        // Nor does a refusal of the old draft, though its range would fit.
        let refused = try FakeBob(preview: fixture("question-missing"))
        try refused.replies(fixture("question-required"))
        refused.model.plainDraft = draft
        refused.model.installCompatibleCaptureGrammarForTests()
        refused.model.submit(openAfterCapture: false)
        XCTAssertTrue(refused.model.isSubmitting)
        refused.model.plainDraft = "!dev:port and more"
        try await waitUntil { !refused.model.isSubmitting }
        XCTAssertEqual(refused.model.plainDraft, "!dev:port and more")
        XCTAssertFalse(refused.model.draftIsJustFilledIn)
    }

    func testOlderBobKeepsReturnAsItWas() async throws {
        let bob = try FakeBob(preview: fixture("question-missing", dropping: "question_close"))
        let model = bob.model
        try await preview(model, draft: draft)
        XCTAssertNil(model.questionClosePresentation)
        XCTAssertNotEqual(model.primaryActionTitle, "Fill In")

        try bob.replies(fixture("question-required", dropping: "question_close"))
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }
        XCTAssertEqual(try bob.writes().count, 1)
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(model.errorCode, "question_answer_required")
        XCTAssertTrue(
            model.errorMessage?.hasPrefix("a question becomes Done only after") ?? false,
            model.errorMessage ?? "no message")
    }

    func testTwoQuestionsLeaveTheRefusalToBob() async throws {
        let both = "!dev:port\n\n!dev:pair"
        let bob = try await previewedBob("question-batch", draft: both)
        XCTAssertEqual(
            bob.model.questionClosePresentation?.title,
            "2 questions need their answers filed first")
        XCTAssertNotEqual(bob.model.primaryActionTitle, "Fill In")
        try bob.replies(
            #"{"ok":false,"error":"file them first","code":"question_answer_required"}"#)
        bob.model.submit(openAfterCapture: false)
        try await waitUntil { !bob.model.isSubmitting }
        XCTAssertEqual(bob.model.plainDraft, both)
        XCTAssertEqual(bob.model.errorMessage, "file them first")
    }

    /// The panel's real key route, on a hosted text view: Undo takes the whole
    /// edit back, with the caret, and Redo puts both back.
    func testOneUndoRestoresTheDraftAndCaret() async throws {
        let cases = [
            NSRange(location: (draft as NSString).length, length: 0),
            NSRange(location: 1, length: 3),
        ]
        for selection in cases {
            let bob = try FakeBob(preview: fixture("question-missing"))
            let model = bob.model
            let controller = CapturePanelController(model: model)
            let panel = controller.makePanelIfNeeded()
            defer { panel.orderOut(nil) }
            let editor = NSTextView()
            editor.allowsUndo = true
            editor.string = draft
            panel.contentView = editor
            XCTAssertTrue(panel.makeFirstResponder(editor))
            editor.setSelectedRange(selection)
            try await preview(model, draft: draft)

            model.submit(openAfterCapture: false)
            XCTAssertEqual(editor.string, filled)
            XCTAssertEqual(model.plainDraft, filled)
            let caret = NSRange(location: answerField, length: 0)
            XCTAssertEqual(editor.selectedRange(), caret)

            editor.undoManager?.undo()
            XCTAssertEqual(editor.string, draft)
            XCTAssertEqual(editor.selectedRange(), selection)
            XCTAssertFalse(editor.undoManager?.canUndo ?? true)
            editor.undoManager?.redo()
            XCTAssertEqual(editor.string, filled)
            XCTAssertEqual(editor.selectedRange(), caret)
        }
    }

    // MARK: - An answer the draft did not write

    /// Return can arrive before Bob has read the draft, or while the preview is
    /// on its way. Both stop at the answer, and the next Return files it.
    func testAnEarlyReturnShowsTheAnswerBeforeItFiles() async throws {
        for (delay, afterParse) in [("0", false), ("0.3", false), ("0.3", true)] {
            let label = "delay \(delay), after the parse \(afterParse)"
            let bob = try typedBob("question-unread", delay: delay)
            let model = bob.model
            type(bare, in: model)
            if afterParse {
                try await waitUntil { model.latestParse?.input == bare }
                XCTAssertNotEqual(model.previewOutputsDraft, bare, label)
            }
            model.submit(openAfterCapture: false)
            try await waitUntil { model.statusText == readFirst }
            XCTAssertFalse(model.isSubmitting, label)
            XCTAssertEqual(model.previewOutputsDraft, bare, label)
            guard case .ready(let shown) = model.previewState else {
                XCTFail("no preview, \(label)")
                continue
            }
            XCTAssertEqual(shown.questionFiled?.form.answer?.text, "Run `bob pair`.", label)
            XCTAssertEqual(model.plainDraft, bare, label)
            XCTAssertEqual(try bob.writes(), [], label)

            model.submit(openAfterCapture: false)
            try await waitUntil { !model.isSubmitting && model.plainDraft.isEmpty }
            XCTAssertEqual(try bob.writes().count, 1, label)
        }
    }

    func testReturnWithTheAnswerOnScreenFilesAtOnce() async throws {
        let bob = try await previewedBob("question-unread", draft: bare)
        try bob.replies(fixture("question-written"))
        bob.model.submit(
            openAfterCapture: false, pressedAt: ProcessInfo.processInfo.systemUptime)
        XCTAssertTrue(bob.model.isSubmitting)
        try await waitUntil { !bob.model.isSubmitting && bob.model.plainDraft.isEmpty }
        XCTAssertEqual(try bob.writes().count, 1)
    }

    /// The main thread can apply the preview before it gets to a Return that
    /// was pressed first.
    func testAReturnPressedBeforeTheAnswerArrivedDoesNotFileIt() async throws {
        let pressedAt = ProcessInfo.processInfo.systemUptime
        let bob = try await previewedBob("question-unread", draft: bare)
        bob.model.submit(openAfterCapture: false, pressedAt: pressedAt)
        XCTAssertFalse(bob.model.isSubmitting)
        XCTAssertEqual(bob.model.statusText, readFirst)
        XCTAssertEqual(try bob.writes(), [])
    }

    /// The panel's real key route: the repeats of one long press never count as
    /// the second Return.
    func testAHeldReturnNeverFilesAnAnswerNobodyRead() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("question-held-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        func path(_ name: String) -> String {
            FakeBob.fixtures.appendingPathComponent("\(name).json").path
        }
        let hosted = try HostedCaptureEditor(
            bare + "|", recordURL: directory.appendingPathComponent("calls"),
            environment: [
                "BOB_DIR": directory.path,
                "FAKE_BOB_PARSE_FIXTURE": "question-unread-parse.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT_FILE": path("question-unread"),
                "FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": "0.2",
                "FAKE_BOB_CAPTURE_WRITE_STDOUT_FILE": path("question-written"),
            ])
        defer { hosted.close() }
        let model = hosted.model
        model.panelDismisser = {}
        func press(isARepeat: Bool) {
            let key = HostedCaptureEditor.event("\r", keyCode: 36, isARepeat: isARepeat)
            XCTAssertNil(hosted.controller.routeKeyDown(key))
        }
        hosted.sync()
        press(isARepeat: false)
        try await waitUntil {
            press(isARepeat: true)
            return model.statusText == readFirst
        }
        XCTAssertTrue(model.heldReturnStops)
        // `fake-bob` lists rows for this draft, and they arrive before the answer.
        XCTAssertFalse(model.completionVisible, "a list would take the next Return")
        for _ in 0..<5 { press(isARepeat: true) }
        XCTAssertFalse(model.isSubmitting)
        XCTAssertEqual(hosted.text, bare)
        XCTAssertEqual(hosted.writes, [], hosted.record)

        press(isARepeat: false)
        try await waitUntil { !model.isSubmitting && model.plainDraft.isEmpty }
        XCTAssertEqual(hosted.writes.count, 1, hosted.record)
    }

    func testAnAnswerTypedInTheDraftTakesOneReturn() async throws {
        let bob = try typedBob("question-ready", delay: "0.2")
        let model = bob.model
        type(answered, in: model)
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting && model.plainDraft.isEmpty }
        XCTAssertEqual(try bob.writes().count, 1)
    }

    func testAnOlderBobTakesOneReturn() async throws {
        let bob = try typedBob("question-unread", dropping: "question_filed", delay: "0.2")
        let model = bob.model
        type(bare, in: model)
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting && model.plainDraft.isEmpty }
        XCTAssertEqual(try bob.writes().count, 1)
    }

    // MARK: - A draft Bob could not preview

    /// Return never files what nobody has seen: it asks Bob for the preview
    /// again, and stops at the answer. The rule covers a batch with one such item.
    func testAFailedPreviewIsAskedForAgainBeforeAnAnswerFiles() async throws {
        for (name, draft) in [("question-unread", bare), ("question-mixed", mixed)] {
            let bob = try await unpreviewedBob(name, draft: draft)
            let model = bob.model
            let asked = try bob.previews().count
            try bob.previews(fixture(name))

            model.submit(openAfterCapture: false)
            XCTAssertFalse(model.isSubmitting, name)
            try await waitUntil { model.statusText == readFirst }
            XCTAssertEqual(try bob.previews().count, asked + 1, name)
            XCTAssertEqual(model.previewOutputsDraft, draft, name)
            guard case .ready(let shown) = model.previewState else {
                XCTFail("no preview, \(name)")
                continue
            }
            XCTAssertEqual(shown.questionFiled?.form.answer?.text, "Run `bob pair`.", name)
            XCTAssertNil(model.errorMessage, name)
            XCTAssertEqual(model.plainDraft, draft, name)
            XCTAssertEqual(try bob.writes(), [], name)

            model.submit(openAfterCapture: false)
            try await waitUntil { !model.isSubmitting && model.plainDraft.isEmpty }
            XCTAssertEqual(try bob.writes().count, 1, name)
        }
    }

    func testNothingIsCapturedWhileEveryPreviewFails() async throws {
        for (name, draft) in [("question-unread", bare), ("question-mixed", mixed)] {
            let bob = try await unpreviewedBob(name, draft: draft)
            let model = bob.model
            for _ in 0..<2 {
                let asked = try bob.previews().count
                model.submit(openAfterCapture: false)
                XCTAssertNotEqual(model.statusText, noPreview, name)
                try await waitUntil { model.statusText == noPreview }
                try await letAWaitingReturnGoOn()
                XCTAssertEqual(model.statusText, noPreview, name)
                XCTAssertTrue(model.statusIsRefusal, name)
                XCTAssertNotNil(model.errorMessage, name)
                XCTAssertFalse(model.isSubmitting, name)
                XCTAssertEqual(try bob.previews().count, asked + 1, name)
                XCTAssertEqual(model.plainDraft, draft, name)
                XCTAssertEqual(try bob.writes(), [], name)
            }
        }
    }

    /// Return can be waiting for the first preview when that one fails.
    func testAReturnThatWaitedForAFailedPreviewAsksOnceMore() async throws {
        let bob = try typedBob("question-unread", delay: "0.2")
        let model = bob.model
        try bob.previews(Self.broken)
        type(bare, in: model)
        model.submit(openAfterCapture: false)
        try await waitUntil { model.statusText == noPreview }
        try await letAWaitingReturnGoOn()
        XCTAssertFalse(model.isSubmitting)
        XCTAssertEqual(try bob.previews().count, 2)
        XCTAssertEqual(model.plainDraft, bare)
        XCTAssertEqual(try bob.writes(), [])
    }

    /// Most of Bob's refusals carry no code.
    func testARefusedPreviewKeepsBobsMessage() async throws {
        let reason = "no task with block ID ^pair in dev.md"
        for code in [nil, "question_album_invalid"] {
            let label = code ?? "no code"
            let coded = code.map { #","code":"\#($0)""# } ?? ""
            let bob = try typedBob("question-unread", delay: "0")
            let model = bob.model
            try bob.previews(#"{"ok":false,"error":"\#(reason)"\#(coded)}"#)
            type(bare, in: model)
            try await waitUntil { model.errorMessage == reason }
            let asked = try bob.previews().count

            model.submit(openAfterCapture: false)
            XCTAssertNil(model.errorMessage, "asking again, \(label)")
            try await waitUntil { model.errorMessage == reason }
            try await letAWaitingReturnGoOn()
            XCTAssertEqual(model.errorMessage, reason, label)
            XCTAssertEqual(model.errorCode, code, label)
            XCTAssertNotEqual(model.statusText, noPreview, label)
            XCTAssertFalse(model.isSubmitting, label)
            XCTAssertEqual(model.plainDraft, bare, label)
            XCTAssertEqual(try bob.previews().count, asked + 1, label)
            XCTAssertEqual(try bob.writes(), [], label)
        }
    }

    /// Nothing needs reading here, so the one Return goes on to capture.
    func testAFailedPreviewCostsATypedAnswerOrATaskNoSecondReturn() async throws {
        for (name, draft) in [
            ("question-ready", answered), ("question-ordinary", "!home:trash"),
        ] {
            let bob = try await unpreviewedBob(name, draft: draft)
            try bob.previews(fixture(name))
            bob.model.submit(openAfterCapture: false)
            XCTAssertFalse(bob.model.isSubmitting, name)
            try await waitUntil { !bob.model.isSubmitting && bob.model.plainDraft.isEmpty }
            let writes = try bob.writes()
            XCTAssertEqual(writes.count, 1, name)
            XCTAssertTrue(writes.first?.contains("-- \(draft)") ?? false, "\(writes)")
        }
    }

    func testAFailedPreviewNeverHoldsBackANewTask() async throws {
        let bob = try FakeBob(preview: Self.broken)
        let model = bob.model
        try bob.replies(fixture("question-written"))
        type("Buy milk", in: model)
        try await waitUntil { failed(model) }
        let asked = try bob.previews().count
        XCTAssertFalse(model.heldReturnStops)

        model.submit(openAfterCapture: false)
        XCTAssertTrue(model.isSubmitting)
        try await waitUntil { !model.isSubmitting && model.plainDraft.isEmpty }
        XCTAssertEqual(try bob.writes().count, 1)
        XCTAssertEqual(try bob.previews().count, asked)
    }

    /// The panel's real key route: one long press asks once more, and its
    /// repeats neither ask again nor capture.
    func testAHeldReturnNeverCapturesWithoutAPreview() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("question-unshown-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let hosted = try HostedCaptureEditor(
            bare + "|", recordURL: directory.appendingPathComponent("calls"),
            environment: [
                "BOB_DIR": directory.path,
                "FAKE_BOB_PARSE_FIXTURE": "question-unread-parse.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": Self.broken,
                "FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": "0.1",
            ])
        defer { hosted.close() }
        let model = hosted.model
        func press(isARepeat: Bool) {
            let key = HostedCaptureEditor.event("\r", keyCode: 36, isARepeat: isARepeat)
            XCTAssertNil(hosted.controller.routeKeyDown(key))
        }
        hosted.sync()
        press(isARepeat: false)
        try await waitUntil {
            press(isARepeat: true)
            return model.statusText == noPreview
        }
        try await letAWaitingReturnGoOn()
        XCTAssertTrue(model.heldReturnStops)
        for _ in 0..<5 {
            press(isARepeat: true)
            XCTAssertFalse(model.isPreviewing)
            XCTAssertFalse(model.isSubmitting)
        }
        XCTAssertEqual(model.statusText, noPreview)

        XCTAssertFalse(model.completionVisible, "a list would take the next Return")
        func previews() -> Int { hosted.record.components(separatedBy: "--dry-run").count - 1 }
        let asked = previews()
        press(isARepeat: false)
        XCTAssertNotEqual(model.statusText, noPreview, "a fresh Return asks again")
        try await waitUntil { model.statusText == noPreview }
        XCTAssertEqual(previews(), asked + 1, hosted.record)
        XCTAssertEqual(hosted.text, bare)
        XCTAssertEqual(hosted.writes, [], hosted.record)
    }

    // MARK: - No record

    /// Both previews offer it. One press adds Bob's bullet, and the capture that
    /// follows is the very draft Bob confirmed.
    func testNoRecordClosesTheQuestionOnceBobConfirmsIt() async throws {
        let cases = [
            ("question-missing", draft, "question-declined-bare", draft + bullet),
            ("question-unread", bare, "question-declined-unread", bare + bullet),
            (
                "question-ready", answered, "question-declined-typed",
                "!dev:port\n- answer:: Port 8080.\(bullet)\n- Only on the tailnet."
            ),
        ]
        for (name, draft, reply, declined) in cases {
            let bob = try await decliningBob(name, draft: draft, reply: reply)
            let model = bob.model
            XCTAssertTrue(model.canDeclineQuestionRecord, name)
            model.declineQuestionRecord()
            XCTAssertEqual(model.plainDraft, declined, name)
            XCTAssertFalse(model.isSubmitting, "Bob has not confirmed it, \(name)")
            XCTAssertFalse(model.canDeclineQuestionRecord, name)
            model.declineQuestionRecord()
            XCTAssertEqual(model.plainDraft, declined, "a second press adds nothing, \(name)")

            try await waitUntil { !model.isSubmitting && model.plainDraft.isEmpty }
            let writes = try bob.writes()
            XCTAssertEqual(writes.count, 1, name)
            XCTAssertTrue(writes.first?.contains("-- \(declined)") ?? false, "\(writes)")
        }
    }

    func testNoRecordKeepsReturnsOtherSteps() async throws {
        // A task in an inbox is still asked where it belongs.
        let inbox = try await decliningBob(
            "question-root-missing", draft: "!mac_inbox:disk", reply: "question-declined-inbox")
        XCTAssertEqual(inbox.model.questionClosePresentation?.answer?.text, "No, half is free.")
        inbox.model.declineQuestionRecord()
        try await waitUntil { inbox.model.inboxRouteChoiceVisible }
        XCTAssertEqual(try inbox.writes(), [])

        // And Took still asks before anything is written.
        let took = try await decliningBob(
            "question-missing", draft: draft, reply: "question-declined-bare")
        var offer = try object("took-offer-clean")
        offer["question_declined"] = try object("question-declined-bare")["question_declined"]
        try took.previews(text(offer))
        took.model.declineQuestionRecord()
        try await waitUntil { took.model.tookCardVisible }
        XCTAssertEqual(took.model.plainDraft, draft + bullet)
        XCTAssertFalse(took.model.canDeclineQuestionRecord)
        XCTAssertEqual(try took.writes(), [])
    }

    /// The draft keeps the bullet, and nothing is written: not when Bob gives a
    /// reason, not when he would file the answer, and not when he cannot say.
    func testNothingIsCapturedUnlessBobConfirmsNoRecord() async throws {
        let reason = try XCTUnwrap(
            JSONDecoder().decode(
                CaptureCommandSuccess.self, from: Data(fixture("question-decline-refused").utf8)
            ).questionClose?.formError?.message)
        for (reply, status) in [
            (try fixture("question-decline-refused"), reason),
            (
                try fixture("question-unread"),
                "Bob can't close this without a record, so nothing was captured"
            ),
            (Self.broken, noPreview),
        ] {
            let bob = try await decliningBob(
                "question-unread", draft: bare, reply: "question-declined-unread")
            try bob.previews(reply)
            bob.model.declineQuestionRecord()
            try await waitUntil { bob.model.statusText == status }
            try await letAWaitingReturnGoOn()
            XCTAssertEqual(bob.model.statusText, status)
            XCTAssertEqual(bob.model.plainDraft, bare + bullet, status)
            XCTAssertFalse(bob.model.isSubmitting, status)
            XCTAssertEqual(try bob.writes(), [], status)
        }
    }

    /// An edit that Bob did not make for this draft changes nothing, and the
    /// draft it leaves alone is not submitted either.
    func testAnEditThatDoesNotFitNeverSubmits() async throws {
        let stale = try await decliningBob(
            "question-unread", draft: bare, reply: "question-declined-unread")
        stale.model.plainDraft = "Buy milk"
        XCTAssertFalse(stale.model.canDeclineQuestionRecord)
        stale.model.declineQuestionRecord()
        XCTAssertEqual(stale.model.plainDraft, "Buy milk")
        XCTAssertFalse(stale.model.isSubmitting)
        XCTAssertEqual(try stale.writes(), [])

        // The editor already holds a key that the model has not seen.
        let behind = try await decliningBob(
            "question-unread", draft: bare, reply: "question-declined-unread")
        behind.model.applyNativeRewriteEdit = { _ in false }
        behind.model.declineQuestionRecord()
        XCTAssertEqual(behind.model.plainDraft, bare)

        func range(_ start: Int, _ end: Int) -> [String: Int] { ["start": start, "end": end] }
        let edits: [[String: Any]?] = [
            ["replacement_range": range(90, 90), "replacement": bullet, "cursor_after": 104],
            ["replacement_range": range(0, 1), "replacement": "!", "cursor_after": 1],
            ["replacement": bullet],
            nil,
        ]
        for edit in edits {
            var preview = try object("question-unread")
            var filed = try XCTUnwrap(preview["question_filed"] as? [String: Any])
            filed["decline_edit"] = edit
            preview["question_filed"] = filed
            let bob = try FakeBob(preview: text(preview))
            try await self.preview(bob.model, draft: bare)
            let label = "\(String(describing: edit))"
            XCTAssertFalse(bob.model.canDeclineQuestionRecord, label)
            bob.model.declineQuestionRecord()
            XCTAssertEqual(bob.model.plainDraft, bare, label)
            XCTAssertFalse(bob.model.isSubmitting, label)
            XCTAssertEqual(try bob.writes(), [], label)
        }
        try await letAWaitingReturnGoOn()
        XCTAssertFalse(behind.model.isSubmitting)
        XCTAssertEqual(try behind.writes(), [])
    }

    /// The key can beat the preview to the main thread, and an agent can write
    /// another answer after it.
    func testNoRecordStopsAtAnAnswerNobodyRead() async throws {
        let early = ProcessInfo.processInfo.systemUptime
        let changed = try fixture("question-declined-unread")
            .replacingOccurrences(of: "Run `bob pair`.", with: "Ask Ana.")
        for (pressedAt, reply) in [
            (early, try fixture("question-declined-unread")), (nil, changed),
        ] as [(TimeInterval?, String)] {
            let bob = try await decliningBob(
                "question-unread", draft: bare, reply: "question-declined-unread")
            let model = bob.model
            try bob.previews(reply)
            model.declineQuestionRecord(pressedAt: pressedAt)
            try await waitUntil { model.statusText == readFirst }
            XCTAssertEqual(model.plainDraft, bare + bullet)
            XCTAssertTrue(model.heldReturnStops)
            XCTAssertFalse(model.isSubmitting)
            XCTAssertEqual(try bob.writes(), [])

            model.submit(openAfterCapture: false)
            try await waitUntil { !model.isSubmitting && model.plainDraft.isEmpty }
            XCTAssertEqual(try bob.writes().count, 1)
        }
    }

    /// The same rule for a bullet the user typed.
    func testAnEarlyReturnShowsTheAnswerItWouldKeep() async throws {
        let bob = try typedBob("question-declined-unread", delay: "0.2")
        let model = bob.model
        type(bare + bullet, in: model)
        model.submit(openAfterCapture: false)
        try await waitUntil { model.statusText == readFirst }
        XCTAssertEqual(try bob.writes(), [])
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting && model.plainDraft.isEmpty }
        XCTAssertEqual(try bob.writes().count, 1)
    }

    /// The panel's real key route. A held key neither presses again nor deletes
    /// the line break after Bob's new bullet.
    func testControlDAtALinesEndClosesWithoutARecord() async throws {
        let (bob, controller, panel, editor) = try await hostedBob(
            "question-ready", draft: answered, reply: "question-declined-typed",
            caret: NSRange(location: 9, length: 0))
        defer { panel.orderOut(nil) }
        XCTAssertNil(controller.routeKeyDown(controlD()))
        let declined = "!dev:port\n- answer:: Port 8080.\(bullet)\n- Only on the tailnet."
        XCTAssertEqual(editor.string, declined)
        XCTAssertEqual(
            editor.selectedRange(),
            NSRange(location: ("!dev:port\n- answer:: Port 8080." + bullet).utf16.count, length: 0))
        for _ in 0..<5 { XCTAssertNil(controller.routeKeyDown(controlD(isARepeat: true))) }
        XCTAssertEqual(editor.string, declined)
        try await waitUntil { !bob.model.isSubmitting && bob.model.plainDraft.isEmpty }
        XCTAssertEqual(try bob.writes().count, 1)
    }

    func testControlDDeletesForwardEverywhereElse() async throws {
        for (caret, isARepeat) in [
            (NSRange(location: 4, length: 0), false),
            (NSRange(location: 4, length: 5), false),
            (NSRange(location: 9, length: 0), true),
        ] {
            let (bob, controller, panel, editor) = try await hostedBob(
                "question-unread", draft: bare, reply: "question-declined-unread", caret: caret)
            defer { panel.orderOut(nil) }
            XCTAssertNotNil(controller.routeKeyDown(controlD(isARepeat: isARepeat)), "\(caret)")
            XCTAssertEqual(editor.string, bare)
            XCTAssertEqual(bob.model.plainDraft, bare)
        }
    }

    func testControlDLeavesEveryMenuItsOwnKey() {
        let router = CaptureKeyCommandRouter()
        func command(
            _ modifiers: NSEvent.ModifierFlags = .control,
            _ change: (inout CaptureKeyRoutingContext) -> Void = { _ in }
        ) -> CaptureKeyCommand? {
            var context = CaptureKeyRoutingContext(canDeclineQuestion: true)
            change(&context)
            return router.command(for: controlD(modifiers), context: context)
        }
        XCTAssertEqual(command(), .declineQuestionRecord)
        XCTAssertEqual(command([.control, .capsLock]), .declineQuestionRecord)
        XCTAssertNil(command([.control, .shift]))
        XCTAssertNil(command(.control) { $0.canDeclineQuestion = false })
        XCTAssertNil(command(.control) { $0.keyIsRepeat = true })
        XCTAssertNil(command(.control) { $0.editorHasMarkedText = true })
        XCTAssertNil(command(.control) { $0.editorSelectionIsCollapsed = false })
        let menus: [(inout CaptureKeyRoutingContext) -> Void] = [
            { $0.completionVisible = true },
            { $0.saseCompletionVisible = true },
            { $0.recordEditorListVisible = true },
            { $0.similarRowFocused = true },
            { $0.pickerVisible = true },
            { $0.stashPickerVisible = true },
        ]
        for (index, menu) in menus.enumerated() {
            XCTAssertNotEqual(command(.control, menu), .declineQuestionRecord, "menu \(index)")
        }
        XCTAssertEqual(
            command(.control) { $0.completionHasSelectedHistoryTheme = true },
            .toggleCompletionThemeVisibility)
    }

    func testOneUndoTakesNoRecordBack() async throws {
        let caret = NSRange(location: bare.utf16.count, length: 0)
        let (bob, controller, panel, editor) = try await hostedBob(
            "question-unread", draft: bare, reply: "question-declined-unread", caret: caret)
        defer { panel.orderOut(nil) }
        // Bob refuses, so the draft stays.
        try bob.previews(fixture("question-decline-refused"))
        XCTAssertNil(controller.routeKeyDown(controlD()))
        XCTAssertEqual(editor.string, bare + bullet)
        try await waitUntil { bob.model.statusText.contains("already has a record") }

        editor.undoManager?.undo()
        XCTAssertEqual(editor.string, bare)
        XCTAssertEqual(editor.selectedRange(), caret)
        XCTAssertFalse(editor.undoManager?.canUndo ?? true)
        XCTAssertEqual(try bob.writes(), [])
    }

    /// The button needs a live preview, so these come from a model with a Bob.
    func testWriteNoRecordRenders() async throws {
        for (name, draft) in [
            ("question-missing", draft), ("question-root-missing", "!mac_inbox:disk"),
            ("question-unread", bare), ("question-declined-unread", bare + bullet),
            ("question-declined-bare", self.draft + bullet),
            ("question-decline-refused", "!mac_inbox:disk" + bullet),
        ] {
            let model = try await previewedBob(name, draft: draft).model
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                try RenderFixtureWriter.write(
                    PreviewPane(model: model, preview: model.previewPresentation)
                        .frame(width: 640),
                    name: "capture-no-record-\(name)", width: 640, appearance: appearance)
            }
        }
    }

    // MARK: - Held Return and the root menu

    func testAHeldReturnStopsAtTheFilledDraft() throws {
        let router = CaptureKeyCommandRouter()
        func command(
            _ modifiers: NSEvent.ModifierFlags = [], stops: Bool = true,
            isRepeat: Bool, completion: Bool = false
        ) -> CaptureKeyCommand? {
            router.command(
                for: NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                    windowNumber: 0, context: nil, characters: "\r",
                    charactersIgnoringModifiers: "\r", isARepeat: isRepeat, keyCode: 36)!,
                context: CaptureKeyRoutingContext(
                    completionVisible: completion, heldReturnStops: stops,
                    keyIsRepeat: isRepeat))
        }
        XCTAssertEqual(command(isRepeat: true), .consumeKey)
        XCTAssertEqual(command(.command, isRepeat: true), .consumeKey)
        XCTAssertEqual(command(isRepeat: true, completion: true), .consumeKey)
        XCTAssertEqual(command(isRepeat: false), .submit, "a fresh Return goes on")
        XCTAssertEqual(command(isRepeat: false, completion: true), .acceptCompletion)
        XCTAssertEqual(command(stops: false, isRepeat: true), .submit)
    }

    /// Bob completes `root` in a close draft, which holds no record. The rows
    /// carry no type of their own, so the menu once stayed hidden.
    func testReturnAddsAnEmptyRootAndListsTheRoots() async throws {
        let close = "!mac_inbox:disk"
        let bob = try await previewedBob(
            "question-root-missing", draft: close,
            environment: [
                "FAKE_BOB_PARSE_FIXTURE": "question-root-parse.json",
                "FAKE_BOB_CAPTURE_COMPLETE_FIXTURE": "question-root-menu.json",
            ])
        let model = bob.model
        XCTAssertEqual(model.questionClosePresentation?.title, "This question needs a root")
        model.submit(openAfterCapture: false)
        XCTAssertEqual(model.plainDraft, close + "\n- root:: ")
        XCTAssertEqual(model.statusText, "Choose a root, then press Return")
        try await waitUntil { model.completionVisible }
        XCTAssertFalse(model.recordCardActive)
        XCTAssertEqual(
            model.completionResponse?.candidates.map(\.replacement), ["dev", "gateway", "home"])
        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, close + "\n- root:: dev")
        XCTAssertFalse(model.completionVisible)
        XCTAssertEqual(try bob.writes(), [])
    }

    func testPreviewsRenderInBothAppearances() throws {
        for name in [
            "question-missing", "question-root-missing", "question-both-missing",
            "question-batch", "question-ready", "question-unread",
            "question-declined-bare", "question-declined-unread", "question-decline-refused",
        ] {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let renderer = ImageRenderer(
                    content: try pane(name)
                        .environment(\.colorScheme, appearance == .aqua ? .light : .dark))
                XCTAssertNotNil(renderer.nsImage, name)
            }
        }
    }

    func testWritePreviewRenders() throws {
        for name in [
            "question-missing", "question-root-missing", "question-ready", "question-unread",
        ] {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                try RenderFixtureWriter.write(
                    pane(name), name: "capture-\(name)", width: 640, appearance: appearance)
            }
        }
    }

    // MARK: - Helpers

    /// A Bob that has previewed `draft`, will preview the next one with `reply`,
    /// and then captures it.
    private func decliningBob(
        _ name: String, draft: String, reply: String
    ) async throws -> FakeBob {
        let bob = try await previewedBob(
            name, draft: draft, environment: ["FAKE_BOB_PARSE_FIXTURE": "\(reply)-parse.json"])
        try bob.previews(fixture(reply))
        try bob.replies(fixture("question-declined-written"))
        return bob
    }

    /// `decliningBob` with its draft in a plain text view, behind the panel's
    /// key route. The panel comes first, so it cannot retire the preview.
    private func hostedBob(
        _ name: String, draft: String, reply: String, caret: NSRange
    ) async throws -> (FakeBob, CapturePanelController, NSPanel, NSTextView) {
        let bob = try FakeBob(
            preview: fixture(name), environment: ["FAKE_BOB_PARSE_FIXTURE": "\(reply)-parse.json"])
        let controller = CapturePanelController(model: bob.model)
        controller.typeAheadNow = { 0 }
        bob.model.panelDismisser = {}
        let panel = controller.makePanelIfNeeded()
        let editor = NSTextView()
        editor.allowsUndo = true
        editor.string = draft
        panel.contentView = editor
        XCTAssertTrue(panel.makeFirstResponder(editor))
        editor.setSelectedRange(caret)
        try await preview(bob.model, draft: draft)
        try bob.previews(fixture(reply))
        try bob.replies(fixture("question-declined-written"))
        XCTAssertTrue(bob.model.canDeclineQuestionRecord)
        return (bob, controller, panel, editor)
    }

    private func controlD(
        _ modifiers: NSEvent.ModifierFlags = .control, isARepeat: Bool = false
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
            characters: "\u{4}", charactersIgnoringModifiers: "d", isARepeat: isARepeat,
            keyCode: 2)!
    }

    private func object(_ name: String) throws -> [String: Any] {
        try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(fixture(name).utf8)) as? [String: Any])
    }

    private func text(_ object: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func pane(_ name: String) throws -> some View {
        let preview = try JSONDecoder().decode(
            CaptureCommandSuccess.self, from: Data(fixture(name).utf8))
        let model = CapturePanelModel()
        model.previewResults = preview.normalizedCaptures
        model.previewState = .ready(preview)
        return PreviewPane(model: model, preview: model.previewPresentation).frame(width: 640)
    }

    private func previewedBob(
        _ name: String, draft: String, environment: [String: String] = [:]
    ) async throws -> FakeBob {
        let bob = try FakeBob(preview: fixture(name), environment: environment)
        try await preview(bob.model, draft: draft)
        return bob
    }

    /// A Bob that reads and previews a draft as it is typed, `delay` seconds
    /// after it is asked for the preview.
    private func typedBob(
        _ name: String, dropping field: String? = nil, delay: String
    ) throws -> FakeBob {
        let bob = try FakeBob(
            preview: fixture(name, dropping: field),
            environment: [
                "FAKE_BOB_PARSE_FIXTURE": "\(name)-parse.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": delay,
            ])
        try bob.replies(fixture("question-written"))
        return bob
    }

    /// A Bob that has read `draft` but failed to preview it, and still does.
    private func unpreviewedBob(_ name: String, draft: String) async throws -> FakeBob {
        let bob = try typedBob(name, delay: "0")
        try bob.previews(Self.broken)
        type(draft, in: bob.model)
        try await waitUntil { failed(bob.model) }
        XCTAssertEqual(bob.model.latestParse?.input, draft)
        XCTAssertTrue(bob.model.heldReturnStops)
        return bob
    }

    /// Time for a Return that waited for a preview to capture, if it would.
    private func letAWaitingReturnGoOn() async throws {
        try await Task.sleep(nanoseconds: 150_000_000)
    }

    private func failed(_ model: CapturePanelModel) -> Bool {
        guard case .failed = model.previewState else { return false }
        return true
    }

    private func type(_ draft: String, in model: CapturePanelModel) {
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
    }

    private func preview(_ model: CapturePanelModel, draft: String) async throws {
        model.plainDraft = draft
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
    }

    private func fixture(_ name: String, dropping field: String? = nil) throws -> String {
        let data = try Data(contentsOf: FakeBob.fixtures.appendingPathComponent("\(name).json"))
        guard let field else { return String(decoding: data, as: UTF8.self) }
        var reply = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(reply.removeValue(forKey: field))
        return String(decoding: try JSONSerialization.data(withJSONObject: reply), as: UTF8.self)
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        condition: @MainActor () throws -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if try condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTFail("Timed out waiting for model state", file: file, line: line)
    }
}

/// A model on `fake-bob` whose next reply a test can swap between calls.
@MainActor
private final class FakeBob {
    static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    let model: CapturePanelModel
    private let directory: URL
    private var record: URL { directory.appendingPathComponent("calls") }
    private var reply: URL { directory.appendingPathComponent("reply.json") }

    init(preview json: String, environment: [String: String] = [:]) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("question-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let preview = directory.appendingPathComponent("preview.json")
        model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: Self.fixtures.appendingPathComponent("fake-bob").path,
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "BOB_DIR": directory.path,
                    "FAKE_BOB_RECORD_PATH": directory.appendingPathComponent("calls").path,
                    "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT_FILE": preview.path,
                    "FAKE_BOB_CAPTURE_WRITE_STDOUT_FILE":
                        directory.appendingPathComponent("reply.json").path,
                ].merging(environment) { _, new in new }
            ),
            debounceNanoseconds: 0
        )
        model.panelDismisser = {}
        try previews(json)
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    func replies(_ json: String) throws {
        try json.write(to: reply, atomically: true, encoding: .utf8)
    }

    /// The answer to every preview from now on.
    func previews(_ json: String) throws {
        try json.write(
            to: directory.appendingPathComponent("preview.json"), atomically: true,
            encoding: .utf8)
    }

    /// Every real capture so far, oldest first.
    func writes() throws -> [String] {
        try captures().filter { !$0.contains("--dry-run") }
    }

    /// Every preview Bob was asked for so far, oldest first.
    func previews() throws -> [String] {
        try captures().filter { $0.contains("--dry-run") }
    }

    private func captures() throws -> [String] {
        guard FileManager.default.fileExists(atPath: record.path) else { return [] }
        return try String(contentsOf: record, encoding: .utf8)
            .components(separatedBy: "argv=")
            .filter { $0.hasPrefix("capture ") }
    }
}
