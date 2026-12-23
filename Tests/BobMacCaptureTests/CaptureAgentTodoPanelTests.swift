import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// The TODO confirm card: Bob refuses a capture that would arm a task with
/// TODOs, `Y` repeats that exact capture once with the report's digest, and
/// everything else keeps the draft. Replies are real Bob output from
/// `Scripts/generate-agent-todo-fixtures.sh`.
@MainActor
final class CaptureAgentTodoPanelTests: XCTestCase {
    private let draft = "@work+ship %o:agent"
    private let todoFlag = "--agent-todos 1bc6b905d78b"
    private let mailFlag = "--mail-close c08dbd556627"

    func testReturnBeforeThePreviewStillAsksAndConfirmsOnce() async throws {
        let bob = try FakeBob(preview: fixture("agent-todo-preview"), previewDelay: "0.2")
        try bob.replies(fixture("agent-todo-required"))
        let model = bob.model
        model.plainDraft = draft
        model.preview()
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        XCTAssertTrue(model.isPreviewing, "Return waits for the preview")
        try await waitUntil { model.agentTodoVisible }

        XCTAssertEqual(try bob.writes().count, 1)
        XCTAssertFalse(
            try bob.writes()[0].contains("--agent-todos"), "a preview digest is not consent")
        XCTAssertEqual(model.agentTodoReport?.title, "Arm #agent with 2 TODOs?")
        XCTAssertTrue(model.inlinePromptVisible)
        XCTAssertTrue(model.editorInputLocked)
        model.submit(openAfterCapture: false)
        XCTAssertFalse(model.isSubmitting, "Return cannot submit under the card")

        try bob.replies(fixture("agent-todo-both-written"))
        model.confirmAgentTodo()
        model.confirmAgentTodo()
        try await waitUntil { !model.isSubmitting }

        let writes = try bob.writes()
        XCTAssertEqual(writes.count, 2)
        XCTAssertTrue(writes[1].contains(todoFlag), writes[1])
        XCTAssertTrue(writes[1].contains("-- \(draft)"), writes[1])
        XCTAssertFalse(model.agentTodoVisible)
        XCTAssertEqual(model.plainDraft, "")
    }

    func testReturnHintsAndCancelDropsTheApproval() async throws {
        let bob = try await askedBob()
        let model = bob.model

        model.hintAgentTodo()
        XCTAssertEqual(model.agentTodoMessage, "Press Y to arm anyway · Esc keeps the draft")
        XCTAssertTrue(model.agentTodoVisible)

        model.cancelAgentTodo()
        XCTAssertFalse(model.agentTodoVisible)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.plainDraft, draft)
        model.confirmAgentTodo()
        XCTAssertEqual(try bob.writes().count, 1)

        model.submit(openAfterCapture: false)
        try await waitUntil { model.agentTodoVisible }
        XCTAssertEqual(try bob.writes().count, 2)
        XCTAssertFalse(try bob.writes()[1].contains("--agent-todos"))
    }

    func testMismatchShowsTheNewReportAndAsksAgain() async throws {
        let bob = try await askedBob(copyTaskText: true)
        let model = bob.model
        let changed = try fixture("agent-todo-mismatch")
            .replacingOccurrences(of: "1bc6b905d78b", with: "2cd7c016e89c")
            .replacingOccurrences(of: "with 2 TODOs?", with: "with 3 TODOs?")
        try bob.replies(changed)

        model.confirmAgentTodo()
        try await waitUntil { model.agentTodoVisible && !model.isSubmitting }
        XCTAssertEqual(model.agentTodoReport?.title, "Arm #agent with 3 TODOs?")
        XCTAssertEqual(
            model.agentTodoMessage, "This changed since you confirmed. Review it again")
        XCTAssertEqual(try bob.writes().count, 2, "a mismatch never resubmits by itself")

        model.confirmAgentTodo()
        try await waitUntil { model.agentTodoVisible && !model.isSubmitting }
        let writes = try bob.writes()
        XCTAssertEqual(writes.count, 3)
        XCTAssertTrue(writes[2].contains("--agent-todos 2cd7c016e89c"), writes[2])
        XCTAssertFalse(writes[2].contains(todoFlag), writes[2])
        for write in writes {
            XCTAssertTrue(write.contains("--copy-text"), write)
        }
    }

    func testEditOrNewClientRetiresTheCard() async throws {
        let edited = try await askedBob()
        edited.model.plainDraft = draft + " now"
        edited.model.editorTextDidChange()
        XCTAssertFalse(edited.model.agentTodoVisible)
        XCTAssertFalse(edited.model.editorInputLocked)
        edited.model.confirmAgentTodo()
        XCTAssertFalse(edited.model.isSubmitting)
        XCTAssertEqual(try edited.writes().count, 1)

        let replaced = try await askedBob()
        replaced.model.processClient = try FakeBob(preview: "{}").model.processClient
        XCTAssertFalse(replaced.model.agentTodoVisible)
        replaced.model.confirmAgentTodo()
        XCTAssertFalse(replaced.model.isSubmitting)
        XCTAssertEqual(try replaced.writes().count, 1)
    }

    func testCodeWithoutAUsableReportShowsTheErrorAndKeepsTheDraft() async throws {
        for report in ["", #","agent_todo":{"digest":"abc","title":"Arm?","tasks":[]}"#] {
            let bob = try FakeBob(preview: fixture("agent-todo-preview"))
            try bob.replies(
                #"{"ok":false,"error":"finish them","code":"agent_todo_confirmation_required"\#(report)}"#
            )
            try await submit(bob.model, draft: draft)
            try await waitUntil { !bob.model.isSubmitting }
            XCTAssertFalse(bob.model.agentTodoVisible)
            XCTAssertEqual(bob.model.errorMessage, "finish them")
            XCTAssertEqual(bob.model.errorCode, "agent_todo_confirmation_required")
            XCTAssertEqual(bob.model.plainDraft, draft)
            XCTAssertEqual(try bob.writes().count, 1)
        }
    }

    /// Successor picks and inbox answers survive both questions, and the last
    /// write carries both digests.
    func testEmailThenTodosKeepsEveryChoice() async throws {
        let bob = try FakeBob(preview: fixture("capture-req-close-mixed"))
        let model = bob.model
        try bob.replies(fixture("inbox-route-choice-required"))
        try await submit(model, draft: "!sase:ship")
        let key = try XCTUnwrap(model.pullInChoice?.selectableKeys.first)
        model.togglePullInOffer(key)
        model.confirmPullInChoice()
        try await waitUntil { model.inboxRouteChoiceVisible }

        try bob.replies(fixture("agent-todo-mail-first"))
        model.selectInboxRouteDestination("health.md")
        model.confirmInboxRouteChoice()
        try await waitUntil { model.mailCloseVisible }

        try bob.replies(fixture("agent-todo-after-mail"))
        model.confirmMailClose()
        try await waitUntil { model.agentTodoVisible }

        try bob.replies(fixture("agent-todo-both-written"))
        model.confirmAgentTodo()
        try await waitUntil { !model.isSubmitting }

        let writes = try bob.writes()
        XCTAssertEqual(writes.count, 4)
        let seed = try XCTUnwrap(
            writes[0].components(separatedBy: "\n").first {
                $0.hasPrefix("BOB_PRIORITY_ROLL_SEED=")
            })
        for write in writes {
            XCTAssertTrue(write.contains(seed), write)
            XCTAssertTrue(write.contains("--pull-in \(key)"), write)
            XCTAssertTrue(write.contains("--req-choice"), write)
        }
        for write in writes.dropFirst() {
            XCTAssertTrue(
                write.contains("--inbox-route mac_inbox.md#^route-task=health.md"), write)
        }
        XCTAssertFalse(writes[1].contains(mailFlag), writes[1])
        XCTAssertTrue(writes[2].contains(mailFlag), writes[2])
        XCTAssertFalse(writes[2].contains("--agent-todos"), writes[2])
        XCTAssertTrue(writes[3].contains("\(mailFlag) \(todoFlag)"), writes[3])
        XCTAssertEqual(model.plainDraft, "")
    }

    /// The clipboard can move while a card is open, and the preview then
    /// refreshes. The approval still covers only the submitted clipboard.
    func testApprovalKeepsTheSubmittedClipboard() async throws {
        let clipDraft = "jot idea %c"
        let submitted = "9d89b7c4f41b58fa0a24e8d3a8a4b3fa5ef2fb872800752b9096d16c69a0c431"
        let preview = try fixture("clip-inline")
        let bob = try FakeBob(preview: preview)
        let model = bob.model
        try bob.replies(fixture("agent-todo-mail-first"))
        model.plainDraft = clipDraft
        model.preview()
        try await waitUntil { !model.isPreviewing }
        try bob.previews(
            preview.replacingOccurrences(
                of: submitted, with: String(repeating: "b", count: 64)))
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        try await waitUntil { model.mailCloseVisible }
        try await waitUntil {
            model.previewResults.first?.clipSHA256 == String(repeating: "b", count: 64)
        }

        try bob.replies(fixture("agent-todo-after-mail"))
        model.confirmMailClose()
        try await waitUntil { model.agentTodoVisible }
        try bob.replies(
            #"{"ok":false,"error":"clipboard changed after preview","code":"clip_changed"}"#)
        model.confirmAgentTodo()
        try await waitUntil { model.visibleClipChangedNotice != nil }

        let writes = try bob.writes()
        XCTAssertEqual(writes.count, 3)
        for write in writes {
            XCTAssertTrue(write.contains("--expect-clip-sha256 \(submitted)"), write)
        }
        XCTAssertFalse(model.agentTodoVisible)
        XCTAssertEqual(model.plainDraft, clipDraft)
    }

    func testOnlyAFreshYApproves() throws {
        let router = CaptureKeyCommandRouter()
        let card = CaptureKeyRoutingContext(agentTodoVisible: true)
        func command(
            _ keyCode: UInt16, _ characters: String = "",
            _ modifiers: NSEvent.ModifierFlags = [], isRepeat: Bool = false
        ) -> CaptureKeyCommand? {
            router.command(
                for: NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                    windowNumber: 0, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: isRepeat,
                    keyCode: keyCode)!,
                context: card)
        }
        XCTAssertEqual(command(16, "y"), .confirmAgentTodo)
        XCTAssertEqual(command(16, "Y", .shift), .confirmAgentTodo)
        XCTAssertEqual(command(16, "Y", .capsLock), .confirmAgentTodo)
        for modifiers: NSEvent.ModifierFlags in [.command, .control, .option] {
            XCTAssertEqual(command(16, "y", modifiers), .consumeKey)
        }
        for modifiers: NSEvent.ModifierFlags in [
            [], .shift, .command, .control, .option, [.control, .shift], [.command, .shift],
        ] {
            XCTAssertEqual(command(36, "\r", modifiers), .hintAgentTodo)
            XCTAssertEqual(command(76, "\r", modifiers), .hintAgentTodo)
        }
        XCTAssertEqual(command(53), .cancelAgentTodo)
        XCTAssertEqual(command(12, "q"), .cancelAgentTodo)
        XCTAssertEqual(command(33, "\u{1B}", .control), .cancelAgentTodo)
        XCTAssertEqual(command(33, "["), .consumeKey)
        XCTAssertEqual(command(0, "a"), .consumeKey)
        for (keyCode, characters) in [(16, "y"), (36, "\r"), (53, ""), (12, "q")] {
            XCTAssertEqual(command(UInt16(keyCode), characters, isRepeat: true), .consumeKey)
        }
    }

    func testCardAndPreviewBannerRenderInBothAppearances() throws {
        let preview = try JSONDecoder().decode(
            CaptureCommandSuccess.self, from: Data(fixture("agent-todo-batch-preview").utf8))
        let report = try XCTUnwrap(preview.agentTodo)
        let model = CapturePanelModel()
        model.previewResults = preview.normalizedCaptures
        model.previewState = .ready(preview)
        for scheme in [ColorScheme.light, .dark] {
            let card = CaptureAgentTodoCard(
                report: report, message: nil, onConfirm: {}, onCancel: {})
            let pane = PreviewPane(model: model, preview: model.previewPresentation)
            for view in [AnyView(card), AnyView(pane)] {
                let renderer = ImageRenderer(
                    content: view.frame(width: 640).environment(\.colorScheme, scheme))
                XCTAssertNotNil(renderer.nsImage)
            }
        }
    }

    // MARK: - Helpers

    /// A model whose first submission Bob refused, with the card open.
    private func askedBob(copyTaskText: Bool = false) async throws -> FakeBob {
        let bob = try FakeBob(preview: fixture("agent-todo-preview"))
        try bob.replies(fixture("agent-todo-required"))
        try await submit(bob.model, draft: draft, copyTaskText: copyTaskText)
        try await waitUntil { bob.model.agentTodoVisible }
        return bob
    }

    private func submit(
        _ model: CapturePanelModel, draft: String, copyTaskText: Bool = false
    ) async throws {
        model.plainDraft = draft
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false, copyTaskText: copyTaskText)
    }

    private func fixture(_ name: String) throws -> String {
        try String(contentsOf: FakeBob.fixtures.appendingPathComponent("\(name).json"))
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        condition: @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTFail("Timed out waiting for model state")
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
    private var preview: URL { directory.appendingPathComponent("preview.json") }
    private var reply: URL { directory.appendingPathComponent("reply.json") }

    init(preview json: String, previewDelay: String = "") throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-todo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: Self.fixtures.appendingPathComponent("fake-bob").path,
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "BOB_DIR": directory.path,
                    "FAKE_BOB_RECORD_PATH": directory.appendingPathComponent("calls").path,
                    "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT_FILE":
                        directory.appendingPathComponent("preview.json").path,
                    "FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": previewDelay,
                    "FAKE_BOB_CAPTURE_WRITE_STDOUT_FILE":
                        directory.appendingPathComponent("reply.json").path,
                ]
            ),
            debounceNanoseconds: 0
        )
        model.panelDismisser = {}
        try previews(json)
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    func previews(_ json: String) throws {
        try json.write(to: preview, atomically: true, encoding: .utf8)
    }

    func replies(_ json: String) throws {
        try json.write(to: reply, atomically: true, encoding: .utf8)
    }

    /// Every real capture so far, oldest first.
    func writes() throws -> [String] {
        try String(contentsOf: record, encoding: .utf8)
            .components(separatedBy: "argv=")
            .filter { $0.hasPrefix("capture ") && !$0.contains("--dry-run") }
    }
}
