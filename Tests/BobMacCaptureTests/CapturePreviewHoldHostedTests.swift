import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Hosted last-good preview hold: no spinner per keystroke, caret moves keep
/// the card, the updating cue waits out the grace, and a held card cannot
/// submit stale pull-in or past-window data.
@MainActor
final class CapturePreviewHoldHostedTests: XCTestCase {
    func testFirstSessionShowsSpinnerBeforeAnyCard() throws {
        let model = try makeModel(debounceNanoseconds: 10_000_000_000)
        typeDraft(model, "x")
        XCTAssertEqual(model.previewState, .loading)
        XCTAssertFalse(model.previewUpdatingCueVisible)
    }

    func testEditHoldsLastGoodCardWithoutSpinner() async throws {
        let model = try makeModel(dryRunDelaySeconds: "0.4")
        typeDraft(model, "x")
        await waitUntil(timeout: 4) {
            if case .ready = model.previewState { return true }
            return false
        }
        let heldKind = model.previewResult?.kind

        typeDraft(model, "Call bank @cash")

        if case .loading = model.previewState {
            XCTFail("must not spinner-blank a held card")
        }
        if case .updating(let success) = model.previewState {
            XCTAssertEqual(success.kind, heldKind)
        } else {
            XCTFail("edit must enter .updating with the last good card")
        }
        XCTAssertEqual(model.previewResult?.kind, heldKind)
        XCTAssertFalse(model.previewResults.isEmpty)
        XCTAssertFalse(model.previewUpdatingCueVisible)
        XCTAssertEqual(model.primaryActionTitle, "Capture")
        XCTAssertFalse(model.previewAuthorizesActions)
    }

    func testCaretMoveKeepsTheCard() async throws {
        let model = try makeModel()
        let draft = "Call bank @cash"
        typeDraft(model, draft)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }
        let held = model.previewResult
        XCTAssertNotNil(held)

        model.editorSelectionDidChange(cursorUTF8Offset: 0)

        if case .ready = model.previewState {
            XCTAssertEqual(model.previewResult?.kind, held?.kind)
        } else {
            XCTFail("caret-only must keep the settled card")
        }
        XCTAssertFalse(model.previewUpdatingCueVisible)
        XCTAssertEqual(model.previewHoldStateForTesting, .idle)
    }

    func testUpdatingCueAppearsOnlyAfterGrace() async throws {
        let model = try makeModel(
            previewUpdatingCueNanoseconds: 40_000_000,
            dryRunDelaySeconds: "0.4"
        )
        typeDraft(model, "x")
        await waitUntil(timeout: 4) {
            if case .ready = model.previewState { return true }
            return false
        }

        typeDraft(model, "Call bank @cash")
        XCTAssertFalse(model.previewUpdatingCueVisible)
        XCTAssertEqual(model.previewHoldStateForTesting, .holding)

        await waitUntil(timeout: 1) { model.previewUpdatingCueVisible }
        XCTAssertEqual(model.previewHoldStateForTesting, .cueVisible)
        if case .updating = model.previewState {
        } else {
            XCTFail("cue must appear on the held card")
        }
    }

    func testHeldPastPreviewCannotSubmitStaleWindows() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let pastDraft = "x=2~1!"
        let nextDraft = "Call bank @cash"
        let model = CapturePanelModel(
            debounceNanoseconds: 0,
            previewUpdatingCueNanoseconds: 10_000_000_000
        )
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_PARSE_FIXTURE": "pomodoro-past-parse-segment.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_FIRST_FIXTURE":
                    "pomodoro-past-preview-segment-repair.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_NEXT_FIXTURE":
                    "pomodoro-past-preview-segment-repair.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": "0.5",
            ]
        )
        typeDraft(model, pastDraft)
        await waitUntil(timeout: 4) {
            model.previewOutputsDraft == pastDraft && !model.isPreviewing
                && model.previewResult?.pomodoroPast?.segment?.index == 1
        }
        XCTAssertTrue(model.previewAuthorizesActions)

        typeDraft(model, nextDraft)
        XCTAssertFalse(model.previewAuthorizesActions)
        XCTAssertEqual(model.previewOutputsDraft, pastDraft)
        if case .updating = model.previewState {
        } else {
            XCTFail("the past card must stay held while the new draft analyzes")
        }

        model.submit(openAfterCapture: false)
        XCTAssertFalse(model.isSubmitting)
        XCTAssertEqual(model.plainDraft, nextDraft)

        let record = try String(contentsOf: recordURL)
        let writes = record.split(separator: "\n").filter { line in
            line.hasPrefix("argv=capture --") && !line.contains("--dry-run")
        }
        XCTAssertTrue(writes.isEmpty, "held card must not authorize a write\n\(record)")
        XCTAssertFalse(record.contains("--expect-past-windows"), record)
    }

    private func makeModel(
        debounceNanoseconds: UInt64 = 0,
        previewUpdatingCueNanoseconds: UInt64 = CapturePreviewHold.cueGraceNanoseconds,
        dryRunDelaySeconds: String? = nil
    ) throws -> CapturePanelModel {
        let model = CapturePanelModel(
            debounceNanoseconds: debounceNanoseconds,
            previewUpdatingCueNanoseconds: previewUpdatingCueNanoseconds
        )
        var environment = ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        if let dryRunDelaySeconds {
            // fake-bob only applies this delay to its sequenced-fixture and
            // stdout paths. A stable success payload makes the held-card
            // interval deterministic without sharing a sequence counter.
            let fixtureURL = URL(fileURLWithPath: try fakeBobPath())
                .deletingLastPathComponent()
                .appendingPathComponent("pomodoro-close-select-park-all-short.json")
            environment["FAKE_BOB_CAPTURE_DRY_RUN_STDOUT"] = try String(
                contentsOf: fixtureURL,
                encoding: .utf8
            )
            environment["FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS"] = dryRunDelaySeconds
        }
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: environment
        )
        return model
    }

    private func typeDraft(_ model: CapturePanelModel, _ draft: String) {
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
    }

    private func waitUntil(
        timeout: TimeInterval = 3,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Condition was not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func fakeBobPath() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return root.appendingPathComponent("Tests/Fixtures/fake-bob").path
    }
}
