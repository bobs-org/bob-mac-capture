import CaptureCore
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
        let preview = model.preview.objectWillChange.sink { previewPublished += 1 }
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
        let preview = model.preview.objectWillChange.sink { previewPublished += 1 }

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
