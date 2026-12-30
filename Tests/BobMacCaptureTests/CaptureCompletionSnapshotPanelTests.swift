import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureCompletionSnapshotPanelTests: XCTestCase {
    private func fakeBobPath() -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot =
            source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return packageRoot.appendingPathComponent("Tests/Fixtures/fake-bob").path
    }

    private func recordURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func client(record: URL, additionalEnvironment: [String: String] = [:])
        -> BobProcessClient
    {
        BobProcessClient(
            executablePath: fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": record.path,
            ].merging(additionalEnvironment) { _, value in value }
        )
    }

    private func record(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func seedTaskLinkSnapshot(
        _ model: CapturePanelModel,
        client: BobProcessClient,
        response: CaptureCompletionResponse
    ) {
        let localDay = CaptureTaskTypeMenuPresentation.todayISODate()
        XCTAssertTrue(
            model.completionSnapshotStore.store(
                response,
                for: .taskLink,
                bobIdentity: client.identityToken,
                vaultIdentity: client.vaultDirectoryIdentity,
                localDay: localDay
            )
        )
        model.completionSnapshotStore.finishRefresh(
            bobIdentity: client.identityToken,
            vaultIdentity: client.vaultDirectoryIdentity,
            localDay: localDay
        )
    }

    func testPanelShowRefreshesDirtySnapshotStore() async throws {
        let logURL = recordURL()
        let client = client(record: logURL, additionalEnvironment: ["FAKE_BOB_TASK_LINK_ROWS": "2"])
        let model = CapturePanelModel(processClient: client)

        model.prepareForPresentation()
        await waitUntil {
            !model.completionSnapshotStore.isDirty
                && model.completionSnapshotStore.snapshot(
                    for: .taskLink,
                    bobIdentity: client.identityToken,
                    vaultIdentity: client.vaultDirectoryIdentity,
                    localDay: CaptureTaskTypeMenuPresentation.todayISODate()
                ) != nil
        }

        XCTAssertTrue(record(logURL).contains("argv=capture-complete"))
        XCTAssertFalse(model.completionSnapshotStore.isDirty)
    }

    func testFilteredWatcherEventMarksHiddenSnapshotsDirty() {
        let model = CapturePanelModel()
        let kind = CaptureCompletionSnapshotKind.taskLink
        let response = CaptureCompletionResponse(
            ok: true,
            cursor: 1,
            replacement: CaptureRange(start: 0, end: 1),
            context: kind.context,
            candidates: []
        )
        let localDay = CaptureTaskTypeMenuPresentation.todayISODate()
        XCTAssertTrue(
            model.completionSnapshotStore.store(
                response,
                for: kind,
                bobIdentity: "bob",
                vaultIdentity: "vault",
                localDay: localDay
            )
        )
        model.completionSnapshotStore.finishRefresh(
            bobIdentity: "bob",
            vaultIdentity: "vault",
            localDay: localDay
        )

        model.captureCompletionSnapshotsDidChange(
            VaultChangeBatch(paths: ["/tmp/vault/inbox.md"]),
            vaultRoot: "/tmp/vault"
        )
        XCTAssertTrue(model.completionSnapshotStore.isDirty)

        model.completionSnapshotStore.finishRefresh(
            bobIdentity: "bob",
            vaultIdentity: "vault",
            localDay: localDay
        )
        model.captureCompletionSnapshotsDidChange(
            VaultChangeBatch(paths: ["/tmp/vault/.obsidian/workspace.json"]),
            vaultRoot: "/tmp/vault"
        )
        XCTAssertFalse(model.completionSnapshotStore.isDirty)
    }

    func testSuccessfulSubmitRefreshesCompletionSnapshots() async throws {
        let logURL = recordURL()
        let client = client(record: logURL, additionalEnvironment: ["FAKE_BOB_TASK_LINK_ROWS": "2"])
        let model = CapturePanelModel(processClient: client)
        model.captureCompletionSnapshotsRefreshIfNeeded(force: true)
        await waitUntil {
            !model.completionSnapshotStore.isDirty
                && model.completionSnapshotStore.snapshot(
                    for: .taskLink,
                    bobIdentity: client.identityToken,
                    vaultIdentity: client.vaultDirectoryIdentity,
                    localDay: CaptureTaskTypeMenuPresentation.todayISODate()
                ) != nil
        }
        let before = record(logURL).components(separatedBy: "argv=capture-complete").count - 1

        model.plainDraft = "Call bank @Cash"
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        await waitUntil { !model.isSubmitting && model.lastSuccess != nil }
        await waitUntil(timeout: 8) {
            !model.completionSnapshotStore.isDirty
                && self.record(logURL).components(separatedBy: "argv=capture-complete").count - 1
                    >= before + 5
        }
        XCTAssertTrue(record(logURL).contains("argv=capture --format json"))
    }

    func testTaskLinkRowsMatchBetweenSnapshotAndLiveFetch() async throws {
        let snapshotLog = recordURL()
        let snapshotClient = client(
            record: snapshotLog,
            additionalEnvironment: ["FAKE_BOB_TASK_LINK_ROWS": "8"]
        )
        let snapshotModel = CapturePanelModel(processClient: snapshotClient)
        let response = try await snapshotClient.captureComplete(":", cursor: 1)
        seedTaskLinkSnapshot(snapshotModel, client: snapshotClient, response: response)

        snapshotModel.plainDraft = ":"
        snapshotModel.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { snapshotModel.pickerVisible }
        await snapshotModel.waitForPickerPresentationForTests()

        let liveLog = recordURL()
        let liveClient = client(
            record: liveLog, additionalEnvironment: ["FAKE_BOB_TASK_LINK_ROWS": "8"])
        let liveModel = CapturePanelModel(processClient: liveClient)
        liveModel.plainDraft = ":"
        liveModel.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { liveModel.pickerVisible }
        await liveModel.waitForPickerPresentationForTests()

        XCTAssertEqual(snapshotModel.picker?.candidates, liveModel.picker?.candidates)
        XCTAssertEqual(
            snapshotModel.pickerPresentation?.rowsByID,
            liveModel.pickerPresentation?.rowsByID
        )
        XCTAssertEqual(
            snapshotModel.pickerPresentation?.orderedRowIDs,
            liveModel.pickerPresentation?.orderedRowIDs
        )
    }

    func testEventDuringEmptyInitialRefreshIsNotLost() async throws {
        let logURL = recordURL()
        let client = client(
            record: logURL,
            additionalEnvironment: [
                "FAKE_BOB_TASK_LINK_ROWS": "2",
                "FAKE_BOB_CAPTURE_COMPLETE_DELAY_SECONDS": "0.6",
            ]
        )
        let model = CapturePanelModel(processClient: client)
        model.prepareForPresentation()
        // Empty store: the first refresh is in flight.
        model.captureCompletionSnapshotsRefreshIfNeeded(force: true)
        // A relevant event during the empty first refresh must bump the epoch.
        model.captureCompletionSnapshotsDidChange(
            VaultChangeBatch(paths: ["/tmp/vault/inbox.md"]),
            vaultRoot: "/tmp/vault"
        )
        await waitUntil(timeout: 8) { model.completionSnapshotStore.isDirty == false }
        // The stale first reply must not have certified the dirty mark clean
        // without a follow-up; the follow-up refresh clears it.
        XCTAssertFalse(model.completionSnapshotStore.isDirty)
        XCTAssertNotNil(
            model.completionSnapshotStore.snapshot(
                for: .taskLink,
                bobIdentity: client.identityToken,
                vaultIdentity: client.vaultDirectoryIdentity,
                localDay: CaptureTaskTypeMenuPresentation.todayISODate()
            )
        )
    }

    func testHiddenEventDuringRefreshSurvivesUntilShow() async throws {
        let logURL = recordURL()
        let client = client(
            record: logURL,
            additionalEnvironment: [
                "FAKE_BOB_TASK_LINK_ROWS": "2",
                "FAKE_BOB_CAPTURE_COMPLETE_DELAY_SECONDS": "0.6",
            ]
        )
        let model = CapturePanelModel(processClient: client)
        // Hidden launch refresh, as AppDelegate does with force while hidden.
        model.captureCompletionSnapshotsRefreshIfNeeded(force: true)
        model.captureCompletionSnapshotsDidChange(
            VaultChangeBatch(paths: ["/tmp/vault/inbox.md"]),
            vaultRoot: "/tmp/vault"
        )
        // While hidden no new process is queued; the dirty mark survives.
        XCTAssertTrue(model.completionSnapshotStore.isDirty)
        // Let the stale in-flight hidden reply land: it must not clear the
        // newer dirty mark, so the store stays dirty until show.
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertTrue(model.completionSnapshotStore.isDirty)
        model.prepareForPresentation()
        await waitUntil(timeout: 8) { model.completionSnapshotStore.isDirty == false }
        XCTAssertFalse(model.completionSnapshotStore.isDirty)
    }

    func testVisibleEventsCoalesceDuringRefresh() async throws {
        let logURL = recordURL()
        let client = client(
            record: logURL,
            additionalEnvironment: [
                "FAKE_BOB_TASK_LINK_ROWS": "2",
                "FAKE_BOB_CAPTURE_COMPLETE_DELAY_SECONDS": "0.8",
            ]
        )
        let model = CapturePanelModel(processClient: client)
        model.prepareForPresentation()
        model.captureCompletionSnapshotsRefreshIfNeeded(force: true)
        // Two visible events during one refresh coalesce into one follow-up.
        model.captureCompletionSnapshotsDidChange(
            VaultChangeBatch(paths: ["/tmp/vault/a.md"]),
            vaultRoot: "/tmp/vault"
        )
        // Allow the debounce to arm the watcher before the second event.
        try? await Task.sleep(nanoseconds: 100_000_000)
        model.captureCompletionSnapshotsDidChange(
            VaultChangeBatch(paths: ["/tmp/vault/b.md"]),
            vaultRoot: "/tmp/vault"
        )
        await waitUntil(timeout: 10) { model.completionSnapshotStore.isDirty == false }
        XCTAssertFalse(model.completionSnapshotStore.isDirty)
        let calls = record(logURL).components(separatedBy: "argv=capture-complete").count - 1
        // 5 probes + 1 pomodoroName per refresh; two refreshes (initial + one
        // coalesced follow-up) is the bound, not one per event. Allow the
        // pomodoroName probe to be absent when the task-link pool has no ID row.
        XCTAssertLessThanOrEqual(calls, 12)
        XCTAssertGreaterThanOrEqual(calls, 5)
    }

    func testPartialFailureStaysDirtyWithoutRetryLoop() async throws {
        let logURL = recordURL()
        let client = client(
            record: logURL,
            additionalEnvironment: [
                "FAKE_BOB_EXIT": "42",
                "FAKE_BOB_STDOUT": "",
            ]
        )
        let model = CapturePanelModel(processClient: client)
        model.prepareForPresentation()
        model.captureCompletionSnapshotsRefreshIfNeeded(force: true)
        // A failed refresh must not certify missing pools as fresh.
        try? await Task.sleep(nanoseconds: 800_000_000)
        XCTAssertTrue(model.completionSnapshotStore.isDirty)
        let callsAfterFailure = record(logURL).components(separatedBy: "argv=capture-complete").count - 1
        // No automatic retry without a new invalidation.
        try? await Task.sleep(nanoseconds: 800_000_000)
        let callsLater = record(logURL).components(separatedBy: "argv=capture-complete").count - 1
        XCTAssertEqual(callsLater, callsAfterFailure)
    }

    func testSnapshotProbeYieldsBobConfirmedTaskGoto() async throws {
        // Contract: the Go To probe sends `--goto tasks` with an empty query
        // and must yield Bob-confirmed task_goto. The store rejects any
        // mismatched context, so a stale or version-skewed pool never
        // certifies as fresh.
        let logURL = recordURL()
        let gotoClient = client(record: logURL)
        let gotoResponse = try await gotoClient.captureComplete("", cursor: 0, goto: .tasks)
        XCTAssertEqual(gotoResponse.context, "task_goto")
        var store = CaptureCompletionSnapshotStore()
        XCTAssertTrue(
            store.store(
                gotoResponse,
                for: .taskGoto,
                bobIdentity: gotoClient.identityToken,
                vaultIdentity: gotoClient.vaultDirectoryIdentity,
                localDay: CaptureTaskTypeMenuPresentation.todayISODate()
            )
        )
        // A prose response must never certify a task_goto pool.
        let proseResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 1,
            replacement: CaptureRange(start: 0, end: 1),
            context: nil,
            candidates: []
        )
        XCTAssertFalse(
            store.store(
                proseResponse,
                for: .taskGoto,
                bobIdentity: gotoClient.identityToken,
                vaultIdentity: gotoClient.vaultDirectoryIdentity,
                localDay: CaptureTaskTypeMenuPresentation.todayISODate()
            )
        )
    }

    func testRelationMissCountsHistoryWithoutMergingIt() async throws {
        let logURL = recordURL()
        let client = client(
            record: logURL,
            additionalEnvironment: [
                "FAKE_BOB_OPEN_FIRST_FIXTURE": "capture-complete-open-first-relation-to.json",
                "FAKE_BOB_CLOSED_TASKS_FIXTURE": "capture-complete-closed-history-relation-to.json",
            ]
        )
        let model = CapturePanelModel(processClient: client)
        model.plainDraft = "New task ~"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        XCTAssertEqual(model.picker?.source, .linksTo)
        XCTAssertEqual(
            model.pickerPresentation?.rowsByID.values.filter {
                $0.displayText == "Archived source"
            }.count,
            1
        )
        var calls = record(logURL)
        XCTAssertEqual(calls.components(separatedBy: "argv=capture-complete").count - 1, 1)
        XCTAssertTrue(calls.contains("--open-first"))
        XCTAssertFalse(calls.contains("--closed-tasks"))

        model.updatePickerFilter("Open task")
        await model.waitForPickerPresentationForTests()
        calls = record(logURL)
        XCTAssertEqual(calls.components(separatedBy: "argv=capture-complete").count - 1, 1)
        XCTAssertFalse(calls.contains("--closed-tasks"))

        // The count can read history, but only Command-X may show its rows.
        model.updatePickerFilter("Closed keeper")
        await model.waitForPickerPresentationForTests()
        await waitUntil {
            model.pickerPresentation?.emptyState?.message == "⌘X Show Closed · 1 match"
        }
        calls = record(logURL)
        XCTAssertEqual(calls.components(separatedBy: "argv=capture-complete").count - 1, 2)
        XCTAssertTrue(calls.contains("--closed-tasks"))
        XCTAssertEqual(
            model.picker?.candidates.filter { $0.text == "Open task" }.count,
            1
        )
        XCTAssertTrue(model.pickerPresentation?.emptyState?.offersClosedScopeToggle ?? false)

        model.updatePickerFilter("")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(
            model.pickerPresentation?.rowsByID.values.filter {
                $0.displayText == "Archived source"
            }.count,
            1
        )
        XCTAssertEqual(record(logURL).components(separatedBy: "argv=capture-complete").count - 1, 2)
    }
}
