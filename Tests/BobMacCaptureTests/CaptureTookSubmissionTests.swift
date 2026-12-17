import Foundation
import XCTest

@testable import BobMacCapture
@testable import CaptureCore

/// Submission phase: bind a Took answer to a fresh preview, validate raw
/// edits with Bob and thread the guarded answer through downstream choices
/// and refusals. Same model entry points the live panel will use.
@MainActor
final class CaptureTookSubmissionTests: XCTestCase {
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
        XCTAssertTrue(model.beginTook())
        // A raw answer never commits inline: it starts an explicit dry run.
        XCTAssertFalse(model.acceptTookIntent(.validateRaw("1")))
        try await waitUntil(timeout: 5) {
            model.statusText == "Duration checked — press Return to capture"
        }
        XCTAssertNil(model.tookValidationMessage)
        model.installCompatibleCaptureGrammarForTests()
        model.panelDismisser = {}
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }

        let blocks = captureBlocks(try recordText(record))
        let validations = blocks.filter { $0.contains("--dry-run") && $0.contains("-T 1") }
        XCTAssertFalse(validations.isEmpty, blocks.joined(separator: "\n"))
        XCTAssertEqual(writeCallCount(try recordText(record)), 1)
        let write = try XCTUnwrap(blocks.last)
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

    // MARK: - Helpers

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
        writeExit: String = "0"
    ) throws -> CapturePanelModel {
        CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "BOB_DIR": "/tmp/took-submission-\(UUID().uuidString)",
                    "FAKE_BOB_RECORD_PATH": record.path,
                    "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": dryRun,
                    "FAKE_BOB_CAPTURE_WRITE_STDOUT": write,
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
        writeExit: String = "0"
    ) throws -> CapturePanelModel {
        CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "BOB_DIR": "/tmp/took-submission-\(UUID().uuidString)",
                    "FAKE_BOB_RECORD_PATH": record.path,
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
