import Foundation
import XCTest

@testable import CaptureCore

final class CaptureTookTests: XCTestCase {
    private func fixtureData(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        return try Data(contentsOf: url)
    }

    private func decodeSuccess(_ name: String) throws -> CaptureCommandSuccess {
        let response = try JSONDecoder().decode(
            CaptureCommandResponse.self,
            from: fixtureData(name)
        )
        guard case .success(let success) = response else {
            throw NSError(domain: "CaptureTookTests", code: 1)
        }
        return success
    }

    private func decodeJSON(_ text: String) throws -> CaptureCommandSuccess {
        let response = try JSONDecoder().decode(
            CaptureCommandResponse.self,
            from: Data(text.utf8)
        )
        guard case .success(let success) = response else {
            throw NSError(domain: "CaptureTookTests", code: 2)
        }
        return success
    }

    private func baseSuccess(
        kind: String = "task_complete",
        action: String? = "completed",
        pastRecord: CapturePastRecord? = nil,
        pomodoroPast: PomodoroPastSummary? = nil,
        captures: [CaptureCommandSuccess] = [],
        took: CaptureTookReceipt? = nil
    ) -> CaptureCommandSuccess {
        CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: false,
            route: "dev",
            routeLabel: "dev.md",
            relativeTarget: "dev.md",
            target: "/tmp/dev.md",
            text: "!dev:task",
            taskLine: "- [x] #task Read Claude reset support request ^task",
            kind: kind,
            created: "2026-12-16",
            placement: "updated",
            pomodoroPast: pomodoroPast,
            taskComplete: action.map {
                CaptureTaskComplete(action: $0, text: "Read Claude reset support request")
            },
            captures: captures,
            pastRecord: pastRecord,
            took: took
        )
    }

    private func usableOffer() -> CapturePastRecord {
        CapturePastRecord(
            supported: true,
            eligible: true,
            defaultChoice: CapturePastRecordDefault(slot: 0, n: 1, answer: "1"),
            slots: [
                CapturePastRecordSlot(
                    key: "now",
                    kind: "now",
                    label: "ending now",
                    edge: "1453",
                    rounded: 0,
                    options: [
                        CapturePastRecordOption(
                            n: 1,
                            minutes: 5,
                            verdict: "ok",
                            answer: "1",
                            window: "1450-1455",
                            manual: "x=1read"
                        )
                    ]
                )
            ]
        )
    }

    private func pastItem(start: String, end: String) -> CaptureCommandSuccess {
        baseSuccess(
            kind: "pomodoro_past",
            action: nil,
            pomodoroPast: PomodoroPastSummary(
                window: PomodoroPastWindow(start: start, end: end, minutes: 25)
            )
        )
    }

    func testCleanOfferFixtureDecodesAndSelectsTheCompletedItem() throws {
        let success = try decodeSuccess("took-offer-clean.json")
        XCTAssertEqual(success.kind, "task_complete")
        XCTAssertEqual(success.taskComplete?.action, "completed")
        let offer = try XCTUnwrap(success.pastRecord)
        XCTAssertTrue(offer.supported)
        XCTAssertTrue(offer.eligible)
        XCTAssertEqual(offer.defaultChoice?.answer, "1")
        XCTAssertEqual(offer.clock, "on")
        guard case .eligible(let binding) = CaptureTookOffer.availability(in: success) else {
            return XCTFail("clean offer should be eligible")
        }
        XCTAssertEqual(binding.itemIndex, 0)
        XCTAssertEqual(binding.offer.defaultChoice?.n, 1)
        let roundTrip = try JSONDecoder().decode(
            CapturePastRecord.self,
            from: JSONEncoder().encode(offer)
        )
        XCTAssertEqual(roundTrip.supported, offer.supported)
        XCTAssertEqual(roundTrip.eligible, offer.eligible)
        XCTAssertEqual(roundTrip.defaultChoice, offer.defaultChoice)
    }

    func testTaskCompletionPreviewUsesOnlyItsBatchSelectedOffer() throws {
        let success = try decodeSuccess("took-offer-clean.json")
        guard case .eligible(let binding) = CaptureTookOffer.availability(in: success) else {
            return XCTFail("clean offer should be eligible")
        }
        let presentation = try XCTUnwrap(
            CaptureTaskCompletePresentation(
                capture: success, tookBinding: binding, itemIndex: binding.itemIndex))
        XCTAssertEqual(
            presentation.transitionText,
            "[ ] → [x]  Read Claude reset support request"
        )
        XCTAssertNil(presentation.ledgerText)
        XCTAssertEqual(
            presentation.tookSummary?.text,
            "Asks how long it took · READ planned"
        )
        XCTAssertEqual(presentation.tookSummary?.ribbonInput?.window, "1450-1455")
        XCTAssertEqual(presentation.tookSummary?.ribbonInput?.before?.name, "FIX")
        XCTAssertTrue(presentation.statusText.contains("Asks how long it took · READ planned"))
        XCTAssertTrue(
            presentation.previewAccessibilitySummary.contains("Read Claude reset support request"))
        XCTAssertTrue(presentation.previewAccessibilitySummary.contains("5 minutes"))
        XCTAssertFalse(presentation.previewAccessibilitySummary.contains("Moves its Task Link"))

        let unrelatedItem = try XCTUnwrap(
            CaptureTaskCompletePresentation(
                capture: success, tookBinding: binding, itemIndex: binding.itemIndex + 1))
        XCTAssertNil(unrelatedItem.tookSummary)
        XCTAssertNotNil(unrelatedItem.ledgerText)
    }

    func testTaskCompletionUsesActualTookReceiptAfterCapture() throws {
        let recorded = try decodeSuccess("took-receipt-recorded.json")
        let recordedBinding = CaptureTookOfferBinding(
            itemIndex: 0, offer: try XCTUnwrap(recorded.pastRecord))
        let recordedPresentation = try XCTUnwrap(
            CaptureTaskCompletePresentation(
                capture: recorded, tookBinding: recordedBinding, itemIndex: 0))
        XCTAssertEqual(
            recordedPresentation.transitionText,
            "[ ] → [x]  Read Claude reset support request"
        )
        XCTAssertNil(recordedPresentation.ledgerText)
        XCTAssertEqual(
            recordedPresentation.tookSummary?.text,
            "Recorded Worked · 5m · 14:50 to 14:55"
        )
        XCTAssertTrue(
            recordedPresentation.statusText.contains("Recorded Worked · 5m · 14:50 to 14:55"))
        XCTAssertEqual(recordedPresentation.tookSummary?.ribbonInput?.window, "1450-1455")

        let skipped = try decodeSuccess("took-receipt-zero.json")
        let skippedPresentation = try XCTUnwrap(CaptureTaskCompletePresentation(capture: skipped))
        XCTAssertNil(skippedPresentation.ledgerText)
        XCTAssertEqual(skippedPresentation.tookSummary?.text, "No Pomodoro recorded")
        XCTAssertTrue(skippedPresentation.statusText.contains("No Pomodoro recorded"))
        XCTAssertNil(skippedPresentation.tookSummary?.ribbonInput)
    }

    func testMultipleClosesPromiseNoTookAndRetainLedgerText() throws {
        let first = try decodeSuccess("took-offer-clean.json")
        let batch = CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: false,
            route: nil,
            routeLabel: "",
            relativeTarget: first.relativeTarget,
            target: first.target,
            text: "",
            taskLine: "",
            kind: "batch",
            created: first.created,
            placement: "batch",
            captures: [first, first]
        )
        XCTAssertEqual(CaptureTookOffer.availability(in: batch), .none)
        for (index, item) in batch.normalizedCaptures.enumerated() {
            let presentation = try XCTUnwrap(
                CaptureTaskCompletePresentation(capture: item, tookBinding: nil, itemIndex: index))
            XCTAssertNil(presentation.tookSummary)
            XCTAssertNotNil(presentation.ledgerText)
        }
    }

    func testOffClockFixtureKeepsClockOptionalHueAndNeighbours() throws {
        let success = try decodeSuccess("took-offer-off-clock.json")
        let offer = try XCTUnwrap(success.pastRecord)
        XCTAssertEqual(offer.clock, "off")
        _ = offer.hue
        _ = offer.ribbon?.before
        _ = offer.source?.name
        guard case .eligible = CaptureTookOffer.availability(in: success) else {
            return XCTFail("off-clock offer should stay eligible")
        }
    }

    func testAnnotatedGapFixtureKeepsTheGapNote() throws {
        let success = try decodeSuccess("took-offer-annotated-gap.json")
        let offer = try XCTUnwrap(success.pastRecord)
        let annotated = try XCTUnwrap(offer.slots?.first { $0.gap?.note != nil })
        XCTAssertFalse(annotated.gap?.note?.isEmpty ?? true)
        guard case .eligible = CaptureTookOffer.availability(in: success) else {
            return XCTFail("annotated gap offer should stay eligible")
        }
    }

    func testTrimFixtureKeepsTrimCostOnTheOption() throws {
        let success = try decodeSuccess("took-offer-trim.json")
        let offer = try XCTUnwrap(success.pastRecord)
        let trimmed = offer.slots?.flatMap(\.options).first { $0.verdict == "trim" }
        XCTAssertEqual(trimmed?.verdict, "trim")
        XCTAssertFalse(trimmed?.trim?.name.isEmpty ?? true)
        XCTAssertGreaterThan(trimmed?.trim?.minutes ?? 0, 0)
        XCTAssertNotNil(trimmed?.answer)
        XCTAssertNotNil(trimmed?.window)
    }

    func testRefusalFixtureOmitsAnswerAndWindow() throws {
        let success = try decodeSuccess("took-offer-refusal.json")
        let offer = try XCTUnwrap(success.pastRecord)
        let refused = try XCTUnwrap(
            offer.slots?.flatMap(\.options).first { $0.verdict == "refuse" })
        XCTAssertNil(refused.answer)
        XCTAssertNil(refused.window)
        XCTAssertNil(refused.manual)
        _ = refused.code
        _ = refused.message
    }

    func testRunningSessionLeavesTheNormalPath() throws {
        let success = try decodeSuccess("took-offer-running-session.json")
        let offer = try XCTUnwrap(success.pastRecord)
        XCTAssertTrue(offer.supported)
        XCTAssertFalse(offer.eligible)
        XCTAssertEqual(offer.reason, "running_session")
        XCTAssertNil(offer.slots)
        XCTAssertEqual(CaptureTookOffer.availability(in: success), .none)
    }

    func testMixedBatchSelectsTheSingleCompletedItem() throws {
        let success = try decodeSuccess("took-offer-mixed-batch.json")
        XCTAssertGreaterThan(success.normalizedCaptures.count, 1)
        let completed = success.normalizedCaptures.filter {
            $0.taskComplete?.action == "completed"
        }
        XCTAssertEqual(completed.count, 1)
        guard case .eligible(let binding) = CaptureTookOffer.availability(in: success) else {
            return XCTFail("mixed batch should select the completed close")
        }
        XCTAssertEqual(
            success.normalizedCaptures[binding.itemIndex].taskComplete?.action,
            "completed"
        )
    }

    func testRecordedReceiptFixtureDecodesWindowAndOmitsNothingRequired() throws {
        let success = try decodeSuccess("took-receipt-recorded.json")
        let took = try XCTUnwrap(success.took)
        XCTAssertEqual(took.answer, "1")
        XCTAssertEqual(took.outcome, "recorded")
        XCTAssertEqual(took.row?.window, "1450-1455")
        XCTAssertEqual(took.row?.minutes, 5)
        XCTAssertEqual(took.row?.clock, "on")
        let roundTrip = try JSONDecoder().decode(
            CaptureTookReceipt.self,
            from: JSONEncoder().encode(took)
        )
        XCTAssertEqual(roundTrip.row?.window, took.row?.window)
    }

    func testZeroReceiptOmitsTheRow() throws {
        let success = try decodeSuccess("took-receipt-zero.json")
        let took = try XCTUnwrap(success.took)
        XCTAssertEqual(took.answer, "0")
        XCTAssertEqual(took.outcome, "skipped")
        XCTAssertEqual(took.disposition, "consumed")
        XCTAssertNil(took.row)
        _ = took.source.name
    }

    func testAbsentOfferLeavesTheNormalPath() {
        let success = baseSuccess(pastRecord: nil)
        XCTAssertEqual(CaptureTookOffer.availability(in: success), .none)
    }

    func testAlreadyDoneLedgerPathIsIgnored() {
        let success = baseSuccess(action: "already_done", pastRecord: usableOffer())
        XCTAssertEqual(CaptureTookOffer.availability(in: success), .none)
    }

    func testNestedRelationCloseIsIgnored() {
        let nested = baseSuccess(pastRecord: usableOffer())
        let wrapper = CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: false,
            route: "dev",
            routeLabel: "dev.md",
            relativeTarget: "dev.md",
            target: "/tmp/dev.md",
            text: "batch",
            taskLine: "- [ ] Task",
            kind: "task",
            created: "2026-12-16",
            placement: "updated",
            relationCompletes: [
                CaptureRelationComplete(
                    taskComplete: nested.taskComplete
                )
            ]
        )
        XCTAssertEqual(CaptureTookOffer.availability(in: wrapper), .none)
    }

    func testTwoCompletedClosesAreNotSelected() {
        let item = baseSuccess(pastRecord: usableOffer())
        let batch = baseSuccess(
            kind: "batch",
            action: "completed",
            pastRecord: usableOffer(),
            captures: [item, item]
        )
        XCTAssertEqual(CaptureTookOffer.availability(in: batch), .none)
    }

    func testUnrelatedItemsAreAllowedBesideOneClose() {
        let past = pastItem(start: "0830", end: "0855")
        let close = baseSuccess(pastRecord: usableOffer())
        let batch = baseSuccess(
            kind: "batch",
            action: nil,
            captures: [past, close]
        )
        guard case .eligible(let binding) = CaptureTookOffer.availability(in: batch) else {
            return XCTFail("unrelated past item should not block Took")
        }
        XCTAssertEqual(binding.itemIndex, 1)
    }

    func testAdvertisedEligiblePayloadWithoutSlotsIsUnusable() throws {
        let success = try decodeJSON(
            """
            {"ok":true,"dry_run":true,"routed":false,"route_label":"","relative_target":"dev.md",\
            "target":"/tmp/dev.md","text":"!dev:task","task_line":"- [x] Task","kind":"task_complete",\
            "created":"2026-12-16","placement":"updated","task_complete":{"action":"completed"},\
            "past_record":{"supported":true,"eligible":true}}
            """
        )
        XCTAssertEqual(
            CaptureTookOffer.availability(in: success),
            .unusable(message: CaptureTookOffer.unusableRefreshMessage)
        )
    }

    func testMalformedEligibleObjectNeverAuthorizesAnUnguardedClose() throws {
        let success = try decodeJSON(
            """
            {"ok":true,"dry_run":true,"routed":false,"route_label":"","relative_target":"dev.md",\
            "target":"/tmp/dev.md","text":"!dev:task","task_line":"- [x] Task","kind":"task_complete",\
            "created":"2026-12-16","placement":"updated","task_complete":{"action":"completed"},\
            "past_record":{"supported":true,"eligible":true,"slots":"bogus"}}
            """
        )
        XCTAssertEqual(
            CaptureTookOffer.availability(in: success),
            .unusable(message: CaptureTookOffer.unusableRefreshMessage)
        )
    }

    func testUnknownVerdictCannotSubmit() {
        let offer = CapturePastRecord(
            supported: true,
            eligible: true,
            defaultChoice: CapturePastRecordDefault(slot: 0, n: 1, answer: "1"),
            slots: [
                CapturePastRecordSlot(
                    key: "now",
                    kind: "now",
                    label: "ending now",
                    edge: "1453",
                    rounded: 0,
                    options: [
                        CapturePastRecordOption(n: 1, minutes: 5, verdict: "maybe", answer: "1")
                    ]
                )
            ]
        )
        XCTAssertFalse(CaptureTookOffer.isUsable(offer))
    }

    func testRawReceiptMustMatchThePreviewedItemAndOpaqueAnswer() throws {
        let receipt = try decodeSuccess("took-receipt-recorded.json")
        let batch = baseSuccess(
            kind: "batch", action: nil,
            captures: [pastItem(start: "0830", end: "0855"), receipt]
        )
        XCTAssertEqual(
            CaptureTookSubmission.acceptRawReceipt(answer: "1", success: batch, itemIndex: 1),
            .accepted(CaptureTookAcceptedAnswer(answer: "1", window: "1450-1455", isRaw: true))
        )
        for (index, token) in [(0, "1"), (1, "2"), (2, "1")] {
            guard
                case .refused = CaptureTookSubmission.acceptRawReceipt(
                    answer: token, success: batch, itemIndex: index)
            else { return XCTFail("Accepted a receipt for a different answer or item") }
        }
        let zero = try decodeSuccess("took-receipt-zero.json")
        XCTAssertEqual(
            CaptureTookSubmission.acceptRawReceipt(answer: "0", success: zero),
            .accepted(
                CaptureTookAcceptedAnswer(answer: "0", window: nil, isSkip: true, isRaw: true))
        )
    }

    func testSubmissionWindowsPreservePositionsAndRejectIncompleteItems() throws {
        let past = pastItem(start: "0830", end: "0855")
        let close = baseSuccess(pastRecord: usableOffer())
        let missing = baseSuccess(kind: "pomodoro_past", action: nil)
        XCTAssertNil(CaptureTookSubmission.pastWindows(in: [missing, close]))
        let windows = try XCTUnwrap(CaptureTookSubmission.pastWindows(in: [past, close]))
        XCTAssertNotEqual(windows, CaptureTookSubmission.pastWindows(in: [close, past]))
        let staged = CaptureTookSubmitContext(
            binding: CaptureTookOfferBinding(itemIndex: 1, offer: usableOffer()),
            draft: "x=fix\n!dev:task", clientIdentity: "bob", proofIdentity: "bob",
            vaultDirectoryIdentity: "/vault", generation: 1, seed: "seed", pastWindows: windows
        )
        XCTAssertFalse(staged.guardWindows().isComplete)
        let answer = CaptureTookAcceptedAnswer(answer: "1", window: "1450-1455")
        XCTAssertEqual(
            staged.accepting(answer).guardWindows().expectPastWindows, "0830-0855,1450-1455")
        let skip = CaptureTookAcceptedAnswer(answer: "0", window: nil, isSkip: true)
        XCTAssertEqual(staged.accepting(skip).guardWindows().expectPastWindows, "0830-0855")
    }

    func testWindowBuilderMixedOrdersZeroAndIncomplete() {
        let past = pastItem(start: "0830", end: "0855")
        let close = baseSuccess(pastRecord: usableOffer())
        let pastThenClose = CaptureTookWindows.expectedPastWindows(
            captures: [past, close],
            tookItemIndex: 1,
            tookWindow: "1450-1455"
        )
        XCTAssertTrue(pastThenClose.isComplete)
        XCTAssertEqual(pastThenClose.expectPastWindows, "0830-0855,1450-1455")

        let closeThenPast = CaptureTookWindows.expectedPastWindows(
            captures: [close, past],
            tookItemIndex: 0,
            tookWindow: "1450-1455"
        )
        XCTAssertTrue(closeThenPast.isComplete)
        XCTAssertEqual(closeThenPast.expectPastWindows, "1450-1455,0830-0855")

        let zero = CaptureTookWindows.expectedPastWindows(
            captures: [past, close],
            tookItemIndex: 1,
            tookWindow: nil
        )
        XCTAssertTrue(zero.isComplete)
        XCTAssertEqual(zero.expectPastWindows, "0830-0855")

        let zeroOnly = CaptureTookWindows.expectedPastWindows(
            captures: [close],
            tookItemIndex: 0,
            tookWindow: nil
        )
        XCTAssertTrue(zeroOnly.isComplete)
        XCTAssertNil(zeroOnly.expectPastWindows)

        let incompletePast = CaptureTookWindows.expectedPastWindows(
            captures: [baseSuccess(kind: "pomodoro_past", action: nil), close],
            tookItemIndex: 1,
            tookWindow: "1450-1455"
        )
        XCTAssertFalse(incompletePast.isComplete)

        let emptyTookWindow = CaptureTookWindows.expectedPastWindows(
            captures: [close],
            tookItemIndex: 0,
            tookWindow: "  "
        )
        XCTAssertFalse(emptyTookWindow.isComplete)

        let outOfRange = CaptureTookWindows.expectedPastWindows(
            captures: [close],
            tookItemIndex: 4,
            tookWindow: "1450-1455"
        )
        XCTAssertFalse(outOfRange.isComplete)
    }

    func testBatchAvailabilityRejectsCompletedPlusAlreadyDoneAndDuplicateInBothOrders() {
        let completed = baseSuccess(pastRecord: usableOffer())
        let alreadyDone = baseSuccess(action: "already_done", pastRecord: nil)
        let unrelated = baseSuccess(kind: "task", action: nil, pastRecord: nil)

        // !dev:task + !dev:done in both orders must not open Took, even when
        // top-level past_record mirrors the completed item.
        let completedThenAlreadyDone = baseSuccess(
            kind: "batch",
            action: nil,
            pastRecord: usableOffer(),
            captures: [completed, alreadyDone]
        )
        XCTAssertEqual(CaptureTookOffer.availability(in: completedThenAlreadyDone), .none)

        let alreadyDoneThenCompleted = baseSuccess(
            kind: "batch",
            action: nil,
            pastRecord: usableOffer(),
            captures: [alreadyDone, completed]
        )
        XCTAssertEqual(CaptureTookOffer.availability(in: alreadyDoneThenCompleted), .none)

        // Duplicate completed tasks (with or without offers) must not open Took.
        let duplicateCloses = baseSuccess(
            kind: "batch",
            action: nil,
            pastRecord: usableOffer(),
            captures: [completed, completed]
        )
        XCTAssertEqual(CaptureTookOffer.availability(in: duplicateCloses), .none)

        // Stray top-level past_record must never leak onto another item in a batch.
        let unrelatedThenBareCompleted = baseSuccess(
            kind: "batch",
            action: nil,
            pastRecord: usableOffer(),
            captures: [unrelated, baseSuccess(pastRecord: nil)]
        )
        XCTAssertEqual(CaptureTookOffer.availability(in: unrelatedThenBareCompleted), .none)
    }

    func testPreviewBlocksSuppressesTookOnlyAndDefersCumulativeWithoutParsingMarkdown() throws {
        // Mixed batch with Took at index 1 suppresses provisional fallback blocks.
        let mixed = try decodeSuccess("took-offer-mixed-batch.json")
        guard case .eligible(let mixedBinding) = CaptureTookOffer.availability(in: mixed) else {
            return XCTFail("Expected eligible binding for took-offer-mixed-batch.json")
        }
        XCTAssertEqual(mixedBinding.itemIndex, 1)
        let mixedResolved = CaptureTookPreviewBlocks.resolve(in: mixed, tookBinding: mixedBinding)
        XCTAssertEqual(mixedResolved.visibleBlocks, [])
        XCTAssertEqual(mixedResolved.deferredBlocks, [])

        // No offer (e.g. multi-close or ordinary capture) leaves all blocks visible.
        XCTAssertEqual(
            CaptureTookPreviewBlocks.resolve(in: mixed, tookBinding: nil),
            CaptureTookPreviewBlocks(visibleBlocks: mixed.pomodoroBlocks, deferredBlocks: [])
        )

        // Single-item dry run hides fallback blocks; committed receipts show everything.
        let readRemoved = CapturePomodoroBlock(
            relativeTarget: "2026/20261216.md",
            line: 9,
            name: "READ",
            status: .queued,
            created: false,
            removed: true,
            roles: ["removed"],
            lines: [CapturePomodoroBlockLine(text: "- [ ] () — READ", depth: 0, change: .removed)]
        )
        let fixRecorded = CapturePomodoroBlock(
            relativeTarget: "2026/20261216.md",
            line: 5,
            name: "FIX",
            timeRange: "1230-1235",
            status: .completed,
            created: true,
            removed: false,
            roles: ["recorded"],
            lines: [
                CapturePomodoroBlockLine(
                    text: "- [x] (**1230-1235** [t:: 5m]) — FIX",
                    depth: 0,
                    change: .added
                )
            ]
        )
        let meetShifted = CapturePomodoroBlock(
            relativeTarget: "2026/20261216.md",
            line: 8,
            name: "MEET",
            timeRange: "1400-1450",
            status: .completed,
            created: false,
            removed: false,
            roles: ["changed"],
            lines: [
                CapturePomodoroBlockLine(
                    text: "- [x] (**1400-1450** [t:: 50m]) — MEET",
                    depth: 0,
                    change: .unchanged
                ),
                CapturePomodoroBlockLine(
                    text: "  - 🍅 ~~[[dev#^task]]~~",
                    depth: 1,
                    change: .added
                ),
            ]
        )
        let closeWithLedger = CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: false,
            routeLabel: "dev.md",
            relativeTarget: "dev.md",
            target: "/tmp/dev.md",
            text: "!dev:task",
            taskLine: "- [x] Task ^task",
            kind: "task_complete",
            created: "2026-12-16",
            placement: "completed",
            taskComplete: CaptureTaskComplete(
                action: "completed",
                text: "Task",
                ledger: TaskCompleteLedger(
                    dayFile: "2026/20261216.md",
                    struck: 1,
                    struckIn: [TaskCompleteLedgerEndpoint(line: 7, name: "READ", status: "queued")],
                    moved: [
                        TaskCompleteLedgerMove(
                            from: TaskCompleteLedgerEndpoint(
                                line: 7, name: "READ", status: "queued"),
                            to: TaskCompleteLedgerEndpoint(
                                line: 7, name: "MEET", status: "completed")
                        )
                    ],
                    removedPlaceholders: [TaskCompleteRemovedPlaceholder(name: "READ")]
                )
            ),
            pastRecord: usableOffer()
        )
        let pastFirst = pastItem(start: "1230", end: "1235")

        // Close first + x= second shifts MEET line from 7 to 8; FIX stays visible
        // while READ (removed) and MEET (changed) stay suppressed.
        let closeThenPastBatch = CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: false,
            routeLabel: "",
            relativeTarget: "dev.md",
            target: "/tmp/dev.md",
            text: "",
            taskLine: "",
            kind: "batch",
            created: "2026-12-16",
            placement: "batch",
            captures: [closeWithLedger, pastFirst],
            pomodoroBlocks: [readRemoved, fixRecorded, meetShifted]
        )
        let closeFirstBinding = CaptureTookOfferBinding(itemIndex: 0, offer: usableOffer())
        XCTAssertEqual(
            CaptureTookPreviewBlocks.resolve(
                in: closeThenPastBatch, tookBinding: closeFirstBinding),
            CaptureTookPreviewBlocks(visibleBlocks: [fixRecorded], deferredBlocks: [])
        )

        // Reverse order (x= first, close second) keeps FIX visible and suppresses
        // READ + MEET too.
        let pastThenCloseBatch = CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: false,
            routeLabel: "",
            relativeTarget: "dev.md",
            target: "/tmp/dev.md",
            text: "",
            taskLine: "",
            kind: "batch",
            created: "2026-12-16",
            placement: "batch",
            captures: [pastFirst, closeWithLedger],
            pomodoroBlocks: [fixRecorded, readRemoved, meetShifted]
        )
        let closeSecondBinding = CaptureTookOfferBinding(itemIndex: 1, offer: usableOffer())
        XCTAssertEqual(
            CaptureTookPreviewBlocks.resolve(
                in: pastThenCloseBatch, tookBinding: closeSecondBinding),
            CaptureTookPreviewBlocks(visibleBlocks: [fixRecorded], deferredBlocks: [])
        )

        // Shared cumulative block (e.g. Follow up @dev:newtask#READ + !dev:task)
        // defers READ with Pending Took wording while still hiding MEET.
        let sharedRead = CapturePomodoroBlock(
            relativeTarget: "2026/20261216.md",
            line: 10,
            name: "READ",
            status: .queued,
            created: false,
            removed: false,
            roles: ["linked", "changed"],
            lines: [
                CapturePomodoroBlockLine(text: "- [ ] () — READ", depth: 0, change: .unchanged),
                CapturePomodoroBlockLine(text: "  - ~~[[dev#^task]]~~", depth: 1, change: .removed),
                CapturePomodoroBlockLine(text: "  - [[dev#^newtask]]", depth: 1, change: .added),
            ]
        )
        let cumulativeCloseLedger = CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: false,
            routeLabel: "dev.md",
            relativeTarget: "dev.md",
            target: "/tmp/dev.md",
            text: "!dev:task",
            taskLine: "- [x] Task ^task",
            kind: "task_complete",
            created: "2026-12-16",
            placement: "completed",
            taskComplete: CaptureTaskComplete(
                action: "completed",
                text: "Task",
                ledger: TaskCompleteLedger(
                    dayFile: "2026/20261216.md",
                    struck: 1,
                    struckIn: [TaskCompleteLedgerEndpoint(line: 9, name: "READ", status: "queued")],
                    moved: [
                        TaskCompleteLedgerMove(
                            from: TaskCompleteLedgerEndpoint(
                                line: 9, name: "READ", status: "queued"),
                            to: TaskCompleteLedgerEndpoint(
                                line: 7, name: "MEET", status: "completed")
                        )
                    ],
                    removedPlaceholders: []
                )
            ),
            pastRecord: usableOffer()
        )
        let cumulativeBatch = CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: false,
            routeLabel: "",
            relativeTarget: "dev.md",
            target: "/tmp/dev.md",
            text: "",
            taskLine: "",
            kind: "batch",
            created: "2026-12-16",
            placement: "batch",
            captures: [baseSuccess(kind: "pomodoro_task", action: nil), cumulativeCloseLedger],
            pomodoroBlocks: [sharedRead, meetShifted]
        )
        let cumulativeResolved = CaptureTookPreviewBlocks.resolve(
            in: cumulativeBatch,
            tookBinding: closeSecondBinding
        )
        XCTAssertEqual(cumulativeResolved.visibleBlocks, [])
        XCTAssertEqual(cumulativeResolved.deferredBlocks, [sharedRead])

        let deferredPresentation = CaptureTookDeferredBlockPresentation(block: sharedRead)
        XCTAssertEqual(deferredPresentation.captionText, "Queued · line 10")
        XCTAssertEqual(deferredPresentation.badgeText, "Pending Took")
        XCTAssertEqual(deferredPresentation.headlineText, "READ")
        XCTAssertTrue(deferredPresentation.accessibilitySummary.contains("Pending Took"))
        XCTAssertFalse(deferredPresentation.accessibilitySummary.contains("[[dev#^task]]"))

        // Committed receipts always render every Pomodoro block regardless of binding.
        let committedReceipt = CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: false,
            routeLabel: "",
            relativeTarget: "dev.md",
            target: "/tmp/dev.md",
            text: "",
            taskLine: "",
            kind: "batch",
            created: "2026-12-16",
            placement: "batch",
            captures: [pastFirst, closeWithLedger],
            pomodoroBlocks: [fixRecorded, readRemoved, meetShifted]
        )
        XCTAssertEqual(
            CaptureTookPreviewBlocks.resolve(in: committedReceipt, tookBinding: closeSecondBinding),
            CaptureTookPreviewBlocks(
                visibleBlocks: [fixRecorded, readRemoved, meetShifted],
                deferredBlocks: []
            )
        )
    }
}
