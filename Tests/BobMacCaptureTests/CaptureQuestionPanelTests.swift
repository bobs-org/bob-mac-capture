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
