@testable import CaptureCore
import Combine
import Foundation
import XCTest

@testable import BobMacCapture

@MainActor
final class CapturePanelPublishTests: XCTestCase {
    func testIdenticalTargetSnapshotDoesNotPublish() {
        let model = CapturePanelModel()
        let snapshot = CaptureTargetsSnapshot(
            targets: CaptureTargetsResponse(
                ok: true,
                targets: [
                    CaptureTarget(
                        route: "today",
                        name: "today",
                        label: "today.md",
                        kind: "daily",
                        relativePath: "daily/today.md"
                    )
                ]
            ),
            refreshedAt: Date(timeIntervalSince1970: 1),
            stale: false,
            errorDescription: nil
        )
        model.updateTargetCacheSnapshot(snapshot)

        var published = 0
        let cancellable = model.objectWillChange.sink { published += 1 }
        model.updateTargetCacheSnapshot(
            CaptureTargetsSnapshot(
                targets: snapshot.targets,
                refreshedAt: Date(timeIntervalSince1970: 2),
                stale: false,
                errorDescription: nil
            )
        )
        XCTAssertEqual(published, 0)
        XCTAssertEqual(model.targetCacheSnapshot.refreshedAt, snapshot.refreshedAt)
        XCTAssertNotNil(cancellable)
    }

    func testIdenticalTemplateRefreshDoesNotPublishModel() async throws {
        let shelf = SavedTemplateShelf(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            )
        )
        shelf.refresh(reason: .launch)
        await waitUntil { shelf.availability == .available }

        let model = CapturePanelModel(savedTemplateShelf: shelf)
        var published = 0
        let cancellable = model.objectWillChange.sink { published += 1 }
        let firstRefresh = shelf.lastRefreshedAt
        shelf.refresh(reason: .submit)
        await waitUntil { shelf.lastRefreshedAt != firstRefresh }
        try? await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(published, 0)
        XCTAssertNotNil(cancellable)
    }

    func testIdenticalAgendaRefreshDoesNotPublishModel() async throws {
        let store = CaptureAgendaStore(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            vaultRootPath: "/vault",
            today: { "2026-08-28" },
            defaultCenter: NotificationCenter()
        )
        let model = CapturePanelModel()
        model.agendaStore = store
        store.refresh(reason: .show)
        await waitUntil { store.status == .ready }

        var published = 0
        let cancellable = model.objectWillChange.sink { published += 1 }
        let firstRefresh = store.lastRefreshedAt
        store.refresh(reason: .show)
        await waitUntil { store.lastRefreshedAt != firstRefresh }
        try? await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(published, 0)
        XCTAssertNotNil(cancellable)
    }

    func testHighlightPublishesEditorWithoutParentBroadcast() {
        let model = CapturePanelModel()
        let draft = "buy milk"
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: draft,
            mode: "task",
            spans: [CaptureSpan(start: 0, end: draft.utf8.count, kind: "task_text")]
        )
        model.plainDraft = draft
        var parentPublished = 0
        var editorPublished = 0
        let parent = model.objectWillChange.sink { parentPublished += 1 }
        let editor = model.editor.objectWillChange.sink { editorPublished += 1 }

        model.applyEditorHighlightingForTests(parse: parse, draft: draft, cursorUTF8: 0)

        XCTAssertEqual(parentPublished, 0)
        XCTAssertGreaterThan(editorPublished, 0)
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertNotNil(parent)
        XCTAssertNotNil(editor)
    }

    func testUnchangedParseDoesNotPublishParent() {
        let model = CapturePanelModel()
        let draft = "buy milk"
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: draft,
            mode: "task",
            spans: [CaptureSpan(start: 0, end: draft.utf8.count, kind: "task_text")]
        )
        model.plainDraft = draft
        model.applyParseForTests(parse, draft: draft)

        var parentPublished = 0
        var editorPublished = 0
        let parent = model.objectWillChange.sink { parentPublished += 1 }
        let editor = model.editor.objectWillChange.sink { editorPublished += 1 }

        model.applyParseForTests(parse, draft: draft)

        XCTAssertEqual(parentPublished, 0)
        XCTAssertGreaterThan(editorPublished, 0)
        XCTAssertEqual(model.latestParse, parse)
        XCTAssertNotNil(parent)
        XCTAssertNotNil(editor)
    }

    func testPreviewUpdatesStayInPreviewOwnerExceptForShellVisibility() {
        let model = CapturePanelModel()

        var parentPublished = 0
        var previewPublished = 0
        var editorPublished = 0
        let parent = model.objectWillChange.sink { parentPublished += 1 }
        let preview = model.previewPresentation.objectWillChange.sink { previewPublished += 1 }
        let editor = model.editor.objectWillChange.sink { editorPublished += 1 }

        model.previewState = .loading
        XCTAssertEqual(parentPublished, 1)
        parentPublished = 0
        previewPublished = 0

        model.previewState = .failed("preview refused")
        model.previewOutputsDraft = "current draft"
        model.closePendingText = "Type a task number after ,"
        model.transferRefusalPresentation = nil

        XCTAssertEqual(parentPublished, 0)
        XCTAssertGreaterThan(previewPublished, 0)
        XCTAssertEqual(editorPublished, 0)
        XCTAssertTrue(model.previewHasContent)
        XCTAssertEqual(model.previewOutputsDraft, "current draft")
        XCTAssertEqual(model.closePendingText, "Type a task number after ,")
        XCTAssertNotNil(parent)
        XCTAssertNotNil(preview)
        XCTAssertNotNil(editor)
    }

    func testCompletionSelectionAndPickerFilterStayInCompletionOwner() {
        let model = CapturePanelModel()

        var parentPublished = 0
        var completionPublished = 0
        var editorPublished = 0
        var previewPublished = 0
        let parent = model.objectWillChange.sink { parentPublished += 1 }
        let completion = model.completion.objectWillChange.sink { completionPublished += 1 }
        let editor = model.editor.objectWillChange.sink { editorPublished += 1 }
        let preview = model.previewPresentation.objectWillChange.sink { previewPublished += 1 }

        // Establish a visible inline menu and an open picker. Shell
        // projections publish while visibility changes.
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 8,
            replacement: CaptureRange(start: 6, end: 8),
            context: "route",
            candidates: [CaptureCompletionCandidate(replacement: "cash", route: "cash")]
        )
        model.picker = CapturePickerState(
            source: .activeTask,
            draftSnapshot: "buy milk",
            replacementRange: CaptureRange(start: 0, end: 8),
            restoreCursor: 8,
            candidates: [CaptureCompletionCandidate(replacement: "milk")],
            warnings: [],
            filterText: "",
            selectedRowID: "milk",
            visibleRowBudget: 4,
            snapshotIsPartial: false
        )
        XCTAssertTrue(model.completionShellVisible)
        XCTAssertTrue(model.pickerShellVisible)
        XCTAssertEqual(model.completionContextForShell, "route")
        XCTAssertEqual(model.completionCountForShell, 1)
        parentPublished = 0
        completionPublished = 0
        editorPublished = 0
        previewPublished = 0

        // Hot traffic: completion selection, picker filter text, and
        // presentation refreshes. None of these change shell visibility.
        model.selectedCompletionIndex = 0
        model.selectedCompletionIndex = nil
        if var picker = model.picker {
            picker.filterText = "mi"
            model.picker = picker
        }
        model.pickerPresentation = CapturePickerPresentation(
            mode: .grouped,
            sections: [],
            orderedRowIDs: [],
            rowsByID: [:],
            totalCount: 0,
            matchCount: 0,
            countText: "0 tasks",
            emptyState: nil,
            visibleRowBudget: 4
        )

        XCTAssertEqual(parentPublished, 0)
        XCTAssertGreaterThan(completionPublished, 0)
        XCTAssertEqual(editorPublished, 0)
        XCTAssertEqual(previewPublished, 0)
        XCTAssertEqual(model.picker?.filterText, "mi")
        XCTAssertTrue(model.pickerShellVisible)
        XCTAssertNotNil(parent)
        XCTAssertNotNil(completion)
        XCTAssertNotNil(editor)
        XCTAssertNotNil(preview)
    }

    func testEveryPickerSourceKeepsSynchronousPresentationParity() async {
        let marker = CaptureRange(start: 0, end: 1)
        let candidate = CaptureCompletionCandidate(
            replacement: "sase|1:abc12345",
            route: "sase",
            status: "open",
            title: "Fix capture worker",
            taskRef: "1:abc12345",
            text: "Fix capture worker",
            group: "next",
            notePath: "sase.md"
        )
        let candidates = [candidate]
        let noteGoto = CaptureCompletionNoteGoto(vaultRoot: "/vault", listed: 1)
        let parentContext = ParentTaskPickerContext(
            scope: .vault,
            scopeToken: "+",
            markerRange: marker,
            triggerRemovalRange: marker
        )
        let moveContext = ProjectTaskMovePickerContext(
            scopeToken: "^",
            markerRange: marker,
            triggerRemovalRange: marker
        )
        let requests: [CapturePickerIndexRequest] = [
            .activeTask(candidates),
            .taskLink(candidates),
            .taskGoto(
                candidates,
                includesClosedTasks: false,
                omittedClosedTasks: nil,
                otherScopeCandidates: nil
            ),
            .noteGoto(candidates, noteGoto: noteGoto, recentNotePaths: []),
            .dependency(candidates),
            .blockedTask(candidates),
            .linksTo(
                candidates,
                includesClosedTasks: false,
                omittedClosedTasks: nil,
                otherScopeCandidates: nil
            ),
            .linkedFrom(
                candidates,
                includesClosedTasks: false,
                omittedClosedTasks: nil,
                otherScopeCandidates: nil
            ),
            .taskComplete(candidates),
            .wikilinkTask(
                candidates,
                includesClosedTasks: false,
                omittedClosedTasks: nil,
                otherScopeCandidates: nil
            ),
            .wikilinkTask(
                candidates,
                includesClosedTasks: true,
                omittedClosedTasks: nil,
                otherScopeCandidates: nil
            ),
            .blockID(
                field: nil,
                candidates: candidates,
                route: "sase.md",
                scope: .note,
                markerLine: 1
            ),
            .parentTask(candidates, context: parentContext),
            .projectTaskMove(candidates, context: moveContext),
        ]
        let worker = CapturePresentationWorker()

        for request in requests {
            let expectedIndex = request.makeIndex()
            let expected = expectedIndex.presentation(filter: "fix")
            let actual = await worker.preparePicker(request: request, filter: "fix")

            XCTAssertEqual(actual?.index.count, expectedIndex.count)
            XCTAssertEqual(actual?.presentation, expected)
        }

        let parse = await worker.prepareParse(
            input: CaptureParsePresentationInput(
                needs: ["task_complete"],
                itemNeeds: [["active_task"]],
                hasTransferSource: false,
                scopes: []
            )
        )
        XCTAssertEqual(parse?.pickerNeed, .activeTask)
    }

    func testPreparationRunsOffMainAndMainActorRemainsAvailable() async {
        let worker = CapturePresentationWorker()
        let observation = WorkerThreadObservation()
        await worker.setTestPreparationHook {
            await observation.record(isMainThread: Thread.isMainThread)
        }
        let candidate = CaptureCompletionCandidate(
            replacement: "sase|1:abc12345",
            route: "sase",
            title: "Fix capture worker",
            taskRef: "1:abc12345",
            text: "Fix capture worker"
        )
        let request = CapturePickerIndexRequest.taskLink([candidate])
        let preparation = Task {
            await worker.preparePicker(request: request, filter: "fix")
        }

        // This synchronous MainActor work runs while the worker owns the job.
        let model = CapturePanelModel(presentationWorker: worker)
        model.statusText = "Main actor is responsive"
        XCTAssertEqual(model.statusText, "Main actor is responsive")

        let result = await preparation.value
        XCTAssertNotNil(result)
        let ranOnMain = await observation.wasMainThread
        XCTAssertEqual(ranOnMain, false)
    }

    func testNewPickerRequestReplacesThePendingRequest() async {
        let worker = CapturePresentationWorker()
        let barrier = PickerPreparationBarrier()
        await worker.setTestPreparationHook { await barrier.holdFirstPreparation() }
        let candidate = CaptureCompletionCandidate(
            replacement: "sase|1:abc12345",
            route: "sase",
            title: "Fix capture worker",
            taskRef: "1:abc12345",
            text: "Fix capture worker"
        )
        let request = CapturePickerIndexRequest.taskLink([candidate])
        let first = Task {
            await worker.preparePicker(request: request, filter: "")
        }

        guard await barrier.waitUntilEntered() else {
            await barrier.release()
            _ = await first.value
            XCTFail("picker preparation did not reach its barrier")
            return
        }

        let replaced = Task {
            await worker.preparePicker(request: request, filter: "obsolete")
        }
        guard await workerWaitUntil({ await worker.pendingLanesForTests.contains(.picker) }) else {
            await barrier.release()
            _ = await first.value
            _ = await replaced.value
            XCTFail("picker request did not enter the pending slot")
            return
        }
        let latest = Task {
            await worker.preparePicker(request: request, filter: "fix")
        }
        guard await workerWaitUntil({ await worker.submittedCountForTests == 3 }) else {
            await barrier.release()
            _ = await first.value
            _ = await replaced.value
            _ = await latest.value
            XCTFail("latest picker request did not replace the pending slot")
            return
        }

        // Releasing the active job lets the current request and only the
        // newest pending request settle. The replaced waiter must be nil.
        await barrier.release()
        _ = await first.value
        let replacedResult = await replaced.value
        let latestResult = await latest.value
        XCTAssertNil(replacedResult)
        XCTAssertNotNil(latestResult)
        guard await workerWaitUntil({ await worker.isIdleForTests }) else {
            XCTFail("picker worker did not drain its bounded queue")
            return
        }
    }

    func testStaleDraftRejectsFinishedPickerPreparation() async {
        let worker = CapturePresentationWorker()
        let barrier = PickerPreparationBarrier()
        await worker.setTestPreparationHook { await barrier.holdFirstPreparation() }
        let model = CapturePanelModel(presentationWorker: worker)
        model.plainDraft = "+"
        let candidate = CaptureCompletionCandidate(
            replacement: "sase|1:abc12345",
            route: "sase",
            title: "Fix capture worker",
            taskRef: "1:abc12345",
            text: "Fix capture worker"
        )
        let request = CapturePickerIndexRequest.taskLink([candidate])
        model.presentPicker(
            source: .taskLink,
            index: request.makeIndex(),
            candidates: [candidate],
            warnings: [],
            draft: "+",
            range: CaptureRange(start: 0, end: 1),
            restoreCursor: 1,
            query: "",
            snapshotIsPartial: false
        )
        guard await barrier.waitUntilEntered() else {
            await barrier.release()
            XCTFail("picker preparation did not reach its barrier")
            return
        }
        model.plainDraft = "changed"
        await barrier.release()
        guard await workerWaitUntil({ await worker.isIdleForTests }) else {
            XCTFail("stale picker worker did not settle")
            return
        }
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertNil(model.pickerPresentation)
    }

    func testClosedAndReopenedPickerAcceptsOnlyTheNewPreparation() async {
        let worker = CapturePresentationWorker()
        let barrier = PickerPreparationBarrier()
        await worker.setTestPreparationHook { await barrier.holdFirstPreparation() }
        let model = CapturePanelModel(presentationWorker: worker)
        model.plainDraft = "+"
        let oldCandidate = CaptureCompletionCandidate(
            replacement: "old",
            route: "sase",
            title: "Old picker result",
            taskRef: "1:old00001",
            text: "Old picker result"
        )
        let newCandidate = CaptureCompletionCandidate(
            replacement: "new",
            route: "sase",
            title: "New picker result",
            taskRef: "1:new00001",
            text: "New picker result"
        )
        let oldRequest = CapturePickerIndexRequest.taskLink([oldCandidate])
        model.presentPicker(
            source: .taskLink,
            index: oldRequest.makeIndex(),
            candidates: [oldCandidate],
            warnings: [],
            draft: "+",
            range: CaptureRange(start: 0, end: 1),
            restoreCursor: 1,
            query: "",
            snapshotIsPartial: false
        )
        guard await barrier.waitUntilEntered() else {
            await barrier.release()
            XCTFail("picker preparation did not reach its barrier")
            return
        }

        model.picker = nil
        let newRequest = CapturePickerIndexRequest.activeTask([newCandidate])
        model.presentPicker(
            source: .activeTask,
            index: newRequest.makeIndex(),
            candidates: [newCandidate],
            warnings: [],
            draft: "+",
            range: CaptureRange(start: 0, end: 1),
            restoreCursor: 1,
            query: "",
            snapshotIsPartial: false
        )
        await barrier.release()

        guard await workerWaitUntil({ await worker.isIdleForTests }) else {
            XCTFail("reopened picker worker did not settle")
            return
        }
        await waitUntil {
            model.picker?.source == .activeTask
                && model.pickerPresentation?.orderedRowIDs == [newCandidate.replacement]
        }
        XCTAssertEqual(model.picker?.source, .activeTask)
        XCTAssertEqual(model.picker?.selectedRowID, newCandidate.replacement)
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs, [newCandidate.replacement])
    }

    func testBobIdentityChangeRejectsFinishedPickerPreparation() async throws {
        let worker = CapturePresentationWorker()
        let barrier = PickerPreparationBarrier()
        await worker.setTestPreparationHook { await barrier.holdFirstPreparation() }
        let processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        var bobIdentity = "bob-before"
        processClient.identityTokenProvider = { bobIdentity }
        let model = CapturePanelModel(
            processClient: processClient,
            presentationWorker: worker
        )
        model.plainDraft = "+"
        let candidate = CaptureCompletionCandidate(
            replacement: "sase|1:abc12345",
            route: "sase",
            title: "Fix capture worker",
            taskRef: "1:abc12345",
            text: "Fix capture worker"
        )
        let request = CapturePickerIndexRequest.taskLink([candidate])
        model.presentPicker(
            source: .taskLink,
            index: request.makeIndex(),
            candidates: [candidate],
            warnings: [],
            draft: "+",
            range: CaptureRange(start: 0, end: 1),
            restoreCursor: 1,
            query: "",
            snapshotIsPartial: false
        )
        guard await barrier.waitUntilEntered() else {
            await barrier.release()
            XCTFail("picker preparation did not reach its barrier")
            return
        }

        bobIdentity = "bob-after"
        await barrier.release()
        guard await workerWaitUntil({ await worker.isIdleForTests }) else {
            XCTFail("picker worker did not settle after the Bob identity change")
            return
        }
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertNil(model.pickerPresentation)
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

    private func waitUntil(
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot = source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return packageRoot
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }
}

private actor WorkerThreadObservation {
    private(set) var wasMainThread: Bool?

    func record(isMainThread: Bool) {
        wasMainThread = isMainThread
    }
}

private actor PickerPreparationBarrier {
    private var firstEntered = false
    private var released = false
    private var waiter: CheckedContinuation<Void, Never>?

    func holdFirstPreparation() async {
        guard !released, !firstEntered else {
            return
        }
        firstEntered = true
        await withCheckedContinuation { waiter = $0 }
    }

    func waitUntilEntered(timeout: Duration = .seconds(3)) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if firstEntered {
                return true
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return firstEntered
    }

    func release() {
        released = true
        waiter?.resume()
        waiter = nil
    }
}
