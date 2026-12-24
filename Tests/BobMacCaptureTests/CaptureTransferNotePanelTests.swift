import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

/// Choosing a record or a section after `>`. Bob owns the rows, the
/// replacement, and what comes next; the panel only follows. Replies come from
/// `Scripts/generate-transfer-preview-fixtures.sh` through fake-bob's
/// `FAKE_BOB_TRANSFER_NOTES` lane.
@MainActor
final class CaptureTransferNotePanelTests: XCTestCase {
    func testAlbumThenRecordFinishesTheAddressWithoutFieldEntry() async throws {
        let recordURL = temporaryURL()
        let model = noteModel(recordURL: recordURL)

        type("@dev+noodle > @", into: model)
        await waitUntil { model.completionResponse?.context == "route" && model.completionVisible }
        let album = try XCTUnwrap(
            model.completionResponse?.candidates.firstIndex { $0.replacement == "question/" })
        model.selectedCompletionIndex = album
        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "@dev+noodle > @question/")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 24)

        await waitUntil {
            model.completionResponse?.context == "record_target" && model.completionVisible
        }
        XCTAssertEqual(model.completionResponse?.candidates.count, 1)
        model.selectedCompletionIndex = 0
        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "@dev+noodle > @question/disk_life")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 33)

        await waitUntil { model.latestParse?.input == "@dev+noodle > @question/disk_life" }
        await settle()
        XCTAssertNil(model.completionResponse)
        XCTAssertNil(model.picker)
        XCTAssertNil(model.recordPresentation)
        let log = recordLog(recordURL)
        XCTAssertFalse(log.contains("--next-missing-field"), log)
        XCTAssertFalse(log.contains("--record-field"), log)
        XCTAssertFalse(log.contains("--cursor 33"), log)
    }

    func testRecordMenuFollowsTypingAndClosesOnTheFullName() async throws {
        let recordURL = temporaryURL()
        let model = noteModel(recordURL: recordURL)

        type("@dev+noodle > @question/dis", into: model)
        await waitUntil {
            model.completionResponse?.context == "record_target" && model.completionVisible
        }

        type("@dev+noodle > @question/disk_life", into: model)
        await waitUntil { self.recordLog(recordURL).contains("--cursor 33") }
        await waitUntil { !model.completionVisible }
        await settle()
        XCTAssertFalse(model.completionVisible)
    }

    func testBareRouteAndFinishedBulletNeverAskForAMenu() async throws {
        for draft in ["@dev+noodle > @q", "@dev+noodle > @lab+cloning"] {
            let recordURL = temporaryURL()
            let model = noteModel(recordURL: recordURL)
            type(draft, into: model)
            await waitUntil { model.latestParse?.input == draft }
            await settle()
            XCTAssertFalse(recordLog(recordURL).contains("argv=capture-complete"), draft)
            XCTAssertNil(model.picker, draft)
            XCTAssertFalse(model.completionVisible, draft)
        }
    }

    func testNearMissSectionShowsBobsHintAsWritten() async throws {
        let model = noteModel(recordURL: temporaryURL(), dryRunDelay: "3")
        type("@dev+noodle > @lab#id", into: model)
        await waitUntil { model.completionResponse?.context == "section" }
        await waitUntil { model.statusText.hasPrefix("no section `id` in lab.md") }
        XCTAssertTrue(model.completionVisible)
    }

    func testNewSectionLeavesNoMenuBetweenReturnAndTheCapture() async throws {
        let recordURL = temporaryURL()
        let model = noteModel(recordURL: recordURL)
        type("@dev+noodle > @work#new-place", into: model)
        await waitUntil { self.recordLog(recordURL).contains("argv=capture-complete") }
        await settle()
        XCTAssertFalse(model.completionVisible)
    }

    // MARK: - Helpers

    private func noteModel(
        recordURL: URL, dryRunDelay: String? = nil
    ) -> CapturePanelModel {
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_TRANSFER_NOTES": "1",
            "FAKE_BOB_RECORD_PATH": recordURL.path,
        ]
        environment["FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS"] = dryRunDelay
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/fake-bob")
                .path,
            environment: environment
        )
        return model
    }

    private func type(_ draft: String, into model: CapturePanelModel) {
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
    }

    /// Long enough for a request the panel should not have made to show up.
    private func settle() async {
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    private func recordLog(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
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
}
