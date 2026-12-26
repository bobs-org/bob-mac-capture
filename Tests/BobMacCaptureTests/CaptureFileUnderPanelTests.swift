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

    // MARK: - A pasted URL list, answered by recorded Bob replies

    func testAParentPerLinkFilesTheListInOneWrite() async throws {
        let recordURL = temporaryRecordURL()
        let model = try await openedListPicker(recordURL: recordURL)
        XCTAssertEqual(model.refParentPicker?.items.map(\.insertAt), [39, 61])
        XCTAssertEqual(model.refParentPicker?.contextLine, "example.com/1 · 1 of 2")
        XCTAssertEqual(
            model.refParentPicker?.orderedTargets.map(\.route), ["books", "sase"])

        model.selectRefParentRoute("sase")
        model.confirmRefParentPicker()
        let first = "\(Self.listTask)https://example.com/1 @sase\nhttps://example.com/2"
        XCTAssertEqual(model.plainDraft, first)
        XCTAssertFalse(model.refParentPickerVisible)

        // Bob reads the edited draft and moves the offset that is left.
        try await waitUntil { model.refParentPickerVisible }
        XCTAssertEqual(model.plainDraft, first)
        XCTAssertEqual(model.refParentPicker?.items.map(\.insertAt), [67])
        XCTAssertEqual(model.refParentPicker?.contextLine, "example.com/2")
        XCTAssertEqual(writeCount(recordURL), 0)

        model.updateRefParentPickerFilter("boo")
        model.confirmRefParentPicker()
        let done = "\(first) @books"
        XCTAssertEqual(model.plainDraft, done)
        try await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }

        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertEqual(model.lastSuccessResults.map(\.kind), ["task", "ref", "ref"])
        XCTAssertEqual(model.lastSuccessResults.first?.text, "Buy smørrebrød")
        XCTAssertEqual(
            model.lastSuccessResults.map { $0.ref?.parent?.route }, [nil, "sase", "books"])
        XCTAssertEqual(writeCount(recordURL), 1)
        let record = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertTrue(record.contains("-- \(done)\nHOME="))
    }

    func testOneParentForEveryLinkFilesTheListInOneWrite() async throws {
        let recordURL = temporaryRecordURL()
        let model = try await openedListPicker(recordURL: recordURL)
        model.selectRefParentRoute("sase")
        model.confirmRefParentPicker(applyRemaining: true)
        XCTAssertEqual(
            model.plainDraft,
            "\(Self.listTask)https://example.com/1 @sase\nhttps://example.com/2 @sase")
        try await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }

        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertEqual(
            model.lastSuccessResults.map { $0.ref?.parent?.route }, [nil, "sase", "sase"])
        XCTAssertEqual(writeCount(recordURL), 1)
    }

    // MARK: - Offers that stop applying

    func testANewPreviewOfTheSameTextRetiresTheOffer() async throws {
        // A library hit, then a refusal about something else.
        for next in ["ref-in-library.json", "task-complete-refusal.json"] {
            let recordURL = temporaryRecordURL()
            let model = try fileUnderModel(extraEnvironment: [
                "FAKE_BOB_REF_PARENT": "1",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ])
            let draft = "https://example.com/captured"
            model.plainDraft = draft
            model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
            try await waitUntil {
                model.statusText == CaptureRefFileUnder.needsHomeStatus && !model.isPreviewing
            }

            try next.write(
                toFile: "\(recordURL.path).ref-parent-next", atomically: true, encoding: .utf8)
            model.preview()
            try await waitUntil { !model.isPreviewing }
            XCTAssertNotEqual(model.statusText, CaptureRefFileUnder.needsHomeStatus, next)
            XCTAssertEqual(model.plainDraft, draft, next)

            model.installCompatibleCaptureGrammarForTests()
            model.submit(openAfterCapture: false)
            XCTAssertFalse(model.refParentPickerVisible, next)
            try await waitUntil { !model.isSubmitting }
            XCTAssertFalse(model.refParentPickerVisible, next)
        }
    }

    func testAnotherVaultClosesTheCardAndDropsTheOffer() async throws {
        let draft = "https://example.com/post"
        let model = try await openedPicker(draft: draft)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin", "BOB_DIR": "/tmp/bob-other"]
        )

        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertFalse(model.editorInputLocked)
        model.confirmRefParentPicker()
        XCTAssertEqual(model.plainDraft, draft)
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        XCTAssertFalse(model.refParentPickerVisible)
    }

    // MARK: - Offsets and bytes

    func testOffsetsForOtherBytesAreNeverSpliced() async throws {
        // macOS hands Bob `e` and U+0301 for this `é`, so Bob's offsets run one
        // byte long.
        let composed = "Caf\u{E9}\n\nhttps://example.com/1"
        let message = "example.com/1 needs a home — add `@<area-or-project>`"
        let refusal = parentRequiredRefusal(
            error: message,
            items: [
                ParentRequiredItem(
                    url: "https://example.com/1", display: "example.com/1", insertAt: 29)
            ])
        let model = try await openedPicker(
            draft: composed,
            extraEnvironment: [
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": refusal,
                "FAKE_BOB_CAPTURE_DRY_RUN_EXIT": "2",
            ])
        XCTAssertEqual(model.refParentPicker?.items.map(\.insertAt), [nil])
        XCTAssertEqual(model.refParentPicker?.contextLine, message)

        model.confirmRefParentPicker()
        model.confirmRefParentPicker(applyRemaining: true)
        XCTAssertTrue(model.refParentPickerVisible)
        XCTAssertEqual(model.statusText, message)
        XCTAssertTrue(model.plainDraft.utf8.elementsEqual(composed.utf8))
    }

    func testAnOfferNeverMovesToCanonicallyEqualText() async throws {
        let decomposed = "Cafe\u{301}\n\nhttps://example.com/1"
        let composed = "Caf\u{E9}\n\nhttps://example.com/1"
        XCTAssertEqual(decomposed, composed)
        let refusal = parentRequiredRefusal(items: [
            ParentRequiredItem(
                url: "https://example.com/1", display: "example.com/1", insertAt: 29)
        ])
        let model = try await openedPicker(
            draft: decomposed,
            extraEnvironment: [
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": refusal,
                "FAKE_BOB_CAPTURE_DRY_RUN_EXIT": "2",
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": refusal,
                "FAKE_BOB_CAPTURE_WRITE_EXIT": "2",
            ])
        XCTAssertEqual(model.refParentPicker?.items.map(\.insertAt), [29])

        // The card opened over other bytes: the draft stays as it is.
        model.plainDraft = composed
        XCTAssertTrue(model.plainDraft.utf8.elementsEqual(composed.utf8))
        model.confirmRefParentPicker()
        XCTAssertFalse(model.refParentPickerVisible)
        XCTAssertTrue(model.plainDraft.utf8.elementsEqual(composed.utf8))

        // The old offer is not reused either: Bob is asked about this text.
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        XCTAssertFalse(model.refParentPickerVisible)
        try await waitUntil { model.refParentPickerVisible }
        XCTAssertEqual(model.refParentPicker?.items.map(\.insertAt), [nil])
        XCTAssertTrue(model.plainDraft.utf8.elementsEqual(composed.utf8))
    }

    // MARK: - Route menus beside a link

    func testWarmRoutesHideInboxesOnlyForAnEmptyQueryBesideALink() async throws {
        // An older Bob omits `is_inbox`, so only the `inbox` kind is known.
        let cases = [
            (try recordedTargets(), ["books", "sase"]),
            (
                try recordedTargets(reportingInboxes: false),
                ["books", "gkeep_inbox", "inbox", "sase"]
            ),
        ]
        for (targets, emptyQueryRoutes) in cases {
            let recordURL = temporaryRecordURL()
            let model = try fileUnderModel(
                extraEnvironment: [
                    "FAKE_BOB_REF_PARENT": "1",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ],
                targets: targets)
            model.plainDraft = "https://example.com/1 @sase"
            model.editorTextDidChange(cursorUTF8Offset: 23)
            try await waitUntil { model.completionResponse?.context == "route" }
            XCTAssertEqual(
                model.completionResponse?.candidates.compactMap(\.route), emptyQueryRoutes)

            let typed = "https://example.com/1 @gk"
            model.plainDraft = typed
            model.editorTextDidChange(cursorUTF8Offset: typed.utf8.count)
            try await waitUntil {
                model.completionResponse?.candidates.compactMap(\.route) == ["gkeep_inbox"]
            }
            let record = try String(contentsOf: recordURL, encoding: .utf8)
            XCTAssertFalse(record.contains("argv=capture-complete"))
        }
    }

    func testAnUnfinishedRouteBesideTextIsLeftToBob() async throws {
        let cases = [
            ("https://example.com/1 @", ["books", "sase"]),
            ("https://example.com/1 %l @", ["books", "sase"]),
            ("Buy milk @", ["mac_inbox", "books", "gkeep_inbox", "inbox", "sase"]),
        ]
        for (draft, routes) in cases {
            let recordURL = temporaryRecordURL()
            let model = try fileUnderModel(
                extraEnvironment: [
                    "FAKE_BOB_REF_PARENT": "1",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ],
                targets: try recordedTargets())
            model.plainDraft = draft
            model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
            try await waitUntil { model.completionResponse?.context == "route" }
            XCTAssertEqual(
                model.completionResponse?.candidates.compactMap(\.route), routes, draft)
            let record = try String(contentsOf: recordURL, encoding: .utf8)
            XCTAssertTrue(record.contains("argv=capture-complete"), draft)
        }
    }

    // MARK: - The remembered parent

    func testOnlyAProvenParentReplacesTheRememberedOne() async throws {
        let area = CaptureTarget(
            route: "sase", name: "sase", label: "sase.md", kind: "area",
            relativePath: "sase.md", isInbox: false)
        let inboxArea = CaptureTarget(
            route: "sase", name: "sase", label: "sase.md", kind: "area",
            relativePath: "sase.md", isInbox: true)
        func snapshot(
            _ targets: [CaptureTarget]?, vault: String? = "/tmp/bob-here", stale: Bool = false
        ) -> CaptureTargetsSnapshot {
            CaptureTargetsSnapshot(
                targets: targets.map {
                    CaptureTargetsResponse(ok: true, bobDirectory: vault, targets: $0)
                },
                refreshedAt: Date(),
                stale: stale,
                errorDescription: stale ? "Target watcher stale" : nil)
        }
        let cases: [(String, CaptureTargetsSnapshot, String)] = [
            ("never listed", snapshot(nil), "bob"),
            ("missing row", snapshot([]), "bob"),
            ("stale", snapshot([area], stale: true), "bob"),
            ("area that is an inbox", snapshot([inboxArea]), "bob"),
            ("another vault", snapshot([area], vault: "/tmp/bob-other"), "bob"),
            ("eligible", snapshot([area]), "sase"),
            ("eligible, older Bob", snapshot([area], vault: nil), "sase"),
        ]
        for (name, snapshot, remembered) in cases {
            UserDefaults.standard.set("bob", forKey: lastUsedKey)
            let model = try fileUnderModel(extraEnvironment: ["BOB_DIR": "/tmp/bob-here"])
            model.updateTargetCacheSnapshot(snapshot)
            model.plainDraft = "https://example.com/post @sase"
            model.installCompatibleCaptureGrammarForTests()
            model.submit(openAfterCapture: false)
            try await waitUntil { !model.isSubmitting && model.plainDraft.isEmpty }
            XCTAssertEqual(
                UserDefaults.standard.string(forKey: lastUsedKey), remembered, name)
        }
    }

    // MARK: - Speed

    /// Opening the card has 100 ms and one filter keystroke has 16 ms. Best of
    /// five, so a busy CI host does not fail the test.
    func testCardOpensAndFiltersWithinBudget() async throws {
        let targets = (0..<500).map { index in
            CaptureTarget(
                route: "project_\(index)", name: "project_\(index)",
                label: "project_\(index).md", kind: "project",
                relativePath: "project_\(index).md", isInbox: false)
        }
        let model = try await openedPicker(draft: "https://example.com/post", targets: targets)
        let clock = ContinuousClock()
        var opens: [Duration] = []
        var filters: [Duration] = []
        for _ in 0..<5 {
            model.cancelRefParentPicker()
            model.installCompatibleCaptureGrammarForTests()
            opens.append(clock.measure { model.submit(openAfterCapture: false) })
            XCTAssertTrue(model.refParentPickerVisible)
            filters.append(clock.measure { model.updateRefParentPickerFilter("49") })
            XCTAssertEqual(model.refParentPicker?.filteredTargets.count, 15)
        }
        let open = try XCTUnwrap(opens.min())
        let filter = try XCTUnwrap(filters.min())
        print("File under with 500 targets: open \(open), filter \(filter)")
        XCTAssertLessThan(open, .milliseconds(100))
        XCTAssertLessThan(filter, .milliseconds(16))
    }

    // MARK: - Helpers

    private struct ParentRequiredItem {
        var url: String
        var display: String
        var insertAt: Int?
    }

    private static let listTask = "Buy smørrebrød\n\n"

    private func openedListPicker(recordURL: URL) async throws -> CapturePanelModel {
        try await openedPicker(
            draft: "\(Self.listTask)https://example.com/1\nhttps://example.com/2",
            extraEnvironment: [
                "FAKE_BOB_REF_PARENT": "1",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ],
            targets: try recordedTargets())
    }

    private func temporaryRecordURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    /// How often Bob was asked to capture for real.
    private func writeCount(_ recordURL: URL) -> Int {
        let record = (try? String(contentsOf: recordURL, encoding: .utf8)) ?? ""
        return record.split(separator: "\n").filter {
            $0.hasPrefix("argv=capture --") && !$0.contains("--dry-run")
        }.count
    }

    /// The targets Bob listed for the recorded vault. An older Bob does not say
    /// which ones are inboxes.
    private func recordedTargets(reportingInboxes: Bool = true) throws -> [CaptureTarget] {
        let url = URL(fileURLWithPath: try fakeBobPath())
            .deletingLastPathComponent()
            .appendingPathComponent("ref-parent-targets.json")
        var json = try String(contentsOf: url, encoding: .utf8)
        if !reportingInboxes {
            for value in ["true", "false"] {
                json = json.replacingOccurrences(of: "\"is_inbox\":\(value),", with: "")
            }
        }
        return try JSONDecoder()
            .decode(CaptureTargetsResponse.self, from: Data(json.utf8)).targets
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
