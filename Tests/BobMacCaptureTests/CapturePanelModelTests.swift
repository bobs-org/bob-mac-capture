import AppKit
import CaptureCore
import Combine
import Foundation
import SwiftUI
import XCTest

@testable import BobMacCapture

@MainActor
final class CapturePanelModelTests: XCTestCase {
    private let routeCompletionFixture = "capture-complete-alias-tip-route-filtered.json"

    private func openNotePaths(in url: URL) -> [String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let rawCount = items.first(where: { $0.name == "count" })?.value,
              let count = Int(rawCount),
              count > 0
        else {
            return []
        }
        return (1...count).compactMap { index in
            items.first(where: { $0.name == "path\(index)" })?.value
        }
    }

    private func recordLog(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    private func hasMutationCapture(in log: String) -> Bool {
        log.split(separator: "\n").contains { line in
            line.hasPrefix("argv=capture --") && !line.contains("--dry-run")
        }
    }

    private let gapNoteCaptureSuccessJSON = #"""
        {"ok":true,"dry_run":false,"routed":false,"route_label":"inbox.md",
         "relative_target":"inbox.md","target":"/tmp/bob/inbox.md","text":"= Build",
         "task_line":"- [ ] Build","kind":"pomodoro_start","created":"2026-12-02",
         "placement":"append","gap_note":{"threshold_minutes":15,"offer":{
           "key":"2026-12-02@1115","date":"2026-12-02","pin":"1115",
           "start":"11:15","end":"13:15","open":false,"minutes":120,
           "fill":"x=~1115","before":{"name":"MEET","start":"10:45",
             "end":"11:15","clock":"worked"},
           "after":{"name":"BUILD","start":"13:15","end":"13:15",
             "clock":"worked","running":true},
           "display":{"kicker":"GAP · 11:15–13:15 · 2h 00m",
             "prompt":"What filled it?","hint":"note it"}},"written":null}}
        """#

    func testSubmitClearsDraftAndRecordsDestinationOnSuccess() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "Call bank @Cash"

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(model.lastSuccess?.routeLabel, "cash.md")
        XCTAssertNil(model.errorMessage)
    }

    func testSuccessfulSubmitDismissesPanelExactlyOnce() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "Call bank @Cash"
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(dismissCount, 1)
        XCTAssertEqual(model.plainDraft, "")
    }

    func testCopySubmitRequiresPositiveBobCapabilityAndKeepsDraft() throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "Task"

        model.submit(openAfterCapture: false, copyTaskText: true)

        XCTAssertEqual(model.plainDraft, "Task")
        XCTAssertEqual(model.errorMessage, "Update bob to copy task text with ⌃⇧↩")
        XCTAssertFalse(model.isSubmitting)
    }

    func testCopySubmitUsesBobTextWithoutOpeningNotes() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_CAPTURE_TEMPLATE_FIXTURE": "capture-copy-text-supported.json",
            ]
        )
        model.plainDraft = "Task"
        var writes: [String] = []
        var openCount = 0
        var dismissCount = 0
        model.copyTextPasteboardChangeCount = { 1 }
        model.copyTextPasteboardWrite = { text in
            writes.append(text)
            return true
        }
        model.copyTextSleep = { _ in await Task.yield() }
        model.noteOpener = { _, completion in
            openCount += 1
            completion(nil)
        }
        model.panelDismisser = { dismissCount += 1 }
        model.installCompatibleCaptureGrammarForTests()
        model.preview()
        try await waitUntil { !model.isPreviewing }
        XCTAssertTrue(model.processClient?.copyTextCapabilityKnown == true)

        model.submit(openAfterCapture: true, copyTaskText: true)
        try await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(writes, ["the ^first task in the ~/bob/day.md file"])
        XCTAssertEqual(model.statusText, "Copied the ^first task in the ~/bob/day.md file")
        XCTAssertEqual(openCount, 0)
        XCTAssertEqual(dismissCount, 1)
    }

    func testBobCopyRefusalsKeepDraftAndLeaveClipboardUntouched() async throws {
        for code in [
            "copy_needs_task",
            "copy_needs_block_id",
            "copy_template_unset",
            "copy_template_invalid",
        ] {
            let record = temporaryURL()
            let refusal = try encodeJSON([
                "ok": false,
                "code": code,
                "error": "Bob refused copy with \(code)",
            ])
            let model = CapturePanelModel()
            model.processClient = BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": record.path,
                    "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": try copyCapabilityPreviewJSON(),
                    "FAKE_BOB_CAPTURE_WRITE_STDOUT": refusal,
                    "FAKE_BOB_CAPTURE_WRITE_EXIT": "1",
                ]
            )
            model.plainDraft = "Task"
            var writes: [String] = []
            model.copyTextPasteboardChangeCount = { 0 }
            model.copyTextPasteboardWrite = { text in
                writes.append(text)
                return true
            }
            model.copyTextSleep = { _ in await Task.yield() }
            model.preview()
            await waitUntil { !model.isPreviewing }
            model.installCompatibleCaptureGrammarForTests()

            model.submit(openAfterCapture: false, copyTaskText: true)
            await waitUntil { !model.isSubmitting }

            XCTAssertEqual(model.plainDraft, "Task", code)
            XCTAssertEqual(model.errorMessage, "Bob refused copy with \(code)", code)
            XCTAssertEqual(writes, [], code)
            XCTAssertTrue(recordLog(record).contains("--copy-text"), code)
        }
    }

    func testCopyProcessFailureKeepsDraftAndLeavesClipboardUntouched() async throws {
        let record = temporaryURL()
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": record.path,
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": try copyCapabilityPreviewJSON(),
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": "not JSON",
                "FAKE_BOB_CAPTURE_WRITE_EXIT": "2",
            ]
        )
        model.plainDraft = "Task"
        var writes: [String] = []
        model.copyTextPasteboardChangeCount = { 0 }
        model.copyTextPasteboardWrite = { text in
            writes.append(text)
            return true
        }
        model.copyTextSleep = { _ in await Task.yield() }
        model.preview()
        await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()

        model.submit(openAfterCapture: false, copyTaskText: true)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, "Task")
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(writes, [])
        XCTAssertTrue(recordLog(record).contains("--copy-text"))
    }

    func testGapNoteOfferKeepsCapturePanelOpenUntilSkipped() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": gapNoteCaptureSuccessJSON,
                "FAKE_BOB_LOGS_FIXTURE": "log-recall-gap.json",
            ]
        )
        model.plainDraft = "= Build"
        var dismissCount = 0
        var openCount = 0
        model.panelDismisser = { dismissCount += 1 }
        model.noteOpener = { _, completion in
            openCount += 1
            completion(nil)
        }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: true)
        await waitUntil { !model.isSubmitting }

        let session = try XCTUnwrap(model.gapNoteSession)
        XCTAssertTrue(model.gapNoteCardVisible)
        XCTAssertEqual(session.offer.pin, "1115")
        XCTAssertEqual(dismissCount, 0)
        XCTAssertEqual(openCount, 0)

        model.escapeGapNoteCard()

        XCTAssertNil(model.gapNoteSession)
        XCTAssertEqual(dismissCount, 1)
        XCTAssertFalse(model.presentGapNoteOffer(session.offer))
    }

    func testFillInsteadPrefillsPinnedCaptureWithoutClosingPanel() throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }
        let success = try JSONDecoder().decode(
            CaptureCommandSuccess.self,
            from: Data(gapNoteCaptureSuccessJSON.utf8)
        )

        XCTAssertTrue(model.presentGapNoteOffer(success.gapNote?.offer))
        XCTAssertTrue(model.gapNoteShellVisible)

        var parentPublished = 0
        var gapPublished = 0
        let parent = model.objectWillChange.sink { parentPublished += 1 }
        let gap = model.gapNote.objectWillChange.sink { gapPublished += 1 }
        model.updateGapNoteDraft("noted the gap")
        XCTAssertEqual(parentPublished, 0)
        XCTAssertGreaterThan(gapPublished, 0)
        XCTAssertEqual(model.gapNoteSession?.draft, "noted the gap")
        XCTAssertTrue(model.gapNoteShellVisible)
        XCTAssertNotNil(parent)
        XCTAssertNotNil(gap)

        model.fillInsteadOfGapNote()

        XCTAssertEqual(model.plainDraft, "x=~1115 ")
        XCTAssertNil(model.gapNoteSession)
        XCTAssertFalse(model.gapNoteShellVisible)
        XCTAssertEqual(dismissCount, 0)
    }

    func testSubmitDecodesRenderedNestedSubBulletsForMultilineDraft() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = nestedMultilineDraft()

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.lastSuccess?.subBullets, renderedNestedSubBullets())
    }

    func testPreviewDecodesRenderedNestedSubBulletsForMultilineDraft() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = nestedMultilineDraft()

        model.preview()
        await waitUntil { !model.isPreviewing }

        XCTAssertEqual(model.previewResult?.subBullets, renderedNestedSubBullets())
    }

    func testSubmitRetainsAggregateBatchSuccessAndCountAwareStatus() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "First item @Cash\n\nSecond item @notes#Ideas"

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(model.lastSuccess?.text, "First item")
        XCTAssertEqual(model.lastSuccessResults.map(\.text), ["First item", "Second item"])
        XCTAssertEqual(model.statusText, "Captured 2 items")
        XCTAssertTrue(model.destinationSummary?.contains("2 captures, 2 destinations") == true)
        XCTAssertNil(model.errorMessage)
    }

    func testPreviewRetainsAggregateBatchResultAndKeepsDraft() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "First item @Cash\n\nSecond item @notes#Ideas"

        model.preview()
        await waitUntil { !model.isPreviewing }

        XCTAssertEqual(model.plainDraft, "First item @Cash\n\nSecond item @notes#Ideas")
        XCTAssertEqual(model.previewResult?.text, "First item")
        XCTAssertEqual(model.previewResults.map(\.relativeTarget), ["cash.md", "notes.md"])
        XCTAssertEqual(model.statusText, "Preview 2 items")
        XCTAssertTrue(model.destinationSummary?.contains("First item; Second item") == true)
    }

    func testGlobalPreviewShowsSharedScopeSummary() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "@@foo\nFirst task\n\nSecond task"

        model.preview()
        await waitUntil { !model.isPreviewing }

        XCTAssertEqual(model.previewGlobalDestination?.destinationLabel, "foo.md")
        XCTAssertEqual(model.previewResults.map(\.text), ["First task", "Second task"])
        XCTAssertTrue(model.statusText.contains("All items \u{2192} foo.md"))
        XCTAssertTrue(model.destinationSummary?.contains("All items \u{2192} foo.md") == true)
        XCTAssertFalse(model.destinationSummary?.contains("@@") == true)
    }

    func testGlobalSubmitKeepsOverrideSummaryAndUniqueTargets() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "@@foo\nFirst task\n\nSecond task @bar"
        var openedPaths: [String] = []
        model.noteOpener = { url, completion in
            openedPaths = self.openNotePaths(in: url)
            completion(nil)
        }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: true)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.lastSuccessGlobalDestination?.destinationLabel, "foo.md")
        XCTAssertEqual(model.lastSuccessResults.map(\.relativeTarget), ["foo.md", "bar.md"])
        XCTAssertTrue(model.statusText.contains("1 local override"))
        XCTAssertTrue(model.destinationSummary?.contains("1 local override") == true)
        XCTAssertEqual(openedPaths, ["/tmp/bob/foo.md", "/tmp/bob/bar.md"])
    }

    func testSubmitAndOpenOpensObsidianURLBuiltFromReturnedTarget() async throws {
        let record = temporaryURL()
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": record.path,
            ]
        )
        model.plainDraft = "Call bank @Cash"
        var openedURL: URL?
        var openCalls = 0
        var writes: [String] = []
        model.copyTextPasteboardWrite = { text in
            writes.append(text)
            return true
        }
        model.noteOpener = { url, completion in
            openCalls += 1
            openedURL = url
            completion(nil)
        }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: true)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(openedURL?.scheme, "obsidian")
        XCTAssertEqual(openedURL?.host, "bob-open-notes")
        XCTAssertEqual(
            URLComponents(url: try XCTUnwrap(openedURL), resolvingAgainstBaseURL: false)?.queryItems?
                .first(where: { $0.name == "path1" })?.value,
            "/tmp/bob/cash.md"
        )
        XCTAssertEqual(openCalls, 1)
        XCTAssertFalse(recordLog(record).contains("--copy-text"))
        XCTAssertEqual(writes, [])
    }

    func testSuccessfulSubmitAndOpenDismissesPanelExactlyOnceAndOpensTarget() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "Call bank @Cash"
        var openedURL: URL?
        var openCalls = 0
        model.noteOpener = { url, completion in
            openCalls += 1
            openedURL = url
            completion(nil)
        }
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: true)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(dismissCount, 1)
        XCTAssertNotNil(openedURL)
        XCTAssertEqual(openCalls, 1)
    }

    func testSuccessfulOpenStillPostsTheCaptureSuccessNotification() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "Call bank @Cash"
        var successPlans: [CaptureOpenPlan] = []
        var openCalls = 0
        var openFailures = 0
        var events: [String] = []
        model.captureSuccessNotifier = { _, _, plan in
            successPlans.append(plan)
            events.append("notify")
        }
        model.captureOpenFailureNotifier = { _, _ in openFailures += 1 }
        model.noteOpener = { _, completion in
            openCalls += 1
            events.append("open")
            completion(nil)
        }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: true)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(successPlans.count, 1)
        XCTAssertFalse(try XCTUnwrap(successPlans.first).isEmpty)
        XCTAssertEqual(openCalls, 1)
        XCTAssertEqual(openFailures, 0)
        XCTAssertEqual(events, ["notify", "open"])
    }

    func testEmptyBobOpenPlanDoesNotOpenObsidianAndKeepsSuccessNotification() async throws {
        let model = CapturePanelModel()
        let response = sameTargetBatchSuccessJSON.replacingOccurrences(
            of: "\"captures\":",
            with: "\"open_notes\": [],\n          \"captures\":"
        )
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": response,
            ]
        )
        model.plainDraft = "First @cash\n\nSecond @cash"
        var openCalls = 0
        var successPlans: [CaptureOpenPlan] = []
        model.noteOpener = { _, completion in
            openCalls += 1
            completion(nil)
        }
        model.captureSuccessNotifier = { _, _, plan in successPlans.append(plan) }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: true)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(openCalls, 0)
        XCTAssertEqual(successPlans.count, 1)
        XCTAssertTrue(successPlans[0].isEmpty)
    }

    func testFailedOpenPostsCaptureSuccessAndOpenFailure() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "Call bank @Cash"
        var successNotifications = 0
        var openFailure: String?
        model.captureSuccessNotifier = { _, _, _ in successNotifications += 1 }
        model.captureOpenFailureNotifier = { message, pick in
            openFailure = message
            XCTAssertNil(pick)
        }
        model.noteOpener = { _, completion in completion(NSError(domain: "test.open", code: 1, userInfo: [NSLocalizedDescriptionKey: "sandbox denied"])) }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: true)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(successNotifications, 1)
        XCTAssertEqual(openFailure, "sandbox denied")
    }

    // MARK: - The machine Bob picked

    private func pickedCaptureJSON(
        dryRun: Bool = false, machine: String, hue: String, summary: String
    ) -> String {
        """
        {"ok":true,"dry_run":\(dryRun),"routed":true,"route_label":"dev.md",
         "relative_target":"dev.md","target":"/tmp/bob/dev.md","text":"Task",
         "task_line":"- [ ] #task Task","kind":"task","created":"2027-01-01",
         "placement":"inserted","machine":"\(machine)",
         "machine_pick":{"source":"auto","reason":"room","hue":"\(hue)","summary":"\(summary)"}}
        """
    }

    private func pickedClient(_ environment: [String: String]) throws -> BobProcessClient {
        BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"].merging(environment) { $1 })
    }

    func testTheSavedPickWinsOverThePreviewedOne() async throws {
        let model = CapturePanelModel()
        model.processClient = try pickedClient([
            "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": pickedCaptureJSON(
                dryRun: true, machine: "athena", hue: "blue", summary: "auto · 20% free"),
            "FAKE_BOB_CAPTURE_WRITE_STDOUT": pickedCaptureJSON(
                machine: "apollo", hue: "orange", summary: "auto · 40% free"),
        ])
        model.plainDraft = "Task"
        var notified: [CaptureCommandSuccess] = []
        model.captureSuccessNotifier = { captures, _, _ in notified = captures }
        model.preview()
        await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(
            model.statusText, "Captured → dev.md · runs on apollo · auto · 40% free")
        XCTAssertEqual(notified.map(\.machine), ["apollo"])
        XCTAssertEqual(notified.first?.machinePick?.summary, "auto · 40% free")
    }

    func testCopySubmitNamesThePickOnlyInTheStatus() async throws {
        let text = "the ^first task in the ~/bob/day.md file"
        var saved = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: Data(
                    pickedCaptureJSON(
                        machine: "apollo", hue: "orange", summary: "auto · 40% free"
                    ).utf8)) as? [String: Any])
        saved["copy_text"] = [
            "supported": true, "template": "the ^{block_id} task in the {path} file",
            "texts": [
                ["item": 0, "text": text, "relative_path": "day.md", "block_id": "first"]
            ],
        ]
        let model = CapturePanelModel()
        model.processClient = try pickedClient([
            "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": try copyCapabilityPreviewJSON(),
            "FAKE_BOB_CAPTURE_WRITE_STDOUT": try encodeJSON(saved),
        ])
        model.plainDraft = "Task"
        var writes: [String] = []
        model.copyTextPasteboardChangeCount = { 1 }
        model.copyTextPasteboardWrite = { text in
            writes.append(text)
            return true
        }
        model.copyTextSleep = { _ in await Task.yield() }
        model.preview()
        await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        let statusTick = model.statusAnnouncementTick
        let successTick = model.successAnnouncementTick
        model.submit(openAfterCapture: false, copyTaskText: true)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.statusText, "Copied \(text) · runs on apollo · auto · 40% free")
        XCTAssertEqual(writes, [text])
        XCTAssertGreaterThan(model.statusAnnouncementTick, statusTick)
        XCTAssertEqual(model.successAnnouncementTick, successTick + 1)
    }

    func testALateOpenFailureKeepsItsOwnSavesPick() async throws {
        let model = CapturePanelModel()
        model.processClient = try pickedClient([
            "FAKE_BOB_CAPTURE_WRITE_STDOUT": pickedCaptureJSON(
                machine: "apollo", hue: "orange", summary: "auto · 40% free")
        ])
        model.captureSuccessNotifier = { _, _, _ in }
        var failures: [(message: String, label: String?)] = []
        model.captureOpenFailureNotifier = { failures.append(($0, $1?.label)) }
        var finishOpen: ((Error?) -> Void)?
        model.noteOpener = { _, completion in finishOpen = completion }
        model.plainDraft = "Task"
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: true)
        await waitUntil { !model.isSubmitting }
        let fail = try XCTUnwrap(finishOpen)

        // Another save lands before Obsidian reports back.
        model.processClient = try pickedClient([
            "FAKE_BOB_CAPTURE_WRITE_STDOUT": pickedCaptureJSON(
                machine: "athena", hue: "blue", summary: "auto · 20% free")
        ])
        model.plainDraft = "Task"
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }
        XCTAssertEqual(model.lastSuccess?.machine, "athena")

        fail(
            NSError(
                domain: "test.open", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "sandbox denied"]))
        XCTAssertEqual(failures.map { $0.message }, ["sandbox denied"])
        XCTAssertEqual(failures.map { $0.label }, ["🟠 apollo"])
    }

    func testControlCompletionAcceptsThenCapturesAndOpensWhenNoFollowUpAppears() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            )
        )
        model.plainDraft = "Call @ca"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 8,
            replacement: CaptureRange(start: 6, end: 8),
            context: "route",
            candidates: [CaptureCompletionCandidate(replacement: "cash", route: "cash")]
        )
        var openedURL: URL?
        model.noteOpener = { url, completion in
            openedURL = url
            completion(nil)
        }

        model.installCompatibleCaptureGrammarForTests()
        model.acceptSelectedCompletionThenSubmitAndOpen()
        await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(openedURL?.host, "bob-open-notes")
        XCTAssertEqual(model.lastSuccess?.kind, "task")
    }

    func testExplicitCompletionSubmitWaitsForCompatibleParse() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                    "FAKE_BOB_PARSE_GRAMMAR": "1",
                ]
            )
        )
        model.plainDraft = "Call @ca"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 8,
            replacement: CaptureRange(start: 6, end: 8),
            context: "route",
            candidates: [CaptureCompletionCandidate(replacement: "cash", route: "cash")]
        )

        model.acceptSelectedCompletionThenSubmitAndOpen()
        await waitUntil { model.latestParse?.input == "Call @cash" }
        await waitUntil { model.statusText == CaptureGrammarGate.blockedMessage }

        XCTAssertEqual(model.plainDraft, "Call @cash")
        XCTAssertFalse(model.isSubmitting)
        XCTAssertFalse(
            (try? String(contentsOf: recordURL, encoding: .utf8))?
                .contains("argv=capture --format json --refuse-override -- Call @cash") ?? false
        )
    }

    func testExplicitCompletionSubmitStopsWhenParseFails() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                    "FAKE_BOB_PARSE_EXIT": "42",
                ]
            )
        )
        model.plainDraft = "Call @ca"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 8,
            replacement: CaptureRange(start: 6, end: 8),
            context: "route",
            candidates: [CaptureCompletionCandidate(replacement: "cash", route: "cash")]
        )

        model.acceptSelectedCompletionThenSubmitAndOpen()
        await waitUntil {
            if case .failed = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.plainDraft, "Call @cash")
        XCTAssertFalse(model.isSubmitting)
        XCTAssertFalse(
            (try? String(contentsOf: recordURL, encoding: .utf8))?
                .contains("argv=capture --format json --refuse-override -- Call @cash") ?? false
        )
    }

    func testExplicitCompletionSubmitIsCanceledByEditingTheDraft() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                    "FAKE_BOB_DELAY_SECONDS": "0.1",
                ]
            )
        )
        model.plainDraft = "Call @ca"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 8,
            replacement: CaptureRange(start: 6, end: 8),
            context: "route",
            candidates: [CaptureCompletionCandidate(replacement: "cash", route: "cash")]
        )

        model.acceptSelectedCompletionThenSubmitAndOpen()
        model.plainDraft = "Different draft"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState {
                return model.latestParse?.input == "Different draft"
            }
            return false
        }

        XCTAssertEqual(model.plainDraft, "Different draft")
        XCTAssertFalse(model.isSubmitting)
        XCTAssertFalse(
            (try? String(contentsOf: recordURL, encoding: .utf8))?
                .contains("argv=capture --format json --refuse-override --") ?? false
        )
    }

    func testExplicitCompletionSubmitIsCanceledWhenPanelRetainsAndHidesDraft() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 0
        )
        model.plainDraft = "Call @ca"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 8,
            replacement: CaptureRange(start: 6, end: 8),
            context: "route",
            candidates: [CaptureCompletionCandidate(replacement: "cash", route: "cash")]
        )

        model.acceptSelectedCompletionThenSubmitAndOpen()
        model.prepareForRetainedClose()
        await waitUntil { model.latestParse?.input == "Call @cash" }

        XCTAssertFalse(model.panelVisible)
        XCTAssertEqual(model.plainDraft, "Call @cash")
        XCTAssertFalse(model.isSubmitting)
        XCTAssertFalse(
            (try? String(contentsOf: recordURL, encoding: .utf8))?
                .contains("argv=capture --format json --refuse-override -- Call @cash") ?? false
        )
    }

    func testExplicitCompletionSubmitIsCanceledWhenBobClientIsReplaced() async throws {
        let oldRecordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let newRecordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": oldRecordURL.path,
                    "FAKE_BOB_DELAY_SECONDS": "0.1",
                ]
            )
        )
        model.plainDraft = "Call @ca"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 8,
            replacement: CaptureRange(start: 6, end: 8),
            context: "route",
            candidates: [CaptureCompletionCandidate(replacement: "cash", route: "cash")]
        )

        model.acceptSelectedCompletionThenSubmitAndOpen()
        model.setProcessClient(
            BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": newRecordURL.path,
                ]
            )
        )
        await waitUntil {
            model.latestParse?.input == "Call @cash"
                && model.latestParse?.grammar == CaptureGrammarGate.minimumRevision
        }

        XCTAssertEqual(model.plainDraft, "Call @cash")
        XCTAssertFalse(model.isSubmitting)
        for recordURL in [oldRecordURL, newRecordURL] {
            XCTAssertFalse(
                (try? String(contentsOf: recordURL, encoding: .utf8))?
                    .contains("argv=capture --format json --refuse-override -- Call @cash") ?? false
            )
        }
    }

    func testNewSubmitGestureDoesNotInheritPendingExplicitContinuation() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            )
        )
        model.plainDraft = "Call @ca"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 8,
            replacement: CaptureRange(start: 6, end: 8),
            context: "route",
            candidates: [CaptureCompletionCandidate(replacement: "cash", route: "cash")]
        )

        model.acceptSelectedCompletionThenSubmitAndOpen()
        model.submit(openAfterCapture: false)
        await waitUntil(timeout: 8) {
            let record = (try? String(contentsOf: recordURL, encoding: .utf8)) ?? ""
            return record.contains("argv=capture --format json --") && !model.isSubmitting
        }

        XCTAssertFalse(model.isSubmitting)
        let record = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertEqual(record.components(separatedBy: "argv=capture --format json --").count - 1, 1)
        XCTAssertTrue(
            record.contains("argv=capture --format json --refuse-override -- Call @cash")
                || record.contains("argv=capture --format json -- Call @cash")
        )
    }

    func testControlCompletionAcceptsButStopsForAnInlinePrompt() {
        let model = CapturePanelModel()
        model.plainDraft = "@Cash+"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 6,
            replacement: CaptureRange(start: 6, end: 6),
            context: "task",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "",
                    route: "cash",
                    taskRef: "8:missingidea",
                    requiresBlockID: true,
                    blockIDSuggestions: ["new-id"]
                ),
            ]
        )

        model.installCompatibleCaptureGrammarForTests()
        model.acceptSelectedCompletionThenSubmitAndOpen()

        XCTAssertTrue(model.taskIDPromptVisible)
        XCTAssertFalse(model.isSubmitting)
        XCTAssertEqual(model.plainDraft, "@Cash+")
    }

    func testSubmitAndOpenBatchOpensUniqueTargetsInSourceOrder() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "First item @Cash\n\nSecond item @notes#Ideas"
        var openedPaths: [String] = []
        model.noteOpener = { url, completion in
            openedPaths = self.openNotePaths(in: url)
            completion(nil)
        }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: true)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(openedPaths, ["/tmp/bob/cash.md", "/tmp/bob/notes.md"])
    }

    func testSubmitAndOpenBatchDeduplicatesTargets() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": sameTargetBatchSuccessJSON,
            ]
        )
        model.plainDraft = "First @cash\n\nSecond @cash"
        var openedPaths: [String] = []
        model.noteOpener = { url, completion in
            openedPaths = self.openNotePaths(in: url)
            completion(nil)
        }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: true)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.lastSuccessResults.map(\.text), ["First", "Second"])
        XCTAssertEqual(openedPaths, ["/tmp/bob/cash.md"])
    }

    func testSuccessfulBatchSubmitAndOpenStoresAllResultsAndOpensUniqueTargetsInSourceOrder() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": """
                {"ok":true,"dry_run":false,"routed":true,"route":"work","route_label":"work.md",
                 "relative_target":"work.md","target":"/tmp/bob/work.md",
                 "text":"Ship release","task_line":"- [ ] #task Ship release [created::2026-08-14]",
                 "kind":"task","created":"2026-08-14","scheduled":null,"placement":"inserted",
                 "captures":[
                   {"ok":true,"dry_run":false,"routed":true,"route":"work","route_label":"work.md",
                    "relative_target":"work.md","target":"/tmp/bob/work.md",
                    "text":"Ship release","task_line":"- [ ] #task Ship release [created::2026-08-14]",
                    "kind":"task","created":"2026-08-14","scheduled":null,"placement":"inserted"},
                   {"ok":true,"dry_run":false,"routed":true,"route":"ideas","route_label":"ideas.md",
                    "relative_target":"ideas.md","target":"/tmp/bob/ideas.md",
                    "text":"Capture follow-up","task_line":"- Capture follow-up",
                    "kind":"bullet","created":"2026-08-14","scheduled":null,"placement":"append"},
                   {"ok":true,"dry_run":false,"routed":true,"route":"work","route_label":"work.md",
                    "relative_target":"work.md","target":"/tmp/bob/work.md",
                    "text":"Backfill notes","task_line":"- Backfill notes",
                    "kind":"bullet","created":"2026-08-14","scheduled":null,"placement":"append"}
                 ]}
                """,
            ]
        )
        model.plainDraft = "Ship release @work\n\nCapture follow-up @ideas\n\nBackfill notes @work"
        var openedPaths: [String] = []
        model.noteOpener = { url, completion in
            openedPaths = self.openNotePaths(in: url)
            completion(nil)
        }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: true)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(openedPaths, ["/tmp/bob/work.md", "/tmp/bob/ideas.md"])
        XCTAssertEqual(model.statusText, "Captured 3 items")
        XCTAssertEqual(model.lastSuccessResults.map(\.text), [
            "Ship release",
            "Capture follow-up",
            "Backfill notes",
        ])
    }

    func testFailedSubmitRetainsCompleteDraftAndSurfacesActionableError() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"ok":false,"error":"clipboard command xclip exited with 1"}"#,
                "FAKE_BOB_EXIT": "1",
            ]
        )
        model.plainDraft = "private captured text"
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, "private captured text")
        XCTAssertEqual(model.errorMessage, "clipboard command xclip exited with 1")
        XCTAssertEqual(dismissCount, 0)
    }

    func testTransportFailureAlsoRetainsDraftAndRedactsCapturedTextAndDoesNotDismiss() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": "{",
            ]
        )
        model.plainDraft = "private captured text"
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, "private captured text")
        XCTAssertNotNil(model.errorMessage)
        XCTAssertFalse(model.errorMessage?.contains("private captured text") ?? true)
        XCTAssertEqual(dismissCount, 0)
    }

    func testSubmitWithoutResolvedBobDoesNotDismissPanel() {
        let model = CapturePanelModel()
        model.plainDraft = "Call bank @Cash"
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        XCTAssertEqual(dismissCount, 0)
    }

    func testPrepareForPresentationAfterSuccessClearsLastSuccessAndDestinationSummary() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "Call bank @Cash"

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }
        XCTAssertNotNil(model.destinationSummary)

        model.prepareForPresentation()

        XCTAssertNil(model.lastSuccess)
        XCTAssertNil(model.destinationSummary)
        XCTAssertEqual(model.statusText, "")
    }

    func testPrepareForPresentationWithRetainedDraftAndErrorPreservesDraftAndError() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"ok":false,"error":"clipboard command xclip exited with 1"}"#,
                "FAKE_BOB_EXIT": "1",
            ]
        )
        model.plainDraft = "private captured text"
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        model.prepareForPresentation()

        XCTAssertEqual(model.plainDraft, "private captured text")
        XCTAssertEqual(model.errorMessage, "clipboard command xclip exited with 1")
    }

    func testDiscardDraftAndCloseClearsDraftAnalysisStateAndDismisses() {
        let model = CapturePanelModel()
        model.plainDraft = "Call bank @Cash"
        model.errorMessage = "Capture failed"
        model.previewResult = sampleSuccess()
        model.parseDiagnostics = [
            CaptureDiagnostic(severity: "error", code: "bad_route", message: "Unknown route")
        ]
        model.previewState = .failed("Preview failed")
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 15,
            replacement: CaptureRange(start: 11, end: 15),
            context: "route",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "Cash",
                    route: "Cash",
                    label: "Cash.md",
                    kind: "cash"
                )
            ]
        )
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        model.discardDraftAndClose()

        XCTAssertEqual(model.plainDraft, "")
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.previewResult)
        XCTAssertEqual(model.parseDiagnostics, [])
        XCTAssertEqual(model.previewState, .idle)
        XCTAssertNil(model.completionResponse)
        XCTAssertEqual(dismissCount, 1)
    }

    func testTogglePresentationAndPrimaryActionTitleReflectASingleItemLivePreview() {
        let model = CapturePanelModel()
        let toggle = toggleSuccess(direction: "next")
        model.previewResult = toggle
        model.previewResults = [toggle]

        XCTAssertEqual(model.togglePresentation?.direction, .next)
        XCTAssertEqual(
            model.togglePresentation?.transitionText,
            "[ ] \u{2192} [*]  #task Finish Google Exit Packet!"
        )
        XCTAssertEqual(
            model.togglePresentation?.dayFileDestinationLabel,
            "2026/20260910.md"
        )
        XCTAssertEqual(model.primaryActionTitle, "Set Next")
    }

    func testPlainTaskToggleDefaultKeepsCompletedDraftValidAndUsesEnsureNextAction() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        model.plainDraft = "@file+goog-exit"
        model.editorTextDidChange(cursorUTF8Offset: "@file+goog-exit".utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.previewResult?.kind, "task_toggle")
        XCTAssertEqual(model.previewResult?.toggleBehavior, "ensure_next")
        XCTAssertEqual(model.previewResult?.blockID, "goog-exit")
        XCTAssertEqual(model.togglePresentation?.primaryActionTitle, "Ensure Next")
        XCTAssertEqual(model.primaryActionTitle, "Ensure Next")
        XCTAssertEqual(model.togglePresentation?.notificationTitle, "Ensured Next and moved")
        XCTAssertTrue(model.togglePresentation?.dayFileChanged == true)

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.lastSuccess?.toggleBehavior, "ensure_next")
        XCTAssertEqual(model.lastSuccess?.pomodoroLinkAction, "moved")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- @file+goog-exit"))
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- @file+goog-exit"))
        XCTAssertTrue(record.contains("argv=capture --format json --refuse-override -- @file+goog-exit"))
        XCTAssertFalse(record.contains(" -- @file+goog-exit!\n"))
    }

    func testExplicitToggleBangKeepsSuffixAndUsesSetNextAction() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        model.plainDraft = "@file+goog-exit!"
        model.editorTextDidChange(cursorUTF8Offset: "@file+goog-exit!".utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.previewResult?.kind, "task_toggle")
        XCTAssertNil(model.previewResult?.toggleBehavior)
        XCTAssertEqual(model.previewResult?.blockID, "goog-exit")
        XCTAssertEqual(model.togglePresentation?.primaryActionTitle, "Set Next")
        XCTAssertEqual(model.primaryActionTitle, "Set Next")
        XCTAssertEqual(model.togglePresentation?.notificationTitle, "Set Next")
        XCTAssertTrue(model.togglePresentation?.dayFileChanged == true)

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertNil(model.lastSuccess?.toggleBehavior)
        XCTAssertEqual(model.lastSuccess?.toggleDirection, "next")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- @file+goog-exit!"))
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- @file+goog-exit!"))
        XCTAssertTrue(record.contains("argv=capture --format json --refuse-override -- @file+goog-exit!"))
        XCTAssertFalse(record.contains(" -- @file+goog-exit\n"))
    }

    func testAcceptingPomodoroNameWithStartSuffixPreservesSuffix() {
        let model = CapturePanelModel()
        model.plainDraft = "Do work @sase:outline#dee=-2"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 25,
            replacement: CaptureRange(start: 22, end: 25),
            context: "pomodoro_name",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "deep",
                    taskRef: "12:0b1c2d3e",
                    statusSymbol: " ",
                    childCount: 0,
                    name: "deep",
                    requiresName: false,
                    line: 12,
                    state: "open",
                    timeRange: nil,
                    placeholder: true,
                    isCurrent: false,
                    matchCount: 1
                ),
            ]
        )
        model.selectedCompletionIndex = 0

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, "Do work @sase:outline#deep=-2")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 26)
        XCTAssertNil(model.completionResponse)
        XCTAssertNil(model.pomodoroNamePrompt)
    }

    func testTypingCaretOpensPickerWithQuietPreview() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }

        // `active_task` never populates the inline list.
        XCTAssertNil(model.completionResponse)
        XCTAssertFalse(model.completionVisible)
        XCTAssertEqual(model.focusRequest.target, .pickerFilter)
        XCTAssertTrue(model.editorInputLocked)
        XCTAssertEqual(model.picker?.filterText, "")
        XCTAssertEqual(model.picker?.candidates.count, 3)
        XCTAssertEqual(
            model.picker?.selectedRowID,
            model.pickerPresentation?.orderedRowIDs.first
        )
        // An incomplete `^` is a state, not an error: no doomed dry run, no
        // red error, just the calm status line.
        XCTAssertEqual(model.previewState, .idle)
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.previewResult)
        XCTAssertTrue(model.previewResults.isEmpty)
        XCTAssertEqual(model.statusText, "Pick an active task — press Tab to browse")
        let record = try String(contentsOf: recordURL)
        XCTAssertFalse(record.contains("argv=capture --dry-run"))
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 1)
    }

    func testColonOpensVaultSizedTaskLinkPickerWithoutDeadlock() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                    "FAKE_BOB_TASK_LINK_ROWS": "600",
                ]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        XCTAssertEqual(model.picker?.source, .taskLink)
        XCTAssertEqual(model.picker?.candidates.count, 600)
        XCTAssertEqual(model.pickerPresentation?.totalCount, 600)
        XCTAssertEqual(model.focusRequest.target, .pickerFilter)
        XCTAssertTrue(model.editorInputLocked)
        XCTAssertEqual(model.statusText, "Pick any open task — press Tab to browse")
        XCTAssertEqual(model.previewState, .idle)
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 1)
    }

    func testSlowParseLandsThenNewestDraftRunsWithoutSigterm() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let termURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                    "FAKE_BOB_TERM_PATH": termURL.path,
                    "FAKE_BOB_DELAY_SECONDS": "0.35",
                ]
            ),
            debounceNanoseconds: 0
        )
        model.plainDraft = "a"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil {
            ((try? String(contentsOf: recordURL)) ?? "").contains(
                "argv=capture-parse --format json -- a"
            )
        }
        model.plainDraft = "ab"
        model.editorTextDidChange(cursorUTF8Offset: 2)
        await waitUntil { model.latestParse?.input == "ab" }

        XCTAssertFalse(FileManager.default.fileExists(atPath: termURL.path))
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- a"))
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- ab"))
        XCTAssertEqual(record.components(separatedBy: "argv=capture-parse").count - 1, 2)
    }

    func testLatestWinsKeepsOnePendingParsePerLane() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let termURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                    "FAKE_BOB_TERM_PATH": termURL.path,
                    "FAKE_BOB_DELAY_SECONDS": "0.35",
                ]
            ),
            debounceNanoseconds: 0
        )
        model.plainDraft = "a"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil {
            ((try? String(contentsOf: recordURL)) ?? "").contains(
                "argv=capture-parse --format json -- a"
            )
        }
        model.plainDraft = "ab"
        model.editorTextDidChange(cursorUTF8Offset: 2)
        model.plainDraft = "abc"
        model.editorTextDidChange(cursorUTF8Offset: 3)
        await waitUntil { model.latestParse?.input == "abc" }

        XCTAssertFalse(FileManager.default.fileExists(atPath: termURL.path))
        let record = try String(contentsOf: recordURL)
        XCTAssertFalse(record.contains("argv=capture-parse --format json -- ab\n"))
        XCTAssertEqual(record.components(separatedBy: "argv=capture-parse").count - 1, 2)
    }

    func testPlusFooOpensPickerWithOneCaptureComplete() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 0
        )
        model.plainDraft = "+bank"
        model.editorTextDidChange(cursorUTF8Offset: 5)
        await waitUntil { model.pickerVisible }

        XCTAssertTrue(model.pickerSourceIsParentTask)
        XCTAssertEqual(model.picker?.filterText, "bank")
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 1)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 0 "))
    }

    func testFastReturnQueuesBehindInFlightParse() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let termURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                    "FAKE_BOB_TERM_PATH": termURL.path,
                    "FAKE_BOB_DELAY_SECONDS": "0.35",
                ]
            ),
            debounceNanoseconds: 0
        )
        model.plainDraft = "Call bank @Cash"
        model.installCompatibleCaptureGrammarForTests()
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil {
            ((try? String(contentsOf: recordURL)) ?? "").contains("argv=capture-parse")
        }
        model.submit(openAfterCapture: false)
        await waitUntil(timeout: 8) { model.lastSuccess != nil || !model.hasDraft }

        XCTAssertFalse(FileManager.default.fileExists(atPath: termURL.path))
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains("argv=capture --format json --refuse-override -- Call bank @Cash")
                || record.contains("argv=capture --format json -- Call bank @Cash")
        )
    }

    func testColonChipReopensWithoutRefetch() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = ":"
        model.editorSelectionDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerChipVisible }

        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.pickerChip?.candidates.count, 8)

        model.openPickerFromChip()
        await waitUntil { model.pickerVisible }

        XCTAssertEqual(model.picker?.source, .taskLink)
        XCTAssertEqual(model.picker?.candidates.count, 8)
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 1)
    }

    private func taskLinkModel(recordURL: URL? = nil) throws -> (CapturePanelModel, URL) {
        let url = recordURL ?? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": url.path,
                ]
            ),
            debounceNanoseconds: 5_000_000
        )
        return (model, url)
    }

    func testTaskLinkBatchSecondItemOpensAtGlobalRange() async throws {
        let (model, recordURL) = try taskLinkModel()
        let draft = "Buy milk\n\n:"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: 11)
        await waitUntil { model.pickerVisible }

        XCTAssertEqual(model.picker?.source, .taskLink)
        XCTAssertEqual(model.picker?.replacementRange, CaptureRange(start: 10, end: 11))
        XCTAssertEqual(model.picker?.candidates.count, 8)
        XCTAssertNil(model.completionResponse)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 10 --format json -- "))
    }

    func testTaskLinkBatchSelectionShowsChipNotPicker() async throws {
        let (model, _) = try taskLinkModel()
        model.plainDraft = "Buy milk\n\n:"
        model.editorSelectionDidChange(cursorUTF8Offset: 11)
        await waitUntil { model.pickerChipVisible }

        XCTAssertFalse(model.pickerVisible)
        XCTAssertNil(model.completionResponse)
        XCTAssertEqual(model.pickerChip?.source, .taskLink)
        XCTAssertEqual(model.pickerChip?.candidates.count, 8)
    }

    func testTaskLinkFilterTypingRunsNoSubprocess() async throws {
        let (model, recordURL) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }

        let before = try String(contentsOf: recordURL)
        XCTAssertEqual(before.components(separatedBy: "argv=capture-complete").count - 1, 1)

        model.updatePickerFilter("dee")
        model.updatePickerFilter("deep")
        try? await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertEqual(model.picker?.filterText, "deep")
        XCTAssertEqual(model.pickerPresentation?.mode, .filtered)
        let after = try String(contentsOf: recordURL)
        XCTAssertEqual(after.components(separatedBy: "argv=capture-complete").count - 1, 1)
    }

    func testBareColonRunsExactlyOneCaptureComplete() async throws {
        let (model, recordURL) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }

        XCTAssertEqual(model.picker?.source, .taskLink)
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 1)
    }

    func testTaskLinkDeeOpensPickerWithOneCaptureComplete() async throws {
        let (model, recordURL) = try taskLinkModel()
        model.plainDraft = ":dee"
        model.editorTextDidChange(cursorUTF8Offset: 4)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        // The first complete asks at the token start, then the picker
        // filters that pool locally — one capture-complete for the gesture.
        XCTAssertEqual(model.picker?.source, .taskLink)
        XCTAssertEqual(model.picker?.filterText, "dee")
        XCTAssertEqual(model.pickerPresentation?.mode, .filtered)
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 1)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 0 "))
    }

    func testTaskLinkAcceptInsertsLinkWithCaretAtEnd() async throws {
        let (model, _) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.acceptSelectedPickerRow(submitAfterInsert: false)

        XCTAssertEqual(model.plainDraft, "@sase:deep-fix")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 14)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.statusText, "Inserted @sase:deep-fix")
    }

    func testTaskLinkShiftAcceptAppendsEquals() async throws {
        let (model, _) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.acceptSelectedPickerRowAndStart()

        XCTAssertEqual(model.plainDraft, "@sase:deep-fix=")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 15)
        XCTAssertEqual(model.statusText, "Inserted @sase:deep-fix= — starts its session when captured")
    }

    func testTaskLinkCommandAcceptInsertsAndSubmits() async throws {
        let (model, recordURL) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.acceptSelectedPickerRow(submitAfterInsert: true)
        await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, "")
        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.lastSuccess?.kind, "pomodoro_link")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --format json --refuse-override -- @sase:deep-fix"))
    }

    func testControlPickerAcceptCapturesAndOpensThePlan() async throws {
        let (model, _) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        var openedURL: URL?
        var openCalls = 0
        model.noteOpener = { url, completion in
            openedURL = url
            openCalls += 1
            completion(nil)
        }

        model.acceptSelectedPickerRowAndSubmitAndOpen()
        await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }

        XCTAssertEqual(model.lastSuccess?.kind, "pomodoro_link")
        XCTAssertEqual(openCalls, 1)
        XCTAssertEqual(openedURL?.host, "bob-open-notes")
    }

    func testTaskLinkBackspaceOnEmptyFilterLeavesEmptyItem() async throws {
        let (model, _) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }

        model.removePickerTrigger()

        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 0)
        XCTAssertFalse(model.pickerVisible)
    }

    func testTaskLinkTwoStageEscapeClearsFilterThenChips() async throws {
        let (model, _) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        // A seeded filter clears first; the picker stays open.
        model.updatePickerFilter("dee")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.pickerPresentation?.mode, .filtered)
        model.escapePicker()
        XCTAssertTrue(model.pickerVisible)
        XCTAssertEqual(model.picker?.filterText, "")
        XCTAssertEqual(model.pickerPresentation?.mode, .grouped)

        // An empty filter cancels: suppression plus the chip.
        model.escapePicker()
        XCTAssertFalse(model.pickerVisible)
        await waitUntil { model.pickerChipVisible }
    }

    func testTaskLinkIdlessPromptPrefilledFromLivePicker() async throws {
        let (model, _) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.acceptPickerRow(id: "sase|7:446bd057", submitAfterInsert: false)

        XCTAssertFalse(model.pickerVisible)
        XCTAssertTrue(model.taskIDPromptVisible)
        XCTAssertTrue(model.taskIDPromptIsTaskLink)
        XCTAssertEqual(model.taskIDPrompt?.authoredID, "fix-flaky-gkeep")
    }

    func testTaskLinkIdlessSuccessSplicesLink() async throws {
        let (model, recordURL) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.acceptPickerRow(id: "sase|7:446bd057", submitAfterInsert: false)
        model.submitTaskIDPrompt()
        await waitUntil { model.taskIDPrompt == nil && model.plainDraft == "@sase:fix-flaky-gkeep" }

        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 21)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture-task-id --route sase --task-ref 7:446bd057 --block-id fix-flaky-gkeep --format json"
            )
        )
    }

    func testTaskLinkIdlessShiftAcceptAppendsEquals() async throws {
        let (model, _) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.acceptPickerRowAndStart(id: "sase|7:446bd057")
        model.submitTaskIDPrompt()
        await waitUntil { model.taskIDPrompt == nil && model.plainDraft == "@sase:fix-flaky-gkeep=" }

        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 22)
    }

    func testTaskLinkIdlessCommandAcceptSubmits() async throws {
        let (model, recordURL) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.acceptPickerRow(id: "sase|7:446bd057", submitAfterInsert: true)
        model.submitTaskIDPrompt()
        await waitUntil {
            model.taskIDPrompt == nil && model.plainDraft.isEmpty && !model.isSubmitting
        }

        XCTAssertEqual(model.lastSuccess?.kind, "pomodoro_link")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --format json --refuse-override -- @sase:fix-flaky-gkeep"))
    }

    func testControlPickerAcceptKeepsOpenIntentThroughAddBlockIDPrompt() async throws {
        let (model, recordURL) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        model.selectPickerRow(id: "sase|7:446bd057")
        let controller = CapturePanelController(model: model)
        var openedURL: URL?
        model.noteOpener = { url, completion in
            openedURL = url
            completion(nil)
        }

        XCTAssertTrue(controller.perform(.acceptPickerRowAndSubmitAndOpen))
        XCTAssertEqual(model.taskIDPrompt?.linkFollowUp, .submitAndOpen)
        model.submitTaskIDPrompt()
        await waitUntil { model.taskIDPrompt == nil && model.plainDraft.isEmpty && !model.isSubmitting }

        XCTAssertEqual(model.lastSuccess?.kind, "pomodoro_link")
        XCTAssertEqual(openedURL?.host, "bob-open-notes")
        XCTAssertTrue(
            try String(contentsOf: recordURL).contains(
                "argv=capture --format json --refuse-override -- @sase:fix-flaky-gkeep"
            )
        )
    }

    func testTaskLinkIdlessDuplicateKeepsPromptWithError() async throws {
        let (model, _) = try taskLinkModel()
        model.plainDraft = ":"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.acceptPickerRow(id: "sase|7:446bd057", submitAfterInsert: false)
        model.updateTaskIDPromptBlockID("deep-fix")
        model.submitTaskIDPrompt()
        await waitUntil { model.taskIDPrompt?.errorMessage != nil }

        XCTAssertTrue(model.taskIDPromptVisible)
        XCTAssertEqual(model.taskIDPrompt?.authoredID, "deep-fix")
        XCTAssertEqual(model.taskIDPrompt?.errorMessage, "block ID ^deep-fix already exists in sase.md")
        XCTAssertEqual(model.plainDraft, ":")
    }

    func testCaretFragmentFetchesFullSnapshotAndSeedsFilter() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^dee"
        model.editorTextDidChange(cursorUTF8Offset: 4)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        // The first complete asks at the token start and the picker filters
        // that pool locally — one capture-complete for the gesture.
        XCTAssertEqual(model.picker?.filterText, "dee")
        XCTAssertEqual(model.picker?.candidates.count, 3)
        XCTAssertEqual(model.picker?.snapshotIsPartial, false)
        XCTAssertEqual(model.pickerPresentation?.mode, .filtered)
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 1)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 1 "))
    }

    func testZeroCandidateCaretResponseOpensFromFullSnapshot() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^zzz"
        model.editorTextDidChange(cursorUTF8Offset: 4)
        await waitUntil { model.pickerVisible }

        XCTAssertEqual(model.picker?.filterText, "zzz")
        XCTAssertEqual(model.picker?.candidates.count, 3)
        XCTAssertEqual(model.picker?.snapshotIsPartial, false)
    }

    func testCaretOnlyMoveShowsChipNotPicker() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^"
        model.editorSelectionDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerChipVisible }

        XCTAssertFalse(model.pickerVisible)
        XCTAssertNil(model.completionResponse)
        XCTAssertEqual(model.pickerChip?.candidates.count, 3)
    }

    func testExactPartShowsNeitherPickerNorChip() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 0
        )
        let draft = "^sase:deep-fix"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready(let preview) = model.previewState {
                return preview.kind == "pomodoro_link"
            }
            return false
        }

        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)
        XCTAssertNil(model.completionResponse)
    }

    func testCaretPickerAcceptInsertsRouteBlockIDWithoutReopening() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^dee"
        model.editorTextDidChange(cursorUTF8Offset: 4)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.candidates.count, 3)

        model.selectPickerRow(id: "sase:deep-fix")
        model.acceptSelectedPickerRow(submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, "^sase:deep-fix")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 14)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.focusRequest.target, .editor)
        XCTAssertEqual(model.statusText, "Inserted ^sase:deep-fix")

        // Mirror SwiftUI's delayed callback for the programmatic binding update.
        // The exact `route:block-id` must not reopen the picker.
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil {
            guard case .ready(let preview) = model.previewState else {
                return false
            }
            return preview.kind == "pomodoro_link"
        }

        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)
        XCTAssertNil(model.completionResponse)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains("argv=capture --dry-run --no-clip --format json -- ^sase:deep-fix")
        )
    }

    func testCaretPickerEditsAfterAcceptShowChipWithoutReopening() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.selectPickerRow(id: "sase:deep-fix")
        model.acceptSelectedPickerRow(submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, "^sase:deep-fix")
        await waitUntil {
            guard case .ready(let preview) = model.previewState else {
                return false
            }
            return preview.kind == "pomodoro_link"
        }

        // Backspace one byte, type inside the existing ID, then delete the
        // whole part. None of these edits writes the `^` trigger.
        for draft in ["^sase:deep-fi", "^sase:deep-fiz", "^"] {
            model.plainDraft = draft
            model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
            await waitUntil {
                model.pickerChipVisible && model.pickerChip?.draftSnapshot == draft
            }

            XCTAssertFalse(model.pickerVisible)
            XCTAssertFalse(model.editorInputLocked)
            XCTAssertEqual(model.pickerChip?.source, .activeTask)
            XCTAssertNil(model.completionResponse)
        }

        model.openPickerFromChip()
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.pickerVisible)
        XCTAssertEqual(model.picker?.source, .activeTask)
    }

    func testCaretPickerStaleChipRerunsAndOpensPicker() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^"
        model.editorSelectionDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerChipVisible }
        XCTAssertFalse(model.pickerVisible)

        model.plainDraft = "^dee"
        model.openPickerFromChip()
        await waitUntil { model.pickerVisible }
        XCTAssertEqual(model.picker?.source, .activeTask)
        XCTAssertEqual(model.picker?.filterText, "dee")
        XCTAssertEqual(model.picker?.candidates.count, 3)
    }

    func testCommandAcceptInsertsAndSubmits() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.acceptSelectedPickerRow(submitAfterInsert: true)
        await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, "")
        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.lastSuccess?.kind, "pomodoro_link")
    }

    func testTwoStageEscapeSuppressesAndChipReopens() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        // A seeded filter clears first; the picker stays open.
        model.updatePickerFilter("dee")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.pickerPresentation?.mode, .filtered)
        model.escapePicker()
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.pickerVisible)
        XCTAssertEqual(model.picker?.filterText, "")
        XCTAssertEqual(model.pickerPresentation?.mode, .grouped)

        // An empty filter cancels: suppression plus the chip.
        model.escapePicker()
        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.focusRequest.target, .editor)
        await waitUntil { model.pickerChipVisible }

        // Further edits of the same token show the chip, not the picker.
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerChipVisible }
        XCTAssertFalse(model.pickerVisible)

        // The chip reopens the picker from its snapshot without a fetch.
        model.openPickerFromChip()
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)
        XCTAssertEqual(model.picker?.candidates.count, 3)
    }

    func testBackspaceOnEmptyFilterRemovesTrigger() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }

        model.removePickerTrigger()
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 0)
        XCTAssertFalse(model.pickerVisible)
    }

    func testBackspaceWithStaleDraftCancels() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }

        model.plainDraft = "^changed"
        model.removePickerTrigger()
        XCTAssertFalse(model.pickerVisible)
        XCTAssertNotNil(model.pickerChip)
    }

    func testStaleDraftAcceptRefusesEdit() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.plainDraft = "^changed"
        model.acceptSelectedPickerRow(submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, "^changed")
        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.statusText, "Draft changed — reopen the task picker")
    }

    func testHideClosesPickerAndReshowReopens() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }

        model.prepareForDismissal()
        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 1)

        model.prepareForPresentation()
        await waitUntil { model.pickerVisible }
    }

    func testLeavingTokenClearsSuppressionAndChip() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "^"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }

        model.escapePicker()
        await waitUntil { model.pickerChipVisible }

        model.plainDraft = "hello"
        model.editorTextDidChange(cursorUTF8Offset: 5)
        await waitUntil { model.pickerChip == nil }

        // Suppression went with the token: typing `^` fresh opens the picker.
        model.plainDraft = "^"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.pickerVisible }
    }

    func testBlockIDLinkTypingOpensPickerWithQuietPreview() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "@file:"
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerVisible }

        // The Link picker opens, never the inline list.
        XCTAssertNil(model.completionResponse)
        XCTAssertFalse(model.completionVisible)
        XCTAssertEqual(model.focusRequest.target, .pickerFilter)
        XCTAssertTrue(model.editorInputLocked)
        XCTAssertEqual(model.picker?.filterText, "")
        XCTAssertEqual(model.picker?.candidates.count, 3)
        guard case .blockID = model.picker?.source else {
            XCTFail("expected a block-ID picker source")
            return
        }
        // An incomplete `@file:` is a state, not an error: the doomed dry
        // run is skipped and a calm status line shows instead.
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.statusText, "Pick a task or type a new ID — press Tab to browse")
        XCTAssertEqual(model.previewState, .idle)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- @file:"))
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 6 --format json -- @file:"))
        XCTAssertFalse(record.contains("--dry-run"))
    }

    func testBlockIDLinkCaretRefetchesFullSnapshotAndSeedsFilter() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "@file:rea"
        model.editorTextDidChange(cursorUTF8Offset: 9)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        XCTAssertEqual(model.picker?.filterText, "rea")
        XCTAssertEqual(model.picker?.candidates.count, 3)
        XCTAssertEqual(model.picker?.snapshotIsPartial, false)
        XCTAssertEqual(model.pickerPresentation?.mode, .filtered)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 6 --format json -- @file:rea"))
    }

    func testBlockIDLinkExactOpensNothing() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 0
        )
        model.plainDraft = "@file:ready"
        model.editorTextDidChange(cursorUTF8Offset: 11)
        await waitUntil {
            if case .ready(let preview) = model.previewState {
                return preview.kind == "pomodoro_link"
            }
            return false
        }

        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)
        XCTAssertNil(model.completionResponse)
    }

    func testBlockIDLinkCaretOnlyMoveShowsChipNotPicker() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "@file:"
        model.editorSelectionDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerChipVisible }

        XCTAssertFalse(model.pickerVisible)
        XCTAssertNil(model.completionResponse)
        XCTAssertEqual(model.pickerChip?.candidates.count, 3)
        guard case .blockID = model.pickerChip?.source else {
            XCTFail("expected a block-ID chip source")
            return
        }
    }

    func testBlockIDLinkAcceptInsertsAndLinks() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "@file:"
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.updatePickerFilter("rea")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.filterText, "rea")
        XCTAssertTrue(model.pickerPresentation?.orderedRowIDs.contains("ready") == true)
        model.selectPickerRow(id: "ready")
        model.acceptSelectedPickerRow(submitAfterInsert: false)

        XCTAssertEqual(model.plainDraft, "@file:ready")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 11)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.focusRequest.target, .editor)
        XCTAssertEqual(model.statusText, "Inserted @file:ready")

        await waitUntil {
            if case .ready(let preview) = model.previewState {
                return preview.kind == "pomodoro_link"
            }
            return false
        }
        XCTAssertEqual(model.previewResult?.kind, "pomodoro_link")
        XCTAssertEqual(model.previewResult?.blockID, "ready")
    }

    func testBlockIDLinkCommandAcceptSubmits() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "@file:"
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        await waitUntil { model.pickerPresentation?.row(id: "ready") != nil }

        model.acceptPickerRow(id: "ready", submitAfterInsert: true)
        await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(model.lastSuccess?.kind, "pomodoro_link")
        XCTAssertFalse(model.pickerVisible)
    }

    func testBlockIDNewIDOpensComposerWithSuggestions() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "Follow up @file^"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        await waitUntil {
            model.pickerPresentation?.orderedRowIDs.first == "suggestion:follow-up"
        }

        XCTAssertNil(model.completionResponse)
        XCTAssertFalse(model.completionVisible)
        XCTAssertEqual(model.picker?.filterText, "")
        guard case .blockID(let context) = model.picker?.source else {
            XCTFail("expected a block-ID picker source")
            return
        }
        XCTAssertTrue(context.isNewIDMode)
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs.first, "suggestion:follow-up")
        XCTAssertEqual(model.picker?.selectedRowID, "suggestion:follow-up")
    }

    func testBlockIDNewIDAcceptInsertsID() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "Follow up @file^"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.updatePickerFilter("new-id")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.selectedRowID, "new:new-id")
        model.acceptSelectedPickerRow(submitAfterInsert: false)

        XCTAssertEqual(model.plainDraft, "Follow up @file^new-id")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 22)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.focusRequest.target, .editor)
        XCTAssertEqual(model.statusText, "Inserted @file^new-id")
    }

    func testProjectTaskPickerOpensLinkedTaskScope() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "Finish it @cash^goog-exit@\n- Draft the memo :"
        model.editorTextDidChange(cursorUTF8Offset: 45)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        await waitUntil {
            model.pickerPresentation?.orderedRowIDs.first == "suggestion:draft-memo"
        }

        guard case .blockID(let context) = model.picker?.source else {
            XCTFail("expected a block-ID picker source")
            return
        }
        XCTAssertEqual(context.scope, .projectTask)
        XCTAssertEqual(context.marker, ":")
        XCTAssertTrue(context.isNewIDMode)
        XCTAssertEqual(context.scopeToken, " :")
        XCTAssertEqual(model.picker?.source.scopeCaption, "Linked task")
        XCTAssertEqual(
            model.pickerPresentation?.orderedRowIDs.first,
            "suggestion:draft-memo"
        )
        XCTAssertEqual(model.picker?.selectedRowID, "suggestion:draft-memo")
    }

    func testProjectTaskAcceptInsertsBareIDWithoutRoute() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "Finish it @cash^goog-exit@\n- Draft the memo :"
        model.editorTextDidChange(cursorUTF8Offset: 45)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.updatePickerFilter("draft-memo")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.selectedRowID, "new:draft-memo")
        model.acceptSelectedPickerRow(submitAfterInsert: false)

        XCTAssertEqual(
            model.plainDraft,
            "Finish it @cash^goog-exit@\n- Draft the memo :draft-memo"
        )
        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.statusText, "Inserted :draft-memo")
    }

    func testBlockIDNewIDTakenSelectsAlternative() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "Follow up @file^"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.updatePickerFilter("taken")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.selectedRowID, "alternative:taken-2")
        model.acceptSelectedPickerRow(submitAfterInsert: false)

        XCTAssertEqual(model.plainDraft, "Follow up @file^taken-2")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 23)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.statusText, "Inserted @file^taken-2")
    }

    func testBlockIDNewIDSpaceTypeThroughKeepsTyping() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "Follow up @file^"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }

        model.updatePickerFilter("new-id")
        model.updatePickerFilter("new-id ")

        XCTAssertEqual(model.plainDraft, "Follow up @file^new-id ")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 23)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.focusRequest.target, .editor)
    }

    func testBlockIDNewIDDottedTypeThroughTogglesColonToCaret() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.applyNativeRewriteEdit = { _ in true }
        model.plainDraft = "Follow up @file:"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }

        model.updatePickerFilter("new-id")
        model.updatePickerFilter("new-id.")

        await waitUntil {
            model.plainDraft == "Follow up @file^new-id"
                && model.statusText == "Changed @file:new-id to @file^new-id"
        }
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 22)
        XCTAssertFalse(model.pickerVisible)
    }

    func testBlockIDNewIDDottedTypeThroughTogglesCaretToColon() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.applyNativeRewriteEdit = { _ in true }
        model.plainDraft = "Follow up @file^"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }

        model.updatePickerFilter("new-id")
        model.updatePickerFilter("new-id.")

        await waitUntil {
            model.plainDraft == "Follow up @file:new-id"
                && model.statusText == "Changed @file^new-id to @file:new-id"
        }
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 22)
        XCTAssertFalse(model.pickerVisible)
    }

    func testBlockIDNewIDCommaTypeThroughSwitchesColonToPlus() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.applyNativeRewriteEdit = { _ in true }
        model.plainDraft = "Follow up @file:"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }

        model.updatePickerFilter("new-id")
        model.updatePickerFilter("new-id,")

        await waitUntil {
            model.plainDraft == "Follow up @file+new-id"
                && model.statusText == "Changed @file:new-id to @file+new-id"
        }
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 22)
        XCTAssertFalse(model.pickerVisible)
    }

    func testBlockIDNewIDCommaTypeThroughSwitchesCaretToPlus() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.applyNativeRewriteEdit = { _ in true }
        model.plainDraft = "Follow up @file^"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }

        model.updatePickerFilter("new-id")
        model.updatePickerFilter("new-id,")

        await waitUntil {
            model.plainDraft == "Follow up @file+new-id"
                && model.statusText == "Changed @file^new-id to @file+new-id"
        }
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 22)
        XCTAssertFalse(model.pickerVisible)
    }

    func testBlockIDNewIDDottedTypeThroughKeepsLiteralWhenBobDeclines() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_REWRITE_DOT_UNCHANGED": "1",
                ]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "Follow up @file:"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }

        model.updatePickerFilter("new-id")
        model.updatePickerFilter("new-id.")

        await waitUntil { model.plainDraft == "Follow up @file:new-id." }
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 23)
        XCTAssertFalse(model.pickerVisible)
    }

    func testBlockIDNewIDSealTypeThroughSealsTheProjectNote() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "Follow up @file^"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }

        // `@` is outside Bob's ID grammar, so it commits the ID and types the
        // seal into the editor, exactly as `+` used to.
        model.updatePickerFilter("new-id")
        model.updatePickerFilter("new-id@")

        XCTAssertEqual(model.plainDraft, "Follow up @file^new-id@")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 23)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.focusRequest.target, .editor)
    }

    func testBlockIDNewIDHashTypeThroughRequestsPomodoroName() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 0
        )
        model.plainDraft = "Follow up @file:"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }
        guard case .blockID(let context) = model.picker?.source else {
            XCTFail("expected a block-ID picker source")
            return
        }
        XCTAssertTrue(context.isNewIDMode)

        model.updatePickerFilter("new-id#")
        XCTAssertEqual(model.plainDraft, "Follow up @file:new-id#")
        await waitUntil { model.completionResponse?.context == "pomodoro_name" }

        XCTAssertFalse(model.pickerVisible)
        XCTAssertTrue(model.completionVisible)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 23 --format json -- Follow up @file:new-id#"))
    }

    func testBlockIDNewIDMidPartEditShowsChip() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "Follow up @file^new-id"
        model.editorTextDidChange(cursorUTF8Offset: 18)
        await waitUntil { model.pickerChipVisible }

        XCTAssertFalse(model.pickerVisible)
        XCTAssertNil(model.completionResponse)
        guard case .blockID = model.pickerChip?.source else {
            XCTFail("expected a block-ID chip source")
            return
        }
    }

    func testBlockIDLinkEditAfterAcceptShowsChipWithoutReopening() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "@file:"
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.updatePickerFilter("rea")
        await model.waitForPickerPresentationForTests()
        model.acceptSelectedPickerRow(submitAfterInsert: false)
        await waitUntil {
            if case .ready(let preview) = model.previewState {
                return preview.kind == "pomodoro_link"
            }
            return false
        }

        model.plainDraft = "@file:rea"
        model.editorTextDidChange(cursorUTF8Offset: 9)
        await waitUntil { model.pickerChipVisible }

        XCTAssertFalse(model.pickerVisible)
        guard case .blockID = model.pickerChip?.source else {
            XCTFail("expected a block-ID chip source")
            return
        }
    }

    func testBlockIDLinkDeletingWholeIDShowsChip() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "@file:ready"
        model.editorTextDidChange(cursorUTF8Offset: 11)
        await waitUntil {
            if case .ready(let preview) = model.previewState {
                return preview.kind == "pomodoro_link"
            }
            return false
        }
        await waitUntil { model.analysisBaselineForTesting == "@file:ready" }
        XCTAssertFalse(model.pickerVisible)

        model.plainDraft = "@file:"
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerChipVisible }

        XCTAssertFalse(model.pickerVisible)
        guard case .blockID = model.pickerChip?.source else {
            XCTFail("expected a block-ID chip source")
            return
        }
    }

    func testBlockIDNewIDTypeThroughThenDeleteSpaceShowsChip() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "Follow up @file^"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }

        model.updatePickerFilter("new-id ")
        XCTAssertEqual(model.plainDraft, "Follow up @file^new-id ")
        await waitUntil {
            if case .ready = model.previewState {
                return true
            }
            return false
        }

        model.plainDraft = "Follow up @file^new-id"
        model.editorTextDidChange(cursorUTF8Offset: 22)
        await waitUntil { model.pickerChipVisible }

        XCTAssertFalse(model.pickerVisible)
        guard case .blockID = model.pickerChip?.source else {
            XCTFail("expected a block-ID chip source")
            return
        }
    }

    func testBlockIDStaleChipRerunsAndOpensPicker() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "@file:ready"
        model.editorTextDidChange(cursorUTF8Offset: 11)
        await waitUntil {
            if case .ready(let preview) = model.previewState {
                return preview.kind == "pomodoro_link"
            }
            return false
        }
        // Preview can settle before editAnalysisBaseline; a stale baseline
        // treats `:` as newly typed and auto-opens the picker instead of the chip.
        await waitUntil { model.analysisBaselineForTesting == "@file:ready" }

        model.plainDraft = "@file:"
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerChipVisible }

        model.plainDraft = "@file:rea"
        model.openPickerFromChip()
        await waitUntil { model.pickerVisible }
        XCTAssertEqual(model.picker?.filterText, "rea")
    }

    func testBlockIDTypedSeparatorAfterSettledRouteOpensPicker() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "file",
                    name: "file",
                    label: "file.md",
                    kind: "area",
                    relativePath: "file.md"
                ),
            ]
        )
        model.plainDraft = "@file"
        model.editorTextDidChange(cursorUTF8Offset: 5)
        await waitUntil { model.completionResponse?.context == "route" }

        model.plainDraft = "@file:"
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerVisible }
    }

    func testBlockIDBurstIncludingSeparatorAfterSettledRouteOpensFilteredPicker() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "file",
                    name: "file",
                    label: "file.md",
                    kind: "area",
                    relativePath: "file.md"
                ),
            ]
        )
        model.plainDraft = "@file"
        model.editorTextDidChange(cursorUTF8Offset: 5)
        await waitUntil { model.completionResponse?.context == "route" }

        model.plainDraft = "@file:rea"
        model.editorTextDidChange(cursorUTF8Offset: 9)
        await waitUntil { model.pickerVisible }
        XCTAssertEqual(model.picker?.filterText, "rea")
    }

    func testBlockIDChildLineMarkerOpensAtGlobalRange() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        let draft = "Parent\n- child @file^"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: 21)
        await waitUntil { model.pickerVisible }

        XCTAssertEqual(model.picker?.replacementRange, CaptureRange(start: 21, end: 21))
        XCTAssertNil(model.completionResponse)
        guard case .blockID = model.picker?.source else {
            XCTFail("expected a block-ID picker source")
            return
        }
    }

    func testBlockIDBatchSecondItemOpensAtGlobalRange() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        let draft = "First @cash\n\nSecond @file^"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: 26)
        await waitUntil { model.pickerVisible }

        XCTAssertEqual(model.picker?.replacementRange, CaptureRange(start: 26, end: 26))
        XCTAssertNil(model.completionResponse)
        guard case .blockID = model.picker?.source else {
            XCTFail("expected a block-ID picker source")
            return
        }
    }

    func testBlockIDEscapeSuppressesAndChipReopens() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "@file:"
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerVisible }

        model.escapePicker()
        await waitUntil { model.pickerChipVisible }
        XCTAssertFalse(model.pickerVisible)

        // Further edits of the same token show the chip, not the picker.
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerChipVisible }
        XCTAssertFalse(model.pickerVisible)

        // The chip reopens the picker from its snapshot without a fetch.
        model.openPickerFromChip()
        XCTAssertTrue(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)
        XCTAssertEqual(model.picker?.candidates.count, 3)
    }

    func testBlockIDLinkBackspaceRemovesTriggerAndResumesRoutes() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 0
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "file",
                    name: "file",
                    label: "file.md",
                    kind: "area",
                    relativePath: "file.md"
                ),
            ]
        )

        model.plainDraft = "@file:"
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerVisible }

        model.removePickerTrigger()
        XCTAssertEqual(model.plainDraft, "@file")
        XCTAssertFalse(model.pickerVisible)
        await waitUntil { model.completionResponse?.context == "route" }
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "file")
    }

    func testBlockIDNewIDBackspaceRemovesTrigger() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "Follow up @file^"
        model.editorTextDidChange(cursorUTF8Offset: 16)
        await waitUntil { model.pickerVisible }

        model.removePickerTrigger()
        XCTAssertEqual(model.plainDraft, "Follow up @file")
        XCTAssertFalse(model.pickerVisible)
    }

    func testBlockIDAcceptAfterDraftChangeRefusesStaleDraft() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "@file:"
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        model.plainDraft = "@file:rea"
        model.acceptSelectedPickerRow(submitAfterInsert: false)

        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.statusText, "Draft changed — reopen the task picker")
        XCTAssertEqual(model.plainDraft, "@file:rea")
    }

    func testBlockIDOlderBobWithoutFieldOpensLinkWithoutNewIDRow() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "@old:"
        model.editorTextDidChange(cursorUTF8Offset: 5)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        XCTAssertNil(model.completionResponse)
        guard case .blockID(let context) = model.picker?.source else {
            XCTFail("expected a block-ID picker source")
            return
        }
        XCTAssertNil(context.field)
        XCTAssertFalse(context.isNewIDMode)
        XCTAssertEqual(model.picker?.source.filterPlaceholder, "Filter old.md tasks")

        model.updatePickerFilter("legacy")
        await model.waitForPickerPresentationForTests()
        XCTAssertFalse(
            model.pickerPresentation?.orderedRowIDs.contains(where: { $0.hasPrefix("blockid-new:") }) == true
        )
        XCTAssertTrue(model.pickerPresentation?.orderedRowIDs.contains("legacy-one") == true)
    }

    func testBlockIDHideClosesPickerAndReshowReopens() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "@file:"
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.pickerVisible }

        model.prepareForDismissal()
        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)
        XCTAssertFalse(model.editorInputLocked)

        model.prepareForPresentation()
        await waitUntil { model.pickerVisible }
    }

    func testAcceptingPomodoroNameAfterCaretLinkPreservesStartSuffix() {
        let model = CapturePanelModel()
        model.plainDraft = "^sase:deep-fix#bu=3"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 16,
            replacement: CaptureRange(start: 15, end: 17),
            context: "pomodoro_name",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "bugs",
                    taskRef: "8:49ff9cb6",
                    statusSymbol: " ",
                    childCount: 1,
                    name: "BUGS",
                    requiresName: false,
                    line: 8,
                    placeholder: true,
                    isCurrent: false
                ),
            ]
        )
        model.selectedCompletionIndex = 0

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, "^sase:deep-fix#bugs=3")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 19)
        XCTAssertNil(model.completionResponse)
        XCTAssertNil(model.pomodoroNamePrompt)
    }

    func testLinkPreviewUsesLinkActionAndLinkFooter() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "^sase:deep-fix"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready(let preview) = model.previewState {
                return preview.kind == "pomodoro_link"
            }
            return false
        }

        XCTAssertNil(model.togglePresentation)
        let link = try XCTUnwrap(model.linkPresentation)
        XCTAssertEqual(link.transitionText, "[*] already Next  #task Fix deep bug")
        XCTAssertEqual(link.ledgerText, "Task Link already in BUGS; no ledger change.")
        XCTAssertEqual(model.primaryActionTitle, "Link")
        XCTAssertTrue(model.statusText.hasPrefix("Would link \u{2192}"))
    }

    func testClosePresentationUsesBobSummaryAndOffersCloseFooterAction() throws {
        let close = try closeSuccessFixture("pomodoro-close-worked.json")
        let model = CapturePanelModel()
        model.previewResult = close
        model.previewResults = [close]

        XCTAssertEqual(model.closePresentation?.variant, .session)
        XCTAssertEqual(model.closePresentation?.title, "Close CAPTURE")
        XCTAssertEqual(model.closePresentation?.sessionText, "0920-0950 → 0920-0940 · 20m")
        XCTAssertEqual(model.closePresentation?.timingText, "13m early")
        XCTAssertEqual(model.closePresentation?.destinationText, "2026/20260928.md · line 5")
        XCTAssertEqual(model.primaryActionTitle, "Close")
    }

    func testCloseLivePreviewAndSubmitUseCloseArgvFooterAndStatus() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "x"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.closePresentation?.variant, .session)
        XCTAssertEqual(model.primaryActionTitle, "Close")
        XCTAssertEqual(
            model.statusText,
            "Would close CAPTURE · 1 started · 3 Work Log entries"
        )

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(
            model.statusText,
            "Closed CAPTURE · 1 started · 3 Work Log entries"
        )
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- \(draft)"))
        XCTAssertTrue(record.contains("argv=capture --format json --refuse-override -- \(draft)"))
    }

    func testFailedCloseDryRunClearsStaleCard() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        // A live close card is showing; then the draft becomes `x3`, whose
        // dry run fails because `x3` names task 3, but CAPTURE has 2 numbered
        // Task Links (1–2). The stale card must go away with the red error.
        model.plainDraft = "x"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }
        XCTAssertNotNil(model.closePresentation)

        model.plainDraft = "x3"
        model.editorTextDidChange(cursorUTF8Offset: 2)
        await waitUntil {
            if case .failed = model.previewState { return true }
            return false
        }

        XCTAssertNil(model.closePresentation)
        XCTAssertNil(model.sessionStartPresentation)
        XCTAssertNil(model.previewResult)
        XCTAssertTrue(model.previewResults.isEmpty)
        XCTAssertNil(model.previewGlobalDestination)
        XCTAssertEqual(model.primaryActionTitle, "Capture")
    }

    func testClosePendingTrimRemovesDanglingSeparators() {
        let comma = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "x1,",
            body: "x1,",
            mode: "incomplete",
            needs: ["pomodoro_close_task"],
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_close"),
                CaptureSpan(start: 1, end: 2, kind: "pomodoro_close_in_progress"),
                CaptureSpan(start: 2, end: 3, kind: "interactive_placeholder"),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: comma, draft: "x1,")?.trimmed,
            "x1"
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: comma, draft: "x1,")?.separator,
            ","
        )

        // Legacy older-Bob shape: `=x!` used to dangle. Updated Bob reports
        // it valid; the trim helper keeps supporting the stale response.
        let bang = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "=x!",
            body: "=x!",
            mode: "incomplete",
            needs: ["pomodoro_close_task"],
            spans: [
                CaptureSpan(start: 0, end: 2, kind: "pomodoro_close"),
                CaptureSpan(start: 2, end: 3, kind: "interactive_placeholder"),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: bang, draft: "=x!")?.trimmed,
            "=x"
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: bang, draft: "=x!")?.separator,
            "!"
        )

        let tilde = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "x1~",
            body: "x1~",
            mode: "incomplete",
            needs: ["pomodoro_close_task"],
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_close"),
                CaptureSpan(start: 1, end: 2, kind: "pomodoro_close_in_progress"),
                CaptureSpan(start: 2, end: 3, kind: "interactive_placeholder"),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: tilde, draft: "x1~")?.trimmed,
            "x1"
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: tilde, draft: "x1~")?.separator,
            "~"
        )
    }

    func testClosePendingTrimIgnoresValidDrafts() {
        let valid = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "x1",
            body: "x1",
            mode: "pomodoro_close",
            needs: [],
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_close"),
                CaptureSpan(start: 1, end: 2, kind: "pomodoro_close_in_progress"),
            ]
        )
        XCTAssertNil(CapturePanelModel.closePendingTrim(in: valid, draft: "x1"))
    }

    func testBareXSelectionPreviewSubmitsUntouchedDraft() async throws {
        // Bare x selections get an immediate dry-run and enable Close;
        // submission sends the exact original argv.
        let cases: [(draft: String, pullInSupported: Bool?, writeArgv: String)] = [
            ("x*", nil, "argv=capture --format json --refuse-override -- x*"),
            ("x!", nil, "argv=capture --format json --refuse-override -- x!"),
            ("x*2", nil, "argv=capture --format json --refuse-override -- x*2"),
            (
                "x*!2",
                true,
                "argv=capture --format json --require-pull-in-choice --refuse-override -- x*!2"
            ),
        ]
        for testCase in cases {
            let draft = testCase.draft
            let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let model = CapturePanelModel(debounceNanoseconds: 0)
            model.processClient = BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            )
            model.plainDraft = draft
            model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
            await waitUntil {
                if case .ready = model.previewState { return true }
                return false
            }
            XCTAssertEqual(model.primaryActionTitle, "Close", "\(draft)")
            XCTAssertNotNil(model.closePresentation, "\(draft)")
            XCTAssertNil(model.pickerPresentation, "\(draft): no completion picker")
            XCTAssertEqual(
                model.previewResult?.pullIn?.supported,
                testCase.pullInSupported,
                "\(draft): preview capability must match the independent fixture expectation"
            )
            model.installCompatibleCaptureGrammarForTests()
            model.submit(openAfterCapture: false)
            await waitUntil { !model.isSubmitting }
            let record = try String(contentsOf: recordURL)
            let invocations = record.split(separator: "\n")
                .filter { $0.hasPrefix("argv=capture --") && !$0.contains("--dry-run") }
                .map(String.init)
            XCTAssertEqual(invocations, [testCase.writeArgv], "\(draft)\n\(record)")
            XCTAssertTrue(
                record.contains("argv=capture --dry-run --no-clip --format json -- \(draft)"),
                "\(draft)\n\(record)"
            )
            XCTAssertNil(model.errorMessage, "\(draft): submission succeeds\n\(record)")
            XCTAssertEqual(model.plainDraft, "", "\(draft): successful submit clears the draft")
        }
    }

    func testPastSegmentSubmitGuardsPreviewWindowsAndRefreshesOnRefusal() async throws {
        let draft = "x=2~1!"
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_PARSE_FIXTURE": "pomodoro-past-parse-segment.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_FIRST_FIXTURE": "pomodoro-past-preview-segment-repair.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_NEXT_FIXTURE": "pomodoro-past-preview-segment-repair.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": "0.3",
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": "{\"ok\":false,\"error\":\"your timeline changed since the preview: x=2~1! now means 0830-0840\",\"code\":\"pomodoro_past_windows_changed\"}",
                "FAKE_BOB_CAPTURE_WRITE_EXIT": "1",
            ]
        )
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)

        await waitUntil {
            model.previewOutputsDraft == draft && !model.isPreviewing
                && model.previewResult?.pomodoroPast?.segment?.index == 1
        }
        XCTAssertTrue(model.captureGrammarAllowsSubmit)
        model.submit(openAfterCapture: false)

        await waitUntil { model.errorCode == "pomodoro_past_windows_changed" }
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(
            model.errorMessage,
            "your timeline changed since the preview: x=2~1! now means 0830-0840"
        )
        XCTAssertNotNil(model.previewState.heldSuccess)
        XCTAssertNotEqual(model.previewState, .loading)

        await waitUntil {
            let record = try? String(contentsOf: recordURL, encoding: .utf8)
            return (record?.components(separatedBy: "argv=capture --dry-run").count ?? 1) >= 3
        }
        await waitUntil {
            model.previewOutputsDraft == draft && !model.isPreviewing
                && model.previewResult?.pomodoroPast?.segment?.index == 1
        }
        await waitUntil {
            guard let record = try? String(contentsOf: recordURL) else {
                return false
            }
            return record.components(separatedBy: "argv=capture --dry-run").count - 1 == 2
        }
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("--expect-past-windows 0830-0840"), record)
        XCTAssertTrue(record.contains("-- \(draft)"), record)
        let dryRuns = record.components(separatedBy: "argv=capture --dry-run").count - 1
        XCTAssertEqual(dryRuns, 2, record)
        XCTAssertEqual(model.plainDraft, draft)
    }

    func testInvalidBareXSelectionBlocksSubmissionAndClearsStaleCard() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = "x*"
        model.editorTextDidChange(cursorUTF8Offset: 2)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }
        XCTAssertNotNil(model.closePresentation)
        // A malformed selection cannot submit and clears the stale card.
        model.plainDraft = "x*abc"
        model.editorTextDidChange(cursorUTF8Offset: 5)
        await waitUntil {
            if case .failed = model.previewState { return true }
            return false
        }
        XCTAssertNil(model.closePresentation)
        // A genuinely incomplete draft disables submission with a pending card.
        model.plainDraft = "x*1,"
        model.editorTextDidChange(cursorUTF8Offset: 4)
        await waitUntil {
            model.closePendingText != nil
                && model.primaryActionTitle == "Close"
                && model.previewOutputsDraft == "x*1"
                && !model.isPreviewing
        }
        XCTAssertEqual(model.closePendingText, "Type a task number after ,")
        XCTAssertTrue(model.isClosePending)
        XCTAssertEqual(model.closePendingAction, "Close")
        XCTAssertEqual(model.statusText, "Type a task number after , — Close is disabled")
        // The trimmed preview cannot authorize the full draft, but the
        // disabled primary button still names the pending Close verb.
        XCTAssertEqual(model.primaryActionTitle, "Close")
        XCTAssertFalse(model.previewAuthorizesActions)

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        XCTAssertFalse(model.isSubmitting)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- x*1\n"))
        XCTAssertFalse(record.contains("argv=capture --format json --refuse-override -- x*1,"))
    }

    func testClosePendingTrimTrimsOnlyNeedingItems() {
        let draft = "x1\n\nx2,"
        // Byte ranges: item 0 is [0, 2), item 1 is [4, 7); the placeholder
        // covers the dangling comma at [6, 7).
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: "",
            mode: "incomplete",
            spans: [
                CaptureSpan(start: 4, end: 5, kind: "pomodoro_close"),
                CaptureSpan(start: 5, end: 6, kind: "pomodoro_close_in_progress"),
                CaptureSpan(start: 6, end: 7, kind: "interactive_placeholder"),
            ],
            items: [
                CaptureParseItem(
                    index: 0,
                    range: CaptureRange(start: 0, end: 2),
                    lineStart: 1,
                    lineEnd: 1,
                    body: "x1",
                    mode: "pomodoro_close"
                ),
                CaptureParseItem(
                    index: 1,
                    range: CaptureRange(start: 4, end: 7),
                    lineStart: 3,
                    lineEnd: 3,
                    body: "x2,",
                    mode: "incomplete",
                    needs: ["pomodoro_close_task"]
                ),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: parse, draft: draft)?.trimmed,
            "x1\n\nx2"
        )
    }

    func testClosePendingTrimBailsWhenPlaceholderShapeIsUnexpected() {
        // A placeholder outside the needing item's range is not the dangling
        // separator: preview the draft exactly as today.
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "x1,",
            body: "x1,",
            mode: "incomplete",
            needs: ["pomodoro_close_task"],
            spans: [CaptureSpan(start: 0, end: 1, kind: "interactive_placeholder")],
            items: [
                CaptureParseItem(
                    index: 0,
                    range: CaptureRange(start: 2, end: 4),
                    lineStart: 1,
                    lineEnd: 1,
                    body: ",",
                    mode: "incomplete",
                    needs: ["pomodoro_close_task"]
                )
            ]
        )
        XCTAssertNil(CapturePanelModel.closePendingTrim(in: parse, draft: "x1,"))
    }

    func testStartPendingTrimRemovesDanglingTildeAndComma() {
        let tilde = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "=~",
            body: "=~",
            mode: "incomplete",
            needs: ["pomodoro_start_task"],
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_start"),
                CaptureSpan(start: 1, end: 2, kind: "interactive_placeholder"),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: tilde, draft: "=~")?.trimmed,
            "="
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: tilde, draft: "=~")?.separator,
            "~"
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: tilde, draft: "=~")?.action,
            "Start"
        )

        let comma = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "=~2,",
            body: "=~2,",
            mode: "incomplete",
            needs: ["pomodoro_start_task"],
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_start"),
                CaptureSpan(start: 1, end: 3, kind: "pomodoro_start_drop"),
                CaptureSpan(start: 3, end: 4, kind: "interactive_placeholder"),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: comma, draft: "=~2,")?.trimmed,
            "=~2"
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: comma, draft: "=~2,")?.separator,
            ","
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: comma, draft: "=~2,")?.action,
            "Start"
        )
    }

    func testStartPendingTrimTrimsChainPerItem() {
        // `x =~`: item 0 is a valid close, item 1 dangles on `~`. Only the
        // start item trims, and the pending action names Start.
        let draft = "x =~"
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: "",
            mode: "incomplete",
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_close"),
                CaptureSpan(start: 2, end: 3, kind: "pomodoro_start"),
                CaptureSpan(start: 3, end: 4, kind: "interactive_placeholder"),
            ],
            items: [
                CaptureParseItem(
                    index: 0,
                    range: CaptureRange(start: 0, end: 1),
                    lineStart: 1,
                    lineEnd: 1,
                    body: "x",
                    mode: "pomodoro_close"
                ),
                CaptureParseItem(
                    index: 1,
                    range: CaptureRange(start: 2, end: 4),
                    lineStart: 1,
                    lineEnd: 1,
                    body: "=~",
                    mode: "incomplete",
                    needs: ["pomodoro_start_task"]
                ),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: parse, draft: draft)?.trimmed,
            "x ="
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: parse, draft: draft)?.action,
            "Start"
        )
    }

    func testMixedPendingTrimKeepsCloseAction() {
        // Both a close list and a start list dangle: the pending verb stays
        // Close, preserving today's behavior whenever a close is involved.
        let draft = "x1, =~"
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: "",
            mode: "incomplete",
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_close"),
                CaptureSpan(start: 1, end: 2, kind: "pomodoro_close_in_progress"),
                CaptureSpan(start: 2, end: 3, kind: "interactive_placeholder"),
                CaptureSpan(start: 4, end: 5, kind: "pomodoro_start"),
                CaptureSpan(start: 5, end: 6, kind: "interactive_placeholder"),
            ],
            items: [
                CaptureParseItem(
                    index: 0,
                    range: CaptureRange(start: 0, end: 3),
                    lineStart: 1,
                    lineEnd: 1,
                    body: "x1,",
                    mode: "incomplete",
                    needs: ["pomodoro_close_task"]
                ),
                CaptureParseItem(
                    index: 1,
                    range: CaptureRange(start: 4, end: 6),
                    lineStart: 1,
                    lineEnd: 1,
                    body: "=~",
                    mode: "incomplete",
                    needs: ["pomodoro_start_task"]
                ),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: parse, draft: draft)?.trimmed,
            "x1 ="
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: parse, draft: draft)?.action,
            "Close"
        )
    }

    func testLogPendingTrimRemovesDanglingBullet() {
        // Real `bob capture-parse` output for `x` plus `- 1`: the number
        // under the placeholder is removed, leaving a `-` placeholder row.
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "x\n- 1",
            body: "x",
            mode: "incomplete",
            needs: ["pomodoro_close_log_text"],
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_close"),
                CaptureSpan(start: 4, end: 5, kind: "interactive_placeholder"),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: parse, draft: "x\n- 1")?.trimmed,
            "x\n-"
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: parse, draft: "x\n- 1")?.separator,
            "1"
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: parse, draft: "x\n- 1")?.action,
            "Close"
        )
    }

    func testLogPendingTrimRemovesDanglingInlineNumber() {
        // Real `bob capture-parse` output for `x 2`: the numeric
        // `interactive_placeholder` is removed, leaving `x`.
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "x 2",
            body: "x 2",
            mode: "incomplete",
            needs: ["pomodoro_close_log_text"],
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_close"),
                CaptureSpan(start: 2, end: 3, kind: "interactive_placeholder"),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: parse, draft: "x 2")?.trimmed,
            "x"
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: parse, draft: "x 2")?.separator,
            "2"
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: parse, draft: "x 2")?.action,
            "Close"
        )
        // `x1,3 3` trims to the bare selection.
        let explicit = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "x1,3 3",
            body: "x1,3 3",
            mode: "incomplete",
            needs: ["pomodoro_close_log_text"],
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_close"),
                CaptureSpan(start: 1, end: 4, kind: "pomodoro_close_in_progress"),
                CaptureSpan(start: 5, end: 6, kind: "interactive_placeholder"),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: explicit, draft: "x1,3 3")?.trimmed,
            "x1,3"
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: explicit, draft: "x1,3 3")?.separator,
            "3"
        )
        // `x 2 =` trims to `x  =`, which bob reads as the chain `x =`.
        // Real `bob capture-parse` output: the owner item dangles with the
        // trail start as its sibling.
        let chained = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "x 2 =",
            body: "x 2",
            mode: "incomplete",
            needs: ["pomodoro_close_log_text"],
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_close"),
                CaptureSpan(start: 2, end: 3, kind: "interactive_placeholder"),
                CaptureSpan(start: 5, end: 6, kind: "pomodoro_start"),
            ],
            items: [
                CaptureParseItem(
                    index: 1,
                    range: CaptureRange(start: 0, end: 3),
                    lineStart: 1,
                    lineEnd: 1,
                    body: "x 2",
                    mode: "incomplete",
                    needs: ["pomodoro_close_log_text"]
                ),
                CaptureParseItem(
                    index: 2,
                    range: CaptureRange(start: 4, end: 5),
                    lineStart: 1,
                    lineEnd: 1,
                    body: "=",
                    mode: "pomodoro_start"
                ),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: chained, draft: "x 2 =")?.trimmed,
            "x  ="
        )
    }

    func testLogPendingTrimRemovesMidDraftDanglingBullets() {
        // A dangling bullet between complete entries trims to a placeholder
        // row: `x\n- 2 a\n- 1` and `x\n- 1\n- 2 a` both keep the complete
        // entry and leave a `-` row for the dangling one.
        let final = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "x\n- 2 a\n- 1",
            body: "x",
            mode: "incomplete",
            needs: ["pomodoro_close_log_text"],
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_close"),
                CaptureSpan(start: 4, end: 5, kind: "pomodoro_close_log_index"),
                CaptureSpan(start: 10, end: 11, kind: "interactive_placeholder"),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: final, draft: "x\n- 2 a\n- 1")?.trimmed,
            "x\n- 2 a\n-"
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: final, draft: "x\n- 2 a\n- 1")?.separator,
            "1"
        )
        let mid = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "x\n- 1\n- 2 a",
            body: "x",
            mode: "incomplete",
            needs: ["pomodoro_close_log_text"],
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_close"),
                CaptureSpan(start: 4, end: 5, kind: "interactive_placeholder"),
                CaptureSpan(start: 8, end: 9, kind: "pomodoro_close_log_index"),
            ]
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: mid, draft: "x\n- 1\n- 2 a")?.trimmed,
            "x\n- \n- 2 a"
        )
        XCTAssertEqual(
            CapturePanelModel.closePendingTrim(in: mid, draft: "x\n- 1\n- 2 a")?.separator,
            "1"
        )
    }

    func testLogPendingTrimIgnoresValidLogDraft() {
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "x\n- 1 wired the lexer\n  - chose a hand-rolled lexer",
            body: "x",
            mode: "pomodoro_close",
            needs: [],
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_close"),
                CaptureSpan(start: 4, end: 5, kind: "pomodoro_close_log_index"),
            ]
        )
        XCTAssertNil(
            CapturePanelModel.closePendingTrim(
                in: parse,
                draft: "x\n- 1 wired the lexer\n  - chose a hand-rolled lexer"
            )
        )
    }

    func testStartPendingListPreviewsTrimmedDraftWithStartDisabled() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "=~"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            model.closePendingText != nil
                && model.primaryActionTitle == "Start"
                && model.previewOutputsDraft == "="
                && !model.isPreviewing
        }

        // The card previews the trimmed draft: the `=` lineup shows with its
        // teaching hint, the pending notice names the dangling separator,
        // and Start is off.
        XCTAssertEqual(model.closePendingText, "Type a task number after ~")
        XCTAssertEqual(model.closePendingAction, "Start")
        XCTAssertTrue(model.isClosePending)
        XCTAssertEqual(model.sessionStartPresentation?.title, "Start CAPTURE")
        XCTAssertEqual(
            model.sessionStartPresentation?.teachingHint?.text,
            "Type ~2 to drop task 2 · #name to start a specific Pomodoro"
        )
        XCTAssertEqual(model.statusText, "Type a task number after ~ — Start is disabled")
        // The trimmed preview cannot authorize the full draft, but the
        // disabled primary button still names the pending Start verb.
        XCTAssertEqual(model.primaryActionTitle, "Start")
        XCTAssertFalse(model.previewAuthorizesActions)

        // The real draft is never submitted: submit explains why and stops.
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        XCTAssertFalse(model.isSubmitting)
        XCTAssertEqual(model.statusText, "Type a task number after ~ — Start is disabled")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- =\n"))
        XCTAssertFalse(record.contains("argv=capture --format json --refuse-override -- =~"))

        // Once the draft becomes valid again, the normal card returns.
        model.plainDraft = "=~2"
        model.editorTextDidChange(cursorUTF8Offset: 3)
        await waitUntil {
            if case .ready = model.previewState { return model.closePendingText == nil }
            return false
        }
        XCTAssertNil(model.closePendingText)
        XCTAssertEqual(model.closePendingAction, "Close")
        XCTAssertFalse(model.isClosePending)
        XCTAssertEqual(model.sessionStartPresentation?.dropSummary, "Dropped 2")
        XCTAssertEqual(
            model.statusText,
            "Would start CAPTURE 0945-1010 (25m) at line 5 · drops 2"
        )
    }

    func testClosePendingListPreviewsTrimmedDraftWithCloseDisabled() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "x1,"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            model.closePendingText != nil
                && model.primaryActionTitle == "Close"
                && model.previewOutputsDraft == "x1"
                && !model.isPreviewing
        }

        // The card previews the trimmed draft: the x1 outcome summary shows,
        // the pending notice names the dangling separator, and Close is off.
        XCTAssertEqual(model.closePendingText, "Type a task number after ,")
        XCTAssertTrue(model.isClosePending)
        XCTAssertEqual(model.closePresentation?.selectionSummary, "In progress 1 · Deferred 2")
        XCTAssertEqual(model.statusText, "Type a task number after , — Close is disabled")
        // The trimmed preview cannot authorize the full draft, but the
        // disabled primary button still names the pending Close verb.
        XCTAssertEqual(model.primaryActionTitle, "Close")
        XCTAssertFalse(model.previewAuthorizesActions)

        // The real draft is never submitted: submit explains why and stops.
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        XCTAssertFalse(model.isSubmitting)
        XCTAssertEqual(model.statusText, "Type a task number after , — Close is disabled")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- x1\n"))
        XCTAssertFalse(record.contains("argv=capture --format json --refuse-override -- x1,"))

        // Once the draft becomes valid again, the normal card returns.
        model.plainDraft = "x1"
        model.editorTextDidChange(cursorUTF8Offset: 2)
        await waitUntil {
            if case .ready = model.previewState { return model.closePendingText == nil }
            return false
        }
        XCTAssertNil(model.closePendingText)
        XCTAssertFalse(model.isClosePending)
        XCTAssertEqual(model.closePresentation?.selectionSummary, "In progress 1 · Deferred 2")
        XCTAssertEqual(
            model.statusText,
            "Would close CAPTURE · 1 started · 3 Work Log entries"
        )
    }

    func testLogPendingPreviewsTrimmedDraftWithCloseDisabled() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "x\n- 1"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil { model.closePendingText != nil }
        await waitUntil { model.previewOutputsDraft == "x\n-" && !model.isPreviewing }

        XCTAssertEqual(model.closePendingText, "Type the Work Log entry for task 1")
        XCTAssertTrue(model.isClosePending)
        XCTAssertEqual(model.closePendingAction, "Close")
        XCTAssertEqual(model.previewOutputsDraft, "x\n-")
        XCTAssertEqual(
            model.statusText,
            "Type the Work Log entry for task 1 — Close is disabled"
        )
        // The trimmed preview cannot authorize the full draft, but the
        // disabled primary button still names the pending Close verb.
        XCTAssertEqual(model.primaryActionTitle, "Close")
        XCTAssertFalse(model.previewAuthorizesActions)

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        XCTAssertFalse(model.isSubmitting)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- x\n"))
        XCTAssertFalse(record.contains("argv=capture --format json --refuse-override -- x\n- 1"))
    }

    func testUnnumberedDraftPreviewsWithoutPendingTrimAndKeepsCloseEnabled() async throws {
        // Unnumbered bullets are complete entries, not dangling ones: the
        // real `bob capture-parse` output carries no placeholder, so no
        // pending trim applies and Close stays enabled.
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let parseData = try Data(
            contentsOf: fixtures.appendingPathComponent("pomodoro-close-parse-log-unresolved.json")
        )
        let parse = try JSONDecoder().decode(CaptureParseResponse.self, from: parseData)
        let draft = "x\n- wired the lexer\n- sketched the URL parser"
        XCTAssertNil(CapturePanelModel.closePendingTrim(in: parse, draft: draft))

        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }
        XCTAssertNil(model.closePendingText)
        XCTAssertFalse(model.isClosePending)
        XCTAssertEqual(model.primaryActionTitle, "Close")
        let rows = try XCTUnwrap(model.closePresentation?.taskRows)
        XCTAssertEqual(
            rows.first(where: { $0.index == 1 })?.typedWorkLogPreviews,
            ["wired the lexer"]
        )
        XCTAssertEqual(
            rows.first(where: { $0.index == 2 })?.typedWorkLogPreviews,
            ["sketched the URL parser"]
        )
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture --dry-run --no-clip --format json -- x\n- wired the lexer\n- sketched the URL parser"
            )
        )
    }

    func testMixedDraftSurfacesBobDiagnostic() async throws {
        // A numbered bullet after an unnumbered one fails the live parse
        // with Bob's diagnostic and clears the stale card.
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "x\n- foo\n- 2 bar"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .failed = model.previewState { return true }
            return false
        }
        XCTAssertNil(model.closePresentation)
    }

    func testStartPresentationUsesBobSummaryAndOffersStartFooterAction() throws {
        let start = try startSuccessFixture("pomodoro-start-next.json")
        let model = CapturePanelModel()
        model.previewResult = start
        model.previewResults = [start]

        XCTAssertEqual(model.sessionStartPresentation?.title, "Started CAPTURE")
        XCTAssertEqual(
            model.sessionStartPresentation?.destinationText,
            "2026/20260928.md · line 4"
        )
        XCTAssertEqual(model.sessionStartPresentation?.taskRows.count, 4)
        XCTAssertEqual(model.sessionStartPresentation?.visibleTaskRows.count, 4)
        XCTAssertEqual(model.sessionStartPresentation?.overflowTaskCount, 0)
        XCTAssertNil(model.closePresentation)
        XCTAssertEqual(model.primaryActionTitle, "Start")
    }

    func testStartLivePreviewAndSubmitUseStartArgvFooterAndStatus() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "="

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.sessionStartPresentation?.title, "Start CAPTURE")
        XCTAssertEqual(model.primaryActionTitle, "Start")
        XCTAssertEqual(
            model.statusText,
            "Would start CAPTURE 0945-1010 (25m) at line 4"
        )

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(
            model.statusText,
            "Started CAPTURE 0945-1010 (25m) at line 4"
        )
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- \(draft)"))
        XCTAssertTrue(record.contains("argv=capture --format json --refuse-override -- \(draft)"))
    }

    func testOverrideRestartPresentationUsesBobSummaryAndOffersRestartFooterAction() throws {
        let restart = try startSuccessFixture("pomodoro-start-override-restart.json")
        let model = CapturePanelModel()
        model.previewResult = restart
        model.previewResults = [restart]

        XCTAssertEqual(model.sessionStartPresentation?.variant, .restart)
        XCTAssertEqual(model.sessionStartPresentation?.title, "Restart CAPTURE")
        XCTAssertEqual(
            model.sessionStartPresentation?.statusText,
            "Would restart CAPTURE 0920-0945 → 0935-1000 (25m) at line 5"
        )
        XCTAssertEqual(model.primaryActionTitle, "Restart")
        XCTAssertTrue(model.primaryActionIsOverride)
    }

    func testOverrideSwapPresentationOffersSwapFooterAction() throws {
        let swap = try startSuccessFixture("pomodoro-start-override-swap-kept.json")
        let model = CapturePanelModel()
        model.previewResult = swap
        model.previewResults = [swap]

        XCTAssertEqual(model.sessionStartPresentation?.variant, .swap)
        XCTAssertEqual(model.sessionStartPresentation?.title, "Swap in BUGS")
        XCTAssertEqual(model.primaryActionTitle, "Swap")
        XCTAssertTrue(model.primaryActionIsOverride)
    }

    func testPlainStartPresentationDoesNotTintOverride() throws {
        let start = try startSuccessFixture("pomodoro-start-next.json")
        let model = CapturePanelModel()
        model.previewResult = start
        model.previewResults = [start]

        XCTAssertEqual(model.sessionStartPresentation?.variant, .start)
        XCTAssertEqual(model.primaryActionTitle, "Start")
        XCTAssertFalse(model.primaryActionIsOverride)
    }

    func testOverrideRestartLivePreviewAndSubmitUseRestartArgvFooterAndStatus() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_POMODORO_RUNNING": "1",
            ]
        )
        let draft = "="

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }
        XCTAssertEqual(model.previewResult?.pullIn?.supported, true, "\(draft)")

        XCTAssertEqual(model.sessionStartPresentation?.title, "Restart CAPTURE")
        XCTAssertEqual(model.primaryActionTitle, "Restart")
        XCTAssertEqual(
            model.statusText,
            "Would restart CAPTURE 0920-0945 → 0935-1000 (25m) at line 5"
        )

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(
            model.statusText,
            "Restarted CAPTURE 0920-0945 → 0935-1000 (25m) at line 5"
        )
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- \(draft)"))
        let invocations = record.split(separator: "\n")
            .filter { $0.hasPrefix("argv=capture --") && !$0.contains("--dry-run") }
            .map(String.init)
        XCTAssertEqual(
            invocations,
            ["argv=capture --format json --require-pull-in-choice -- ="],
            "\(draft)\n\(record)"
        )
        XCTAssertFalse(record.contains("--refuse-override"))
    }

    func testUnpreviewedEqualsSubmitSendsRefuseOverride() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: recordURL) }
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_POMODORO_RUNNING": "1",
            ]
        )
        model.plainDraft = "="

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --format json --refuse-override -- ="))
        XCTAssertFalse(record.contains("argv=capture --dry-run"))
    }

    func testOlderBobRetriesSubmitWithoutRefuseOverride() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: recordURL) }
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_POMODORO_RUNNING": "1",
                "FAKE_BOB_REFUSE_OVERRIDE_FLAG_UNSUPPORTED": "1",
            ]
        )
        model.plainDraft = "="

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, "")
        XCTAssertTrue(model.processClient?.refuseOverrideKnownUnsupported == true)
        let record = try String(contentsOf: recordURL)
        let invocations = record.split(separator: "\n").filter { $0.hasPrefix("argv=capture --") }
        XCTAssertEqual(invocations.count, 2, record)
        guard invocations.count == 2 else { return }
        XCTAssertTrue(invocations[0].contains("--refuse-override"))
        XCTAssertFalse(invocations[1].contains("--refuse-override"))
    }

    func testUnpreviewedOverrideRefusalKeepsDraftAndSecondReturnCommits() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: recordURL) }
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_OVERRIDE_REFUSAL": "1",
                "FAKE_BOB_POMODORO_RUNNING": "1",
            ]
        )
        model.plainDraft = "="

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.plainDraft, "=")
        XCTAssertTrue(model.primaryActionIsOverride)
        XCTAssertEqual(model.previewResult?.pullIn?.supported, true, "=")
        XCTAssertEqual(
            model.statusText,
            "A Pomodoro is running — review the override, then press Return again"
        )
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.errorCode)

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(
            model.statusText,
            "Restarted CAPTURE 0920-0945 → 0935-1000 (25m) at line 5"
        )
        let record = try String(contentsOf: recordURL, encoding: .utf8)
        let invocations = record.split(separator: "\n")
            .filter { $0.hasPrefix("argv=capture --") && !$0.contains("--dry-run") }
            .map(String.init)
        XCTAssertEqual(
            invocations,
            [
                "argv=capture --format json --refuse-override -- =",
                "argv=capture --format json --require-pull-in-choice -- =",
            ],
            "=\n\(record)"
        )
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- ="))
    }

    func testStaleOverridePreviewForAnotherDraftSendsRefuseOverride() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: recordURL) }
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_POMODORO_RUNNING": "1",
            ]
        )
        let previewed = "="
        model.plainDraft = previewed
        model.editorTextDidChange(cursorUTF8Offset: previewed.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }
        XCTAssertTrue(model.primaryActionIsOverride)

        let stale = "=#bugs"
        model.plainDraft = stale
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains("argv=capture --format json --refuse-override -- \(stale)")
        )
    }

    func testOverrideSwapLivePreviewUsesSwapFooterAndStatus() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "=#bugs"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.sessionStartPresentation?.title, "Swap in BUGS")
        XCTAssertEqual(model.primaryActionTitle, "Swap")
        XCTAssertEqual(
            model.statusText,
            "Would swap in BUGS 0920-0945 (takes over CAPTURE) at line 5"
        )
    }

    func testLivePreviewWithStartSwitchDraftKeepsBothItemsAndCaptureAction() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "x\n\n="

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(
            model.previewResults.map(\.kind),
            ["pomodoro_close", "pomodoro_start"]
        )
        XCTAssertNil(model.closePresentation)
        XCTAssertNil(model.sessionStartPresentation)
        // A batch never names a single-item action.
        XCTAssertEqual(model.primaryActionTitle, "Capture")

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.primaryActionTitle, "Capture")
        XCTAssertFalse(model.primaryActionIsOverride)
    }

    func testCountedRestartLivePreviewUsesRestartFooter() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "=3"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.sessionStartPresentation?.variant, .restart)
        XCTAssertEqual(model.sessionStartPresentation?.title, "Restart CAPTURE")
        XCTAssertEqual(model.primaryActionTitle, "Restart")
        XCTAssertTrue(model.primaryActionIsOverride)
    }

    func testNamedStartIncompleteDraftRequestsStartNameCompletion() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = "=#"
        model.editorTextDidChange(cursorUTF8Offset: 2)
        await waitUntil { model.completionResponse?.context == "pomodoro_start_name" }

        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(model.completionResponse?.candidates.count, 4)
        XCTAssertEqual(model.completionResponse?.candidates.first?.replacement, "bugs")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 2 --format json -- =#"))
    }

    func testNamedStartCountedIncompleteRequestsStartNameCompletion() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "=3#"
        model.editorTextDidChange(cursorUTF8Offset: 3)
        await waitUntil { model.completionResponse?.context == "pomodoro_start_name" }

        XCTAssertTrue(model.completionVisible)
    }

    func testNamedStartQueryRequestsStartNameCompletion() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "=#de"
        model.editorTextDidChange(cursorUTF8Offset: 4)
        await waitUntil { model.completionResponse?.context == "pomodoro_start_name" }

        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(model.completionResponse?.candidates.first?.replacement, "deep-work")
    }

    func testNamedStartChainTokenRequestsStartNameCompletion() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = "x =de"
        model.editorTextDidChange(cursorUTF8Offset: 5)
        await waitUntil { model.completionResponse?.context == "pomodoro_start_name" }

        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(
            model.completionResponse?.replacement,
            CaptureRange(start: 3, end: 5)
        )
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 5 --format json -- x =de"))
    }

    func testStartSuffixCaretRequestsNoCompletion() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        // A caret on the `=<X>` suffix offers no name completion: Bob is never
        // even asked. The dry run still runs and previews the counted restart.
        model.plainDraft = "=3"
        model.editorTextDidChange(cursorUTF8Offset: 2)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertNil(model.completionResponse)
        XCTAssertFalse(model.completionVisible)
        let record = try String(contentsOf: recordURL)
        XCTAssertFalse(record.contains("argv=capture-complete"))
    }

    func testNamedStartIncompleteShowsCalmStatusWithoutDryRun() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = "=#"
        model.editorTextDidChange(cursorUTF8Offset: 2)
        await waitUntil { model.completionResponse?.context == "pomodoro_start_name" }

        // An incomplete `=#` is a state, not an error: no doomed dry run, no
        // red error, just the calm status line — with the list kept open.
        XCTAssertEqual(model.previewState, .idle)
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.previewResult)
        XCTAssertTrue(model.previewResults.isEmpty)
        XCTAssertEqual(model.statusText, "Pick a Pomodoro to start, or type a new name")
        XCTAssertTrue(model.completionVisible)
        let record = try String(contentsOf: recordURL)
        XCTAssertFalse(record.contains("argv=capture --dry-run"))
    }

    func testNamedStartRunningVariantLeadsWithNextUpAndTrailsRunning() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_POMODORO_RUNNING": "1",
            ]
        )
        model.plainDraft = "=#"
        model.editorTextDidChange(cursorUTF8Offset: 2)
        await waitUntil { model.completionResponse?.context == "pomodoro_start_name" }

        XCTAssertEqual(model.completionResponse?.candidates.first?.replacement, "deep-work")
        XCTAssertEqual(model.completionResponse?.candidates.last?.replacement, "bugs")
        XCTAssertEqual(model.statusText, "Pick a Pomodoro to take over BUGS's 0840–0905")
        XCTAssertTrue(model.completionVisible)
    }

    func testOverridePickerKeepsStatusAndTakeoverRows() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_OVERRIDE": "1",
            ]
        )
        model.plainDraft = "=#"
        model.editorTextDidChange(cursorUTF8Offset: 2)
        await waitUntil { model.completionResponse?.context == "pomodoro_start_name" }

        // An incomplete `=#` is a state, not an error: the calm picker
        // status names the running session the pick would displace, with
        // the list kept open.
        XCTAssertEqual(model.previewState, .idle)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(
            model.statusText,
            "Pick a Pomodoro to take over CAPTURE's 0920–0945"
        )
        XCTAssertTrue(model.completionVisible)
        let candidates = try XCTUnwrap(model.completionResponse?.candidates)
        XCTAssertEqual(candidates.first?.replacement, "sase")
        XCTAssertEqual(candidates.last?.replacement, "capture")
        XCTAssertEqual(
            model.rowContent(for: candidates[0]).secondaryText,
            "Takes over 0920–0945"
        )
        let running = try XCTUnwrap(candidates.last)
        XCTAssertEqual(
            model.rowContent(for: running).secondaryText,
            "Running 0920–0945"
        )
        XCTAssertEqual(
            model.rowContent(for: running).accessibilityHint,
            "Already running — = restarts it; pick another Pomodoro to swap in"
        )
    }

    func testOverridePickerFreshStatusNamesFirstFuture() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_OVERRIDE": "1",
            ]
        )
        model.plainDraft = "=3#"
        model.editorTextDidChange(cursorUTF8Offset: 3)
        await waitUntil { model.completionResponse?.context == "pomodoro_start_name" }

        XCTAssertEqual(model.previewState, .idle)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(
            model.statusText,
            "Pick a Pomodoro to start now · CAPTURE returns to first future"
        )
        XCTAssertTrue(model.completionVisible)
        let candidates = try XCTUnwrap(model.completionResponse?.candidates)
        let running = try XCTUnwrap(candidates.last)
        XCTAssertEqual(
            model.rowContent(for: running).accessibilityHint,
            "Restarts it now"
        )
    }

    func testNamedStartLivePreviewShowsStartCardWithStartFooter() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "=#deep-work"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.sessionStartPresentation?.title, "Start DEEP WORK")
        XCTAssertNil(model.sessionStartPresentation?.createdBadgeText)
        XCTAssertEqual(
            model.sessionStartPresentation?.teachingHint?.text,
            "Type ~2 to drop task 2"
        )
        XCTAssertEqual(model.primaryActionTitle, "Start")
        XCTAssertEqual(
            model.statusText,
            "Would start DEEP WORK 0905-0930 (25m) at line 7"
        )
    }

    func testNamedCreatedLivePreviewShowsNewBadge() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "=#review"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.sessionStartPresentation?.title, "Start REVIEW")
        XCTAssertEqual(model.sessionStartPresentation?.createdBadgeText, "New")
        XCTAssertNil(model.sessionStartPresentation?.teachingHint)
        XCTAssertTrue(model.statusText.contains("(created)"))
        XCTAssertEqual(model.primaryActionTitle, "Start")
    }

    func testNamedStartWhileRunningShowsSwapCard() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_POMODORO_RUNNING": "1",
            ]
        )
        let draft = "=#deep-work"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.sessionStartPresentation?.variant, .swap)
        XCTAssertEqual(model.sessionStartPresentation?.title, "Swap in DEEP WORK")
        XCTAssertEqual(model.primaryActionTitle, "Swap")
        XCTAssertTrue(model.primaryActionIsOverride)
        XCTAssertEqual(
            model.sessionStartPresentation?.overrideWarning?.headline,
            "Overrides the running BUGS"
        )
    }

    func testAcceptingStartNameNewRowAnnouncesCreationAndStart() {
        let model = CapturePanelModel()
        installStartNameCompletion(
            on: model,
            draft: "=#rev",
            replacementStart: 2,
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "rev",
                    childCount: 0,
                    name: "REV",
                    requiresName: false,
                    state: "open",
                    placeholder: true,
                    createsPomodoro: true
                ),
            ]
        )

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, "=#rev")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 5)
        XCTAssertNil(model.completionResponse)
        XCTAssertNil(model.pomodoroNamePrompt)
        XCTAssertEqual(model.statusText, "REV will be created and started when captured")
    }

    func testAcceptingStartNameAgainRowAnnouncesNewSession() {
        let model = CapturePanelModel()
        installStartNameCompletion(
            on: model,
            draft: "=#pl",
            replacementStart: 2,
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "plan",
                    taskRef: "5:fc7e2072",
                    statusSymbol: "x",
                    childCount: 1,
                    name: "PLAN",
                    requiresName: false,
                    line: 5,
                    state: "completed",
                    timeRange: "0830-0855",
                    placeholder: false,
                    createsPomodoro: true
                ),
            ]
        )

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, "=#plan")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 6)
        XCTAssertNil(model.completionResponse)
        XCTAssertNil(model.pomodoroNamePrompt)
        XCTAssertEqual(model.statusText, "Starts a new PLAN session when captured")
    }

    func testAcceptingStartNameItRowOpensNamePromptWithoutChangingDraft() {
        let model = CapturePanelModel()
        installStartNameCompletion(
            on: model,
            draft: "=#",
            replacementStart: 2,
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "",
                    taskRef: "12:5c651ef9",
                    statusSymbol: " ",
                    childCount: 1,
                    name: nil,
                    requiresName: true,
                    line: 12,
                    state: "open",
                    timeRange: nil,
                    placeholder: true,
                    isCurrent: false,
                    matchCount: 1
                ),
            ]
        )
        let initialFocusSequence = model.focusRequest.sequence

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, "=#")
        XCTAssertFalse(model.completionVisible)
        XCTAssertEqual(model.pomodoroNamePrompt?.candidate.taskRef, "12:5c651ef9")
        XCTAssertEqual(model.statusText, "Name Pomodoro")
        XCTAssertEqual(model.focusRequest.target, .pomodoroNamePromptName)
        XCTAssertGreaterThan(model.focusRequest.sequence, initialFocusSequence)
        XCTAssertTrue(model.editorInputLocked)
    }

    func testRepresentationRefreshesStaleCloseTiming() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = "x"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }
        XCTAssertNotNil(model.closePresentation)
        let dryRunLine = "argv=capture --dry-run --no-clip --format json -- x"
        let runsBefore = try String(contentsOf: recordURL)
            .components(separatedBy: dryRunLine).count - 1
        XCTAssertEqual(runsBefore, 1)

        // Re-presenting with the retained draft re-runs analysis so `closed_at`
        // and the timing resolve fresh instead of going stale.
        model.prepareForPresentation()
        await waitUntil {
            guard case .ready = model.previewState else {
                return false
            }
            let runs = (try? String(contentsOf: recordURL))?
                .components(separatedBy: dryRunLine).count ?? 1
            return runs - 1 == 2
        }
        XCTAssertNotNil(model.closePresentation)
        XCTAssertEqual(model.primaryActionTitle, "Close")
    }

    func testCloseSpanStaysOutOfCompletionGating() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        // Inside the `x` suffix there is nothing to complete.
        model.plainDraft = "x"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }
        XCTAssertNil(model.completionResponse)
    }

    func testCloseLivePreviewDecodesFakeBobFixtureAndShowsCloseAction() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "x"
        model.editorTextDidChange(cursorUTF8Offset: 1)

        await waitUntil {
            if case .ready(let preview) = model.previewState {
                return preview.pomodoroClose != nil
            }
            return false
        }

        XCTAssertEqual(model.closePresentation?.variant, .session)
        XCTAssertEqual(model.primaryActionTitle, "Close")
        XCTAssertTrue(model.statusText.hasPrefix("Would close CAPTURE"))
    }

    func testTaskCompleteLivePreviewDecodesFakeBobFixtureAndShowsCompleteAction() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "!sase:fix-flaky"
        model.editorTextDidChange(cursorUTF8Offset: 15)

        await waitUntil {
            if case .ready(let preview) = model.previewState {
                return preview.kind == "task_complete"
            }
            return false
        }

        let complete = try XCTUnwrap(model.taskCompletePresentation)
        XCTAssertEqual(complete.destinationLabel, "sase.md · ^fix-flaky")
        XCTAssertEqual(model.primaryActionTitle, "Complete")
        XCTAssertTrue(model.statusText.contains("sase.md"))
    }

    func testEditingDraftHoldsStaleClosePreviewAndFooterStaysCapture() throws {
        let close = try closeSuccessFixture("pomodoro-close-worked.json")
        let model = CapturePanelModel(debounceNanoseconds: 10_000_000_000)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.previewResult = close
        model.previewResults = [close]
        model.previewState = .ready(close)
        model.plainDraft = "Call bank @cash"

        model.editorTextDidChange()

        XCTAssertNotNil(model.closePresentation)
        XCTAssertEqual(model.previewResult?.kind, close.kind)
        XCTAssertEqual(model.previewResults.count, 1)
        XCTAssertEqual(model.primaryActionTitle, "Capture")
        XCTAssertFalse(model.previewAuthorizesActions)
        if case .updating(let held) = model.previewState {
            XCTAssertEqual(held.kind, close.kind)
        } else {
            XCTFail("edit must hold the last good card in .updating")
        }
        XCTAssertFalse(model.previewUpdatingCueVisible)
    }

    func testCaretMoveKeepsSettledCardAtFullStrength() throws {
        let close = try closeSuccessFixture("pomodoro-close-worked.json")
        let draft = "Call bank @cash"
        let model = CapturePanelModel(debounceNanoseconds: 10_000_000_000)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.previewResult = close
        model.previewResults = [close]
        model.previewState = .ready(close)
        model.previewOutputsDraft = draft
        model.plainDraft = draft

        model.editorSelectionDidChange(cursorUTF8Offset: 0)

        if case .ready(let held) = model.previewState {
            XCTAssertEqual(held.kind, close.kind)
        } else {
            XCTFail("caret-only must keep the settled card")
        }
        XCTAssertEqual(model.primaryActionTitle, "Close")
        XCTAssertTrue(model.previewAuthorizesActions)
        XCTAssertFalse(model.previewUpdatingCueVisible)
        XCTAssertEqual(model.previewHoldStateForTesting, .idle)
    }

    func testLinkStartPreviewUsesStartFooter() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "^sase:outline="

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready(let preview) = model.previewState {
                return preview.kind == "pomodoro_link"
            }
            return false
        }

        let link = try XCTUnwrap(model.linkPresentation)
        XCTAssertEqual(link.transitionText, "[/] stays In Progress  #task Outline talk")
        XCTAssertEqual(link.ledgerText, "Linked under BUGS")
        XCTAssertEqual(model.primaryActionTitle, "Start")
        XCTAssertEqual(link.notificationTitle, "Started BUGS")
        let session = try XCTUnwrap(model.previewResult.flatMap(CapturePomodoroStartPresentation.init))
        XCTAssertEqual(session.sessionText, "0905-0930 (25m)")
    }

    func testNearMissLinkPreviewSurfacesInvalidLinkError() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "^sase:deep-fix extra words"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .failed(let message) = model.previewState {
                return message.contains("must be the whole capture item")
            }
            return false
        }

        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertNil(model.linkPresentation)
        XCTAssertEqual(model.primaryActionTitle, "Capture")
    }

    func testLivePreviewWithStartSuffixRecordsSessionAndKeepsDraft() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "Write outline @sase:outline=3"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(model.previewResult?.pomodoroStart?.start, "0930")
        XCTAssertEqual(model.previewResult?.pomodoroStart?.end, "0945")
        XCTAssertEqual(model.previewResult?.pomodoroStart?.durationMinutes, 15)
        let presentation = try XCTUnwrap(model.previewResult.flatMap(CapturePomodoroStartPresentation.init))
        XCTAssertEqual(presentation.sessionText, "0930-0945 (15m)")
        XCTAssertEqual(presentation.destinationText, "sase.md · line 12")

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.lastSuccess?.pomodoroStart?.durationMinutes, 15)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- \(draft)"))
        XCTAssertTrue(record.contains("argv=capture --format json --refuse-override -- \(draft)"))
    }

    func testLivePreviewWithStartConflictSurfacesActionableError() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "Busy work @sase:outline=3"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .failed(let message) = model.previewState {
                return message == "finish the current Pomodoro first"
            }
            return false
        }

        XCTAssertEqual(model.plainDraft, draft)
    }

    func testLivePreviewWithAdjustmentRecordsBeforeAfterAndKeepsDraft() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "+5"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(model.previewResult?.kind, "pomodoro_adjust")
        XCTAssertEqual(model.previewResult?.pomodoroAdjust?.beforeStart, "0900")
        XCTAssertEqual(model.previewResult?.pomodoroAdjust?.afterEnd, "0955")
        XCTAssertEqual(model.previewResult?.pomodoroAdjust?.deltaMinutes, 25)
        let presentation = try XCTUnwrap(model.previewResult.flatMap(CapturePomodoroAdjustPresentation.init))
        XCTAssertEqual(presentation.sessionText, "0900-0930 (30m) → 0900-0955 (55m), +25m")
        XCTAssertEqual(presentation.destinationText, "FOCUS · line 3")
        XCTAssertEqual(
            presentation.statusText,
            "Would adjust FOCUS 0900-0930 (30m) to 0900-0955 (55m), +25m at line 3"
        )

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.lastSuccess?.pomodoroAdjust?.deltaMinutes, 25)
        XCTAssertFalse(model.lastSuccess?.dryRun ?? true)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- \(draft)"))
        XCTAssertTrue(record.contains("argv=capture --format json --refuse-override -- \(draft)"))
    }

    func testLivePreviewWithAdjustmentYieldsOneBlockAndDeduplicatedSummary() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "+5"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        // The batch block arrives with the live preview: one FOCUS block
        // with the cumulative adjust diff.
        XCTAssertEqual(model.previewResult?.pomodoroBlocks.count, 1)
        XCTAssertEqual(model.previewResult?.pomodoroBlocks.first?.name, "FOCUS")
        XCTAssertEqual(model.previewResult?.pomodoroBlocks.first?.roles, ["adjusted"])
        // The display label already is the path for this unrouted capture,
        // so the summary names it once.
        let summary = try XCTUnwrap(model.destinationSummary)
        XCTAssertTrue(summary.contains("Preview → day.md:"))
        XCTAssertFalse(summary.contains("(day.md)"))
    }

    func testFailedDryRunClearsBlocksAlongWithTheCard() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "+0"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .failed = model.previewState { return true }
            return false
        }

        // A failed live dry run must never leave a stale card — or stale
        // blocks — beside the red error.
        XCTAssertNil(model.previewResult)
        XCTAssertEqual(model.previewResults, [])
        XCTAssertNil(model.destinationSummary)
    }

    func testOlderBobFixtureRendersNoBlocks() throws {
        // A Bob that omits `pomodoro_blocks` decodes to empty blocks and
        // still previews: the pane renders exactly as before.
        let success = try closeSuccessFixture("pomodoro-close-worked.json")
        XCTAssertEqual(success.pomodoroBlocks, [])

        let model = CapturePanelModel()
        model.previewResult = success
        model.previewResults = [success]
        XCTAssertEqual(model.previewResult?.pomodoroBlocks, [])
        XCTAssertNotNil(model.destinationSummary)
    }

    func testLivePreviewWithInvalidAdjustmentSurfacesActionableError() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "+0"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .failed(let message) = model.previewState {
                return message.contains("Pomodoro adjustment magnitude must be positive")
            }
            return false
        }

        XCTAssertEqual(model.plainDraft, draft)
    }

    func testLivePreviewWithShiftRecordsBeforeAfterAndUsesShiftAction() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "++3"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.previewResult?.kind, "pomodoro_shift")
        XCTAssertEqual(model.previewResult?.pomodoroShift?.beforeStart, "0900")
        XCTAssertEqual(model.previewResult?.pomodoroShift?.afterStart, "0915")
        XCTAssertEqual(model.previewResult?.pomodoroShift?.afterEnd, "0940")
        XCTAssertEqual(model.previewResult?.pomodoroShift?.deltaMinutes, 15)
        let presentation = try XCTUnwrap(model.previewResult.flatMap(CapturePomodoroShiftPresentation.init))
        XCTAssertEqual(presentation.sessionText, "0900-0925 → 0915-0940 (25m), 15m later")
        XCTAssertEqual(presentation.destinationText, "FOCUS · line 3")
        XCTAssertEqual(presentation.symbolName, "chevron.forward.2")
        XCTAssertEqual(model.shiftPresentation?.sessionText, "0900-0925 → 0915-0940 (25m), 15m later")
        XCTAssertEqual(model.primaryActionTitle, "Shift")

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.lastSuccess?.pomodoroShift?.deltaMinutes, 15)
        XCTAssertFalse(model.lastSuccess?.dryRun ?? true)
    }

    func testLivePreviewWithBareShiftDefaultsToOneUnitAndEarlierChevron() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "--"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.previewResult?.kind, "pomodoro_shift")
        XCTAssertEqual(model.previewResult?.pomodoroShift?.requestedUnits, 1)
        XCTAssertEqual(
            model.previewResult.flatMap(CapturePomodoroShiftPresentation.init)?.symbolName,
            "chevron.backward.2"
        )
        XCTAssertEqual(model.primaryActionTitle, "Shift")
    }

    func testLivePreviewWithInvalidShiftSurfacesActionableError() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "++0"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .failed(let message) = model.previewState {
                return message.contains("Pomodoro shift magnitude must be positive")
            }
            return false
        }

        XCTAssertEqual(model.plainDraft, draft)
    }

    func testLivePreviewWithMixedShiftDraftKeepsBothItemsAndShiftAction() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "++3\n\nTest note"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(
            model.previewResults.map(\.kind),
            ["pomodoro_shift", "task"]
        )
        XCTAssertEqual(model.previewResults[0].pomodoroShift?.deltaMinutes, 15)
        // A batch never names a single-item action.
        XCTAssertEqual(model.primaryActionTitle, "Capture")
    }

    func testSingleAdjustPreviewUsesAdjustFooterAction() throws {
        let adjust = CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: false,
            routeLabel: "",
            relativeTarget: "day.md",
            target: "/tmp/bob/day.md",
            text: "+5",
            taskLine: "- [ ] (**0900-0955** [t:: 55m]) — FOCUS",
            kind: "pomodoro_adjust",
            created: "2026-08-14",
            placement: "toggled",
            pomodoroName: "FOCUS",
            pomodoroAdjust: PomodoroAdjustSummary(
                direction: "plus",
                requestedUnits: 5,
                requestedMinutes: 25,
                deltaMinutes: 25,
                beforeStart: "0900",
                beforeEnd: "0930",
                beforeDurationMinutes: 30,
                afterStart: "0900",
                afterEnd: "0955",
                afterDurationMinutes: 55,
                pomodoroLine: 3,
                pomodoroName: "FOCUS",
                timeRange: "(**0900-0955** [t:: 55m])",
                clamped: false
            )
        )
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.previewResult = adjust
        model.previewResults = [adjust]

        XCTAssertEqual(model.adjustPresentation?.sessionText, "0900-0930 (30m) → 0900-0955 (55m), +25m")
        XCTAssertEqual(model.primaryActionTitle, "Adjust")
    }

    func testLivePreviewWithMixedAdjustDraftKeepsBothItems() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "+5\n\njot idea"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(
            model.previewResults.map(\.kind),
            ["pomodoro_adjust", "task"]
        )
        XCTAssertEqual(model.previewResults[0].pomodoroAdjust?.deltaMinutes, 25)
    }

    func testTaskTypeRetypeMoveKeepsDraftAndUsesEnsureNextAction() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        model.plainDraft = "@file+goog-exit#fix"
        model.editorTextDidChange(cursorUTF8Offset: "@file+goog-exit#fix".utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.previewResult?.kind, "task_toggle")
        XCTAssertEqual(model.previewResult?.toggleBehavior, "ensure_next")
        XCTAssertEqual(model.previewResult?.pomodoroLinkAction, "moved")
        XCTAssertEqual(model.previewResult?.pomodoroName, "FIX")
        XCTAssertEqual(model.previewResult?.taskTheme?.action, "set")
        XCTAssertEqual(model.previewResult?.taskTheme?.theme?.name, "FIX")
        XCTAssertEqual(model.togglePresentation?.primaryActionTitle, "Ensure Next")
        XCTAssertEqual(model.primaryActionTitle, "Ensure Next")
        XCTAssertEqual(model.togglePresentation?.notificationTitle, "Ensured Next and moved")
        XCTAssertEqual(
            model.togglePresentation?.relocationText,
            "Moved LATER \u{2192} FIX"
        )
        XCTAssertTrue(model.togglePresentation?.dayFileChanged == true)

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.lastSuccess?.toggleBehavior, "ensure_next")
        XCTAssertEqual(model.lastSuccess?.pomodoroLinkAction, "moved")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- @file+goog-exit#fix"))
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- @file+goog-exit#fix"))
        XCTAssertTrue(record.contains("argv=capture --format json --refuse-override -- @file+goog-exit#fix"))
        XCTAssertFalse(record.contains(" -- @file+goog-exit!\n"))
    }

    func testTaskTypeKeptWhenAlreadySetIsANoOpAndStillEnsureNext() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
            ]
        )

        model.plainDraft = "@file+goog-exit#build"
        model.editorTextDidChange(cursorUTF8Offset: "@file+goog-exit#build".utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        XCTAssertEqual(model.previewResult?.toggleBehavior, "ensure_next")
        XCTAssertEqual(model.previewResult?.pomodoroLinkAction, "already_current")
        XCTAssertEqual(model.togglePresentation?.primaryActionTitle, "Ensure Next")
        XCTAssertEqual(model.togglePresentation?.notificationTitle, "Already Next")
        XCTAssertEqual(
            model.togglePresentation?.relocationText,
            "Already in BUILD; no Pomodoro changes"
        )
        XCTAssertTrue(model.togglePresentation?.dayFileChanged == false)
        XCTAssertNil(model.togglePresentation?.removedLinksText)
    }

    func testTaskTypeRefusedShowsPreviewError() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
            ]
        )

        model.plainDraft = "@file+goog-exit#nope"
        model.editorTextDidChange(cursorUTF8Offset: "@file+goog-exit#nope".utf8.count)
        await waitUntil {
            if case .failed = model.previewState { return true }
            return false
        }

        XCTAssertNil(model.previewResult)
        XCTAssertNil(model.togglePresentation)
        XCTAssertEqual(model.primaryActionTitle, "Capture")
    }

    func testPrimaryActionTitleDefaultsToCaptureWithoutAToggleAndForABatch() {
        let model = CapturePanelModel()

        XCTAssertNil(model.togglePresentation)
        XCTAssertEqual(model.primaryActionTitle, "Capture")

        let toggle = toggleSuccess(direction: "open")
        model.previewResult = toggle
        // A toggle participates normally in a multi-item draft, but "Set Open" would
        // misname the primary action once other items are in the same batch.
        model.previewResults = [toggle, sampleSuccess()]

        XCTAssertNil(model.togglePresentation)
        XCTAssertEqual(model.primaryActionTitle, "Capture")
    }

    func testDefaultConstructionCreatesUsableCanceledDraftStash() {
        let model = CapturePanelModel()
        model.plainDraft = "Call bank @Cash"

        model.stashDraftAndClose()

        XCTAssertEqual(model.stashEntries.map(\.text), ["Call bank @Cash"])
        XCTAssertEqual(model.stashCount, 1)
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(model.statusText, "Canceled draft stashed")
    }

    func testStashDraftAndCloseStoresExactNonemptyDraftClearsStateAndDismisses() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        let draft = "  café task @Cash\n- keep whitespace  "
        model.plainDraft = draft
        model.errorMessage = "Capture failed"
        model.previewResult = sampleSuccess()
        model.parseDiagnostics = [
            CaptureDiagnostic(severity: "error", code: "bad_route", message: "Unknown route")
        ]
        model.previewState = .failed("Preview failed")
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 15,
            replacement: CaptureRange(start: 11, end: 15),
            context: "route",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "Cash",
                    route: "Cash",
                    label: "Cash.md",
                    kind: "cash"
                )
            ]
        )
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        model.stashDraftAndClose()

        XCTAssertEqual(stash.entries.map(\.text), [draft])
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.previewResult)
        XCTAssertEqual(model.parseDiagnostics, [])
        XCTAssertEqual(model.previewState, .idle)
        XCTAssertNil(model.completionResponse)
        XCTAssertEqual(model.statusText, "Canceled draft stashed")
        XCTAssertEqual(dismissCount, 1)
    }

    func testStashDraftAndCloseWhitespaceOnlyDraftDoesNotStoreAndClearsEditor() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        model.plainDraft = " \n\t "
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        model.stashDraftAndClose()

        XCTAssertTrue(stash.entries.isEmpty)
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(model.statusText, "")
        XCTAssertEqual(dismissCount, 1)
    }

    func testStashDraftForTerminationPushesExactTextWithoutClearingOrDismissing() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        let draft = "  café task @Cash\n- keep whitespace  "
        model.plainDraft = draft
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        let entry = model.stashDraftForTermination()

        XCTAssertEqual(entry?.text, draft)
        XCTAssertEqual(stash.entries.map(\.text), [draft])
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(model.statusText, "")
        XCTAssertEqual(dismissCount, 0)
    }

    func testStashDraftForTerminationWhitespaceOnlyAndEmptyDraftsPushNothing() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        model.plainDraft = " \n\t "
        XCTAssertNil(model.stashDraftForTermination())
        XCTAssertTrue(stash.entries.isEmpty)
        XCTAssertEqual(model.plainDraft, " \n\t ")

        model.plainDraft = ""
        XCTAssertNil(model.stashDraftForTermination())
        XCTAssertTrue(stash.entries.isEmpty)
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(model.statusText, "")
        XCTAssertEqual(dismissCount, 0)
    }

    func testStashDraftForTerminationCapacityZeroPushesNothing() {
        let stash = CanceledDraftStash(capacity: 0)
        let model = CapturePanelModel(canceledDraftStash: stash)
        model.plainDraft = "Call bank @Cash"

        XCTAssertNil(model.stashDraftForTermination())
        XCTAssertTrue(stash.entries.isEmpty)
        XCTAssertEqual(model.plainDraft, "Call bank @Cash")
    }

    func testStashDraftForTerminationAddsSecondEntryForIdenticalText() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        stash.push("Call bank @Cash")
        model.plainDraft = "Call bank @Cash"

        let entry = model.stashDraftForTermination()

        XCTAssertEqual(entry?.text, "Call bank @Cash")
        XCTAssertEqual(stash.entries.map(\.text), ["Call bank @Cash", "Call bank @Cash"])
        XCTAssertEqual(stash.entries.first?.id, entry?.id)
        XCTAssertEqual(model.plainDraft, "Call bank @Cash")
    }

    func testStashDraftForTerminationPushesDraftWithTemplateOriginUnchanged() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        model.plainDraft = "weekly body @Cash"
        model.templateOrigin = "weekly-review"

        let entry = model.stashDraftForTermination()

        XCTAssertEqual(entry?.text, "weekly body @Cash")
        XCTAssertEqual(stash.entries.map(\.text), ["weekly body @Cash"])
        XCTAssertEqual(model.plainDraft, "weekly body @Cash")
        XCTAssertEqual(model.templateOrigin, "weekly-review")
        XCTAssertEqual(model.statusText, "")
    }

    func testDiscardDraftAndCloseDoesNotAddToStash() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        model.plainDraft = "Call bank @Cash"
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        model.discardDraftAndClose()

        XCTAssertTrue(stash.entries.isEmpty)
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(dismissCount, 1)
    }

    func testStashPickerOpeningReportsEmptyAndRefusesLiveDraft() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)

        model.presentStashPicker()
        XCTAssertFalse(model.isStashPickerPresented)
        XCTAssertEqual(model.statusText, "No canceled drafts yet")

        stash.push("retained")
        model.plainDraft = "live draft"
        model.presentStashPicker()

        XCTAssertFalse(model.isStashPickerPresented)
        XCTAssertEqual(model.statusText, "Capture, retain, or cancel the current draft before opening stash")
        XCTAssertEqual(model.plainDraft, "live draft")
        XCTAssertEqual(stash.entries.map(\.text), ["retained"])
    }

    func testStashPickerSelectionWrapsAndClampsWhenStoreChanges() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        stash.push("old")
        stash.push("middle")
        stash.push("new")

        model.presentStashPicker()
        XCTAssertTrue(model.isStashPickerPresented)
        XCTAssertEqual(model.selectedStashIndex, 0)

        model.selectPreviousStashEntry()
        XCTAssertEqual(model.selectedStashIndex, 2)

        model.selectNextStashEntry()
        XCTAssertEqual(model.selectedStashIndex, 0)

        model.selectedStashIndex = 2
        stash.updateCapacity(1)
        XCTAssertEqual(stash.entries.map(\.text), ["new"])
        XCTAssertEqual(model.selectedStashIndex, 0)
        XCTAssertTrue(model.isStashPickerPresented)

        stash.clear()
        XCTAssertEqual(model.selectedStashIndex, 0)
        XCTAssertFalse(model.isStashPickerPresented)
    }

    func testClearCanceledDraftStashFromPickerClearsAllEntriesAndKeepsPanelAndEditorIntact() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        stash.push("older private draft @Cash")
        stash.push("newer private draft @Cash")
        model.presentStashPicker()
        model.selectedStashIndex = 1
        model.errorMessage = nil
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }
        let tick = model.statusAnnouncementTick
        let focusSequence = model.focusRequest.sequence

        model.clearCanceledDraftStashFromPicker()

        XCTAssertTrue(stash.entries.isEmpty)
        XCTAssertEqual(stash.capacity, 10)
        XCTAssertFalse(model.isStashPickerPresented)
        XCTAssertEqual(model.selectedStashIndex, 0)
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(model.statusText, "Canceled draft stash cleared")
        XCTAssertEqual(model.statusAnnouncementTick, tick + 1)
        XCTAssertFalse(model.statusText.contains("private draft"))
        XCTAssertEqual(dismissCount, 0)
        XCTAssertEqual(model.focusRequest.target, .editor)
        XCTAssertGreaterThan(model.focusRequest.sequence, focusSequence)
    }

    func testClearCanceledDraftStashFromPickerIgnoresNonPickerCalls() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        stash.push("retained")

        model.clearCanceledDraftStashFromPicker()

        XCTAssertEqual(stash.entries.map(\.text), ["retained"])
        XCTAssertFalse(model.isStashPickerPresented)
        XCTAssertEqual(model.statusText, "")
    }

    func testStashPickerDoesNotOpenWhileTaskIDPromptIsVisible() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        stash.push("retained")
        installMissingTaskCompletion(on: model)
        model.acceptSelectedCompletion()
        let promptFocusSequence = model.focusRequest.sequence

        model.presentStashPicker()

        XCTAssertFalse(model.isStashPickerPresented)
        XCTAssertNotNil(model.taskIDPrompt)
        XCTAssertEqual(model.statusText, "Finish or cancel the block ID prompt before opening stash")
        XCTAssertEqual(model.focusRequest.target, .taskIDPromptBlockID)
        XCTAssertGreaterThan(model.focusRequest.sequence, promptFocusSequence)
    }

    func testRestoreStashEntryInstallsExactTextAtEndSchedulesFreshAnalysisAndPopsOnlyThatEntry() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 0,
            canceledDraftStash: stash
        )
        let older = try XCTUnwrap(stash.push("older @Cash"))
        let chosen = try XCTUnwrap(stash.push("Restored café @Cash\n- child"))
        _ = older
        model.presentStashPicker()

        model.restoreStashEntry(id: chosen.id)

        XCTAssertEqual(model.plainDraft, "Restored café @Cash\n- child")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), model.plainDraft.utf8.count)
        XCTAssertFalse(model.isStashPickerPresented)
        XCTAssertEqual(stash.entries.map(\.text), ["older @Cash"])
        XCTAssertEqual(model.statusText, "Restored canceled draft")

        await waitUntil {
            guard case .ready(let preview) = model.previewState else {
                return false
            }
            return preview.routeLabel == "cash.md"
        }

        let record = try String(contentsOf: recordURL)
        let input = "\nstdin=Restored café @Cash\n- child"
        XCTAssertTrue(record.contains("argv=capture-parse --format json" + input))
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json" + input))
    }

    func testRestoreStashEntryRefusesToOverwriteLiveDraftAndLeavesEntry() throws {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        let entry = try XCTUnwrap(stash.push("retained"))
        model.plainDraft = "live"

        model.restoreStashEntry(id: entry.id)

        XCTAssertEqual(model.plainDraft, "live")
        XCTAssertEqual(stash.entries, [entry])
        XCTAssertEqual(model.statusText, "Capture, retain, or cancel the current draft before opening stash")
    }

    func testRestoreStashEntryPersistsRemainingEntriesInStoreOrder() throws {
        let store = RecordingCanceledDraftStashStore()
        let stash = CanceledDraftStash(capacity: 10, store: store)
        let oldest = try XCTUnwrap(stash.push("oldest @Cash"))
        _ = try XCTUnwrap(stash.push("middle @Cash"))
        let newest = try XCTUnwrap(stash.push("newest @Cash"))
        let model = CapturePanelModel(canceledDraftStash: stash)
        model.presentStashPicker()

        model.restoreStashEntry(id: newest.id)

        XCTAssertEqual(model.plainDraft, "newest @Cash")
        XCTAssertEqual(stash.entries.map(\.text), ["middle @Cash", "oldest @Cash"])
        XCTAssertEqual(store.snapshots.last?.map(\.text), ["middle @Cash", "oldest @Cash"])
        XCTAssertEqual(store.snapshots.last?.map(\.id), stash.entries.map(\.id))
        XCTAssertEqual(stash.entries.last?.id, oldest.id)
    }

    func testCloseRetainingEmptyDraftDismissesWithoutDraftRetainedStatus() {
        let model = CapturePanelModel()
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        model.closeRetainingDraft()

        XCTAssertEqual(dismissCount, 1)
        XCTAssertEqual(model.statusText, "")
    }

    func testCloseRetainingDraftThenPrepareKeepsDraftCaretTemplateAndError() throws {
        let model = CapturePanelModel()
        model.plainDraft = "Call bank @Cash and @Home"
        let insertion = try XCTUnwrap(
            attributedStringIndex(in: model.attributedDraft, utf8Offset: 10)
        )
        let selection = AttributedTextSelection(insertionPoint: insertion)
        model.editorSelection = selection
        model.templateOrigin = "weekly-review"
        model.errorMessage = "Capture failed"
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        model.closeRetainingDraft()
        XCTAssertEqual(dismissCount, 1)

        model.prepareForPresentation()

        XCTAssertEqual(model.plainDraft, "Call bank @Cash and @Home")
        XCTAssertEqual(model.editorSelection, selection)
        XCTAssertEqual(model.templateOrigin, "weekly-review")
        XCTAssertEqual(model.errorMessage, "Capture failed")
    }

    func testDoubleSubmitIsSuppressedWhileOneMutationIsInFlight() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = "Call bank @Cash"

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        model.submit(openAfterCapture: false)
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        let record = (try? String(contentsOf: recordURL)) ?? ""
        let invocationCount = record.components(separatedBy: "argv=")
            .dropFirst()
            .filter { $0.hasPrefix("capture ") }
            .count
        XCTAssertEqual(invocationCount, 1)
    }

    func testPreviewUsesDryRunWithoutSuppressingClipboardAndKeepsDraft() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = "Call bank @Cash"

        model.preview()
        await waitUntil { !model.isPreviewing }

        XCTAssertEqual(model.plainDraft, "Call bank @Cash")
        XCTAssertTrue(model.previewResult?.dryRun ?? false)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("--dry-run"))
        XCTAssertFalse(record.contains("--no-clip"))
    }

    func testSubmitWithoutResolvedBobSurfacesErrorWithoutCrashing() {
        let model = CapturePanelModel()
        model.plainDraft = "Call bank @Cash"

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        XCTAssertFalse(model.isSubmitting)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.plainDraft, "Call bank @Cash")
    }

    func testBareAtAtRewriteTriggerAppliesDraftAndAnnouncesSummary() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = "Buy milk @dev @@"

        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil {
            model.plainDraft == "Buy milk @@dev"
                && model.statusText == "Moved @dev into @@dev"
        }

        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), "Buy milk @@dev".utf8.count)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-rewrite --cursor 16 --format json -- Buy milk @dev @@"))
    }

    func testBareAtAtRewriteDropsStaleResponse() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_REWRITE_DELAY_SECONDS": "0.2",
            ]
        )

        model.plainDraft = "Buy milk @dev @@"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        model.plainDraft = "Buy milk @dev @@ and keep typing"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)

        try await Task.sleep(nanoseconds: 400_000_000)

        XCTAssertEqual(model.plainDraft, "Buy milk @dev @@ and keep typing")
        XCTAssertNotEqual(model.plainDraft, "Buy milk @@dev")
        XCTAssertNotEqual(model.statusText, "Moved @dev into @@dev")
    }

    func testBareAtAtRewriteNoticeDoesNotMutateDraft() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "note @notes#Ideas @@"
        model.plainDraft = draft

        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil { model.statusText.contains("@@ cannot take a section") }

        XCTAssertEqual(model.plainDraft, draft)
    }

    func testRouteAndTemplateDirectiveDoNotTriggerRewrite() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        model.plainDraft = "Buy milk @dev @"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil {
            ((try? String(contentsOf: recordURL)) ?? "").contains("argv=capture-parse")
        }

        model.plainDraft = "Buy milk @dev %t"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil {
            ((try? String(contentsOf: recordURL)) ?? "").contains("Buy milk @dev %t")
        }

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(nonCloseAliasRewriteCalls(in: record).isEmpty)
    }

    func testAcceptedCompletionStaysDismissedUntilNextUserEdit() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 5_000_000
        )
        model.plainDraft = "idea @ma"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil { model.completionVisible }

        model.acceptSelectedCompletion()
        XCTAssertEqual(model.plainDraft, "idea @mac_inbox")
        XCTAssertNil(model.completionResponse)

        // Mirror SwiftUI's delayed callback for the programmatic binding update.
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil {
            guard case .ready(let preview) = model.previewState else {
                return false
            }
            return preview.taskLine.contains("accepted completion")
                && model.parseDiagnostics.contains { $0.code == "accepted_fixture" }
        }

        XCTAssertNil(model.completionResponse)
        var record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 1)
        XCTAssertTrue(
            record.contains("argv=capture-parse --format json -- idea @mac_inbox")
        )
        XCTAssertTrue(
            record.contains("argv=capture --dry-run --no-clip --format json -- idea @mac_inbox")
        )

        model.plainDraft = "idea @mac_inboxx"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil { model.completionVisible }

        XCTAssertEqual(
            model.completionResponse?.replacement,
            CaptureRange(start: 6, end: 16)
        )
        record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 2)
    }

    func testEditorAnalysisUsesRealCaretForWikilinkCompletion() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = "prefix [[AI suffix"
        let insertion = try XCTUnwrap(attributedStringIndex(
            in: model.attributedDraft,
            utf8Offset: "prefix [[AI".utf8.count
        ))
        model.editorSelection = AttributedTextSelection(insertionPoint: insertion)

        model.editorTextDidChange(cursorUTF8Offset: "prefix [[AI".utf8.count)
        await waitUntil { model.completionResponse?.context == "wikilink_note" }

        XCTAssertEqual(model.completionResponse?.warnings, ["skipped unreadable note"])
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), "prefix [[AI".utf8.count)
        XCTAssertEqual(model.statusText, "Link completion warning: skipped unreadable note")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 11 --format json -- prefix [[AI suffix"))
    }

    func testRowContentDerivesQueryFromDraftReplacementAndCursorForWikilinkNote() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "prefix [[AI suffix"
        let insertion = try XCTUnwrap(attributedStringIndex(
            in: model.attributedDraft,
            utf8Offset: "prefix [[AI".utf8.count
        ))
        model.editorSelection = AttributedTextSelection(insertionPoint: insertion)

        model.editorTextDidChange(cursorUTF8Offset: "prefix [[AI".utf8.count)
        await waitUntil { model.completionResponse?.context == "wikilink_note" }

        let candidate = try XCTUnwrap(model.completionResponse?.candidates.first)
        let content = model.rowContent(for: candidate)

        XCTAssertEqual(content.contextLabel, "Note")
        XCTAssertEqual(content.primaryText, "AI")
        XCTAssertEqual(content.secondaryText, "Artificial Intelligence.md")
        XCTAssertEqual(content.badges, ["Alias"])
        XCTAssertEqual(content.primaryMatchRange, 0..<2)
    }

    func testRowContentDerivesQueryFromDraftReplacementAndCursorForRoute() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "idea @ma"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil { model.completionVisible }

        let candidate = try XCTUnwrap(model.completionResponse?.candidates.first)
        let content = model.rowContent(for: candidate)

        XCTAssertEqual(content.contextLabel, "Destination")
        XCTAssertEqual(content.primaryText, "mac_inbox")
        XCTAssertEqual(content.secondaryText, "mac_inbox.md")
        XCTAssertEqual(content.badges, ["inbox"])
        XCTAssertEqual(content.primaryMatchRange, 0..<2)
    }

    func testTaskBlockIDRouteSpanUsesCachedRouteCompletion() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "mac_inbox",
                    name: "mac_inbox",
                    label: "mac_inbox.md",
                    kind: "inbox",
                    relativePath: "mac_inbox.md"
                ),
            ]
        )
        model.plainDraft = "idea @ma^new-id"

        model.editorTextDidChange(cursorUTF8Offset: "idea @ma".utf8.count)
        await waitUntil { self.analysisSettled(for: model, recordURL: recordURL, draft: "idea @ma^new-id") }

        XCTAssertEqual(model.completionResponse?.context, "route")
        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 6, end: 8))
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "mac_inbox")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- idea @ma^new-id"))
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- idea @ma^new-id"))
        XCTAssertFalse(record.contains("capture-complete"))
    }

    func testOrdinaryRouteSpanUsesCachedRouteCompletionWithoutBobComplete() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "mac_inbox",
                    name: "mac_inbox",
                    label: "mac_inbox.md",
                    kind: "inbox",
                    relativePath: "mac_inbox.md"
                ),
            ]
        )
        model.plainDraft = "idea @ma"

        model.editorTextDidChange(cursorUTF8Offset: "idea @ma".utf8.count)
        await waitUntil { self.analysisSettled(for: model, recordURL: recordURL, draft: "idea @ma") }

        XCTAssertEqual(model.completionResponse?.context, "route")
        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 6, end: 8))
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "mac_inbox")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- idea @ma"))
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- idea @ma"))
        XCTAssertFalse(record.contains("capture-complete"))
    }

    func testCachedRecordRouteAcceptsAndRequestsItsNextMissingField() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_CAPTURE_COMPLETE_FIXTURE": routeCompletionFixture,
                "FAKE_BOB_RECORD_ASSIST": "1",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "movies/",
                    name: "movies",
                    label: "Movie",
                    kind: "record",
                    relativePath: "movies.md",
                    recordType: "movie",
                    emoji: "🎬",
                    count: 10
                ),
            ]
        )
        let draft = "The Little Mermaid @mo"
        model.plainDraft = draft

        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil { self.analysisSettled(for: model, recordURL: recordURL, draft: draft) }

        // The cached route proves it uses the target cache, not Bob: Bob's
        // route fixture would offer `eat/ ` first and must never be consulted.
        XCTAssertEqual(model.completionResponse?.context, "route")
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "movies/")
        XCTAssertEqual(model.completionResponse?.candidates.first?.kind, "record")
        XCTAssertEqual(model.completionResponse?.candidates.first?.replacement, "movies/ ")
        XCTAssertEqual(model.completionResponse?.candidates.first?.recordType, "movie")
        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 20, end: 22))
        XCTAssertFalse(recordLog(recordURL).contains("capture-complete"))

        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "The Little Mermaid @movies/ ")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 28)

        await waitUntil { self.recordLog(recordURL).contains("--next-missing-field") }
        let nextMissingCount = recordLog(recordURL)
            .components(separatedBy: "\n")
            .filter { $0.contains("--next-missing-field") }
            .count
        XCTAssertEqual(nextMissingCount, 1)
        XCTAssertFalse(hasMutationCapture(in: recordLog(recordURL)))

        // The follow-up is Bob's real first-missing-field value menu for the
        // title-bearing movie draft, not the overridden route fixture.
        await waitUntil { model.completionResponse?.context == "record_value" }
        let valueCandidates = model.completionResponse?.candidates ?? []
        XCTAssertEqual(valueCandidates.first?.replacement, "\n- status:: to_watch")
        XCTAssertEqual(valueCandidates.first?.display, "To watch")
        XCTAssertEqual(valueCandidates.first?.kind, "choices")
        XCTAssertEqual(model.completionResponse?.record?.field, "status")
        XCTAssertEqual(model.completionResponse?.record?.title, "The Little Mermaid")
    }

    func testBareAlbumSlashSkipsCachedRouteAndListsRecordTargets() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_ASSIST": "1",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(on: model, targets: [eatAlbumTarget()])
        let textView = NSTextView()
        textView.isEditable = true
        textView.allowsUndo = true
        textView.string = "@eat"
        textView.setSelectedRange(NSRange(location: 4, length: 0))
        model.plainDraft = "@eat"
        wireNativeApply(model, textView: textView)

        typeSlash(into: textView, model: model)
        await waitUntil {
            model.plainDraft == "@eat/"
                && model.completionResponse?.context == "record_target"
        }

        XCTAssertEqual(model.plainDraft, "@eat/")
        XCTAssertEqual(textView.string, "@eat/")
        XCTAssertEqual(model.completionResponse?.context, "record_target")
        XCTAssertEqual(model.completionResponse?.candidates.first?.title, "Burger Joint")
        XCTAssertEqual(
            model.completionResponse?.candidates.first?.replacement,
            "@eat/burger_joint"
        )
        XCTAssertTrue(recordLog(recordURL).contains("capture-complete"))
        XCTAssertTrue(
            recordLog(recordURL).contains(
                "argv=capture-rewrite --cursor 5 --format json -- @eat/"
            )
        )
        XCTAssertFalse(
            model.completionResponse?.candidates.contains(where: {
                $0.kind == "record" && $0.route == "eat/"
            }) == true
        )
    }

    func testAcceptingItemLeadingAlbumRouteListsRecordTargets() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_ASSIST": "1",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(on: model, targets: [eatAlbumTarget()])
        let draft = "@ea"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            model.completionResponse?.context == "route"
                && self.analysisSettled(for: model, recordURL: recordURL, draft: draft)
        }

        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "eat/")
        XCTAssertEqual(model.completionResponse?.candidates.first?.replacement, "eat/")
        XCTAssertFalse(
            model.completionResponse?.candidates.first?.recordContinuation?.nextMissingField
                ?? true
        )
        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "@eat/")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 5)

        await waitUntil { model.completionResponse?.context == "record_target" }
        XCTAssertEqual(model.completionResponse?.context, "record_target")
        XCTAssertTrue(recordLog(recordURL).contains("capture-complete"))
        XCTAssertFalse(recordLog(recordURL).contains("--next-missing-field"))
    }

    func testAcceptingItemLeadingAlbumRouteInBatchListsRecordTargets() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_ASSIST": "1",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(on: model, targets: [eatAlbumTarget()])
        let draft = "Buy milk\n\n@ea"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            model.completionResponse?.context == "route"
                && self.analysisSettled(for: model, recordURL: recordURL, draft: draft)
        }

        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "eat/")
        XCTAssertEqual(model.completionResponse?.candidates.first?.replacement, "eat/")
        XCTAssertFalse(
            model.completionResponse?.candidates.first?.recordContinuation?.nextMissingField
                ?? true
        )
        XCTAssertTrue(model.acceptSelectedCompletion())
        let accepted = "Buy milk\n\n@eat/"
        XCTAssertEqual(model.plainDraft, accepted)
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), accepted.utf8.count)

        await waitUntil { model.completionResponse?.context == "record_target" }
        XCTAssertEqual(model.completionResponse?.context, "record_target")
        XCTAssertTrue(recordLog(recordURL).contains("capture-complete"))
        XCTAssertFalse(recordLog(recordURL).contains("--next-missing-field"))
    }

    func testTitleBearingAlbumSlashStillUsesCachedRecordRoute() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_ASSIST": "1",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(on: model, targets: [eatAlbumTarget()])
        let draft = "Ramen Nagi @eat/"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            self.analysisSettled(for: model, recordURL: recordURL, draft: draft)
        }

        XCTAssertEqual(model.completionResponse?.context, "route")
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "eat/")
        XCTAssertEqual(model.completionResponse?.candidates.first?.kind, "record")
        XCTAssertEqual(model.completionResponse?.candidates.first?.replacement, "eat/ ")
        XCTAssertFalse(recordLog(recordURL).contains("capture-complete"))
    }

    func testRecordRouteRowsDoNotQuickCommitPlusOrComma() async throws {
        for separator in ["+", ","] {
            let recordURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
            let model = CapturePanelModel(debounceNanoseconds: 0)
            model.processClient = BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_ASSIST": "1",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            )
            installTargetCache(
                on: model,
                targets: [
                    CaptureTarget(
                        route: "movies/",
                        name: "movies",
                        label: "Movie",
                        kind: "record",
                        relativePath: "movies.md",
                        recordType: "movie",
                        emoji: "🎬",
                        count: 10
                    ),
                ]
            )
            let draft = "The Little Mermaid @mo"
            model.plainDraft = draft
            model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
            await waitUntil { self.analysisSettled(for: model, recordURL: recordURL, draft: draft) }

            XCTAssertEqual(model.completionResponse?.candidates.first?.route, "movies/")
            XCTAssertEqual(model.completionResponse?.candidates.first?.kind, "record")

            let typedDraft = "\(draft)\(separator)"
            model.plainDraft = typedDraft
            model.editorTextDidChange(cursorUTF8Offset: typedDraft.utf8.count)

            // The skip decision keeps the keystroke literal: no accept, no
            // vault mutation, and the cached record row stays offered.
            XCTAssertEqual(model.plainDraft, typedDraft)
            XCTAssertTrue(model.completionVisible)
            XCTAssertEqual(model.selectedCompletion?.kind, "record")
            XCTAssertEqual(model.selectedCompletion?.route, "movies/")
            XCTAssertEqual(model.selectedCompletion?.replacement, "movies/ ")
            XCTAssertFalse(recordLog(recordURL).contains("--next-missing-field"))
            XCTAssertFalse(hasMutationCapture(in: recordLog(recordURL)))
            XCTAssertTrue(model.completionResponse?.candidates.contains(where: { $0.kind == "record" && $0.route == "movies/" }) == true)
        }
    }

    func testGlobalRouteSpanSkipsCacheAndUsesBobComplete() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "mac_inbox",
                    name: "mac_inbox",
                    label: "mac_inbox.md",
                    kind: "inbox",
                    relativePath: "mac_inbox.md"
                ),
            ]
        )
        let draft = "@@ma\nFirst task"
        model.plainDraft = draft

        model.editorTextDidChange(cursorUTF8Offset: "@@ma".utf8.count)
        await waitUntil { self.analysisSettled(for: model, recordURL: recordURL, draft: draft) }

        XCTAssertEqual(model.completionResponse?.context, "route")
        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 2, end: 4))
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "mac_inbox")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- \(draft)"))
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- \(draft)"))
        XCTAssertTrue(record.contains("capture-complete"))
    }

    func testTaskBlockIDAuthoredIDSideOpensNewIDComposerWithLivePreview() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = "idea @mac_inbox^new-id"

        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()

        // An authored `^` ID at the caret end opens the New ID composer,
        // exactly like typing forward: Bob answers `task_block_id`.
        guard case .blockID(let context) = model.picker?.source else {
            return XCTFail("Expected block-ID picker source")
        }
        XCTAssertTrue(context.isNewIDMode)
        XCTAssertEqual(model.picker?.filterText, "new-id")
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs, ["new:new-id"])
        XCTAssertEqual(model.picker?.selectedRowID, "new:new-id")

        await waitUntil {
            guard case .ready(let preview) = model.previewState else {
                return false
            }
            return preview.taskLine == "- [ ] #task idea [created::2026-08-14] ^new-id"
        }

        XCTAssertNil(model.completionResponse)
        guard case .ready(let preview) = model.previewState else {
            return XCTFail("Expected ready preview")
        }
        XCTAssertEqual(preview.kind, "task")
        XCTAssertEqual(preview.blockID, "new-id")
        XCTAssertNil(preview.dayFile)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- idea @mac_inbox^new-id"))
        XCTAssertTrue(record.contains("capture-complete"))
    }

    func testRangeSelectionSuppressesCompletionButKeepsPreviewAnalysis() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = "prefix [[AI suffix"

        model.editorSelectionDidChange(cursorUTF8Offset: nil)
        await waitUntil {
            if case .ready = model.previewState {
                return true
            }
            return false
        }

        XCTAssertNil(model.completionResponse)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- prefix [[AI suffix"))
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- prefix [[AI suffix"))
        XCTAssertFalse(record.contains("capture-complete"))
    }

    func testPlusSubBulletAndCaretIdOnlySubmitThroughDirectArgv() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        model.plainDraft = "Follow up @file^new-id"
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }
        XCTAssertEqual(model.lastSuccess?.kind, "task")
        XCTAssertEqual(model.lastSuccess?.blockID, "new-id")
        XCTAssertNil(model.lastSuccess?.dayFile)
        XCTAssertNil(model.lastSuccess?.blockLink)
        XCTAssertNil(model.lastSuccess?.pomodoroLinkPlacement)

        model.plainDraft = "Add context @file+parent-id"
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }
        XCTAssertEqual(model.lastSuccess?.kind, "sub_bullet")
        XCTAssertEqual(model.lastSuccess?.blockID, "parent-id")

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --format json --refuse-override -- Follow up @file^new-id"))
        XCTAssertTrue(record.contains("argv=capture --format json --refuse-override -- Add context @file+parent-id"))
    }

    func testPreviewDecodesAuthoredIdOnlyTaskWithoutPomodoroFields() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        model.plainDraft = "Follow up @file^new-id"

        model.preview()
        await waitUntil { !model.isPreviewing }

        XCTAssertEqual(model.previewResult?.kind, "task")
        XCTAssertEqual(model.previewResult?.blockID, "new-id")
        XCTAssertEqual(
            model.previewResult?.taskLine,
            "- [ ] #task Follow up [created::2026-08-14] ^new-id"
        )
        XCTAssertNil(model.previewResult?.dayFile)
        XCTAssertNil(model.previewResult?.blockLink)
        XCTAssertNil(model.previewResult?.pomodoroLinkPlacement)
    }

    func testCachedRouteCompletionWorksOnPlusAndCaretRouteSpans() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "file",
                    name: "file",
                    label: "file.md",
                    kind: "area",
                    relativePath: "file.md"
                ),
            ]
        )

        model.plainDraft = "Add context @file+parent-id"
        model.editorTextDidChange(cursorUTF8Offset: "Add context @file".utf8.count)
        await waitUntil { self.analysisSettled(for: model, recordURL: recordURL, draft: "Add context @file+parent-id") }
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "file")
        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 13, end: 17))

        model.plainDraft = "Follow up @file^new-id"
        model.editorTextDidChange(cursorUTF8Offset: "Follow up @file".utf8.count)
        await waitUntil { self.analysisSettled(for: model, recordURL: recordURL, draft: "Follow up @file^new-id") }
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "file")
        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 11, end: 15))

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- Add context @file+parent-id"))
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- Add context @file+parent-id"))
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- Follow up @file^new-id"))
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- Follow up @file^new-id"))
        XCTAssertFalse(record.contains("capture-complete"))
    }

    func testLeadingBareAtUsesCachedRouteCompletionAfterSigil() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(route: "file", name: "file", label: "file.md", kind: "area", relativePath: "file.md"),
            ]
        )

        model.plainDraft = "@"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { model.completionResponse?.context == "route" }

        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 1, end: 1))
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "file")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- @"))
        XCTAssertFalse(
            record.contains("argv=capture-complete --all-tasks --cursor 1 --format json -- @")
        )
    }

    func testLeadingRouteFragmentKeepsCachedCompletionDespiteLiteralParse() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(route: "file", name: "file", label: "file.md", kind: "area", relativePath: "file.md"),
                CaptureTarget(route: "cash", name: "cash", label: "cash.md", kind: "area", relativePath: "cash.md"),
            ]
        )

        model.plainDraft = "@fi"
        model.editorTextDidChange(cursorUTF8Offset: 3)
        await waitUntil { self.analysisSettled(for: model, recordURL: recordURL, draft: "@fi") }

        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 1, end: 3))
        XCTAssertEqual(model.completionResponse?.candidates.map(\.route), ["file"])
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- @fi"))
        XCTAssertFalse(record.contains("capture-complete"))
    }

    func testLeadingRouteFragmentCacheMissFallsBackToBobCompletion() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(route: "today", name: "today", label: "today.md", kind: "inbox", relativePath: "today.md"),
            ]
        )

        model.plainDraft = "@fi"
        model.editorTextDidChange(cursorUTF8Offset: 3)
        await waitUntil { model.completionResponse?.context == "route" }

        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 1, end: 3))
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "file")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- @fi"))
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 3 --format json -- @fi"))
    }

    func testPlusCommitsLeadingRouteCompletionAndSelectsTask() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(route: "file", name: "file", label: "file.md", kind: "area", relativePath: "file.md"),
            ]
        )

        model.plainDraft = "@fi"
        model.editorTextDidChange(cursorUTF8Offset: 3)
        await waitUntil { model.completionResponse?.context == "route" }

        model.plainDraft = "@fi+"
        model.editorTextDidChange(cursorUTF8Offset: nil)

        XCTAssertEqual(model.plainDraft, "@file+")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 6)
        await waitUntil { model.completionResponse?.context == "task" }
        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 6, end: 6))
        XCTAssertEqual(model.completionResponse?.candidates.first?.blockID, "goog-exit")

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, "@file+goog-exit")
        XCTAssertNil(model.completionResponse)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 6 --format json -- @file+"))
    }

    func testPlusCommitsPartialCachedRouteCompletionAndOpensTaskPicker() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(route: "cash", name: "cash", label: "cash.md", kind: "area", relativePath: "cash.md"),
            ]
        )

        model.plainDraft = "Call bank @Ca"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil { model.completionResponse?.context == "route" }
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "cash")

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = model.plainDraft
        let end = (textView.string as NSString).length
        textView.setSelectedRange(NSRange(location: end, length: 0))
        CapturePanelController.noteSeparatorToggleIntentIfEligible(
            event: NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "+",
                charactersIgnoringModifiers: "+",
                isARepeat: false,
                keyCode: 24
            )!,
            firstResponder: textView,
            model: model,
            modalFieldActive: false
        )
        textView.insertText("+", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        model.editorTextDidChange(cursorUTF8Offset: nil)

        XCTAssertEqual(model.plainDraft, "Call bank @cash+")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 16)

        await waitUntil { model.completionResponse?.context == "task" }
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(nonCloseAliasRewriteCalls(in: record).isEmpty)
        XCTAssertTrue(
            record.contains("argv=capture-complete --all-tasks --cursor 16 --format json -- Call bank @cash+")
        )
    }

    func testCommaCommitsPartialRouteThenBobOpensParentTaskPicker() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_PARENT_TASK_COMMA": "1",
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "cash", name: "cash", label: "cash.md", kind: "area",
                    relativePath: "cash.md")
            ]
        )

        model.plainDraft = "Call bank @ca"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil { model.completionResponse?.context == "route" }
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "cash")

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = model.plainDraft
        textView.setSelectedRange(
            NSRange(location: (textView.string as NSString).length, length: 0))
        wireNativeApply(model, textView: textView)
        let editorSync = bindEditor(model, to: textView)
        CapturePanelController.noteSeparatorToggleIntentIfEligible(
            event: NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: ",",
                charactersIgnoringModifiers: ",",
                isARepeat: false,
                keyCode: 43
            )!,
            firstResponder: textView,
            model: model,
            modalFieldActive: false
        )
        textView.insertText(",", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        model.editorTextDidChange(cursorUTF8Offset: nil)

        await waitUntil {
            model.plainDraft == "Call bank @cash+" && model.pickerSourceIsParentTask
        }
        withExtendedLifetime(editorSync) {}
        XCTAssertEqual(textView.string, "Call bank @cash+")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 16)
        XCTAssertNil(model.completionResponse)
        guard case .parentTask(let context)? = model.picker?.source else {
            XCTFail("expected a parent-task picker")
            return
        }
        XCTAssertEqual(context.scope, .note)
        XCTAssertEqual(context.scopeToken, "@cash+")
        XCTAssertEqual(context.noteTarget, "cash.md")
        XCTAssertEqual(context.continuation, " +")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains("argv=capture-rewrite --cursor 16 --format json -- Call bank @cash,"))
        XCTAssertTrue(
            record.contains(
                "argv=capture-complete --all-tasks --cursor 16 --format json -- Call bank @cash+"))
    }

    func testCommaOnExactRouteUsesBobRewriteLane() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_PARENT_TASK_COMMA": "1",
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "cash", name: "cash", label: "cash.md", kind: "area",
                    relativePath: "cash.md")
            ]
        )

        model.plainDraft = "Call bank @cash"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil { model.completionResponse?.context == "route" }

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = model.plainDraft
        textView.setSelectedRange(
            NSRange(location: (textView.string as NSString).length, length: 0))
        wireNativeApply(model, textView: textView)
        let editorSync = bindEditor(model, to: textView)
        CapturePanelController.noteSeparatorToggleIntentIfEligible(
            event: NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: ",",
                charactersIgnoringModifiers: ",",
                isARepeat: false,
                keyCode: 43
            )!,
            firstResponder: textView,
            model: model,
            modalFieldActive: false
        )
        textView.insertText(",", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        model.editorTextDidChange(cursorUTF8Offset: nil)

        await waitUntil {
            model.plainDraft == "Call bank @cash+" && model.pickerSourceIsParentTask
        }
        withExtendedLifetime(editorSync) {}
        XCTAssertEqual(textView.string, "Call bank @cash+")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 16)
        XCTAssertNil(model.completionResponse)
        guard case .parentTask(let context)? = model.picker?.source else {
            XCTFail("expected a parent-task picker")
            return
        }
        XCTAssertEqual(context.scope, .note)
        XCTAssertEqual(context.scopeToken, "@cash+")
        XCTAssertEqual(context.continuation, " +")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains("argv=capture-rewrite --cursor 16 --format json -- Call bank @cash,"))
        XCTAssertTrue(
            record.contains(
                "argv=capture-complete --all-tasks --cursor 16 --format json -- Call bank @cash+"))
        XCTAssertFalse(
            record.contains(
                "capture-complete --all-tasks --cursor 16 --format json -- Call bank @cash,"))
    }

    func testPlusOnExactTypedRouteKeepsDraftAndOpensTaskPicker() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(route: "cash", name: "cash", label: "cash.md", kind: "area", relativePath: "cash.md"),
            ]
        )

        model.plainDraft = "Call bank @Cash"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil { model.completionResponse?.context == "route" }
        XCTAssertEqual(model.completionResponse?.candidates.count, 1)
        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "cash")

        model.plainDraft = "Call bank @Cash+"
        model.editorTextDidChange(cursorUTF8Offset: nil)

        // An exact typed route (case-insensitive) is kept as typed, never re-cased.
        XCTAssertEqual(model.plainDraft, "Call bank @Cash+")

        await waitUntil { model.completionResponse?.context == "task" }
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains("argv=capture-complete --all-tasks --cursor 16 --format json -- Call bank @Cash+")
        )
    }

    func testPlusWithNavigatedSelectionInsertsSecondCandidateRoute() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(route: "dev", name: "dev", label: "dev.md", kind: "area", relativePath: "dev.md"),
                CaptureTarget(route: "design", name: "design", label: "design.md", kind: "area", relativePath: "design.md"),
            ]
        )

        model.plainDraft = "Add note @de"
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil { model.completionResponse?.context == "route" }
        XCTAssertEqual(model.completionResponse?.candidates.map(\.route), ["dev", "design"])

        model.selectNextCompletion()
        XCTAssertEqual(model.selectedCompletion?.route, "design")

        model.plainDraft = "Add note @de+"
        model.editorTextDidChange(cursorUTF8Offset: nil)

        XCTAssertEqual(model.plainDraft, "Add note @design+")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 17)

        await waitUntil { model.completionResponse?.context == "task" }
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains("argv=capture-complete --all-tasks --cursor 17 --format json -- Add note @design+")
        )
    }

    func testPlusDoesNotCommitOutsideCommitConditions() async throws {
        // (a) The `+` lands inside the route text, not immediately after it.
        let recordURLA = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let modelA = CapturePanelModel(debounceNanoseconds: 0)
        modelA.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURLA.path,
            ]
        )
        installTargetCache(
            on: modelA,
            targets: [
                CaptureTarget(route: "cash", name: "cash", label: "cash.md", kind: "area", relativePath: "cash.md"),
            ]
        )
        modelA.plainDraft = "Call bank @Cash"
        modelA.editorTextDidChange(cursorUTF8Offset: modelA.plainDraft.utf8.count)
        await waitUntil { modelA.completionResponse?.context == "route" }

        modelA.plainDraft = "Call bank @Ca+sh"
        modelA.editorTextDidChange(cursorUTF8Offset: nil)
        XCTAssertEqual(modelA.plainDraft, "Call bank @Ca+sh")

        // (b) The route query is still empty (a bare `@` trigger); a bare `@` followed
        // by `+` must never be auto-filled.
        let recordURLB = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let modelB = CapturePanelModel(debounceNanoseconds: 0)
        modelB.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURLB.path,
            ]
        )
        installTargetCache(
            on: modelB,
            targets: [
                CaptureTarget(route: "cash", name: "cash", label: "cash.md", kind: "area", relativePath: "cash.md"),
            ]
        )
        modelB.plainDraft = "note @"
        modelB.editorTextDidChange(cursorUTF8Offset: modelB.plainDraft.utf8.count)
        await waitUntil { modelB.completionResponse?.context == "route" }
        XCTAssertFalse(modelB.completionResponse?.candidates.isEmpty ?? true)

        modelB.plainDraft = "note @+"
        modelB.editorTextDidChange(cursorUTF8Offset: nil)
        XCTAssertEqual(modelB.plainDraft, "note @+")

        // (c) The visible completion is not a route (e.g. an already-open task list).
        let modelC = CapturePanelModel()
        modelC.plainDraft = "Add context @file+"
        modelC.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 19,
            replacement: CaptureRange(start: 19, end: 19),
            context: "task",
            candidates: [
                CaptureCompletionCandidate(replacement: "goog-exit", route: "file")
            ]
        )

        modelC.plainDraft = "Add context @file++"
        modelC.editorTextDidChange(cursorUTF8Offset: nil)
        XCTAssertEqual(modelC.plainDraft, "Add context @file++")
    }

    func testEditorSelectionDidChangeUsesEmittedSelectionNotStaleModelState() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(route: "cash", name: "cash", label: "cash.md", kind: "area", relativePath: "cash.md"),
            ]
        )
        model.plainDraft = "Call bank @Cash+"

        // Simulate the `@Published` willSet ordering: `model.editorSelection` still
        // holds the caret from before the edit (15) while the freshly emitted value
        // from the selection publisher already reflects the new caret (16).
        let staleIndex = try XCTUnwrap(attributedStringIndex(in: model.attributedDraft, utf8Offset: 15))
        model.editorSelection = AttributedTextSelection(insertionPoint: staleIndex)

        let emittedIndex = try XCTUnwrap(attributedStringIndex(in: model.attributedDraft, utf8Offset: 16))
        model.editorSelectionDidChange(to: AttributedTextSelection(insertionPoint: emittedIndex))

        await waitUntil {
            let record = (try? String(contentsOf: recordURL)) ?? ""
            return record.contains("argv=capture-complete --all-tasks --cursor 16 --format json -- Call bank @Cash+")
        }

        let record = try String(contentsOf: recordURL)
        XCTAssertFalse(record.contains("argv=capture-complete --all-tasks --cursor 15"))
    }

    func testRouteCompletionFallsBackToBobWhenCacheHasNoMatch() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "today",
                    name: "today",
                    label: "today.md",
                    kind: "inbox",
                    relativePath: "today.md"
                ),
            ]
        )
        model.plainDraft = "idea @ma"

        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil { model.completionResponse?.context == "route" }

        XCTAssertEqual(model.completionResponse?.candidates.first?.route, "mac_inbox")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 8 --format json -- idea @ma"))
    }

    func testInteractivePlaceholderCompletionUsesBobEvenWithMatchingCache() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "cash",
                    name: "cash",
                    label: "cash.md",
                    kind: "area",
                    relativePath: "cash.md"
                ),
            ]
        )
        model.plainDraft = "Call bank @Cash+"

        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        await waitUntil {
            let record = (try? String(contentsOf: recordURL)) ?? ""
            return record.contains("argv=capture-complete --all-tasks --cursor 16 --format json -- Call bank @Cash+")
        }

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- Call bank @Cash+"))
        XCTAssertTrue(
            record.contains("argv=capture-complete --all-tasks --cursor 16 --format json -- Call bank @Cash+")
        )
    }

    func testPlusRightSideOffersTasksAndCaretAuthoredIdOpensNewIDPicker() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installTargetCache(
            on: model,
            targets: [
                CaptureTarget(
                    route: "cash",
                    name: "cash",
                    label: "cash.md",
                    kind: "area",
                    relativePath: "cash.md"
                ),
            ]
        )

        model.plainDraft = "note @Cash+goog"
        model.editorTextDidChange(cursorUTF8Offset: "note @Cash+goog".utf8.count)
        await waitUntil { model.completionResponse?.context == "task" }
        XCTAssertEqual(model.completionResponse?.candidates.first?.blockID, "goog-exit")
        XCTAssertTrue(model.completionVisible)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 15 --format json -- note @Cash+goog"))

        // The authored `^` ID now opens the New ID picker instead of the
        // inline list: no inline completion, but a picker seeded with the
        // typed part.
        model.plainDraft = "Do work @Dev^new-id"
        model.editorTextDidChange(cursorUTF8Offset: "Do work @Dev^new-id".utf8.count)
        await waitUntil { model.pickerVisible }
        XCTAssertFalse(model.completionVisible)
        XCTAssertNil(model.completionResponse)
        XCTAssertEqual(model.picker?.filterText, "new-id")
        guard case .blockID(let context) = model.picker?.source else {
            XCTFail("expected a block-ID picker source")
            return
        }
        XCTAssertTrue(context.isNewIDMode)
    }

    func testHashAfterResolvedSubBulletOpensDrawerCompletion() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "Postgres 17 minimum @foo+bar#"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil { model.completionResponse?.context == "drawer" }

        XCTAssertTrue(model.completionVisible)
        // The replacement covers the glued `#` and the name.
        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 28, end: 29))
        XCTAssertEqual(model.completionResponse?.candidates.first?.replacement, "#requirements")
        XCTAssertEqual(model.completionResponse?.candidates.first?.title, "Requirements")
        XCTAssertEqual(model.completionResponse?.candidates.first?.text, "Upgrade Postgres")
        XCTAssertEqual(model.completionResponse?.candidates.first?.blockID, "bar")
        XCTAssertEqual(model.completionResponse?.candidates.first?.entryCount, 3)
        XCTAssertEqual(model.completionResponse?.target?.blockID, "bar")
        XCTAssertNil(model.selectedCompletionIndex, "the empty-query drawer menu opens unselected")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture-complete --all-tasks --cursor 29 --format json -- Postgres 17 minimum @foo+bar#"
            )
        )
    }

    func testTypedSubBulletDrawerKeepsDrawerCompletionOpenAndPreselectsTheBestRow() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "Postgres 17 minimum @foo+bar#req"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil { model.completionResponse?.context == "drawer" }

        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 28, end: 32))
        XCTAssertEqual(model.completionResponse?.candidates.first?.replacement, "#requirements")
        XCTAssertEqual(model.selectedCompletionIndex, 0, "typing preselects the best row")
    }

    func testBareTrailingHashOpensTaskTypeNotDrawerCompletion() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_TASK_TYPE_CHOOSER": "1",
            ]
        )
        let draft = "jot idea #"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil { model.completionResponse?.context == "task_type" }
        XCTAssertEqual(model.completionResponse?.query, "")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete"))
    }

    func testNoteBulletHashStillOpensSectionCompletion() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "jot idea @foo#"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil { model.completionResponse?.context == "section" }

        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(model.completionResponse?.candidates.first?.title, "Ideas")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture-complete --all-tasks --cursor 14 --format json -- jot idea @foo#"
            )
        )
    }

    func testAcceptingDrawerCandidateInsertsSlugAndLandsCaret() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "Postgres 17 minimum @foo+bar#"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil { model.completionResponse?.context == "drawer" }

        // Tab on the unselected menu takes the first row.
        model.acceptSelectedCompletion()

        let accepted = "Postgres 17 minimum @foo+bar#requirements"
        XCTAssertEqual(model.plainDraft, accepted)
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), accepted.utf8.count)
        XCTAssertNil(model.completionResponse)
        XCTAssertFalse(model.completionVisible)
        XCTAssertNil(model.taskIDPrompt)
    }

    func testMissingTaskCompletionOpensTaskIDPromptWithoutChangingDraft() {
        let model = CapturePanelModel()
        installMissingTaskCompletion(on: model)
        let initialFocusSequence = model.focusRequest.sequence

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, "note @Cash+goog")
        XCTAssertFalse(model.completionVisible)
        XCTAssertEqual(model.taskIDPrompt?.candidate.text, "Plan the handoff")
        XCTAssertEqual(model.taskIDPrompt?.candidate.route, "cash")
        XCTAssertEqual(model.taskIDPrompt?.candidate.taskRef, "8:missingidea")
        XCTAssertEqual(model.taskIDPrompt?.draftSnapshot, "note @Cash+goog")
        XCTAssertEqual(model.taskIDPrompt?.replacementRange, CaptureRange(start: 11, end: 15))
        XCTAssertEqual(model.statusText, "Add block ID")
        XCTAssertEqual(model.focusRequest.target, .taskIDPromptBlockID)
        XCTAssertGreaterThan(model.focusRequest.sequence, initialFocusSequence)
        XCTAssertTrue(model.editorInputLocked)
    }

    func testTaskIDPromptLocksEditorInPresentingTurn() async {
        let model = CapturePanelModel()
        installMissingTaskCompletion(on: model)

        model.acceptSelectedCompletion()

        XCTAssertTrue(model.taskIDPromptVisible)
        XCTAssertEqual(model.focusRequest.target, .taskIDPromptBlockID)
        XCTAssertTrue(model.editorInputLocked)

        await Task.yield()

        XCTAssertTrue(model.editorInputLocked)
        XCTAssertTrue(model.taskIDPromptVisible)
        XCTAssertEqual(model.focusRequest.target, .taskIDPromptBlockID)
    }

    func testCancelTaskIDPromptUnlocksEditorImmediately() async {
        let model = CapturePanelModel()
        installMissingTaskCompletion(on: model)

        model.acceptSelectedCompletion()
        XCTAssertTrue(model.taskIDPromptVisible)
        XCTAssertTrue(model.editorInputLocked)
        model.cancelTaskIDPrompt()

        XCTAssertNil(model.taskIDPrompt)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.focusRequest.target, .editor)

        await Task.yield()
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertNil(model.taskIDPrompt)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.focusRequest.target, .editor)
    }

    func testPrepareForDismissalClearsTaskIDPromptAndEditorInputLock() async {
        let model = CapturePanelModel()
        installMissingTaskCompletion(on: model)
        model.acceptSelectedCompletion()
        XCTAssertTrue(model.editorInputLocked)

        model.prepareForDismissal()

        XCTAssertNil(model.taskIDPrompt)
        XCTAssertFalse(model.editorInputLocked)
    }

    func testLaterBatchTaskIDPromptSuccessSplicesGlobalRangeAndKeepsCaptureContract() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = laterTaskBatchDraft()
        let assignedDraft = laterTaskIDBatchDraft()
        let draftSuffix = "File follow-up @file+hand"
        let assignedSuffix = "File follow-up @file+new-id"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            model.completionResponse?.context == "task"
                && model.completionResponse?.candidates.count == 2
        }
        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 39, end: 43))
        XCTAssertEqual(model.plainDraft, draft)

        model.selectedCompletionIndex = 1
        model.acceptSelectedCompletion()
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(model.taskIDPrompt?.draftSnapshot, draft)
        XCTAssertEqual(model.taskIDPrompt?.replacementRange, CaptureRange(start: 39, end: 43))
        XCTAssertEqual(model.taskIDPrompt?.candidate.text, "Plan the handoff")

        model.updateTaskIDPromptBlockID("new-id")
        model.submitTaskIDPrompt()
        await waitUntil { model.taskIDPrompt == nil && model.plainDraft == assignedDraft }

        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), assignedDraft.utf8.count)
        XCTAssertNil(model.completionResponse)
        XCTAssertFalse(model.editorInputLocked)
        await waitUntil {
            guard case .ready(let preview) = model.previewState else {
                return false
            }
            return preview.normalizedCaptures.map(\.text) == ["Plan café", "File follow-up"]
        }
        guard case .ready(let livePreview) = model.previewState else {
            return XCTFail("Expected ready live preview")
        }
        XCTAssertEqual(livePreview.normalizedCaptures.map(\.kind), ["task", "sub_bullet"])

        var record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains("argv=capture-complete --all-tasks --cursor 43 --format json -- ")
        )
        XCTAssertTrue(record.contains(draftSuffix))
        XCTAssertEqual(
            record.components(
                separatedBy: "argv=capture-task-id --route file --task-ref 8:missingidea --block-id new-id --format json"
            ).count - 1,
            1
        )
        XCTAssertTrue(record.contains("argv=capture-parse --format json\nstdin="))
        XCTAssertTrue(
            record.contains("argv=capture --dry-run --no-clip --format json\nstdin=")
        )
        XCTAssertTrue(record.contains(assignedSuffix))

        model.preview()
        await waitUntil { !model.isPreviewing }
        XCTAssertEqual(model.previewResults.map(\.text), ["Plan café", "File follow-up"])

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(model.lastSuccessResults.map(\.text), ["Plan café", "File follow-up"])

        record = try String(contentsOf: recordURL)
        XCTAssertEqual(
            record.components(
                separatedBy: "argv=capture --format json --dry-run\nstdin="
            ).count - 1,
            1
        )
        XCTAssertEqual(
            record.components(
                separatedBy: "argv=capture --format json --refuse-override\nstdin="
            ).count - 1,
            1
        )
        XCTAssertTrue(record.contains(assignedSuffix))
    }

    func testTaskIDPromptRejectsInvalidLocalBlockIDWithoutCallingBob() throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installMissingTaskCompletion(on: model)
        model.acceptSelectedCompletion()
        let promptFocusSequence = model.focusRequest.sequence

        model.updateTaskIDPromptBlockID("bad_id")
        model.submitTaskIDPrompt()

        XCTAssertEqual(model.plainDraft, "note @Cash+goog")
        XCTAssertEqual(model.taskIDPrompt?.authoredID, "bad_id")
        XCTAssertEqual(model.taskIDPrompt?.errorMessage, "Use only letters, numbers, and hyphens.")
        XCTAssertEqual(model.focusRequest.target, .taskIDPromptBlockID)
        XCTAssertGreaterThan(model.focusRequest.sequence, promptFocusSequence)
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordURL.path))
    }

    func testTaskIDPromptSuccessSplicesReturnedIDAfterBobConfirms() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installMissingTaskCompletion(on: model)
        model.acceptSelectedCompletion()
        var focusEvents: [(target: CapturePanelFocusTarget, draft: String, cursor: Int?)] = []
        let focusCancellable = model.$focusRequest.dropFirst().sink { request in
            focusEvents.append(
                (
                    target: request.target,
                    draft: model.plainDraft,
                    cursor: model.collapsedSelectionUTF8Offset()
                )
            )
        }

        model.updateTaskIDPromptBlockID("new-id")
        model.submitTaskIDPrompt()
        await waitUntil { model.taskIDPrompt == nil && model.plainDraft == "note @Cash+new-id" }

        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), "note @Cash+new-id".utf8.count)
        XCTAssertNil(model.completionResponse)
        XCTAssertEqual(focusEvents.last?.target, .editor)
        XCTAssertEqual(focusEvents.last?.draft, "note @Cash+new-id")
        XCTAssertEqual(focusEvents.last?.cursor, "note @Cash+new-id".utf8.count)
        XCTAssertFalse(model.editorInputLocked)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains("argv=capture-task-id --route cash --task-ref 8:missingidea --block-id new-id --format json")
        )
        withExtendedLifetime(focusCancellable) {}
    }

    func testTaskIDPromptServerFailureRetainsDraftTaskAndAuthoredID() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"ok":false,"error":"block ID ^duplicate-id already exists in cash.md"}"#,
                "FAKE_BOB_EXIT": "1",
            ]
        )
        installMissingTaskCompletion(on: model)
        model.acceptSelectedCompletion()
        XCTAssertTrue(model.editorInputLocked)
        let promptFocusSequence = model.focusRequest.sequence

        model.updateTaskIDPromptBlockID("duplicate-id")
        model.submitTaskIDPrompt()
        await waitUntil { model.taskIDPrompt?.isSaving == false }

        XCTAssertEqual(model.plainDraft, "note @Cash+goog")
        XCTAssertEqual(model.taskIDPrompt?.candidate.text, "Plan the handoff")
        XCTAssertEqual(model.taskIDPrompt?.authoredID, "duplicate-id")
        XCTAssertEqual(model.taskIDPrompt?.errorMessage, "block ID ^duplicate-id already exists in cash.md")
        XCTAssertEqual(model.statusText, "Add block ID failed")
        XCTAssertEqual(model.focusRequest.target, .taskIDPromptBlockID)
        XCTAssertGreaterThan(model.focusRequest.sequence, promptFocusSequence)
        XCTAssertTrue(model.editorInputLocked)
        XCTAssertNotNil(model.taskIDPrompt)
    }

    func testLaterBatchTaskIDPromptServerFailureRetainsEntireDraftAndSelection() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"ok":false,"error":"block ID ^duplicate-id already exists in file.md"}"#,
                "FAKE_BOB_EXIT": "1",
            ]
        )
        installLaterTaskBatchMissingTaskCompletion(on: model)
        model.acceptSelectedCompletion()

        model.updateTaskIDPromptBlockID("duplicate-id")
        model.submitTaskIDPrompt()
        await waitUntil { model.taskIDPrompt?.isSaving == false }

        XCTAssertEqual(model.plainDraft, laterTaskBatchDraft())
        XCTAssertEqual(model.taskIDPrompt?.candidate.text, "Plan the handoff")
        XCTAssertEqual(model.taskIDPrompt?.authoredID, "duplicate-id")
        XCTAssertEqual(model.taskIDPrompt?.replacementRange, CaptureRange(start: 39, end: 43))
        XCTAssertEqual(model.taskIDPrompt?.errorMessage, "block ID ^duplicate-id already exists in file.md")
        XCTAssertEqual(model.statusText, "Add block ID failed")
    }

    func testLaterBatchTaskIDPromptTransportFailureRetainsEntireDraftAndSelection() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_EXIT": "64",
            ]
        )
        installLaterTaskBatchMissingTaskCompletion(on: model)
        model.acceptSelectedCompletion()

        model.updateTaskIDPromptBlockID("new-id")
        model.submitTaskIDPrompt()
        await waitUntil { model.taskIDPrompt?.isSaving == false }

        XCTAssertEqual(model.plainDraft, laterTaskBatchDraft())
        XCTAssertEqual(model.taskIDPrompt?.candidate.text, "Plan the handoff")
        XCTAssertEqual(model.taskIDPrompt?.authoredID, "new-id")
        XCTAssertEqual(model.taskIDPrompt?.replacementRange, CaptureRange(start: 39, end: 43))
        XCTAssertTrue(model.taskIDPrompt?.errorMessage?.contains("bob command failed (exit 64)") == true)
        XCTAssertEqual(model.statusText, "Add block ID failed")
    }

    func testCancelTaskIDPromptRestoresChooserSelectionWithoutMutation() {
        let model = CapturePanelModel()
        installMissingTaskCompletion(on: model)
        model.acceptSelectedCompletion()
        model.updateTaskIDPromptBlockID("new-id")
        let promptFocusSequence = model.focusRequest.sequence

        model.cancelTaskIDPrompt()

        XCTAssertNil(model.taskIDPrompt)
        XCTAssertEqual(model.plainDraft, "note @Cash+goog")
        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(model.selectedCompletionIndex, 1)
        XCTAssertEqual(model.completionResponse?.candidates[1].text, "Plan the handoff")
        XCTAssertEqual(model.focusRequest.target, .editor)
        XCTAssertGreaterThan(model.focusRequest.sequence, promptFocusSequence)
    }

    func testLaterBatchCancelTaskIDPromptRestoresChooserSelectionWithoutMutation() {
        let model = CapturePanelModel()
        installLaterTaskBatchMissingTaskCompletion(on: model)
        model.acceptSelectedCompletion()
        model.updateTaskIDPromptBlockID("new-id")

        model.cancelTaskIDPrompt()

        XCTAssertNil(model.taskIDPrompt)
        XCTAssertEqual(model.plainDraft, laterTaskBatchDraft())
        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(model.selectedCompletionIndex, 1)
        XCTAssertEqual(model.completionResponse?.replacement, CaptureRange(start: 39, end: 43))
        XCTAssertEqual(model.completionResponse?.candidates[1].text, "Plan the handoff")
    }

    func testLaterBatchTaskIDPromptStaleRangeRetainsDraftAndSelectionWithoutCallingBob() throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = laterTaskBatchDraft()
        model.plainDraft = draft
        model.taskIDPrompt = CaptureTaskIDPromptState(
            candidate: laterTaskBatchMissingCandidate(),
            draftSnapshot: draft,
            replacementRange: CaptureRange(start: 200, end: 204),
            selectedCompletionIndex: 1,
            authoredID: "new-id",
            isSaving: false,
            errorMessage: nil
        )

        model.submitTaskIDPrompt()

        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(model.taskIDPrompt?.candidate.text, "Plan the handoff")
        XCTAssertEqual(model.taskIDPrompt?.authoredID, "new-id")
        XCTAssertEqual(
            model.taskIDPrompt?.errorMessage,
            "Completion range is stale. Return to the task list and choose again."
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordURL.path))
    }

    func testCanceledTaskIDPromptIgnoresLateAssignmentResponse() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_DELAY_SECONDS": "0.2",
            ]
        )
        installMissingTaskCompletion(on: model)
        model.acceptSelectedCompletion()
        model.updateTaskIDPromptBlockID("new-id")

        model.submitTaskIDPrompt()
        XCTAssertEqual(model.taskIDPrompt?.isSaving, true)
        model.cancelTaskIDPrompt()
        let canceledFocusRequest = model.focusRequest
        try await Task.sleep(nanoseconds: 450_000_000)

        XCTAssertNil(model.taskIDPrompt)
        XCTAssertEqual(model.plainDraft, "note @Cash+goog")
        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(model.focusRequest, canceledFocusRequest)
    }

    func testAcceptingSelectablePomodoroNameSplicesSlug() {
        let model = CapturePanelModel()
        installPomodoroNameCompletion(on: model, query: "")

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, pomodoroNameDraft(query: "memory"))
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), pomodoroNameDraft(query: "memory").utf8.count)
        XCTAssertNil(model.completionResponse)
        XCTAssertNil(model.pomodoroNamePrompt)
    }

    func testAcceptingPomodoroCreationPreservesCanonicalMarkerWithoutNaming() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installPomodoroCreationCompletion(on: model, query: "fut", replacement: "future", name: "FUTURE")
        let initialFocusSequence = model.focusRequest.sequence

        model.acceptSelectedCompletion()

        let accepted = pomodoroNameDraft(query: "future")
        XCTAssertEqual(model.plainDraft, accepted)
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), accepted.utf8.count)
        XCTAssertNil(model.completionResponse)
        XCTAssertFalse(model.completionVisible)
        XCTAssertNil(model.pomodoroNamePrompt)
        XCTAssertNil(model.taskIDPrompt)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.focusRequest.target, .editor)
        XCTAssertGreaterThan(model.focusRequest.sequence, initialFocusSequence)
        XCTAssertEqual(model.statusText, "FUTURE will be created when captured")
        await waitUntil {
            if case .ready = model.previewState {
                return true
            }
            return false
        }
        let record = try String(contentsOf: recordURL)
        XCTAssertFalse(record.contains("capture-pomodoro-name"))
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- "))
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- "))
        XCTAssertTrue(record.contains(accepted))
    }

    func testAcceptingPomodoroCreationUsesGlobalRangeOnLaterNonASCIIItem() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = laterPomodoroCreationDraft(query: "fut")
        let accepted = laterPomodoroCreationDraft(query: "future")
        let marker = "@sase:some-id#"
        let prefix = String(draft[..<draft.range(of: marker)!.upperBound])
        installPomodoroCreationCompletion(
            on: model,
            draft: draft,
            replacementStart: prefix.utf8.count,
            replacement: "future",
            name: "FUTURE"
        )

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, accepted)
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), accepted.utf8.count)
        XCTAssertNil(model.completionResponse)
        XCTAssertNil(model.pomodoroNamePrompt)
        XCTAssertEqual(model.statusText, "FUTURE will be created when captured")
        await waitUntil {
            if case .ready = model.previewState {
                return true
            }
            return false
        }
        let record = try String(contentsOf: recordURL)
        XCTAssertFalse(record.contains("capture-pomodoro-name"))
        XCTAssertTrue(record.contains(accepted))
    }

    func testAcceptingNameableRowAfterCreationCandidateStillOpensNamePrompt() {
        let model = CapturePanelModel()
        installPomodoroCreationCompletion(on: model, query: "fut", replacement: "future", name: "FUTURE")
        model.selectedCompletionIndex = 1
        let initialFocusSequence = model.focusRequest.sequence

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, pomodoroNameDraft(query: "fut"))
        XCTAssertFalse(model.completionVisible)
        XCTAssertEqual(model.pomodoroNamePrompt?.candidate.taskRef, "38:0b1c2d3e")
        XCTAssertEqual(model.pomodoroNamePrompt?.authoredName, "FUT")
        XCTAssertEqual(model.statusText, "Name Pomodoro")
        XCTAssertEqual(model.focusRequest.target, .pomodoroNamePromptName)
        XCTAssertGreaterThan(model.focusRequest.sequence, initialFocusSequence)
        XCTAssertTrue(model.editorInputLocked)
        XCTAssertNil(model.taskIDPrompt)
    }

    func testAcceptingNameablePomodoroOpensPromptWithoutChangingDraft() {
        let model = CapturePanelModel()
        installPomodoroNameCompletion(on: model, query: "")
        model.selectedCompletionIndex = 1
        let initialFocusSequence = model.focusRequest.sequence

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, pomodoroNameDraft(query: ""))
        XCTAssertFalse(model.completionVisible)
        XCTAssertEqual(model.pomodoroNamePrompt?.candidate.taskRef, "38:0b1c2d3e")
        XCTAssertEqual(model.pomodoroNamePrompt?.authoredName, "")
        XCTAssertEqual(model.pomodoroNamePrompt?.draftSnapshot, pomodoroNameDraft(query: ""))
        XCTAssertEqual(model.pomodoroNamePrompt?.replacementRange, CaptureRange(start: 26, end: 26))
        XCTAssertEqual(model.statusText, "Name Pomodoro")
        XCTAssertEqual(model.focusRequest.target, .pomodoroNamePromptName)
        XCTAssertGreaterThan(model.focusRequest.sequence, initialFocusSequence)
        XCTAssertTrue(model.editorInputLocked)
        XCTAssertNil(model.taskIDPrompt)
    }

    func testPomodoroNamePromptPrefillsFromHyphenatedQuery() {
        let model = CapturePanelModel()
        installPomodoroNameCompletion(on: model, query: "deep-work")
        model.selectedCompletionIndex = 1

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.pomodoroNamePrompt?.authoredName, "DEEP WORK")
        XCTAssertEqual(model.plainDraft, pomodoroNameDraft(query: "deep-work"))
        XCTAssertEqual(model.pomodoroNamePromptCanonicalName, "DEEP WORK")
        XCTAssertTrue(model.pomodoroNamePromptCanSubmit)
    }

    func testPomodoroNamePromptLoadsAndUsesRecentThemeSuggestions() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_STDOUT": #"{"schema_version":1,"themes":[{"key":"books","name":"BOOKS","hue":"aqua","hue_source":"hash","hidden":false,"last_used":"2026-10-21","days_used":3}]}"#,
            ]
        )
        installPomodoroNameCompletion(on: model, query: "")
        model.selectedCompletionIndex = 1

        model.acceptSelectedCompletion()
        await waitUntil {
            model.pomodoroNamePrompt?.suggestionsLoading == false
                && model.pomodoroNamePrompt?.suggestions.first?.name == "BOOKS"
        }

        let theme = try XCTUnwrap(model.pomodoroNamePrompt?.suggestions.first)
        XCTAssertEqual(theme.hue, .aqua)
        model.usePomodoroNameSuggestion(theme)
        XCTAssertEqual(model.pomodoroNamePrompt?.authoredName, "BOOKS")
        await waitUntil {
            model.pomodoroNamePrompt?.suggestionQuery == "BOOKS"
                && model.pomodoroNamePrompt?.suggestionsLoading == false
        }
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=themes list --format json --limit 12"))
        XCTAssertTrue(record.contains("argv=themes list --format json --limit 12 --query BOOKS"))
    }

    func testPomodoroNamePromptUsesConfiguredThemesInConfigOrder() async throws {
        let stdout = """
            {"schema_version":1,"themes":[\
            {"key":"snack","name":"SNACK","hue":null,"hue_source":"unconfigured","hidden":false,"configured":false},\
            {"key":"build","name":"BUILD","hue":"yellow","hue_source":"config","hidden":false,"configured":true},\
            {"key":"plan","name":"PLAN","hue":"blue","hue_source":"config","hidden":false,"configured":true},\
            {"key":"chore","name":"CHORE","hue":"red","hue_source":"config","hidden":true,"configured":true}\
            ],"configured_themes":[\
            {"key":"plan","name":"PLAN","color":"blue"},\
            {"key":"build","name":"BUILD","color":"yellow"},\
            {"key":"chore","name":"CHORE","color":"red"}\
            ]}
            """
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": stdout,
            ]
        )
        installPomodoroNameCompletion(on: model, query: "")
        model.selectedCompletionIndex = 1

        model.acceptSelectedCompletion()
        await waitUntil {
            model.pomodoroNamePrompt?.suggestionsLoading == false
                && model.pomodoroNamePrompt?.suggestions.map(\.name) == ["PLAN", "BUILD"]
        }

        XCTAssertEqual(model.pomodoroNamePrompt?.configuredThemes?.map(\.key), [
            "plan", "build", "chore",
        ])
        model.updatePomodoroNamePromptName("SNACK")
        XCTAssertEqual(model.pomodoroNamePromptWarnings.map(\.label), ["SNACK"])
        XCTAssertEqual(
            model.pomodoroNamePromptWarnings.first?.message,
            "SNACK isn't one of your types; tasks here keep their own types"
        )
        model.updatePomodoroNamePromptName("BUI")
        XCTAssertTrue(model.pomodoroNamePromptWarnings.isEmpty)
        model.updatePomodoroNamePromptName("BUILD")
        XCTAssertTrue(model.pomodoroNamePromptWarnings.isEmpty)
    }

    func testVisibleThemeNotConfiguredWarningsHoldBackConfiguredPrefixes() throws {
        let model = CapturePanelModel()
        let draft = "=BUI"
        model.plainDraft = draft
        let insertion = try XCTUnwrap(
            attributedStringIndex(in: model.attributedDraft, utf8Offset: draft.utf8.count)
        )
        model.editorSelection = AttributedTextSelection(insertionPoint: insertion)
        model.configuredThemes = [
            CaptureConfiguredTheme(key: "build", name: "BUILD", color: .yellow)
        ]
        model.latestParse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: draft,
            mode: "task",
            spans: [
                CaptureSpan(
                    start: 1,
                    end: 4,
                    kind: "pomodoro_name",
                    themes: [
                        CapturePomodoroThemeRef(
                            key: "bui",
                            name: "BUI",
                            hueSource: "unconfigured",
                            configured: false,
                            start: 1,
                            end: 4
                        )
                    ]
                )
            ]
        )
        let success = CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: true,
            routeLabel: "Cash.md",
            relativeTarget: "Cash.md",
            target: "/tmp/Cash.md",
            text: draft,
            taskLine: "- [ ] \(draft)",
            kind: "task",
            created: "2026-08-14",
            placement: "append",
            warnings: [
                .structured(
                    StructuredCaptureWarning(
                        code: "theme_not_configured",
                        label: "BUI",
                        message: "BUI isn't one of your configured themes"
                    )
                )
            ]
        )

        XCTAssertTrue(model.visibleThemeNotConfiguredWarnings(from: success).isEmpty)

        let start = try XCTUnwrap(
            attributedStringIndex(in: model.attributedDraft, utf8Offset: 0)
        )
        model.editorSelection = AttributedTextSelection(insertionPoint: start)
        XCTAssertEqual(
            model.visibleThemeNotConfiguredWarnings(from: success).map(\.label),
            ["BUI"]
        )
    }

    func testCaretMoveWithUnconfiguredThemeDoesNotRewriteEditor() throws {
        let model = CapturePanelModel()
        let draft = "=#fo"
        model.plainDraft = draft
        let end = try XCTUnwrap(
            attributedStringIndex(in: model.attributedDraft, utf8Offset: draft.utf8.count)
        )
        model.editorSelection = AttributedTextSelection(insertionPoint: end)
        model.latestParse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: draft,
            mode: "pomodoro_start",
            spans: [
                CaptureSpan(start: 0, end: 1, kind: "pomodoro_start"),
                CaptureSpan(
                    start: 2,
                    end: 4,
                    kind: "pomodoro_name",
                    themes: [
                        CapturePomodoroThemeRef(
                            key: "fo",
                            name: "fo",
                            hueSource: "unconfigured",
                            known: false,
                            configured: false,
                            start: 2,
                            end: 4
                        )
                    ]
                ),
            ]
        )
        var draftEmissions = 0
        var selectionEmissions = 0
        var cancellables = Set<AnyCancellable>()
        model.editor.$attributedDraft.dropFirst().sink { _ in
            draftEmissions += 1
        }.store(in: &cancellables)
        model.editor.$editorSelection.dropFirst().sink { _ in
            selectionEmissions += 1
        }.store(in: &cancellables)

        model.editorSelectionDidChange(cursorUTF8Offset: 0)
        model.editorSelectionDidChange(cursorUTF8Offset: draft.utf8.count)

        XCTAssertEqual(draftEmissions, 0)
        XCTAssertEqual(selectionEmissions, 0)
    }

    func testCaretLeavingUnconfiguredThemeUnderlinesAfterAnalysis() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_PARSE_FIXTURE":
                    "capture-parse-unconfigured-theme-start.json",
            ]
        )
        let draft = "=#fo"
        model.plainDraft = draft
        let endIndex = try XCTUnwrap(
            attributedStringIndex(in: model.attributedDraft, utf8Offset: draft.utf8.count)
        )
        model.editorSelection = AttributedTextSelection(insertionPoint: endIndex)
        let startIndex = try XCTUnwrap(
            attributedStringIndex(in: model.attributedDraft, utf8Offset: 0)
        )
        model.editorSelection = AttributedTextSelection(insertionPoint: startIndex)
        model.editorSelectionDidChange(cursorUTF8Offset: 0)
        await waitUntil {
            CaptureEditorUnderline.unconfiguredTheme.marked(in: model.attributedDraft) == ["fo"]
        }
        XCTAssertEqual(
            CaptureEditorUnderline.unconfiguredTheme.marked(in: model.attributedDraft),
            ["fo"]
        )
        // Re-resolve the caret from the current editor value: the first
        // analysis repainted attributedDraft, so the earlier index is stale.
        let endIndexAfterAnalysis = try XCTUnwrap(
            attributedStringIndex(in: model.attributedDraft, utf8Offset: draft.utf8.count)
        )
        model.editorSelection = AttributedTextSelection(insertionPoint: endIndexAfterAnalysis)
        model.editorSelectionDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            CaptureEditorUnderline.unconfiguredTheme.marked(in: model.attributedDraft).isEmpty
        }
        XCTAssertTrue(
            CaptureEditorUnderline.unconfiguredTheme.marked(in: model.attributedDraft).isEmpty
        )
    }

    func testNotebookNewSectionUsesDottedPurpleUnderlineAndRepaintClearsIt() throws {
        let draft = "@dev_nvim#New Section"
        let span = CaptureSpan(
            start: "@dev_nvim#".utf8.count,
            end: draft.utf8.count,
            kind: "section",
            notebook: true,
            sectionAction: "create",
            title: "New Section"
        )
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            grammar: 26,
            input: draft,
            body: draft,
            mode: "task",
            spans: [span]
        )
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: [span]))
        var attributed = AttributedString(draft)

        XCTAssertFalse(CapturePanelModel.paintHighlighting(
            &attributed,
            parse: parse,
            draft: draft,
            ranges: ranges
        ))
        XCTAssertEqual(
            CaptureEditorUnderline.newSection.marked(in: attributed), ["New Section"])

        let existingSpan = CaptureSpan(
            start: span.start,
            end: span.end,
            kind: "section",
            notebook: true,
            sectionAction: "existing",
            title: "New Section"
        )
        let existing = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            grammar: 26,
            input: draft,
            body: draft,
            mode: "task",
            spans: [existingSpan]
        )
        let existingRanges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: [existingSpan]))
        XCTAssertFalse(CapturePanelModel.paintHighlighting(
            &attributed,
            parse: existing,
            draft: draft,
            ranges: existingRanges
        ))
        XCTAssertEqual(CaptureEditorUnderline.allMarked(in: attributed), [])

        let generic = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            grammar: 26,
            input: draft,
            body: draft,
            mode: "task",
            spans: [CaptureSpan(start: span.start, end: span.end, kind: "section", title: "New Section")]
        )
        let genericRanges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: generic.spans))
        _ = CapturePanelModel.paintHighlighting(
            &attributed,
            parse: generic,
            draft: draft,
            ranges: genericRanges
        )
        XCTAssertEqual(CaptureEditorUnderline.allMarked(in: attributed), [])
    }

    func testRecentThemeCtrlDHidesAndUndoesThroughBob() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = pomodoroNameDraft(query: "boo")
        let end = draft.utf8.count
        let candidate = CaptureCompletionCandidate(
            replacement: "BOOKS",
            name: "BOOKS",
            createsPomodoro: true,
            themes: [CapturePomodoroThemeRef(key: "books", name: "BOOKS", hue: .aqua)],
            origin: "history",
            lastUsed: "2026-10-21",
            daysUsed: 3
        )
        model.plainDraft = draft
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: end,
            replacement: CaptureRange(start: end - 3, end: end),
            context: "pomodoro_name",
            candidates: [candidate]
        )
        model.selectedCompletionIndex = 0

        XCTAssertTrue(model.completionHasSelectedHistoryTheme)
        model.toggleSelectedCompletionThemeVisibility()
        await waitUntil {
            !model.completionThemeVisibilityWriteInFlight
                && model.temporarilyHiddenThemeKey == "books"
        }
        XCTAssertEqual(model.rowContent(for: candidate).secondaryText, "Hidden · ⌃D undo")

        model.toggleSelectedCompletionThemeVisibility()
        await waitUntil {
            !model.completionThemeVisibilityWriteInFlight
                && model.temporarilyHiddenThemeKey == nil
        }
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=themes hide BOOKS --via bob-mac-capture --format json"))
        XCTAssertTrue(record.contains("argv=themes unhide BOOKS --via bob-mac-capture --format json"))
    }

    func testDraftChangeWhilePomodoroNamePromptIsOpenCancelsIt() {
        let model = CapturePanelModel()
        installPomodoroNameCompletion(on: model, query: "")
        model.selectedCompletionIndex = 1
        model.acceptSelectedCompletion()
        XCTAssertNotNil(model.pomodoroNamePrompt)

        model.plainDraft = "changed draft"
        model.editorTextDidChange()

        XCTAssertNil(model.pomodoroNamePrompt)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.focusRequest.target, .editor)
        XCTAssertEqual(model.plainDraft, "changed draft")
    }

    func testPomodoroNamePromptSuccessSplicesReturnedSlugAndRestoresEditorFocus() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installPomodoroNameCompletion(on: model, query: "")
        model.selectedCompletionIndex = 1
        model.acceptSelectedCompletion()
        model.updatePomodoroNamePromptName("DEEP WORK")
        var focusEvents: [(target: CapturePanelFocusTarget, draft: String, cursor: Int?)] = []
        let focusCancellable = model.$focusRequest.dropFirst().sink { request in
            focusEvents.append(
                (
                    target: request.target,
                    draft: model.plainDraft,
                    cursor: model.collapsedSelectionUTF8Offset()
                )
            )
        }

        model.submitPomodoroNamePrompt()
        let namedDraft = pomodoroNameDraft(query: "deep-work")
        await waitUntil { model.pomodoroNamePrompt == nil && model.plainDraft == namedDraft }

        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), namedDraft.utf8.count)
        XCTAssertNil(model.completionResponse)
        XCTAssertEqual(focusEvents.last?.target, .editor)
        XCTAssertEqual(focusEvents.last?.draft, namedDraft)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.statusText, "Named DEEP WORK in 2026/20260828.md")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture-pomodoro-name --pomodoro-ref 38:0b1c2d3e --name DEEP WORK --format json"
            )
        )
        withExtendedLifetime(focusCancellable) {}
    }

    func testPomodoroNamePromptServerFailureRetainsDraftAndAuthoredName() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"ok":false,"error":"Pomodoro 38:0b1c2d3e already has a selectable name"}"#,
                "FAKE_BOB_EXIT": "1",
            ]
        )
        installPomodoroNameCompletion(on: model, query: "")
        model.selectedCompletionIndex = 1
        model.acceptSelectedCompletion()
        let promptFocusSequence = model.focusRequest.sequence

        model.updatePomodoroNamePromptName("DEEP WORK")
        model.submitPomodoroNamePrompt()
        await waitUntil { model.pomodoroNamePrompt?.isSaving == false }

        XCTAssertEqual(model.plainDraft, pomodoroNameDraft(query: ""))
        XCTAssertEqual(model.pomodoroNamePrompt?.authoredName, "DEEP WORK")
        XCTAssertEqual(
            model.pomodoroNamePrompt?.errorMessage,
            "Pomodoro 38:0b1c2d3e already has a selectable name"
        )
        XCTAssertEqual(model.statusText, "Name Pomodoro failed")
        XCTAssertEqual(model.focusRequest.target, .pomodoroNamePromptName)
        XCTAssertGreaterThan(model.focusRequest.sequence, promptFocusSequence)
        XCTAssertTrue(model.editorInputLocked)
        XCTAssertNotNil(model.pomodoroNamePrompt)
    }

    func testPomodoroNamePromptTransportFailureRetainsDraft() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_EXIT": "64",
            ]
        )
        installPomodoroNameCompletion(on: model, query: "")
        model.selectedCompletionIndex = 1
        model.acceptSelectedCompletion()

        model.updatePomodoroNamePromptName("DEEP WORK")
        model.submitPomodoroNamePrompt()
        await waitUntil { model.pomodoroNamePrompt?.isSaving == false }

        XCTAssertEqual(model.plainDraft, pomodoroNameDraft(query: ""))
        XCTAssertEqual(model.pomodoroNamePrompt?.authoredName, "DEEP WORK")
        XCTAssertTrue(model.pomodoroNamePrompt?.errorMessage?.contains("bob command failed (exit 64)") == true)
        XCTAssertEqual(model.statusText, "Name Pomodoro failed")
    }

    func testPomodoroNamePromptRejectsInvalidNameWithoutCallingBob() throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        installPomodoroNameCompletion(on: model, query: "")
        model.selectedCompletionIndex = 1
        model.acceptSelectedCompletion()
        let promptFocusSequence = model.focusRequest.sequence

        model.updatePomodoroNamePromptName("snake_case")
        model.submitPomodoroNamePrompt()

        XCTAssertEqual(model.plainDraft, pomodoroNameDraft(query: ""))
        XCTAssertEqual(model.pomodoroNamePrompt?.authoredName, "snake_case")
        XCTAssertEqual(
            model.pomodoroNamePrompt?.errorMessage,
            "Use only letters, numbers, spaces, and & ' ( ) , . / -."
        )
        XCTAssertEqual(model.focusRequest.target, .pomodoroNamePromptName)
        XCTAssertGreaterThan(model.focusRequest.sequence, promptFocusSequence)
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordURL.path))
    }

    func testCancelPomodoroNamePromptRestoresChooserSelectionWithoutMutation() {
        let model = CapturePanelModel()
        installPomodoroNameCompletion(on: model, query: "")
        model.selectedCompletionIndex = 1
        model.acceptSelectedCompletion()
        model.updatePomodoroNamePromptName("DEEP WORK")
        let promptFocusSequence = model.focusRequest.sequence

        model.cancelPomodoroNamePrompt()

        XCTAssertNil(model.pomodoroNamePrompt)
        XCTAssertEqual(model.plainDraft, pomodoroNameDraft(query: ""))
        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(model.selectedCompletionIndex, 1)
        XCTAssertEqual(model.completionResponse?.candidates[1].requiresName, true)
        XCTAssertEqual(model.focusRequest.target, .editor)
        XCTAssertGreaterThan(model.focusRequest.sequence, promptFocusSequence)
    }

    func testCanceledPomodoroNamePromptIgnoresLateAssignmentResponse() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_DELAY_SECONDS": "0.2",
            ]
        )
        installPomodoroNameCompletion(on: model, query: "")
        model.selectedCompletionIndex = 1
        model.acceptSelectedCompletion()
        model.updatePomodoroNamePromptName("DEEP WORK")

        model.submitPomodoroNamePrompt()
        XCTAssertEqual(model.pomodoroNamePrompt?.isSaving, true)
        model.cancelPomodoroNamePrompt()
        let canceledFocusRequest = model.focusRequest
        try await Task.sleep(nanoseconds: 450_000_000)

        XCTAssertNil(model.pomodoroNamePrompt)
        XCTAssertEqual(model.plainDraft, pomodoroNameDraft(query: ""))
        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(model.focusRequest, canceledFocusRequest)
    }

    func testPomodoroNameAndTaskIDPromptsAreMutuallyExclusive() {
        let model = CapturePanelModel()
        installMissingTaskCompletion(on: model)
        model.acceptSelectedCompletion()
        XCTAssertNotNil(model.taskIDPrompt)
        XCTAssertNil(model.pomodoroNamePrompt)

        installPomodoroNameCompletion(on: model, query: "")
        model.selectedCompletionIndex = 1
        model.acceptSelectedCompletion()

        XCTAssertNil(model.taskIDPrompt)
        XCTAssertNotNil(model.pomodoroNamePrompt)
        XCTAssertTrue(model.editorInputLocked)
        XCTAssertEqual(model.focusRequest.target, .pomodoroNamePromptName)

        installMissingTaskCompletion(on: model)
        model.acceptSelectedCompletion()

        XCTAssertNotNil(model.taskIDPrompt)
        XCTAssertNil(model.pomodoroNamePrompt)
        XCTAssertEqual(model.focusRequest.target, .taskIDPromptBlockID)
    }

    func testStashPickerDoesNotOpenWhilePomodoroNamePromptIsVisible() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        stash.push("retained")
        installPomodoroNameCompletion(on: model, query: "")
        model.selectedCompletionIndex = 1
        model.acceptSelectedCompletion()
        let promptFocusSequence = model.focusRequest.sequence

        model.presentStashPicker()

        XCTAssertFalse(model.isStashPickerPresented)
        XCTAssertNotNil(model.pomodoroNamePrompt)
        XCTAssertEqual(model.statusText, "Finish or cancel the Pomodoro name prompt before opening stash")
        XCTAssertEqual(model.focusRequest.target, .pomodoroNamePromptName)
        XCTAssertGreaterThan(model.focusRequest.sequence, promptFocusSequence)
    }

    func testLaterBatchCaptureFailureAfterTaskIDAssignmentReportsNoPartialSuccessOrDraftClearing() async throws {
        let model = CapturePanelModel()
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"ok":false,"error":"capture item 2 starting on line 3: duplicate block ID"}"#,
                "FAKE_BOB_EXIT": "1",
            ]
        )
        let assignedDraft = laterTaskIDBatchDraft()
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }
        model.plainDraft = assignedDraft

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.plainDraft, assignedDraft)
        XCTAssertNil(model.lastSuccess)
        XCTAssertTrue(model.lastSuccessResults.isEmpty)
        XCTAssertEqual(model.errorMessage, "capture item 2 starting on line 3: duplicate block ID")
        XCTAssertEqual(model.statusText, "Capture failed")
        XCTAssertEqual(dismissCount, 0)
    }

    func testCaretOnlyMoveRequeriesCompletionAtNewOffset() async throws {
        let recordURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        model.plainDraft = "prefix [[AI suffix"

        model.editorSelectionDidChange(cursorUTF8Offset: "prefix [[".utf8.count)
        await waitUntil { model.completionResponse?.context == "wikilink_note" }

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 9 --format json -- prefix [[AI suffix"))
    }

    func testLivePreviewWithSubBulletYieldsTaskBlockAndParentStatus() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "Should reuse as much of PIW sase-core code as possible! @sase+capture"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }

        // The batch task block arrives with the live preview: one ^capture
        // block with the cumulative sub-bullet diff.
        let blocks = try XCTUnwrap(model.previewResult?.taskBlocks)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks.first?.blockID, "capture")
        // A single sub-bullet names its parent in the status and summary.
        let summary = try XCTUnwrap(model.destinationSummary)
        XCTAssertTrue(summary.contains("Preview \u{2192} sase.md \u{203A} ^capture:"))
        model.preview()
        await waitUntil { !model.isPreviewing }
        XCTAssertTrue(model.statusText.contains("sase.md \u{203A} ^capture"))
    }

    func testRelationshipPreviewFixturesCoverAllOwnerKinds() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let cases: [(draft: String, kind: String, rows: [String])] = [
            (
                "@body+excercise &foo:bar",
                "task_dependency",
                ["⛓ depends on · Buy shoes · foo.md ^bar · Ready → In Progress"]
            ),
            (
                "@body+excercise *job:cleanup",
                "task_dependency",
                ["🧱 blocks · Do cleanup tasks · job.md ^cleanup · Next → Blocked"]
            ),
            (
                "@body+excercise &foo:bar *job:cleanup",
                "task_dependency",
                [
                    "⛓ depends on · Buy shoes · foo.md ^bar · Ready → In Progress",
                    "🧱 blocks · Do cleanup tasks · job.md ^cleanup · Next → Blocked",
                ]
            ),
            (
                "^body:excercise &foo:bar",
                "task_dependency",
                ["⛓ depends on · Buy shoes · foo.md ^bar · Ready → In Progress"]
            ),
            (
                "^body:excercise *job:cleanup",
                "task_dependency",
                ["🧱 blocks · Do cleanup tasks · job.md ^cleanup · Next → Blocked"]
            ),
            (
                "Buy milk &foo:bar",
                "task",
                ["⛓ depends on · Buy shoes · foo.md ^bar · Ready"]
            ),
            (
                "Waiting @body+excercise &foo:bar",
                "sub_bullet",
                ["⛓ depends on · Buy shoes · foo.md ^bar · Ready → In Progress"]
            ),
        ]

        for testCase in cases {
            model.plainDraft = testCase.draft
            model.editorTextDidChange(cursorUTF8Offset: testCase.draft.utf8.count)
            await waitUntil {
                guard case .ready(let preview) = model.previewState else {
                    return false
                }
                return preview.kind == testCase.kind
                    && CaptureRelationshipPresentation(capture: preview).rows.map(\.text)
                    == testCase.rows
            }

            let capture = try XCTUnwrap(model.previewResult)
            XCTAssertEqual(capture.kind, testCase.kind, testCase.draft)
            XCTAssertEqual(
                CaptureRelationshipPresentation(capture: capture).rows.map(\.text),
                testCase.rows,
                testCase.draft
            )
        }
    }

    func testConsumedRelationshipFixtureCanPreviewThroughFakeBob() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_CAPTURE_FIXTURE": "task-dependency-preview-existing-owner-consumed.json",
            ]
        )
        let draft = "@body+excercise &foo:bar"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            guard case .ready = model.previewState else {
                return false
            }
            return model.previewResult != nil
        }

        let capture = try XCTUnwrap(model.previewResult)
        let notification = try XCTUnwrap(
            CaptureRelationshipPresentation(capture: capture).notification
        )
        XCTAssertTrue(notification.body.contains("would remove its Task Link from FOCUS"))
    }

    func testLivePreviewStaleFailureClearsToReadyOnSubBulletSuccess() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let failing = "+0"
        model.plainDraft = failing
        model.editorTextDidChange(cursorUTF8Offset: failing.utf8.count)
        await waitUntil {
            if case .failed = model.previewState { return true }
            return false
        }
        XCTAssertEqual(model.statusText, "Preview failed")

        let draft = "Should reuse as much of PIW sase-core code as possible! @sase+capture"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .ready = model.previewState { return true }
            return false
        }
        // A successful live preview with no kind-specific status clears the
        // stale failure; empty reads as Ready in the footer.
        XCTAssertEqual(model.statusText, "")
        XCTAssertEqual(model.previewResult?.taskBlocks.count, 1)
    }

    func testFailedDryRunClearsTaskBlocksAlongWithTheCard() async throws {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "+0"

        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            if case .failed = model.previewState { return true }
            return false
        }

        // A failed live dry run must never leave a stale card — or stale
        // task blocks — beside the red error.
        XCTAssertNil(model.previewResult)
        XCTAssertEqual(model.previewResults, [])
        XCTAssertNil(model.destinationSummary)
    }

    func testOlderBobSubBulletHasNoTaskBlocks() throws {
        // A Bob without `task_blocks` still previews: the pane renders the
        // old item lines exactly as before.
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let data = try Data(contentsOf: fixtures.appendingPathComponent("sub-bullet-task-block.json"))
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        object.removeValue(forKey: "task_blocks")
        let stripped = try JSONSerialization.data(withJSONObject: object)
        let response = try JSONDecoder().decode(CaptureCommandResponse.self, from: stripped)
        guard case .success(let success) = response else {
            XCTFail("expected a successful Bob response")
            throw NSError(domain: "CapturePanelModelTests", code: 3)
        }
        XCTAssertEqual(success.taskBlocks, [])
        XCTAssertEqual(success.kind, "sub_bullet")

        let model = CapturePanelModel()
        model.previewResult = success
        model.previewResults = [success]
        XCTAssertEqual(model.previewResult?.taskBlocks, [])
        XCTAssertNotNil(model.destinationSummary)
    }

    func testTransferPreviewUsesMoveAndMergeFooterVerbs() throws {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let move = try JSONDecoder().decode(
            CaptureCommandSuccess.self,
            from: Data(contentsOf: fixtures.appendingPathComponent("capture-transfer-move.json"))
        )
        let merge = try JSONDecoder().decode(
            CaptureCommandSuccess.self,
            from: Data(contentsOf: fixtures.appendingPathComponent("capture-transfer-merge.json"))
        )

        let model = CapturePanelModel()
        model.previewResult = move
        model.previewResults = [move]
        XCTAssertEqual(model.primaryActionTitle, "Move")
        XCTAssertEqual(model.destinationSummary, "Would move 2 tasks into db.md › Tasks")

        model.previewResult = merge
        model.previewResults = [merge]
        XCTAssertEqual(model.primaryActionTitle, "Merge")
        XCTAssertEqual(
            model.destinationSummary,
            "Would merge 2 tasks into “Always add capture time to ref marker note!” · work.md"
        )
    }

    func testMergeInPendingPreviewStaysCalmAndIsBoundToItsDraftRevision() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let pendingJSON = #"{"ok":false,"error":"pick tasks to merge in after <","code":"incomplete_merge_in","merge_in_pending":{"item":1,"need":"merge_in_source","sources":[{"block_id":"aaa","line":5,"marker":"@inbox+aaa","mergeable":true,"path":"inbox.md","status_name":"Ready","status_symbol":" ","title":"Alpha task"}]}}"#
        let draft = "New outcome < +"
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_PARSE_FIXTURE": "capture-merge-in-parse-pending-plus.json",
                "FAKE_BOB_CAPTURE_COMPLETE_FIXTURE": "capture-merge-in-complete-slot.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": pendingJSON,
                "FAKE_BOB_CAPTURE_DRY_RUN_EXIT": "1",
            ]
        )
        model.plainDraft = draft

        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            model.currentMergeInPending != nil
                && model.picker?.source.parentTaskContext?.mergeInTargetTitle == "New outcome"
        }

        XCTAssertEqual(model.currentMergeInPending?.sources.first?.title, "Alpha task")
        XCTAssertEqual(model.picker?.source.parentTaskContext?.continuation, " +")
        XCTAssertTrue(model.mergeInNeedsSource)
        XCTAssertFalse(model.primaryActionEnabled)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.statusText, CapturePickerNeed.mergeInSource.statusText)

        model.submit(openAfterCapture: false)
        XCTAssertFalse(model.isSubmitting)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run"))
        XCTAssertFalse(record.components(separatedBy: "\n").contains {
            $0.hasPrefix("argv=capture ") && !$0.contains("--dry-run")
        })

        model.plainDraft = "Different draft"
        XCTAssertNil(model.currentMergeInPending)
        XCTAssertFalse(model.mergeInNeedsSource)
    }

    func testDiagnosticRewriteIsExplicitUnicodeSafeAndRejectsStaleAction() async throws {
        let original = "Tâche <@inbox+aaa"
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_PARSE_FIXTURE": "capture-merge-in-parse-rewrite-spacing-unicode.json",
            ]
        )
        model.plainDraft = original
        model.editorTextDidChange(cursorUTF8Offset: original.utf8.count)
        await waitUntil {
            model.latestParse?.input == original
                && model.parseDiagnostics.first?.rewrite?.label == "Add spaces"
        }

        XCTAssertEqual(model.plainDraft, original, "diagnostic rewrites must wait for an explicit action")
        let rewrite = try XCTUnwrap(model.parseDiagnostics.first?.rewrite)
        var edits: [CaptureNativeRewriteEdit] = []
        model.applyNativeRewriteEdit = { edit in
            edits.append(edit)
            return true
        }
        XCTAssertTrue(model.applyDiagnosticRewrite(rewrite))
        XCTAssertEqual(model.plainDraft, "Tâche < @inbox+aaa")
        XCTAssertEqual(edits.count, 1)
        XCTAssertEqual(edits[0].resultingDraft, model.plainDraft)

        model.plainDraft += "!"
        XCTAssertFalse(model.applyDiagnosticRewrite(rewrite))
        XCTAssertEqual(edits.count, 1)
    }

    func testMergeInIDlessPickCanCancelThenSpliceBobsParentReplacement() async throws {
        let draft = "New outcome < +"
        let pendingJSON = #"{"ok":false,"error":"pick tasks to merge in after <","code":"incomplete_merge_in","merge_in_pending":{"item":1,"need":"merge_in_source","sources":[]}}"#
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_PARSE_FIXTURE": "capture-merge-in-parse-pending-plus.json",
                "FAKE_BOB_CAPTURE_COMPLETE_FIXTURE": "capture-merge-in-slot-idless.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": pendingJSON,
                "FAKE_BOB_CAPTURE_DRY_RUN_EXIT": "1",
                "FAKE_BOB_TASK_ID_FIXTURE": "parent-task-task-id-success.json",
            ]
        )
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil {
            model.picker?.source.parentTaskContext?.mergeInTargetTitle == "New outcome"
                && model.pickerPresentation?.row(id: "mac_inbox|4:bf5e981c") != nil
        }
        await model.waitForPickerPresentationForTests()

        model.acceptPickerRow(id: "mac_inbox|4:bf5e981c", submitAfterInsert: false)
        XCTAssertNotNil(model.taskIDPrompt)
        model.cancelTaskIDPrompt()
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(model.picker?.source.parentTaskContext?.mergeInTargetTitle, "New outcome")
        await model.waitForPickerPresentationForTests()

        model.acceptPickerRow(id: "mac_inbox|4:bf5e981c", submitAfterInsert: false)
        XCTAssertEqual(model.taskIDPrompt?.authoredID, "call-bank")
        model.submitTaskIDPrompt()
        await waitUntil { model.plainDraft == "New outcome < @mac_inbox+call-bank" }
    }

    private func wireNativeApply(_ model: CapturePanelModel, textView: NSTextView) {
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applySeparatorToggleInEditableTextView(
                edit,
                firstResponder: textView
            )
        }
    }

    private func eatAlbumTarget() -> CaptureTarget {
        CaptureTarget(
            route: "eat/",
            name: "eat/",
            label: "Restaurant",
            kind: "record",
            relativePath: "eat/",
            recordType: "restaurant",
            emoji: "🍽️",
            count: 9
        )
    }

    private func typeSlash(into textView: NSTextView, model: CapturePanelModel) {
        CapturePanelController.noteSeparatorToggleIntentIfEligible(
            event: NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: "/",
                charactersIgnoringModifiers: "/",
                isARepeat: false,
                keyCode: 44
            )!,
            firstResponder: textView,
            model: model,
            modalFieldActive: false
        )
        textView.insertText("/", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        let caretUTF16 = textView.selectedRange().location
        let caretUTF8 = utf8Offset(in: textView.string, utf16Offset: caretUTF16)
            ?? textView.string.utf8.count
        model.editorTextDidChange(cursorUTF8Offset: caretUTF8)
    }

    /// Mirrors the real panel's SwiftUI draft binding: a programmatic model
    /// rewrite (partial-route comma acceptance) must reach the detached
    /// NSTextView before Bob's native edit is applied.
    private func bindEditor(
        _ model: CapturePanelModel,
        to textView: NSTextView
    ) -> AnyCancellable {
        model.editor.$attributedDraft.sink { attributed in
            let text = String(attributed.characters)
            guard textView.string != text else {
                return
            }
            textView.string = text
            let end = (text as NSString).length
            textView.setSelectedRange(NSRange(location: end, length: 0))
        }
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

    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func copyCapabilityPreviewJSON() throws -> String {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let fixtureURL = fixtures.appendingPathComponent("capture-copy-text-supported.json")
        let data = try Data(contentsOf: fixtureURL)
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        payload["dry_run"] = true
        payload["copy_text"] = ["supported": true]
        return try encodeJSON(payload)
    }

    private func encodeJSON(_ payload: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        return try XCTUnwrap(String(data: data, encoding: .utf8))
    }

    private func closeSuccessFixture(_ name: String) throws -> CaptureCommandSuccess {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let data = try Data(contentsOf: fixtures.appendingPathComponent(name))
        let response = try JSONDecoder().decode(CaptureCommandResponse.self, from: data)
        guard case .success(let success) = response else {
            XCTFail("expected a successful Bob close response")
            throw NSError(domain: "CapturePanelModelTests", code: 1)
        }
        return success
    }

    private func startSuccessFixture(_ name: String) throws -> CaptureCommandSuccess {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let data = try Data(contentsOf: fixtures.appendingPathComponent(name))
        let response = try JSONDecoder().decode(CaptureCommandResponse.self, from: data)
        guard case .success(let success) = response else {
            XCTFail("expected a successful Bob start response")
            throw NSError(domain: "CapturePanelModelTests", code: 1)
        }
        return success
    }

    private func analysisSettled(
        for model: CapturePanelModel,
        recordURL: URL,
        draft: String
    ) -> Bool {
        guard model.plainDraft == draft,
              model.completionResponse?.context == "route",
              case .ready = model.previewState
        else {
            return false
        }

        let record = (try? String(contentsOf: recordURL)) ?? ""
        return record.contains("argv=capture-parse --format json -- \(draft)")
            && record.contains("argv=capture --dry-run --no-clip --format json -- \(draft)")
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

    private func sampleSuccess() -> CaptureCommandSuccess {
        CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: true,
            route: "Cash",
            routeLabel: "Cash.md",
            relativeTarget: "Cash.md",
            target: "/tmp/Cash.md",
            text: "Call bank",
            taskLine: "- [ ] Call bank",
            kind: "task",
            created: "2026-08-14",
            placement: "append"
        )
    }

    private func toggleSuccess(direction: String) -> CaptureCommandSuccess {
        CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: true,
            route: "cash",
            routeLabel: "cash.md",
            relativeTarget: "cash.md",
            target: "/tmp/bob/cash.md",
            text: "",
            taskLine: "- [*] #task Finish Google Exit Packet! ^goog-exit",
            kind: "task_toggle",
            created: "2026-09-10",
            placement: "toggled",
            blockID: "goog-exit",
            dayFile: "/tmp/bob/2026/20260910.md",
            blockLink: "[[cash#^goog-exit]]",
            toggleDirection: direction,
            previousTaskLine: "- [ ] #task Finish Google Exit Packet! ^goog-exit",
            statusSymbol: direction == "next" ? "*" : " ",
            statusName: direction == "next" ? "Next" : "Ready",
            previousStatusSymbol: direction == "next" ? " " : "*",
            previousStatusName: direction == "next" ? "Ready" : "Next",
            createsPomodoro: false,
            pomodoroAlreadyLinked: false,
            removedPomodoroLinks: 0,
            pomodoroSelectorUnused: false
        )
    }

    private func installMissingTaskCompletion(on model: CapturePanelModel) {
        model.plainDraft = "note @Cash+goog"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 15,
            replacement: CaptureRange(start: 11, end: 15),
            context: "task",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "goog-exit",
                    route: "cash",
                    taskRef: "4:googexit",
                    blockID: "goog-exit",
                    requiresBlockID: false,
                    statusSymbol: "*",
                    statusName: "Next",
                    statusType: "ON_HOLD",
                    text: "Finish Google Exit Packet!",
                    section: "Tasks",
                    depth: 1,
                    childCount: 1
                ),
                CaptureCompletionCandidate(
                    replacement: "",
                    route: "cash",
                    taskRef: "8:missingidea",
                    blockID: nil,
                    requiresBlockID: true,
                    statusSymbol: " ",
                    statusName: "Todo",
                    statusType: "TODO",
                    text: "Plan the handoff",
                    section: "Tasks",
                    depth: 1,
                    childCount: 0
                ),
            ]
        )
        model.selectedCompletionIndex = 1
    }

    private func installLaterTaskBatchMissingTaskCompletion(on model: CapturePanelModel) {
        model.plainDraft = laterTaskBatchDraft()
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 43,
            replacement: CaptureRange(start: 39, end: 43),
            context: "task",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "hand-ready",
                    route: "file",
                    taskRef: "4:handready",
                    blockID: "hand-ready",
                    requiresBlockID: false,
                    statusSymbol: "*",
                    statusName: "Next",
                    statusType: "ON_HOLD",
                    text: "Handoff ready",
                    section: "Tasks",
                    depth: 1,
                    childCount: 0
                ),
                laterTaskBatchMissingCandidate(),
            ]
        )
        model.selectedCompletionIndex = 1
    }

    private func laterTaskBatchMissingCandidate() -> CaptureCompletionCandidate {
        CaptureCompletionCandidate(
            replacement: "",
            route: "file",
            taskRef: "8:missingidea",
            blockID: nil,
            requiresBlockID: true,
            statusSymbol: " ",
            statusName: "Todo",
            statusType: "TODO",
            text: "Plan the handoff",
            section: "Tasks",
            depth: 1,
            childCount: 0
        )
    }

    private func laterTaskBatchDraft() -> String {
        "Plan café @Cash\n\nFile follow-up @file+hand"
    }

    private func pomodoroNameDraft(query: String) -> String {
        "Fix startup @sase:some-id#\(query)"
    }

    private func laterPomodoroCreationDraft(query: String) -> String {
        "Plan café @Cash\n\nFix startup @sase:some-id#\(query)"
    }

    private func installPomodoroCreationCompletion(
        on model: CapturePanelModel,
        query: String,
        replacement: String,
        name: String
    ) {
        let draft = pomodoroNameDraft(query: query)
        let start = pomodoroNameDraft(query: "").utf8.count
        installPomodoroCreationCompletion(
            on: model,
            draft: draft,
            replacementStart: start,
            replacement: replacement,
            name: name
        )
    }

    private func installPomodoroCreationCompletion(
        on model: CapturePanelModel,
        draft: String,
        replacementStart: Int,
        replacement: String,
        name: String
    ) {
        let end = draft.utf8.count
        model.plainDraft = draft
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: end,
            replacement: CaptureRange(start: replacementStart, end: end),
            context: "pomodoro_name",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: replacement,
                    childCount: 0,
                    name: name,
                    requiresName: false,
                    placeholder: true,
                    createsPomodoro: true
                ),
                CaptureCompletionCandidate(
                    replacement: "",
                    taskRef: "38:0b1c2d3e",
                    statusSymbol: " ",
                    childCount: 0,
                    name: nil,
                    requiresName: true,
                    line: 38,
                    state: "open",
                    timeRange: nil,
                    placeholder: true,
                    isCurrent: false,
                    matchCount: 1
                ),
            ]
        )
        model.selectedCompletionIndex = 0
    }

    private func installPomodoroNameCompletion(on model: CapturePanelModel, query: String) {
        let draft = pomodoroNameDraft(query: query)
        let start = pomodoroNameDraft(query: "").utf8.count
        let end = draft.utf8.count
        model.plainDraft = draft
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: end,
            replacement: CaptureRange(start: start, end: end),
            context: "pomodoro_name",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "memory",
                    taskRef: "31:1a2b3c4d",
                    statusSymbol: " ",
                    childCount: 5,
                    name: "MEMORY",
                    requiresName: false,
                    line: 31,
                    state: "open",
                    timeRange: "1205-1230",
                    placeholder: false,
                    isCurrent: true,
                    matchCount: 2
                ),
                CaptureCompletionCandidate(
                    replacement: "",
                    taskRef: "38:0b1c2d3e",
                    statusSymbol: " ",
                    childCount: 0,
                    name: nil,
                    requiresName: true,
                    line: 38,
                    state: "open",
                    timeRange: nil,
                    placeholder: true,
                    isCurrent: false,
                    matchCount: 1
                ),
            ]
        )
        model.selectedCompletionIndex = 0
    }

    private func installStartNameCompletion(
        on model: CapturePanelModel,
        draft: String,
        replacementStart: Int,
        candidates: [CaptureCompletionCandidate]
    ) {
        let end = draft.utf8.count
        model.plainDraft = draft
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: end,
            replacement: CaptureRange(start: replacementStart, end: end),
            context: "pomodoro_start_name",
            candidates: candidates
        )
        model.selectedCompletionIndex = 0
    }

    private func laterTaskIDBatchDraft() -> String {
        "Plan café @Cash\n\nFile follow-up @file+new-id"
    }

    private func nestedMultilineDraft() -> String {
        [
            "Prepare launch",
            "- confirm owner",
            "  - text owner",
            "- attach checklist",
            "  - verify links",
        ].joined(separator: "\n")
    }

    private func renderedNestedSubBullets() -> [String] {
        [
            "  - confirm owner",
            "    - text owner",
            "  - attach checklist",
            "    - verify links",
        ]
    }

    private var sameTargetBatchSuccessJSON: String {
        """
        {
          "ok": true,
          "dry_run": false,
          "routed": true,
          "route": "cash",
          "route_label": "cash.md",
          "relative_target": "cash.md",
          "target": "/tmp/bob/cash.md",
          "text": "First",
          "task_line": "- [ ] #task First [created::2026-08-14]",
          "kind": "task",
          "created": "2026-08-14",
          "scheduled": null,
          "placement": "inserted",
          "captures": [
            {
              "ok": true,
              "dry_run": false,
              "routed": true,
              "route": "cash",
              "route_label": "cash.md",
              "relative_target": "cash.md",
              "target": "/tmp/bob/cash.md",
              "text": "First",
              "task_line": "- [ ] #task First [created::2026-08-14]",
              "kind": "task",
              "created": "2026-08-14",
              "scheduled": null,
              "placement": "inserted"
            },
            {
              "ok": true,
              "dry_run": false,
              "routed": true,
              "route": "cash",
              "route_label": "cash.md",
              "relative_target": "cash.md",
              "target": "/tmp/bob/cash.md",
              "text": "Second",
              "task_line": "- [ ] #task Second [created::2026-08-14]",
              "kind": "task",
              "created": "2026-08-14",
              "scheduled": null,
              "placement": "inserted"
            }
          ]
        }
        """
    }
}
