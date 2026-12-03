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

    func testOpenFirstLoadsClosedHistoryOnlyAfterAnOpenFilterMissAndMergesOnce() async throws {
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

        model.updatePickerFilter("Closed keeper")
        await waitUntil {
            model.picker?.candidates.contains { $0.text == "Closed keeper" } == true
        }
        await model.waitForPickerPresentationForTests()
        calls = record(logURL)
        XCTAssertEqual(calls.components(separatedBy: "argv=capture-complete").count - 1, 2)
        XCTAssertTrue(calls.contains("--closed-tasks"))
        XCTAssertEqual(
            model.picker?.candidates.filter { $0.text == "Open task" }.count,
            1
        )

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
