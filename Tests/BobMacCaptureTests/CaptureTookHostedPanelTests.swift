import AppKit
import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

/// Hosted live-panel tests for Took: drives `CapturePanelController` and the
/// hosted `CapturePanelView` with `fake-bob` through keyboard routing, focus,
/// choices, refusals, invalidation, and Gap Note chaining.
@MainActor
final class CaptureTookHostedPanelTests: XCTestCase {
    @MainActor
    private struct HostedPanel {
        let model: CapturePanelModel
        let controller: CapturePanelController
        let panel: NSPanel
        let recordURL: URL
        let dismissCount: () -> Int

        var record: String {
            (try? String(contentsOf: recordURL, encoding: .utf8)) ?? ""
        }

        var writes: [String] {
            captureBlocks(record).filter { !$0.contains("--dry-run") }
        }

        func tearDown() {
            model.prepareForDismissal()
            panel.orderOut(nil)
            try? FileManager.default.removeItem(at: recordURL)
        }
    }

    func testHostedReturnOpensTookDefault5mAndWritesOnce() async throws {
        let hosted = try makeHostedPanel(
            dryRun: fixture("took-offer-clean.json"),
            write: recordedWriteFixture()
        )
        defer { hosted.tearDown() }

        try await previewSettled(hosted, draft: "!dev:task")
        XCTAssertEqual(hosted.model.previewTookBinding?.itemIndex, 0)
        XCTAssertTrue(hosted.model.statusText.contains("Asks how long it took · READ planned"))

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.tookCardVisible)
        XCTAssertTrue(hosted.model.editorInputLocked)
        XCTAssertEqual(hosted.model.tookCardSelection?.currentOption?.minutes, 5)
        XCTAssertEqual(hosted.writes.count, 0)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        try await waitUntil { !hosted.model.isSubmitting && !hosted.writes.isEmpty }

        XCTAssertEqual(hosted.writes.count, 1)
        let write = try XCTUnwrap(hosted.writes.first)
        XCTAssertTrue(write.contains("-T 1"), write)
        XCTAssertTrue(write.contains("--expect-past-windows 1450-1455"), write)
        XCTAssertFalse(hosted.model.tookCardVisible)
        XCTAssertEqual(hosted.model.plainDraft, "")
        XCTAssertEqual(hosted.dismissCount(), 1)
        XCTAssertFalse(hosted.model.gapNoteCardVisible)
    }

    func testHostedCleanDigitCommitsImmediately() async throws {
        let hosted = try makeHostedPanel(
            dryRun: fixture("took-offer-clean.json"),
            write: recordedWriteFixture()
        )
        defer { hosted.tearDown() }

        try await previewSettled(hosted, draft: "!dev:task")
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.tookCardVisible)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 19, characters: "2")))
        try await waitUntil { !hosted.model.isSubmitting && !hosted.writes.isEmpty }

        XCTAssertEqual(hosted.writes.count, 1)
        let write = try XCTUnwrap(hosted.writes.first)
        XCTAssertTrue(write.contains("-T 2"), write)
        XCTAssertTrue(write.contains("--expect-past-windows 1445-1455"), write)
    }

    func testHostedDirtyTrimAndAnnotatedGapRequireDeliberateConfirmation() async throws {
        let trimHosted = try makeHostedPanel(
            dryRun: fixture("took-offer-trim.json"),
            write: recordedWriteFixture()
        )
        defer { trimHosted.tearDown() }

        try await previewSettled(trimHosted, draft: "!dev:task")
        XCTAssertNil(trimHosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(trimHosted.model.tookCardVisible)

        // First press of trim digit warns without writing.
        XCTAssertNil(trimHosted.controller.routeKeyDown(keyEvent(keyCode: 19, characters: "2")))
        XCTAssertTrue(trimHosted.model.tookCardVisible)
        XCTAssertNotNil(trimHosted.model.tookCardSelection?.pendingConfirmation)
        XCTAssertEqual(trimHosted.writes.count, 0)

        // Auto-repeat and Return cannot bypass the same-digit confirmation.
        XCTAssertNil(
            trimHosted.controller.routeKeyDown(
                keyEvent(keyCode: 19, characters: "2", isARepeat: true)))
        XCTAssertNil(trimHosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(trimHosted.model.tookCardVisible)
        XCTAssertEqual(trimHosted.writes.count, 0)

        // Second deliberate press of the same digit commits.
        XCTAssertNil(trimHosted.controller.routeKeyDown(keyEvent(keyCode: 19, characters: "2")))
        try await waitUntil { !trimHosted.model.isSubmitting && !trimHosted.writes.isEmpty }
        XCTAssertEqual(trimHosted.writes.count, 1)
        let trimWrite = try XCTUnwrap(trimHosted.writes.first)
        XCTAssertTrue(trimWrite.contains("-T 2!"), trimWrite)
        XCTAssertTrue(trimWrite.contains("--expect-past-windows 1445-1455"), trimWrite)

        // Annotated gap slot also requires a second press before writing.
        let gapHosted = try makeHostedPanel(
            dryRun: fixture("took-offer-annotated-gap.json"),
            write: recordedWriteFixture()
        )
        defer { gapHosted.tearDown() }

        try await previewSettled(gapHosted, draft: "!dev:task")
        XCTAssertNil(gapHosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        let slots = gapHosted.model.tookCardSelection?.slots ?? []
        let annotatedIndex = try XCTUnwrap(
            slots.firstIndex(where: { !($0.gap?.note ?? "").isEmpty }))
        for _ in 0..<annotatedIndex {
            XCTAssertNil(
                gapHosted.controller.routeKeyDown(
                    keyEvent(keyCode: 50, modifiers: .shift, characters: "~")))
        }
        XCTAssertEqual(gapHosted.model.tookCardSelection?.slotIndex, annotatedIndex)
        let expectedOption = try XCTUnwrap(
            gapHosted.model.tookCardSelection?.currentSlot?.options.first(where: { $0.n == 1 }))
        let expectedAnswer = try XCTUnwrap(expectedOption.answer)
        let expectedWindow = try XCTUnwrap(expectedOption.window)

        XCTAssertNil(gapHosted.controller.routeKeyDown(keyEvent(keyCode: 18, characters: "1")))
        XCTAssertTrue(gapHosted.model.tookCardVisible)
        XCTAssertNotNil(gapHosted.model.tookCardSelection?.pendingConfirmation)
        XCTAssertEqual(gapHosted.writes.count, 0)

        XCTAssertNil(gapHosted.controller.routeKeyDown(keyEvent(keyCode: 18, characters: "1")))
        try await waitUntil { !gapHosted.model.isSubmitting && !gapHosted.writes.isEmpty }
        XCTAssertEqual(gapHosted.writes.count, 1)
        let gapWrite = try XCTUnwrap(gapHosted.writes.first)
        XCTAssertTrue(gapWrite.contains("-T \(expectedAnswer)"), gapWrite)
        XCTAssertTrue(gapWrite.contains("--expect-past-windows \(expectedWindow)"), gapWrite)
    }

    func testHostedZeroSkipsWithoutWindowGuard() async throws {
        let hosted = try makeHostedPanel(
            dryRun: fixture("took-offer-clean.json"),
            write: skippedWriteFixture()
        )
        defer { hosted.tearDown() }

        try await previewSettled(hosted, draft: "!dev:task")
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.tookCardVisible)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 29, characters: "0")))
        try await waitUntil { !hosted.model.isSubmitting && !hosted.writes.isEmpty }

        XCTAssertEqual(hosted.writes.count, 1)
        let write = try XCTUnwrap(hosted.writes.first)
        XCTAssertTrue(write.contains("-T 0"), write)
        XCTAssertFalse(write.contains("--expect-past-windows"), write)
    }

    func testHostedRawEditFocusErrorAndSuccess() async throws {
        let dryRunFile = temporaryURL()
        defer { try? FileManager.default.removeItem(at: dryRunFile) }
        try fixture("took-offer-clean.json")
            .write(to: dryRunFile, atomically: true, encoding: .utf8)

        let hosted = try makeHostedPanel(
            extra: [
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT_FILE": dryRunFile.path,
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": recordedWriteFixture(),
            ]
        )
        defer { hosted.tearDown() }

        try await previewSettled(hosted, draft: "!dev:task")
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.tookCardVisible)

        // Pressing `=` enters raw editing and focuses the native answer field.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 24, characters: "=")))
        XCTAssertTrue(hosted.model.tookCardRawEditing)
        let rawField = try waitForRawField(in: hosted.panel)
        if !rawField.holdsFirstResponder {
            XCTAssertTrue(hosted.panel.makeFirstResponder(rawField))
        }
        XCTAssertTrue(rawField.holdsFirstResponder)

        // `q` types into the focused raw field instead of cancelling Took.
        XCTAssertNotNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 12, characters: "q")))
        XCTAssertTrue(hosted.model.tookCardVisible)
        XCTAssertTrue(hosted.model.tookCardRawEditing)

        // Invalid raw answer keeps the card open with inline teaching error and editable text.
        try #"{"ok":false,"error":"Duration 9 does not fit."}"#
            .write(to: dryRunFile, atomically: true, encoding: .utf8)
        hosted.model.updateTookRawText("9")
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        try await waitUntil(timeout: 5) {
            hosted.model.tookValidationMessage == "Duration 9 does not fit."
        }
        XCTAssertTrue(hosted.model.tookCardVisible)
        XCTAssertTrue(hosted.model.tookCardRawEditing)
        XCTAssertEqual(hosted.model.tookCardSelection?.rawText, "9")
        XCTAssertEqual(hosted.writes.count, 0)

        // Editing to a valid answer clears the error and validates before writing once.
        try fixture("took-receipt-recorded.json")
            .write(to: dryRunFile, atomically: true, encoding: .utf8)
        hosted.model.updateTookRawText("1")
        XCTAssertNil(hosted.model.tookValidationMessage)
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        try await waitUntil(timeout: 5) {
            !hosted.model.isSubmitting && !hosted.writes.isEmpty
        }

        XCTAssertEqual(hosted.writes.count, 1)
        let write = try XCTUnwrap(hosted.writes.first)
        XCTAssertTrue(write.contains("-T 1"), write)
        XCTAssertTrue(write.contains("--expect-past-windows 1450-1455"), write)
    }

    func testHostedEscapeLayersCancelInFlightRawAndRestoreDraftAndFocus() async throws {
        let hosted = try makeHostedPanel(
            extra: [
                "FAKE_BOB_CAPTURE_DRY_RUN_FIRST_FIXTURE": "took-offer-clean.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_NEXT_FIXTURE": "took-receipt-recorded.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_THIRD_FIXTURE": "took-receipt-recorded.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": "0.25",
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": recordedWriteFixture(),
            ]
        )
        defer { hosted.tearDown() }

        try await previewSettled(hosted, draft: "!dev:task")
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.tookCardVisible)

        // Start slow raw validation, then Esc out of raw editing before it returns.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 24, characters: "=")))
        XCTAssertTrue(hosted.model.tookCardRawEditing)
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 53, characters: "")))
        XCTAssertTrue(hosted.model.tookCardVisible)
        XCTAssertFalse(hosted.model.tookCardRawEditing)
        XCTAssertEqual(hosted.model.focusRequest.target, .tookCard)

        // Wait past the delayed validation reply: it must not submit after backing out.
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(hosted.writes.count, 0)
        XCTAssertTrue(hosted.model.tookCardVisible)

        // Second Esc leaves Took and restores the unchanged draft and editor focus.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 53, characters: "")))
        XCTAssertFalse(hosted.model.tookCardVisible)
        XCTAssertFalse(hosted.model.editorInputLocked)
        XCTAssertEqual(hosted.model.plainDraft, "!dev:task")
        XCTAssertEqual(hosted.model.focusRequest.target, .editor)
        XCTAssertEqual(hosted.writes.count, 0)

        // `q` and Ctrl+[ mirror Esc from the Took card layer.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.tookCardVisible)
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 12, characters: "q")))
        XCTAssertFalse(hosted.model.tookCardVisible)
        XCTAssertEqual(hosted.model.focusRequest.target, .editor)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.tookCardVisible)
        XCTAssertNil(
            hosted.controller.routeKeyDown(
                keyEvent(keyCode: 33, modifiers: .control, characters: "\u{1b}")))
        XCTAssertFalse(hosted.model.tookCardVisible)
        XCTAssertEqual(hosted.model.plainDraft, "!dev:task")
        XCTAssertEqual(hosted.model.focusRequest.target, .editor)
        XCTAssertEqual(hosted.writes.count, 0)
    }

    func testHostedFastReturnWaitsForLivePreviewWithoutBypassingTook() async throws {
        let hosted = try makeHostedPanel(
            dryRun: fixture("took-offer-clean.json"),
            write: recordedWriteFixture(),
            extra: ["FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": "0.8"]
        )
        defer { hosted.tearDown() }

        hosted.model.plainDraft = "!dev:task"
        try await waitUntil(timeout: 5) {
            hosted.model.livePreviewInFlightForTests && hosted.model.previewResult == nil
        }
        XCTAssertFalse(hosted.model.tookCardVisible)

        // Two fast Returns while live preview is in flight must wait and open Took, never write.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertFalse(hosted.model.tookCardVisible)
        XCTAssertEqual(hosted.writes.count, 0)

        try await waitUntil(timeout: 5) { hosted.model.tookCardVisible }
        XCTAssertEqual(hosted.writes.count, 0)
    }

    func testHostedChoicesBackNavigationAndSingleGuardedClose() async throws {
        let hosted = try makeHostedPanel(
            dryRun: try choicePreview(includeRoute: true),
            write: fixture("capture-req-close-write.json")
        )
        defer { hosted.tearDown() }

        try await previewSettled(hosted, draft: "!sase:ship")
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.tookCardVisible)
        XCTAssertEqual(hosted.writes.count, 0)

        // Accepting Took opens Pull-In without writing.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 18, characters: "1")))
        XCTAssertFalse(hosted.model.tookCardVisible)
        XCTAssertTrue(hosted.model.pullInChoiceVisible)
        XCTAssertEqual(hosted.writes.count, 0)

        // Esc on Pull-In restores Took with its current selection intact.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 53, characters: "")))
        XCTAssertTrue(hosted.model.tookCardVisible)
        XCTAssertEqual(hosted.model.tookCardSelection?.currentOption?.answer, "1")
        XCTAssertEqual(hosted.writes.count, 0)

        // Re-accept Took, pick an explicit successor, confirm into Inbox Route.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.pullInChoiceVisible)
        let key = try XCTUnwrap(hosted.model.pullInChoice?.selectableKeys.first)
        hosted.model.togglePullInOffer(key)
        hosted.model.confirmPullInChoice()
        XCTAssertTrue(hosted.model.inboxRouteChoiceVisible)
        XCTAssertEqual(hosted.writes.count, 0)

        // Back from Inbox Route restores Pull-In, then confirm through to one guarded write.
        hosted.model.backInboxRouteChoice()
        XCTAssertTrue(hosted.model.pullInChoiceVisible)
        hosted.model.confirmPullInChoice()
        XCTAssertTrue(hosted.model.inboxRouteChoiceVisible)
        hosted.model.selectInboxRouteDestination("health.md")
        hosted.model.confirmInboxRouteChoice()
        try await waitUntil { !hosted.model.isSubmitting && !hosted.writes.isEmpty }

        XCTAssertEqual(hosted.writes.count, 1)
        let write = try XCTUnwrap(hosted.writes.first)
        for token in [
            "-T 1",
            "--expect-past-windows 1450-1455",
            "--pull-in \(key)",
            "--inbox-route mac_inbox.md#^route-task=health.md",
            "-- !sase:ship",
        ] {
            XCTAssertTrue(write.contains(token), write)
        }
    }

    func testHostedOldExecutableRunningSessionAndBulkCloseBypassTook() async throws {
        // Older Bob without past_record keeps the plain close path.
        let legacyHosted = try makeHostedPanel(
            dryRun: legacyClosePreview(),
            write: fixture("capture-req-close-write.json")
        )
        defer { legacyHosted.tearDown() }
        try await previewSettled(legacyHosted, draft: "!sase:ship")
        XCTAssertNil(legacyHosted.model.previewTookBinding)
        XCTAssertNil(legacyHosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        try await waitUntil { !legacyHosted.model.isSubmitting && !legacyHosted.writes.isEmpty }
        XCTAssertFalse(legacyHosted.model.tookCardVisible)
        XCTAssertEqual(legacyHosted.writes.count, 1)
        let legacyWrite = try XCTUnwrap(legacyHosted.writes.first)
        XCTAssertFalse(legacyWrite.contains("-T"), legacyWrite)
        XCTAssertFalse(legacyWrite.contains("--expect-past-windows"), legacyWrite)

        // Running session reports eligible: false and bypasses Took.
        let runningHosted = try makeHostedPanel(
            dryRun: fixture("took-offer-running-session.json"),
            write: fixture("capture-req-close-write.json")
        )
        defer { runningHosted.tearDown() }
        try await previewSettled(runningHosted, draft: "!dev:task")
        XCTAssertNil(runningHosted.model.previewTookBinding)
        XCTAssertNil(runningHosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        try await waitUntil { !runningHosted.model.isSubmitting && !runningHosted.writes.isEmpty }
        XCTAssertFalse(runningHosted.model.tookCardVisible)
        XCTAssertEqual(runningHosted.writes.count, 1)
        let runningWrite = try XCTUnwrap(runningHosted.writes.first)
        XCTAssertFalse(runningWrite.contains("-T"), runningWrite)

        // Bulk close (two whole-item completions) never promises or opens Took.
        let bulkHosted = try makeHostedPanel(
            dryRun: try bulkClosePreview(),
            write: fixture("capture-req-close-write.json")
        )
        defer { bulkHosted.tearDown() }
        try await previewSettled(bulkHosted, draft: "!dev:task\n\n!dev:task2")
        XCTAssertNil(bulkHosted.model.previewTookBinding)
        XCTAssertNil(bulkHosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        try await waitUntil { !bulkHosted.model.isSubmitting && !bulkHosted.writes.isEmpty }
        XCTAssertFalse(bulkHosted.model.tookCardVisible)
        XCTAssertEqual(bulkHosted.writes.count, 1)
        let bulkWrite = try XCTUnwrap(bulkHosted.writes.first)
        XCTAssertFalse(bulkWrite.contains("-T"), bulkWrite)
    }

    func testHostedHeldPreviewChangedVaultAndStaleWindowRefresh() async throws {
        // Held preview cannot authorize Took when a new draft is updating.
        do {
            let heldHosted = try makeHostedPanel(
                write: recordedWriteFixture(),
                extra: [
                    "FAKE_BOB_CAPTURE_DRY_RUN_FIRST_FIXTURE": "took-offer-clean.json",
                    "FAKE_BOB_CAPTURE_DRY_RUN_NEXT_FIXTURE": "took-offer-running-session.json",
                    "FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": "0.5",
                ]
            )
            defer { heldHosted.tearDown() }
            try await previewSettled(heldHosted, draft: "!dev:task")
            XCTAssertEqual(heldHosted.model.previewTookBinding?.itemIndex, 0)

            heldHosted.model.plainDraft = "Call bank"
            try await waitUntil(timeout: 5) {
                if case .updating = heldHosted.model.previewState,
                    heldHosted.model.livePreviewInFlightForTests
                {
                    return true
                }
                return false
            }
            XCTAssertNil(heldHosted.model.previewTookBinding)
            XCTAssertFalse(heldHosted.model.beginTook())
            XCTAssertNil(
                heldHosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
            XCTAssertFalse(heldHosted.model.tookCardVisible)
            XCTAssertEqual(heldHosted.writes.count, 0)

            try await waitUntil(timeout: 5) {
                !heldHosted.model.isSubmitting && !heldHosted.writes.isEmpty
            }
            XCTAssertFalse(heldHosted.model.tookCardVisible)
            XCTAssertEqual(heldHosted.writes.count, 1)
            let heldWrite = try XCTUnwrap(heldHosted.writes.first)
            XCTAssertFalse(heldWrite.contains("-T"), heldWrite)
            XCTAssertTrue(heldWrite.contains("Call bank"), heldWrite)
        }

        // Changed vault invalidates an open Took card with zero writes.
        do {
            let vaultHosted = try makeHostedPanel(
                dryRun: fixture("took-offer-clean.json"),
                write: recordedWriteFixture()
            )
            defer { vaultHosted.tearDown() }
            try await previewSettled(vaultHosted, draft: "!dev:task")
            XCTAssertNil(
                vaultHosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
            XCTAssertTrue(vaultHosted.model.tookCardVisible)

            vaultHosted.model.processClient = BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "BOB_DIR": "/tmp/took-changed-vault-\(UUID().uuidString)",
                    "FAKE_BOB_RECORD_PATH": vaultHosted.recordURL.path,
                ]
            )
            XCTAssertFalse(vaultHosted.model.tookCardVisible)
            XCTAssertFalse(vaultHosted.model.editorInputLocked)
            XCTAssertEqual(vaultHosted.writes.count, 0)
        }

        // Stale-window refusal keeps the draft, refreshes, and never auto-retries.
        do {
            let staleResponse =
                #"{"ok":false,"error":"Past windows changed","#
                + #""code":"pomodoro_past_windows_changed"}"#
            let staleHosted = try makeHostedPanel(
                dryRun: fixture("took-offer-clean.json"),
                write: staleResponse,
                writeExit: "1",
                extra: ["FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": "0.4"]
            )
            defer { staleHosted.tearDown() }
            try await previewSettled(staleHosted, draft: "!dev:task")
            XCTAssertNil(
                staleHosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
            XCTAssertNil(
                staleHosted.controller.routeKeyDown(keyEvent(keyCode: 18, characters: "1")))
            try await waitUntil(timeout: 5) {
                staleHosted.model.errorCode == "pomodoro_past_windows_changed"
            }
            XCTAssertEqual(staleHosted.writes.count, 1)
            XCTAssertEqual(staleHosted.model.plainDraft, "!dev:task")
            XCTAssertFalse(staleHosted.model.tookCardVisible)
            try await waitUntil(timeout: 5) {
                captureBlocks(staleHosted.record).filter { $0.contains("--dry-run") }.count >= 2
            }
            XCTAssertEqual(staleHosted.writes.count, 1)
        }
    }

    func testHostedSuccessWithGapNoteOfferKeepsPanelOpen() async throws {
        let hosted = try makeHostedPanel(
            dryRun: fixture("took-offer-clean.json"),
            write: try recordedWriteWithGapNoteOffer(),
            extra: ["FAKE_BOB_LOGS_FIXTURE": "log-recall-gap.json"]
        )
        defer { hosted.tearDown() }

        try await previewSettled(hosted, draft: "!dev:task")
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 18, characters: "1")))
        try await waitUntil { !hosted.model.isSubmitting && hosted.model.gapNoteCardVisible }

        XCTAssertEqual(hosted.writes.count, 1)
        XCTAssertTrue(hosted.model.gapNoteCardVisible)
        XCTAssertEqual(hosted.dismissCount(), 0)

        hosted.model.escapeGapNoteCard()
        XCTAssertFalse(hosted.model.gapNoteCardVisible)
        XCTAssertEqual(hosted.dismissCount(), 1)
    }

    // MARK: - Helpers

    private func makeHostedPanel(
        dryRun: String? = nil,
        write: String? = nil,
        writeExit: String = "0",
        extra: [String: String] = [:]
    ) throws -> HostedPanel {
        let recordURL = temporaryURL()
        var env: [String: String] = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "BOB_DIR": "/tmp/took-hosted-\(UUID().uuidString)",
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_CAPTURE_WRITE_EXIT": writeExit,
        ]
        if let dryRun { env["FAKE_BOB_CAPTURE_DRY_RUN_STDOUT"] = dryRun }
        if let write { env["FAKE_BOB_CAPTURE_WRITE_STDOUT"] = write }
        for (key, value) in extra { env[key] = value }

        let model = CapturePanelModel(
            processClient: BobProcessClient(executablePath: try fakeBobPath(), environment: env),
            debounceNanoseconds: 0
        )
        let controller = CapturePanelController(model: model)
        var dismissals = 0
        model.panelDismisser = { dismissals += 1 }
        let panel = controller.makePanelIfNeeded()
        controller.show()
        _ = try waitForEditor(in: panel)
        return HostedPanel(
            model: model,
            controller: controller,
            panel: panel,
            recordURL: recordURL,
            dismissCount: { dismissals }
        )
    }

    private func waitForEditor(in panel: NSPanel, timeout: TimeInterval = 5) throws -> NSTextView {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            panel.contentView?.layoutSubtreeIfNeeded()
            if let editor = findEditableTextView(in: panel.contentView) {
                return editor
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        return try XCTUnwrap(findEditableTextView(in: panel.contentView))
    }

    private func findEditableTextView(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let textView = view as? NSTextView, textView.isEditable {
            return textView
        }
        for subview in view.subviews {
            if let found = findEditableTextView(in: subview) {
                return found
            }
        }
        return nil
    }

    private func previewSettled(_ hosted: HostedPanel, draft: String) async throws {
        hosted.model.plainDraft = draft
        try await waitUntil(timeout: 5) {
            if case .ready = hosted.model.previewState,
                hosted.model.previewOutputsDraft == draft,
                hosted.model.previewResult != nil,
                !hosted.model.isPreviewing,
                !hosted.model.livePreviewInFlightForTests,
                hosted.model.captureGrammarAllowsSubmit
            {
                return true
            }
            return false
        }
    }

    private func waitForRawField(
        in panel: NSPanel,
        timeout: TimeInterval = 3
    ) throws -> CapturePickerFilterNSTextField {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            panel.contentView?.layoutSubtreeIfNeeded()
            if let field = CapturePanelController.findPickerFilterField(
                in: panel.contentView,
                identifier: tookRawFieldAccessibilityIdentifier,
                firstResponder: panel.firstResponder
            ) {
                return field
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        return try XCTUnwrap(
            CapturePanelController.findPickerFilterField(
                in: panel.contentView,
                identifier: tookRawFieldAccessibilityIdentifier,
                firstResponder: panel.firstResponder
            )
        )
    }

    private func recordedWriteFixture() throws -> String {
        try fixture("took-receipt-recorded.json")
            .replacingOccurrences(of: "\"dry_run\":true", with: "\"dry_run\":false")
    }

    private func skippedWriteFixture() throws -> String {
        try fixture("took-receipt-zero.json")
            .replacingOccurrences(of: "\"dry_run\":true", with: "\"dry_run\":false")
    }

    private func recordedWriteWithGapNoteOffer() throws -> String {
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(recordedWriteFixture().utf8)) as? [String: Any])
        object["gap_note"] = [
            "threshold_minutes": 15,
            "offer": [
                "key": "2026-12-16@1355",
                "date": "2026-12-16",
                "pin": "1355",
                "start": "13:55",
                "end": "14:50",
                "open": false,
                "minutes": 55,
                "fill": "x=~1355",
                "before": ["name": "FIX", "start": "13:45", "end": "13:55", "clock": "worked"],
                "after": ["name": "READ", "start": "14:50", "end": "14:55", "clock": "worked"],
                "display": [
                    "kicker": "GAP · 13:55–14:50 · 55m",
                    "prompt": "What filled it?",
                    "hint": "note it",
                ],
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: object)
        return String(decoding: data, as: UTF8.self)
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

    private func bulkClosePreview() throws -> String {
        let item = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(fixture("took-offer-clean.json").utf8))
                as? [String: Any])
        var second = item
        second["block_id"] = "task2"
        let batch: [String: Any] = [
            "ok": true,
            "dry_run": true,
            "routed": false,
            "route_label": "",
            "relative_target": "dev.md",
            "target": "/tmp/dev.md",
            "text": "",
            "task_line": "",
            "kind": "batch",
            "created": "2026-12-16",
            "placement": "batch",
            "captures": [item, second],
        ]
        let data = try JSONSerialization.data(withJSONObject: batch)
        return String(decoding: data, as: UTF8.self)
    }

    private func legacyClosePreview() -> String {
        """
        {"ok":true,"dry_run":true,"routed":false,"route":null,"route_label":"",\
        "relative_target":"sase.md","target":"/tmp/sase.md","text":"!sase:ship",\
        "task_line":"- [x] #task Ship parser","kind":"task_complete","created":"2026-10-05",\
        "placement":"updated","pull_in":{"supported":true,"offer_count":0,"choice":null,\
        "picked_count":0},"task_complete":{"raw":"!sase:ship","action":"completed",\
        "unblocked":[]}}
        """
    }

    private func keyEvent(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = [],
        characters: String,
        isARepeat: Bool = false
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: isARepeat,
            keyCode: keyCode
        )!
    }

    private func fakeBobPath() throws -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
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

    private func waitUntil(
        timeout: TimeInterval = 3,
        file: StaticString = #filePath,
        line: UInt = #line,
        condition: @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("Timed out waiting for hosted panel state", file: file, line: line)
    }
}

private func captureBlocks(_ record: String) -> [String] {
    record.components(separatedBy: "argv=")
        .dropFirst()
        .filter { $0.hasPrefix("capture ") }
}
