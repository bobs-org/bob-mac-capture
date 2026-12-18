import Foundation
import XCTest

@testable import BobMacCapture
@testable import CaptureCore

/// Submission phase: bind a Took answer to a fresh preview, validate raw
/// edits with Bob and thread the guarded answer through downstream choices
/// and refusals. Same model entry points the live panel will use.
@MainActor
final class CaptureTookSubmissionTests: XCTestCase {
    func testCommonSubmitOpensTookAndDefaultAcceptWritesOnce() async throws {
        let record = temporaryURL()
        let model = try makeTookModel(
            record: record,
            dryRun: fixture("took-offer-clean.json"),
            write: fixture("took-receipt-recorded.json")
        )
        model.plainDraft = "!dev:task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.panelDismisser = {}

        model.submit(openAfterCapture: false)

        XCTAssertTrue(model.tookCardVisible)
        XCTAssertEqual(model.tookCardSelection?.currentOption?.minutes, 5)
        XCTAssertEqual(writeCallCount(try recordText(record)), 0)

        model.handleTookKey(.acceptHighlighted)
        try await waitUntil { !model.isSubmitting }

        let writes = captureBlocks(try recordText(record)).filter { !$0.contains("--dry-run") }
        XCTAssertEqual(writes.count, 1)
        XCTAssertTrue(try XCTUnwrap(writes.first).contains("--expect-past-windows 1450-1455"))
        XCTAssertFalse(model.tookCardVisible)
    }

    func testBackFromSuccessorRestoresTheCurrentTookChoice() async throws {
        let record = temporaryURL()
        let model = try makeTookModel(
            record: record,
            dryRun: choicePreview(includeRoute: true),
            write: fixture("capture-req-close-write.json")
        )
        model.plainDraft = "!sase:ship"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.panelDismisser = {}

        model.submit(openAfterCapture: false)
        XCTAssertTrue(model.tookCardVisible)
        XCTAssertEqual(writeCallCount(try recordText(record)), 0)

        model.handleTookKey(.acceptHighlighted)
        XCTAssertFalse(model.tookCardVisible)
        XCTAssertTrue(model.pullInChoiceVisible)
        XCTAssertEqual(writeCallCount(try recordText(record)), 0)

        model.cancelPullInChoiceFromKeyboard()
        XCTAssertTrue(model.tookCardVisible)
        XCTAssertEqual(model.tookCardSelection?.currentOption?.answer, "1")
        XCTAssertEqual(writeCallCount(try recordText(record)), 0)
    }

    func testCleanAcceptSendsSingleGuardedWrite() async throws {
        let record = temporaryURL()
        let model = try makeTookModel(
            record: record,
            dryRun: fixture("took-offer-clean.json"),
            write: fixture("took-receipt-recorded.json")
        )
        model.plainDraft = "!dev:task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        XCTAssertTrue(model.beginTook())
        XCTAssertTrue(model.acceptTookIntent(.accept(answer: "1", window: "1450-1455")))
        model.installCompatibleCaptureGrammarForTests()
        model.panelDismisser = {}
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }

        XCTAssertEqual(writeCallCount(try recordText(record)), 1)
        let write = try XCTUnwrap(captureBlocks(try recordText(record)).last)
        XCTAssertFalse(write.contains("--dry-run"), write)
        XCTAssertTrue(write.contains("-T 1"), write)
        XCTAssertTrue(write.contains("--expect-past-windows 1450-1455"), write)
    }

    func testSkipSendsZeroWithoutAddedWindow() async throws {
        let record = temporaryURL()
        let model = try makeTookModel(
            record: record,
            dryRun: fixture("took-offer-clean.json"),
            write: fixture("took-receipt-zero.json")
        )
        model.plainDraft = "!dev:task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        XCTAssertTrue(model.beginTook())
        XCTAssertTrue(model.acceptTookIntent(.skip))
        model.installCompatibleCaptureGrammarForTests()
        model.panelDismisser = {}
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }

        XCTAssertEqual(writeCallCount(try recordText(record)), 1)
        let write = try XCTUnwrap(captureBlocks(try recordText(record)).last)
        XCTAssertTrue(write.contains("-T 0"), write)
        XCTAssertFalse(write.contains("--expect-past-windows"), write)
    }

    func testDraftEditAfterAcceptWritesNothing() async throws {
        let record = temporaryURL()
        let model = try makeTookModel(
            record: record,
            dryRun: fixture("took-offer-clean.json"),
            write: fixture("took-receipt-recorded.json")
        )
        model.plainDraft = "!dev:task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        XCTAssertTrue(model.beginTook())
        XCTAssertTrue(model.acceptTookIntent(.accept(answer: "1", window: "1450-1455")))

        model.plainDraft = "!dev:other"
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.panelDismisser = {}
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }

        XCTAssertEqual(writeCallCount(try recordText(record)), 0)
        XCTAssertEqual(model.plainDraft, "!dev:other")
    }

    func testExecutableReplacementWritesNothing() async throws {
        let record = temporaryURL()
        var identity = "bob-first"
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "BOB_DIR": "/tmp/took-submission-\(UUID().uuidString)",
                "FAKE_BOB_RECORD_PATH": record.path,
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": try fixture("took-offer-clean.json"),
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": try fixture("took-receipt-recorded.json"),
                "FAKE_BOB_CAPTURE_WRITE_EXIT": "0",
            ]
        )
        client.identityTokenProvider = { identity }
        let model = CapturePanelModel(processClient: client, debounceNanoseconds: 0)
        model.plainDraft = "!dev:task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        XCTAssertTrue(model.beginTook())
        XCTAssertTrue(model.acceptTookIntent(.accept(answer: "1", window: "1450-1455")))

        identity = "bob-replaced"
        // The replaced executable refuses further Took intents on the stale
        // proof instead of authorizing anything.
        XCTAssertFalse(model.acceptTookIntent(.skip))
        XCTAssertEqual(model.tookValidationMessage, CaptureTookSubmission.staleMessage)
        model.installCompatibleCaptureGrammarForTests()
        model.panelDismisser = {}
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }

        XCTAssertEqual(writeCallCount(try recordText(record)), 0)
        XCTAssertEqual(model.plainDraft, "!dev:task")
    }

    func testRawValidationDryRunThenGuardedWrite() async throws {
        let record = temporaryURL()
        let model = try makeSequencedTookModel(
            record: record,
            first: "took-offer-clean.json",
            next: "took-receipt-recorded.json",
            third: "took-receipt-recorded.json",
            write: fixture("took-receipt-recorded.json")
        )
        model.plainDraft = "!dev:task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        XCTAssertTrue(model.beginTook(moveInSelection: "none"))
        model.installCompatibleCaptureGrammarForTests()
        model.panelDismisser = {}
        var continuations = 0
        let immediate = model.acceptTookIntent(.validateRaw("1")) {
            continuations += 1
            model.submit(openAfterCapture: false)
        }
        XCTAssertFalse(immediate)
        try await waitUntil(timeout: 5) { continuations > 0 && !model.isSubmitting }
        XCTAssertEqual(continuations, 1)
        XCTAssertNil(model.tookValidationMessage)

        let blocks = captureBlocks(try recordText(record))
        XCTAssertEqual(blocks.count, 3)
        let validation = try XCTUnwrap(blocks.dropFirst().first)
        XCTAssertTrue(validation.contains("--dry-run"), validation)
        XCTAssertTrue(validation.contains("-T 1"), validation)
        XCTAssertTrue(validation.contains("--move-in none"), validation)
        XCTAssertFalse(validation.contains("--expect-past-windows"), validation)
        XCTAssertEqual(writeCallCount(try recordText(record)), 1)
        let write = try XCTUnwrap(blocks.last)
        XCTAssertTrue(write.contains("--move-in none"), write)
        XCTAssertFalse(write.contains("--dry-run"), write)
        XCTAssertTrue(write.contains("-T 1"), write)
        XCTAssertTrue(write.contains("--expect-past-windows 1450-1455"), write)
    }

    func testRawValidationFailureKeepsDraftWithoutWrite() async throws {
        let record = temporaryURL()
        let model = try makeSequencedTookModel(
            record: record,
            first: "took-offer-clean.json",
            next: "took-validate-refused.json",
            third: "took-validate-refused.json",
            write: fixture("took-receipt-recorded.json")
        )
        model.plainDraft = "!dev:task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        XCTAssertTrue(model.beginTook())
        XCTAssertFalse(model.acceptTookIntent(.validateRaw("9")))
        try await waitUntil(timeout: 5) { model.tookValidationMessage != nil }
        XCTAssertEqual(model.tookValidationMessage, "Bob refused that duration.")
        XCTAssertEqual(model.plainDraft, "!dev:task")
        XCTAssertEqual(writeCallCount(try recordText(record)), 0)
    }

    func testRawValidationNotApplicableRefusesStaleTookWithoutDanglingMessage() async throws {
        let record = temporaryURL()
        let dryRunFile = temporaryURL()
        defer { try? FileManager.default.removeItem(at: dryRunFile) }
        try fixture("took-offer-clean.json")
            .write(to: dryRunFile, atomically: true, encoding: .utf8)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "BOB_DIR": "/tmp/took-submission-\(UUID().uuidString)",
                    "FAKE_BOB_RECORD_PATH": record.path,
                    "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT_FILE": dryRunFile.path,
                    "FAKE_BOB_CAPTURE_WRITE_STDOUT": try fixture("took-receipt-recorded.json"),
                    "FAKE_BOB_CAPTURE_WRITE_EXIT": "0",
                ]
            ),
            debounceNanoseconds: 0
        )
        model.plainDraft = "!dev:task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        XCTAssertTrue(model.beginTook())

        try #"{"ok":false,"code":"took_not_applicable","error":"A Pomodoro is already running."}"#
            .write(to: dryRunFile, atomically: true, encoding: .utf8)
        XCTAssertFalse(model.acceptTookIntent(.validateRaw("1")))
        try await waitUntil(timeout: 5) {
            model.errorMessage == "A Pomodoro is already running."
        }
        XCTAssertNil(model.tookValidationMessage)
        XCTAssertFalse(model.tookCardVisible)
        XCTAssertEqual(model.plainDraft, "!dev:task")
        XCTAssertEqual(writeCallCount(try recordText(record)), 0)
    }

    func testTookNotApplicableKeepsDraftWithoutRetry() async throws {
        let record = temporaryURL()
        let model = try makeTookModel(
            record: record,
            dryRun: fixture("took-offer-clean.json"),
            write: tookNotApplicable(),
            writeExit: "1"
        )
        model.plainDraft = "!dev:task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        XCTAssertTrue(model.beginTook())
        XCTAssertTrue(model.acceptTookIntent(.accept(answer: "1", window: "1450-1455")))
        model.installCompatibleCaptureGrammarForTests()
        model.panelDismisser = {}
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }

        XCTAssertEqual(writeCallCount(try recordText(record)), 1)
        XCTAssertEqual(model.plainDraft, "!dev:task")
        XCTAssertEqual(model.errorCode, "took_not_applicable")
    }

    func testUnusableOfferFailsSafeWithoutWrite() async throws {
        let record = temporaryURL()
        let model = try makeTookModel(
            record: record,
            dryRun: unusableOffer(),
            write: fixture("took-receipt-recorded.json")
        )
        model.plainDraft = "!dev:task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        XCTAssertFalse(model.beginTook())
        model.installCompatibleCaptureGrammarForTests()
        model.panelDismisser = {}
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }

        XCTAssertEqual(writeCallCount(try recordText(record)), 0)
        XCTAssertEqual(model.errorMessage, CaptureTookOffer.unusableRefreshMessage)
        XCTAssertEqual(model.plainDraft, "!dev:task")
    }

    func testLegacyBinaryKeepsPlainArgv() async throws {
        let record = temporaryURL()
        let model = try makeTookModel(
            record: record,
            dryRun: capabilityPreviewWithoutTook(),
            write: fixture("capture-req-close-write.json")
        )
        model.plainDraft = "!sase:ship"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        XCTAssertFalse(model.beginTook())
        model.installCompatibleCaptureGrammarForTests()
        model.panelDismisser = {}
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }

        XCTAssertEqual(writeCallCount(try recordText(record)), 1)
        let write = try XCTUnwrap(captureBlocks(try recordText(record)).last)
        XCTAssertFalse(write.contains("-T"), write)
        XCTAssertFalse(write.contains("--expect-past-windows"), write)
    }

    func testSameDraftReplacementPreviewRetiresAcceptedAnswer() async throws {
        let record = temporaryURL()
        let model = try makeTookModel(
            record: record,
            dryRun: fixture("took-offer-clean.json"),
            write: fixture("took-receipt-recorded.json")
        )
        try await stageTook(model)
        model.preview()
        XCTAssertFalse(model.beginTook())
        try await waitUntil { !model.isPreviewing }
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }
        XCTAssertEqual(writeCallCount(try recordText(record)), 0)
        XCTAssertEqual(model.plainDraft, "!dev:task")
    }

    func testRawAnswerCannotBeBypassedOrOverwriteANewerChoice() async throws {
        let record = temporaryURL()
        let model = try makeSequencedTookModel(
            record: record,
            first: "took-offer-clean.json",
            next: "took-receipt-recorded.json",
            third: "took-receipt-recorded.json",
            write: fixture("took-receipt-zero.json"),
            delay: "0.15"
        )
        try await stageTook(model)
        XCTAssertFalse(model.acceptTookIntent(.validateRaw("1")))
        model.submit(openAfterCapture: false)
        try await waitUntil {
            (try? self.recordText(record).contains("-T 1")) == true
        }
        XCTAssertEqual(writeCallCount(try recordText(record)), 0)
        model.cancelTook()
        XCTAssertTrue(model.beginTook())
        XCTAssertTrue(model.acceptTookIntent(.skip))
        // Allow the first reply to arrive after a new card took over.
        try await Task.sleep(nanoseconds: 350_000_000)
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }
        let log = try recordText(record)
        XCTAssertEqual(writeCallCount(log), 1)
        let write = try XCTUnwrap(captureBlocks(log).last)
        XCTAssertTrue(write.contains("-T 0"), write)
        XCTAssertFalse(write.contains("--expect-past-windows"), write)
    }

    func testSuccessorRequirementAndRouteUseOneGuardedWrite() async throws {
        let record = temporaryURL()
        let model = try makeTookModel(
            record: record, dryRun: choicePreview(includeRoute: true),
            write: fixture("capture-req-close-write.json")
        )
        try await stageTook(model, draft: "!sase:ship", move: "none")
        model.submit(openAfterCapture: false)
        var choice = try XCTUnwrap(model.pullInChoice)
        let key = try XCTUnwrap(choice.selectableKeys.first)
        let req = try XCTUnwrap(choice.outcomes.requirementRows.last?.offer.key)
        choice.stageRequirementCarry(req)
        choice.toggleJump(key)
        model.pullInChoice = choice
        model.togglePullInOffer(key)
        model.confirmPullInChoice()
        XCTAssertTrue(model.inboxRouteChoiceVisible)
        XCTAssertEqual(writeCallCount(try recordText(record)), 0)
        model.backInboxRouteChoice()
        XCTAssertEqual(model.pullInChoice?.jumpKey, key)
        model.confirmPullInChoice()
        XCTAssertTrue(model.inboxRouteChoiceVisible)
        model.selectInboxRouteDestination("health.md")
        model.confirmInboxRouteChoice()
        try await waitUntil { !model.isSubmitting }

        let log = try recordText(record)
        let blocks = captureBlocks(log)
        XCTAssertEqual(blocks.count, 2, log)
        XCTAssertEqual(writeCallCount(log), 1)
        let write = try XCTUnwrap(blocks.last)
        for token in [
            "-T 1", "--expect-past-windows 1450-1455", "--move-in none", "--req-choice",
            "--carry \(req)", "--jump-offer \(key)", "--pull-in \(key)",
            "--inbox-route mac_inbox.md#^route-task=health.md", "-- !sase:ship",
        ] {
            XCTAssertTrue(write.contains(token), write)
        }
        XCTAssertEqual(model.plainDraft, "")
    }

    func testInboxRefusalThenMailConfirmationKeepsAllAnswers() async throws {
        let record = temporaryURL()
        let response = temporaryURL()
        defer { try? FileManager.default.removeItem(at: response) }
        try fixture("inbox-route-choice-required.json")
            .write(to: response, atomically: true, encoding: .utf8)
        let model = try makeTookModel(
            record: record, dryRun: choicePreview(includeRoute: false),
            write: response.path, writeIsFile: true
        )
        try await stageTook(model, draft: "!sase:ship")
        model.submit(openAfterCapture: false)
        let key = try XCTUnwrap(model.pullInChoice?.selectableKeys.first)
        model.togglePullInOffer(key)
        model.confirmPullInChoice()
        try await waitUntil { model.inboxRouteChoiceVisible }
        XCTAssertEqual(writeCallCount(try recordText(record)), 1)

        let mail = """
            {"ok":false,"code":"mail_close_confirmation_required","error":"Confirm",\
            "mail_close":{"digest":"deadbeef1234","verb":"close","title":"Close?",\
            "subtitle":"Ship","tone":"calm","consequence":"Archive","confirm":"Y","tasks":[]}}
            """
        try mail.write(to: response, atomically: true, encoding: .utf8)
        model.selectInboxRouteDestination("health.md")
        model.confirmInboxRouteChoice()
        try await waitUntil { model.mailCloseReport != nil }
        XCTAssertEqual(writeCallCount(try recordText(record)), 2)
        try fixture("capture-req-close-write.json")
            .write(to: response, atomically: true, encoding: .utf8)
        model.confirmMailClose()
        try await waitUntil { !model.isSubmitting }

        let blocks = captureBlocks(try recordText(record))
        XCTAssertEqual(blocks.count, 4)
        let preview = try XCTUnwrap(blocks.first)
        let seed = try XCTUnwrap(
            preview.components(separatedBy: "\n").first {
                $0.hasPrefix("BOB_PRIORITY_ROLL_SEED=")
            })
        for block in blocks.dropFirst() {
            XCTAssertTrue(block.contains(seed), block)
            XCTAssertTrue(block.contains("-T 1"), block)
            XCTAssertTrue(block.contains("--expect-past-windows 1450-1455"), block)
            XCTAssertTrue(block.contains("--pull-in \(key)"), block)
            XCTAssertTrue(block.contains("--req-choice"), block)
        }
        let final = try XCTUnwrap(blocks.last)
        XCTAssertTrue(final.contains("--mail-close deadbeef1234"), final)
        XCTAssertTrue(final.contains("--inbox-route mac_inbox.md#^route-task=health.md"), final)
        XCTAssertEqual(model.plainDraft, "")
    }

    func testReplacementClientDuringRouteDoesNotWrite() async throws {
        let record = temporaryURL()
        let model = try makeTookModel(
            record: record, dryRun: choicePreview(includeRoute: true),
            write: fixture("capture-req-close-write.json")
        )
        try await stageTook(model, draft: "!sase:ship")
        model.submit(openAfterCapture: false)
        model.chooseNoPullInOffers()
        XCTAssertTrue(model.inboxRouteChoiceVisible)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp", "PATH": "/usr/bin:/bin",
                "BOB_DIR": "/tmp/another-vault-\(UUID().uuidString)",
                "FAKE_BOB_RECORD_PATH": record.path,
            ]
        )
        model.confirmInboxRouteChoice()
        try await waitUntil { !model.isSubmitting }
        XCTAssertFalse(model.inboxRouteChoiceVisible)
        XCTAssertEqual(writeCallCount(try recordText(record)), 0)
        XCTAssertEqual(model.plainDraft, "!sase:ship")
    }

    func testStaleWindowsAndInvalidCloseCountsDoNotRetry() async throws {
        for code in ["pomodoro_past_windows_changed", "took_ambiguous", "took_needs_close"] {
            let record = temporaryURL()
            let model = try makeTookModel(
                record: record, dryRun: fixture("took-offer-clean.json"),
                write: #"{"ok":false,"error":"Review the draft","code":"\#(code)"}"#,
                writeExit: "1"
            )
            try await stageTook(model)
            model.submit(openAfterCapture: false)
            try await waitUntil { !model.isSubmitting }
            XCTAssertEqual(writeCallCount(try recordText(record)), 1)
            XCTAssertEqual(model.errorCode, code)
            XCTAssertEqual(model.plainDraft, "!dev:task")
            XCTAssertFalse(model.acceptTookIntent(.skip))
        }
    }

    // MARK: - Helpers

    private func stageTook(
        _ model: CapturePanelModel, draft: String = "!dev:task", move: String? = nil
    ) async throws {
        model.plainDraft = draft
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.panelDismisser = {}
        XCTAssertTrue(model.beginTook(moveInSelection: move))
        XCTAssertTrue(model.acceptTookIntent(.accept(answer: "1", window: "1450-1455")))
    }

    private func choicePreview(includeRoute: Bool) throws -> String {
        func object(_ name: String) throws -> [String: Any] {
            let bytes = Data(try fixture(name).utf8)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        }
        var preview = try object("capture-req-close-mixed.json")
        preview["past_record"] = try object("took-offer-clean.json")["past_record"]
        if includeRoute {
            preview["inbox_route"] = try object("inbox-route-choice-required.json")["inbox_route"]
        }
        let data = try JSONSerialization.data(withJSONObject: preview)
        return String(decoding: data, as: UTF8.self)
    }

    /// A write-free Took refusal: the draft stays and nothing is retried.
    private func tookNotApplicable() -> String {
        """
        {"ok":false,"error":"This close takes no duration.","code":"took_not_applicable"}
        """
    }

    /// A newer Bob with pull-in support but no Took offer: the plain close
    /// path stays intact and no `-T` flag goes out.
    private func capabilityPreviewWithoutTook() -> String {
        """
        {"ok":true,"dry_run":true,"routed":false,"route":null,"route_label":"",\
        "relative_target":"sase.md","target":"/tmp/sase.md","text":"!sase:ship",\
        "task_line":"- [x] #task Ship parser",\
        "kind":"task_complete","created":"2026-10-05","placement":"updated",\
        "pull_in":{"supported":true,"offer_count":0,"choice":null,"picked_count":0},\
        "task_complete":{"raw":"!sase:ship","unblocked":[]}}
        """
    }

    private func unusableOffer() -> String {
        """
        {"ok":true,"dry_run":true,"routed":false,"route":null,"route_label":"",\
        "relative_target":"dev.md","target":"/tmp/dev.md","text":"!dev:task",\
        "task_line":"- [x] Task","kind":"task_complete",\
        "created":"2026-12-16","placement":"updated","task_complete":{"action":"completed"},\
        "past_record":{"supported":true,"eligible":true}}
        """
    }

    private func makeTookModel(
        record: URL,
        dryRun: String,
        write: String,
        writeExit: String = "0",
        writeIsFile: Bool = false
    ) throws -> CapturePanelModel {
        let key =
            writeIsFile ? "FAKE_BOB_CAPTURE_WRITE_STDOUT_FILE" : "FAKE_BOB_CAPTURE_WRITE_STDOUT"
        return CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "BOB_DIR": "/tmp/took-submission-\(UUID().uuidString)",
                    "FAKE_BOB_RECORD_PATH": record.path,
                    "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": dryRun,
                    key: write,
                    "FAKE_BOB_CAPTURE_WRITE_EXIT": writeExit,
                ]
            ),
            debounceNanoseconds: 0
        )
    }

    private func makeSequencedTookModel(
        record: URL,
        first: String,
        next: String,
        third: String,
        write: String,
        writeExit: String = "0",
        delay: String = ""
    ) throws -> CapturePanelModel {
        CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "BOB_DIR": "/tmp/took-submission-\(UUID().uuidString)",
                    "FAKE_BOB_RECORD_PATH": record.path,
                    "FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": delay,
                    "FAKE_BOB_CAPTURE_DRY_RUN_FIRST_FIXTURE": first,
                    "FAKE_BOB_CAPTURE_DRY_RUN_NEXT_FIXTURE": next,
                    "FAKE_BOB_CAPTURE_DRY_RUN_THIRD_FIXTURE": third,
                    "FAKE_BOB_CAPTURE_WRITE_STDOUT": write,
                    "FAKE_BOB_CAPTURE_WRITE_EXIT": writeExit,
                ]
            ),
            debounceNanoseconds: 0
        )
    }

    private func fakeBobPath() throws -> String {
        let path = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
        guard FileManager.default.isExecutableFile(atPath: path) else {
            throw NSError(
                domain: "CaptureTookSubmissionTests",
                code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey: "missing fake-bob at \(path)"
                ]
            )
        }
        return path
    }

    private func fixture(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func recordText(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    private func waitUntil(
        timeout: TimeInterval = 3,
        condition: @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTFail("Timed out waiting for model state")
    }
}

private func captureBlocks(_ record: String) -> [String] {
    record.components(separatedBy: "argv=")
        .dropFirst()
        .filter { $0.hasPrefix("capture ") }
}

private func writeCallCount(_ record: String) -> Int {
    captureBlocks(record).filter { !$0.contains("--dry-run") }.count
}
