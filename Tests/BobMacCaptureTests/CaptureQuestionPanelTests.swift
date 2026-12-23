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
    private let filled = "!dev:port\n- answer:: \n- topic:: gateway"
    private let answered =
        "!dev:port\n- answer:: Port 8080.\n- Only on the tailnet.\n- topic:: gateway"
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

    func testAHeldReturnStopsAtTheFilledDraft() throws {
        let router = CaptureKeyCommandRouter()
        func command(
            _ modifiers: NSEvent.ModifierFlags = [], justFilled: Bool = true,
            isRepeat: Bool, completion: Bool = false
        ) -> CaptureKeyCommand? {
            router.command(
                for: NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                    windowNumber: 0, context: nil, characters: "\r",
                    charactersIgnoringModifiers: "\r", isARepeat: isRepeat, keyCode: 36)!,
                context: CaptureKeyRoutingContext(
                    completionVisible: completion, draftIsJustFilledIn: justFilled,
                    keyIsRepeat: isRepeat))
        }
        XCTAssertEqual(command(isRepeat: true), .consumeKey)
        XCTAssertEqual(command(.command, isRepeat: true), .consumeKey)
        XCTAssertEqual(command(isRepeat: true, completion: true), .consumeKey)
        XCTAssertEqual(command(isRepeat: false), .submit, "a fresh Return goes on")
        XCTAssertEqual(command(isRepeat: false, completion: true), .acceptCompletion)
        XCTAssertEqual(command(justFilled: false, isRepeat: true), .submit)
    }

    /// Bob completes `topic` in a close draft, which holds no record. The rows
    /// carry no type of their own, so the menu once stayed hidden.
    func testTopicMenuOpensAndFillsTheTopic() async throws {
        let menu = "!dev:pair\n- topic:: "
        let bob = try FakeBob(
            preview: fixture("question-topic-missing"),
            environment: [
                "FAKE_BOB_PARSE_FIXTURE": "question-topic-parse.json",
                "FAKE_BOB_CAPTURE_COMPLETE_FIXTURE": "question-topic-menu.json",
            ])
        let model = bob.model
        model.plainDraft = menu
        model.editorTextDidChange(cursorUTF8Offset: menu.utf8.count)
        try await waitUntil { model.completionVisible }
        XCTAssertFalse(model.recordCardActive)
        XCTAssertEqual(
            model.completionResponse?.candidates.map(\.replacement), ["gateway", "house"])
        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, menu + "gateway")
        XCTAssertFalse(model.completionVisible)
    }

    func testPreviewsRenderInBothAppearances() throws {
        for name in [
            "question-missing", "question-topic-missing", "question-batch", "question-ready",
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
        for name in ["question-missing", "question-ready"] {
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

    private func previewedBob(_ name: String, draft: String) async throws -> FakeBob {
        let bob = try FakeBob(preview: fixture(name))
        try await preview(bob.model, draft: draft)
        return bob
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
        condition: @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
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
        try json.write(to: preview, atomically: true, encoding: .utf8)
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
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    func replies(_ json: String) throws {
        try json.write(to: reply, atomically: true, encoding: .utf8)
    }

    /// Every real capture so far, oldest first.
    func writes() throws -> [String] {
        guard FileManager.default.fileExists(atPath: record.path) else { return [] }
        return try String(contentsOf: record, encoding: .utf8)
            .components(separatedBy: "argv=")
            .filter { $0.hasPrefix("capture ") && !$0.contains("--dry-run") }
    }
}
