import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Panel-side tests for the Return-opened File-under parent picker.
/// A queued URL never auto-opens the list; Return opens the card, filter
/// typing never edits the draft, inbox rows stay out, and Esc dismisses
/// without choosing. Trigger (a) uses `FAKE_BOB_CAPTURE_DRY_RUN_STDOUT`;
/// trigger (b) uses fake-bob's `https://example.com/post` queued-default.
@MainActor
final class CaptureFileUnderPanelTests: XCTestCase {
    private let lastUsedKey = "refFileUnderLastUsedParent"

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: lastUsedKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: lastUsedKey)
        super.tearDown()
    }

    func testBareURLDoesNotAutoOpenFileUnder() async throws {
        let model = try fileUnderModel()
        let draft = "https://example.com/post"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        try await waitUntil {
            model.statusText == CaptureRefFileUnder.needsHomeStatus
        }

        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertFalse(model.completionVisible)
        XCTAssertFalse(model.fileUnderActive)
        XCTAssertNil(model.completionResponse)
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertNil(model.errorMessage)
    }

    func testReturnOpensPickerForQueuedDefaultTriggerB() async throws {
        let model = try fileUnderModel()
        model.plainDraft = "https://example.com/post"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        try await waitUntil {
            model.statusText == CaptureRefFileUnder.needsHomeStatus
        }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        XCTAssertTrue(model.refParentPickerVisible)
        XCTAssertTrue(model.editorInputLocked)
        XCTAssertFalse(model.isSubmitting)
        XCTAssertEqual(
            model.refParentPicker?.orderedTargets.map(\.route),
            ["sase", "bob"]
        )
        XCTAssertEqual(model.refParentPicker?.highlightedRoute, "sase")
        XCTAssertFalse(
            model.refParentPicker?.orderedTargets.contains { $0.route == "mac_inbox" } ?? true
        )
    }

    func testReturnOpensPickerForRefParentRequiredTriggerA() async throws {
        let draft = "https://example.com/essay"
        let refusal = parentRequiredRefusal(
            error: "example.com/essay would become a reference, which needs a home",
            items: [
                ParentRequiredItem(
                    url: draft,
                    display: "example.com/essay",
                    insertAt: 25
                )
            ]
        )
        let model = try fileUnderModel(
            extraEnvironment: [
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": refusal,
                "FAKE_BOB_CAPTURE_DRY_RUN_EXIT": "2",
            ]
        )
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        try await waitUntil {
            model.statusText == CaptureRefFileUnder.needsHomeStatus
        }
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.refParentPickerVisible)

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        XCTAssertTrue(model.refParentPickerVisible)
        XCTAssertEqual(model.refParentPicker?.items.first?.insertAt, 25)
        XCTAssertEqual(model.refParentPicker?.highlightedRoute, "sase")
        XCTAssertEqual(model.plainDraft, draft)
    }

    func testSubmitRefusalOpensPickerWithoutPreview() async throws {
        let draft = "https://example.com/essay"
        let refusal = parentRequiredRefusal(
            items: [
                ParentRequiredItem(url: draft, display: "example.com/essay", insertAt: 25)
            ]
        )
        let model = try fileUnderModel(
            extraEnvironment: [
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": refusal,
                "FAKE_BOB_CAPTURE_WRITE_EXIT": "2",
            ]
        )
        model.plainDraft = draft
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        try await waitUntil { model.refParentPickerVisible }

        XCTAssertFalse(model.isSubmitting)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(model.statusText, "example.com/essay")
        XCTAssertEqual(model.refParentPicker?.contextLine, "example.com/essay")
    }

    func testFilterTypingDoesNotChangeDraft() async throws {
        let model = try await openedPicker(draft: "https://example.com/post")
        let before = model.plainDraft
        model.updateRefParentPickerFilter("sa")

        XCTAssertEqual(model.plainDraft, before)
        XCTAssertEqual(model.refParentPicker?.filterText, "sa")
        XCTAssertEqual(model.refParentPicker?.filteredTargets.map(\.route), ["sase"])
        XCTAssertEqual(model.refParentPicker?.highlightedRoute, "sase")
    }

    func testInboxRowsAbsentWithAndWithoutIsInbox() async throws {
        let model = try await openedPicker(
            draft: "https://example.com/post",
            targets: inboxPresenceTargets()
        )
        let routes = model.refParentPicker?.orderedTargets.map(\.route) ?? []
        XCTAssertEqual(routes, ["sase", "bob", "health", "gmail_inbox"])
        XCTAssertFalse(routes.contains("mac_inbox"))
        XCTAssertFalse(routes.contains("gkeep_inbox"))
    }

    func testEscapeThenReturnReopensPickerWithDraftIntact() async throws {
        let draft = "https://example.com/post"
        let model = try await openedPicker(draft: draft)
        model.cancelRefParentPicker()

        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.statusText, CaptureRefFileUnder.needsHomeStatus)

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        XCTAssertTrue(model.refParentPickerVisible)
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(model.refParentPicker?.highlightedRoute, "sase")
    }

    func testConfirmSplicesRouteAndResumesSubmit() async throws {
        let model = try await openedPicker(draft: "https://example.com/post")
        model.confirmRefParentPicker()

        XCTAssertEqual(model.plainDraft, "https://example.com/post @sase")
        XCTAssertFalse(model.refParentPickerVisible)
        try await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }
        XCTAssertEqual(UserDefaults.standard.string(forKey: lastUsedKey), "sase")
        XCTAssertTrue(model.statusText.contains("sase"))
    }

    func testListenDraftSplicesAtEndOnOlderBob() async throws {
        let draft = "https://example.com/post %l"
        let model = try await openedPicker(
            draft: draft,
            extraEnvironment: [
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": queuedWriteSuccess(route: "sase"),
                "FAKE_BOB_CAPTURE_WRITE_EXIT": "0",
            ]
        )
        model.confirmRefParentPicker()

        XCTAssertEqual(model.plainDraft, "https://example.com/post %l @sase")
        XCTAssertFalse(model.refParentPickerVisible)
    }

    func testApplyAllSplicesRemainingOffsetsDescending() async throws {
        let draft = "https://a.com\nhttps://b.com"
        let refusal = parentRequiredRefusal(
            items: [
                ParentRequiredItem(url: "https://a.com", display: "a.com", insertAt: 13),
                ParentRequiredItem(url: "https://b.com", display: "b.com", insertAt: 27),
            ]
        )
        let model = try fileUnderModel(
            extraEnvironment: [
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": refusal,
                "FAKE_BOB_CAPTURE_DRY_RUN_EXIT": "2",
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": queuedWriteSuccess(route: "sase"),
                "FAKE_BOB_CAPTURE_WRITE_EXIT": "0",
            ]
        )
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        try await waitUntil {
            model.statusText == CaptureRefFileUnder.needsHomeStatus
        }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        XCTAssertEqual(model.refParentPicker?.items.count, 2)
        XCTAssertEqual(model.refParentPicker?.contextLine, "a.com · 1 of 2")

        model.confirmRefParentPicker(applyRemaining: true)
        XCTAssertEqual(model.plainDraft, "https://a.com @sase\nhttps://b.com @sase")
        XCTAssertFalse(model.refParentPickerVisible)
    }

    func testNullInsertAtTemplateRowIsUnpickable() async throws {
        let draft = "{{url}}"
        let message = "template rows need an explicit parent in the template"
        let refusal = parentRequiredRefusal(
            error: message,
            items: [
                ParentRequiredItem(
                    url: "https://example.com/templated",
                    display: "example.com/templated",
                    insertAt: nil
                )
            ]
        )
        let model = try fileUnderModel(
            extraEnvironment: [
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": refusal,
                "FAKE_BOB_CAPTURE_DRY_RUN_EXIT": "2",
            ]
        )
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        try await waitUntil {
            model.statusText == CaptureRefFileUnder.needsHomeStatus
        }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        XCTAssertTrue(model.refParentPicker?.currentIsTemplate == true)
        XCTAssertEqual(model.refParentPicker?.contextLine, message)
        model.confirmRefParentPicker()
        XCTAssertTrue(model.refParentPickerVisible)
        XCTAssertEqual(model.plainDraft, draft)
    }

    func testReturnBeforeAnalysisWaitsThenOpensPicker() async throws {
        let model = try fileUnderModel()
        let draft = "https://example.com/post"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        model.submit(openAfterCapture: false)

        XCTAssertFalse(model.refParentPickerVisible)
        try await waitUntil { model.refParentPickerVisible }
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertFalse(model.isSubmitting)
    }

    func testFileUnderNeverOpensForLibraryHits() async throws {
        let model = try fileUnderModel()
        let draft = "https://example.com/captured"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        try await waitUntil { model.previewResult != nil }

        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertFalse(model.completionVisible)
        XCTAssertEqual(model.statusText, "Already in your library: Captured Post")

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }
        XCTAssertFalse(model.refParentPickerVisible)
    }

    func testExplicitRouteDraftNeverOpensFileUnder() async throws {
        let model = try fileUnderModel()
        let draft = "https://example.com/post @sase"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        try await waitUntil { model.previewResult != nil }

        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertEqual(model.statusText, "Would queue example.com/post → sase")

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }
        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertEqual(model.plainDraft, "")
    }

    func testStaleInboxLastUsedIsIgnoredOnFirstRun() async throws {
        UserDefaults.standard.set("mac_inbox", forKey: lastUsedKey)
        let model = try await openedPicker(draft: "https://example.com/post")
        XCTAssertEqual(model.refParentPicker?.highlightedRoute, "sase")
        XCTAssertEqual(
            model.refParentPicker?.orderedTargets.map(\.route),
            ["sase", "bob"]
        )
    }

    func testRememberRefParentSkipsInboxOnQueuedDefaultWrite() async throws {
        let model = try fileUnderModel()
        model.plainDraft = "https://example.com/post"
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting && model.plainDraft.isEmpty }

        XCTAssertNil(UserDefaults.standard.string(forKey: lastUsedKey))
        XCTAssertFalse(model.refParentPickerVisible)
    }

    func testFirstEligibleTargetLeadsWithoutLastUsed() async throws {
        let model = try await openedPicker(draft: "https://example.com/post")
        XCTAssertEqual(model.refParentPicker?.highlightedRoute, "sase")
        XCTAssertEqual(model.refParentPicker?.orderedTargets.first?.route, "sase")
    }

    func testHeldRefParentRefusalOpensPickerWithoutPrematureWrite() async throws {
        let draft = "https://example.com/essay"
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let refusal = parentRequiredRefusal(
            error: "example.com/essay would become a reference, which needs a home",
            items: [
                ParentRequiredItem(url: draft, display: "example.com/essay", insertAt: 25)
            ]
        )
        let model = try fileUnderModel(
            extraEnvironment: [
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": refusal,
                "FAKE_BOB_CAPTURE_DRY_RUN_EXIT": "2",
                "FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": "2",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        model.installCompatibleCaptureGrammarForTests()
        try await waitUntil(timeout: 5) {
            let record = (try? String(contentsOf: recordURL)) ?? ""
            return record.contains(
                "argv=capture --dry-run --no-clip --format json -- \(draft)"
            )
        }
        // Return while the delayed dry run is held: no premature write, no draft loss.
        model.submit(openAfterCapture: false)
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertFalse(model.plainDraft.isEmpty)
        try await waitUntil(timeout: 10) { model.refParentPickerVisible }
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertFalse(model.isSubmitting)
        XCTAssertEqual(model.refParentPicker?.items.first?.insertAt, 25)
    }

    func testHeldQueuedDefaultOpensPickerWithoutPrematureWrite() async throws {
        let draft = "https://example.com/post"
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = try fileUnderModel(
            extraEnvironment: [
                "FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": "2",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        model.installCompatibleCaptureGrammarForTests()
        try await waitUntil(timeout: 5) {
            let record = (try? String(contentsOf: recordURL)) ?? ""
            return record.contains(
                "argv=capture --dry-run --no-clip --format json -- \(draft)"
            )
        }
        model.submit(openAfterCapture: false)
        XCTAssertEqual(model.plainDraft, draft)
        try await waitUntil(timeout: 10) { model.refParentPickerVisible }
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertFalse(model.isSubmitting)
    }

    func testEditingDraftAfterPendingOfferPreventsStaleReopen() async throws {
        let draft = "https://example.com/post"
        let model = try await openedPicker(draft: draft)
        model.cancelRefParentPicker()
        XCTAssertEqual(model.statusText, CaptureRefFileUnder.needsHomeStatus)
        // Edit to a routed draft: the new analysis needs no parent, so the
        // same-draft offer must retire and Return must submit, not reopen.
        let routed = "https://example.com/post @sase"
        model.plainDraft = routed
        model.editorTextDidChange(cursorUTF8Offset: routed.utf8.count)
        try await waitUntil { model.previewResult != nil }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }
        XCTAssertFalse(model.refParentPickerVisible)
    }

    // MARK: - Helpers

    private struct ParentRequiredItem {
        var url: String
        var display: String
        var insertAt: Int?
    }

    private func openedPicker(
        draft: String,
        extraEnvironment: [String: String] = [:],
        targets: [CaptureTarget]? = nil
    ) async throws -> CapturePanelModel {
        let model = try fileUnderModel(
            extraEnvironment: extraEnvironment, targets: targets)
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        try await waitUntil {
            model.statusText == CaptureRefFileUnder.needsHomeStatus
        }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        XCTAssertTrue(model.refParentPickerVisible)
        return model
    }

    private func fileUnderModel(
        extraEnvironment: [String: String] = [:],
        targets: [CaptureTarget]? = nil
    ) throws -> CapturePanelModel {
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
        ]
        for (key, value) in extraEnvironment {
            environment[key] = value
        }
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: environment
            ),
            debounceNanoseconds: 0
        )
        installTargetCache(on: model, targets: targets ?? defaultTargets())
        return model
    }

    private func defaultTargets() -> [CaptureTarget] {
        [
            CaptureTarget(
                route: "mac_inbox",
                name: "mac_inbox",
                label: "mac_inbox.md",
                kind: "inbox",
                isDefault: true,
                relativePath: "mac_inbox.md"
            ),
            CaptureTarget(
                route: "sase",
                name: "sase",
                label: "sase.md",
                kind: "project",
                status: "wip",
                relativePath: "sase.md"
            ),
            CaptureTarget(
                route: "bob",
                name: "bob",
                label: "bob.md",
                kind: "project",
                relativePath: "bob.md"
            ),
        ]
    }

    private func inboxPresenceTargets() -> [CaptureTarget] {
        defaultTargets() + [
            CaptureTarget(
                route: "gkeep_inbox",
                name: "gkeep_inbox",
                label: "gkeep_inbox.md",
                kind: "area",
                relativePath: "gkeep_inbox.md",
                isInbox: true
            ),
            CaptureTarget(
                route: "health",
                name: "health",
                label: "health.md",
                kind: "area",
                relativePath: "health.md",
                isInbox: false
            ),
            CaptureTarget(
                route: "gmail_inbox",
                name: "gmail_inbox",
                label: "gmail_inbox.md",
                kind: "area",
                relativePath: "gmail_inbox.md"
            ),
        ]
    }

    private func installTargetCache(
        on model: CapturePanelModel,
        targets: [CaptureTarget]
    ) {
        model.updateTargetCacheSnapshot(
            CaptureTargetsSnapshot(
                targets: CaptureTargetsResponse(ok: true, targets: targets),
                refreshedAt: Date(),
                stale: false,
                errorDescription: nil
            )
        )
    }

    private func parentRequiredRefusal(
        error: String = "needs a home",
        items: [ParentRequiredItem]
    ) -> String {
        let encoded = items.enumerated().map { index, item in
            let insert = item.insertAt.map(String.init) ?? "null"
            return "{"
                + "\"item\":\(index + 1),"
                + "\"url\":\"\(item.url)\","
                + "\"display\":\"\(item.display)\","
                + "\"verdict\":\"not_found\","
                + "\"line\":\(index + 1),"
                + "\"insert_at\":\(insert)"
                + "}"
        }.joined(separator: ",")
        return "{"
            + "\"ok\":false,"
            + "\"error\":\"\(error)\","
            + "\"code\":\"ref_parent_required\","
            + "\"ref_parent_required\":{\"items\":[\(encoded)]}"
            + "}"
    }

    private func queuedWriteSuccess(route: String) -> String {
        "{"
            + "\"ok\":true,\"dry_run\":false,\"routed\":false,\"route\":null,"
            + "\"route_label\":\"\",\"relative_target\":\"\",\"target\":\"\","
            + "\"text\":\"https://example.com/post\",\"task_line\":\"\","
            + "\"kind\":\"ref\",\"created\":\"2026-10-07\",\"scheduled\":null,"
            + "\"placement\":\"queued\",\"ref\":{"
            + "\"url\":\"https://example.com/post\","
            + "\"cleaned_url\":\"https://example.com/post\","
            + "\"dedupe_key\":\"https://example.com/post\","
            + "\"display\":\"example.com/post\",\"route_hint\":\"article\","
            + "\"library\":{\"verdict\":\"not_found\"},"
            + "\"parent\":{\"route\":\"\(route)\",\"label\":\"\(route).md\","
            + "\"kind\":\"project\",\"source\":\"explicit\"}"
            + "}}"
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return source
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @escaping @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("Condition not met before timeout", file: file, line: line)
    }
}
