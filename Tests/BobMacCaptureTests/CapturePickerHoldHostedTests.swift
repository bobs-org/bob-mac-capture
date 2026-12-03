import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Held picker rows: last-good presentation stays mounted while a large
/// filter/index is pending, the delayed cue never flashes on a fast answer,
/// and held rows cannot be accepted.
@MainActor
final class CapturePickerHoldHostedTests: XCTestCase {
    func testLargeFilterHoldsRowsAndRejectsStaleAccept() async {
        let worker = CapturePresentationWorker()
        let barrier = RepeatablePreparationBarrier()
        let model = CapturePanelModel(
            pickerUpdatingCueNanoseconds: 40_000_000,
            presentationWorker: worker
        )
        model.plainDraft = "+"
        let candidates = Self.manyCandidates(81)
        let firstID = candidates[0].replacement
        presentTaskLink(model, candidates: candidates, query: "")
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.pickerPresentationAuthorizesActions)
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs.first, firstID)

        await worker.setTestPreparationHook { await barrier.hold() }
        model.updatePickerFilter("zzz-no-match")
        XCTAssertEqual(model.picker?.filterText, "zzz-no-match")
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs.first, firstID)
        XCTAssertFalse(model.pickerPresentationAuthorizesActions)
        XCTAssertFalse(model.pickerUpdatingCueVisible)
        XCTAssertEqual(model.pickerHoldStateForTesting, .holding)

        let draftBefore = model.plainDraft
        model.acceptPickerRow(id: firstID, submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, draftBefore)
        model.selectPickerRow(id: firstID)
        XCTAssertEqual(model.picker?.selectedRowID, firstID)

        guard await barrier.waitUntilEntered() else {
            await barrier.release()
            XCTFail("filter preparation did not reach its barrier")
            return
        }
        await waitUntil { model.pickerUpdatingCueVisible }
        XCTAssertEqual(model.pickerHoldStateForTesting, .cueVisible)
        model.acceptPickerRow(id: firstID, submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, draftBefore)

        await barrier.release()
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.pickerPresentationAuthorizesActions)
        XCTAssertFalse(model.pickerUpdatingCueVisible)
        XCTAssertEqual(model.picker?.filterText, "zzz-no-match")
        XCTAssertFalse(model.pickerPresentation?.orderedRowIDs.contains(firstID) ?? true)
    }

    func testFastLargeFilterNeverShowsCue() async {
        let worker = CapturePresentationWorker()
        let model = CapturePanelModel(
            pickerUpdatingCueNanoseconds: 40_000_000,
            presentationWorker: worker
        )
        model.plainDraft = "+"
        presentTaskLink(model, candidates: Self.manyCandidates(81), query: "")
        await model.waitForPickerPresentationForTests()

        model.updatePickerFilter("Task 2")
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.pickerPresentationAuthorizesActions)
        XCTAssertFalse(model.pickerUpdatingCueVisible)
        XCTAssertEqual(model.pickerHoldStateForTesting, .idle)
    }

    func testTypingBeforeFirstSettleKeepsOpenIntent() async {
        let worker = CapturePresentationWorker()
        let barrier = RepeatablePreparationBarrier()
        await worker.setTestPreparationHook { await barrier.hold() }
        let model = CapturePanelModel(presentationWorker: worker)
        model.plainDraft = "+"
        let candidates = Self.manyCandidates(81)
        presentTaskLink(
            model,
            candidates: candidates,
            query: "",
            opensWithoutSelection: true,
            preservingBudget: 7
        )
        guard await barrier.waitUntilEntered() else {
            await barrier.release()
            XCTFail("first picker preparation did not reach its barrier")
            return
        }
        XCTAssertNil(model.pickerPresentation)
        XCTAssertEqual(model.picker?.visibleRowBudget, 7)

        model.updatePickerFilter("Task 1")
        await barrier.release()
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.filterText, "Task 1")
        XCTAssertTrue(model.pickerPresentationAuthorizesActions)
        XCTAssertEqual(model.picker?.visibleRowBudget, 7)
        XCTAssertNil(model.picker?.selectedRowID)
        XCTAssertEqual(model.completion.pickerAuthorizedFilter, "Task 1")
    }

    func testLatestFilterWinsAndReplacedWaiterIsNil() async {
        let worker = CapturePresentationWorker()
        let barrier = RepeatablePreparationBarrier()
        await worker.setTestPreparationHook { await barrier.hold() }
        let candidates = Self.manyCandidates(81)
        let request = CapturePickerIndexRequest.taskLink(candidates)
        let first = Task {
            await worker.preparePicker(request: request, filter: "Task 1")
        }
        guard await barrier.waitUntilEntered() else {
            await barrier.release()
            _ = await first.value
            XCTFail("completion preparation did not reach its barrier")
            return
        }
        let replaced = Task {
            await worker.preparePicker(request: request, filter: "obsolete")
        }
        let latest = Task {
            await worker.preparePicker(request: request, filter: "Task 2")
        }
        await barrier.release()
        _ = await first.value
        let replacedValue = await replaced.value
        let latestValue = await latest.value
        XCTAssertNil(replacedValue)
        XCTAssertNotNil(latestValue)
    }

    func testUnrelatedSourceClearsHeldRows() async {
        let worker = CapturePresentationWorker()
        let barrier = RepeatablePreparationBarrier()
        let model = CapturePanelModel(presentationWorker: worker)
        model.plainDraft = "+"
        let oldCandidates = [
            CaptureCompletionCandidate(
                replacement: "old-row",
                route: "sase",
                title: "Old picker result",
                taskRef: "1:old00001",
                text: "Old picker result"
            )
        ]
        presentTaskLink(model, candidates: oldCandidates, query: "")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs, ["sase|1:old00001"])

        await worker.setTestPreparationHook { await barrier.hold() }
        let newCandidates = [
            CaptureCompletionCandidate(
                replacement: "new-row",
                route: "sase",
                title: "New picker result",
                taskRef: "1:new00001",
                text: "New picker result"
            )
        ]
        let newRequest = CapturePickerIndexRequest.activeTask(newCandidates)
        model.presentPicker(
            source: .activeTask,
            index: newRequest.makeIndex(),
            candidates: newCandidates,
            warnings: [],
            draft: "+",
            range: CaptureRange(start: 0, end: 1),
            restoreCursor: 1,
            query: "",
            snapshotIsPartial: false
        )
        XCTAssertNil(model.pickerPresentation)
        XCTAssertFalse(model.pickerPresentationAuthorizesActions)
        await barrier.release()
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs, ["new-row"])
        XCTAssertEqual(model.picker?.source, .activeTask)
    }

    func testCaretChangeRejectsFinishedPreparation() async {
        let worker = CapturePresentationWorker()
        let barrier = RepeatablePreparationBarrier()
        await worker.setTestPreparationHook { await barrier.hold() }
        let model = CapturePanelModel(presentationWorker: worker)
        model.plainDraft = "+"
        presentTaskLink(model, candidates: Self.manyCandidates(3), query: "")
        guard await barrier.waitUntilEntered() else {
            await barrier.release()
            XCTFail("picker preparation did not reach its barrier")
            return
        }
        model.editorSelection = AttributedTextSelection(
            insertionPoint: model.attributedDraft.startIndex
        )
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 0)
        model.editorSelectionDidChange(cursorUTF8Offset: 0)
        await barrier.release()
        guard await workerWaitUntil({ await worker.isIdleForTests }) else {
            XCTFail("caret-changed picker worker did not settle")
            return
        }
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertNil(model.pickerPresentation)
    }

    func testInlineCompletionPreparationRunsOffMain() async {
        let worker = CapturePresentationWorker()
        let observation = CompletionThreadObservation()
        await worker.setTestPreparationHook {
            await observation.record(isMainThread: Thread.isMainThread)
        }
        let response = CaptureCompletionResponse(
            ok: true,
            cursor: 8,
            replacement: CaptureRange(start: 6, end: 8),
            context: "drawer",
            candidates: [CaptureCompletionCandidate(replacement: "Inbox", title: "Inbox")]
        )
        let prepared = await worker.prepareInlineCompletion(
            input: InlineCompletionPreparationInput(
                response: response,
                query: "",
                retainedKey: nil,
                oldScope: nil,
                placeMenuSelectionWasExplicit: false,
                temporarilyHiddenThemeKey: nil,
                today: "2026-12-02"
            )
        )
        XCTAssertNotNil(prepared?.placeMenu)
        let ranOnMain = await observation.wasMainThread
        XCTAssertEqual(ranOnMain, false)
    }

    private func presentTaskLink(
        _ model: CapturePanelModel,
        candidates: [CaptureCompletionCandidate],
        query: String,
        opensWithoutSelection: Bool = false,
        preservingBudget: Int? = nil
    ) {
        let request = CapturePickerIndexRequest.taskLink(candidates)
        model.presentPicker(
            source: .taskLink,
            index: request.makeIndex(),
            candidates: candidates,
            warnings: [],
            draft: "+",
            range: CaptureRange(start: 0, end: 1),
            restoreCursor: 1,
            query: query,
            snapshotIsPartial: false,
            opensWithoutSelection: opensWithoutSelection,
            preservingBudget: preservingBudget
        )
    }

    private static func manyCandidates(_ count: Int) -> [CaptureCompletionCandidate] {
        (1...count).map { index in
            CaptureCompletionCandidate(
                replacement: String(format: "sase|1:task%05d", index),
                route: "sase",
                title: "Task \(index)",
                taskRef: String(format: "1:task%05d", index),
                text: "Task \(index)"
            )
        }
    }

    private func waitUntil(
        timeout: Duration = .seconds(1),
        file: StaticString = #filePath,
        line: UInt = #line,
        _ predicate: @escaping () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if predicate() {
                return
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        if !predicate() {
            XCTFail("condition was not met before timeout", file: file, line: line)
        }
    }

    private func workerWaitUntil(
        timeout: Duration = .seconds(3),
        _ predicate: @escaping @Sendable () async -> Bool
    ) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if await predicate() {
                return true
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return await predicate()
    }
}

private actor RepeatablePreparationBarrier {
    private var entered = false
    private var released = false
    private var waiter: CheckedContinuation<Void, Never>?

    func hold() async {
        entered = true
        guard !released else {
            return
        }
        await withCheckedContinuation { waiter = $0 }
    }

    func waitUntilEntered(timeout: Duration = .seconds(3)) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if entered {
                return true
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return entered
    }

    func release() {
        released = true
        waiter?.resume()
        waiter = nil
    }
}

private actor CompletionThreadObservation {
    private(set) var wasMainThread: Bool?

    func record(isMainThread: Bool) {
        wasMainThread = isMainThread
    }
}
