import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureInboxRouteChoiceModelTests: XCTestCase {
    func testPreviewOpensRouteCardAndReturnSubmitsOpaqueAnswer() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("inbox-route-moved.json"), to: responseFile)
        let model = makeModel(record: record, responseFile: responseFile)
        model.plainDraft = "@mac_inbox:route-task"
        model.preview()
        try await waitUntil { !model.isPreviewing }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        XCTAssertTrue(model.inboxRouteChoiceVisible)
        XCTAssertFalse(model.isSubmitting)
        XCTAssertTrue(model.editorInputLocked)
        XCTAssertEqual(captureCallCount(try recordText(record)), 1)
        XCTAssertEqual(model.inboxRouteChoice?.currentCandidate?.key, "mac_inbox.md#^route-task")

        model.selectInboxRouteDestination("health.md")
        model.confirmInboxRouteChoice()
        try await waitUntil { !model.isSubmitting }

        let calls = try recordText(record)
        XCTAssertEqual(captureCallCount(calls), 2)
        XCTAssertTrue(
            calls.contains(
                "argv=capture --format json --inbox-route mac_inbox.md#^route-task=health.md "
                    + "--require-inbox-route-choice --refuse-override -- @mac_inbox:route-task"
            )
        )
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertTrue(model.statusText.contains("moved to health"))
    }

    func testCopyIntentSurvivesInboxRouteRefusalAndReturnRetry() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("inbox-route-refused.json"), to: responseFile)
        let preview = try addingCopyCapability(to: fixture("inbox-route-preview-one.json"))
        let model = makeModel(
            record: record,
            responseFile: responseFile,
            dryRunResponse: preview
        )
        model.plainDraft = "@mac_inbox:route-task"
        var writes: [String] = []
        var openCount = 0
        model.copyTextPasteboardChangeCount = { 0 }
        model.copyTextPasteboardWrite = { text in
            writes.append(text)
            return true
        }
        model.copyTextSleep = { _ in await Task.yield() }
        model.noteOpener = { _, completion in
            openCount += 1
            completion(nil)
        }
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        XCTAssertTrue(model.processClient?.copyTextCapabilityKnown == true)

        model.submit(openAfterCapture: false, copyTaskText: true)
        XCTAssertTrue(model.inboxRouteChoiceVisible)
        model.selectInboxRouteDestination("health.md")
        model.confirmInboxRouteChoice()
        try await waitUntil { !model.isSubmitting }

        XCTAssertTrue(model.inboxRouteChoiceVisible)
        XCTAssertNotNil(model.inboxRouteChoice?.refusalMessage)
        XCTAssertEqual(model.plainDraft, "@mac_inbox:route-task")
        XCTAssertEqual(writes, [])

        let success = try addingCopyResult(
            to: fixture("inbox-route-moved.json"),
            text: "the ^route-task task in the health.md file",
            path: "health.md",
            blockID: "route-task"
        )
        try write(success, to: responseFile)
        model.confirmInboxRouteChoice()
        try await waitUntil { !model.isSubmitting }

        let calls = try recordText(record)
        let submit = try XCTUnwrap(captureBlocks(calls).last)
        let copyFlag = try XCTUnwrap(submit.range(of: "--copy-text"))
        let separator = try XCTUnwrap(submit.range(of: " -- "))
        XCTAssertLessThan(copyFlag.lowerBound, separator.lowerBound, submit)
        XCTAssertTrue(
            submit.contains("--inbox-route mac_inbox.md#^route-task=health.md"), submit)
        XCTAssertEqual(writes, ["the ^route-task task in the health.md file"])
        XCTAssertEqual(openCount, 0)
        XCTAssertEqual(model.plainDraft, "")
    }

    func testMultipleCandidatesAreAnsweredOneAtATimeInBobOrder() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("inbox-route-moved.json"), to: responseFile)
        let model = makeModel(record: record, responseFile: responseFile)
        model.plainDraft = "@mac_inbox:route-task\n\n@gkeep_inbox:gkeep-task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        XCTAssertTrue(model.inboxRouteChoiceVisible)
        XCTAssertEqual(model.inboxRouteChoice?.candidates.map(\.n), [1, 2])
        let candidates = try XCTUnwrap(model.inboxRouteChoice?.candidates)
        let firstKey = try XCTUnwrap(model.inboxRouteChoice?.currentCandidate?.key)
        model.selectInboxRouteDestination("health.md")
        model.confirmInboxRouteChoice()
        XCTAssertEqual(model.inboxRouteChoice?.cursor, 1)
        XCTAssertEqual(model.inboxRouteChoice?.answers[firstKey], .move(destination: "health.md"))
        XCTAssertEqual(captureCallCount(try recordText(record)), 1)

        model.keepInboxRouteCandidate()
        try await waitUntil { !model.isSubmitting }

        let calls = try recordText(record)
        XCTAssertEqual(captureCallCount(calls), 2)
        let submit = try XCTUnwrap(captureBlocks(calls).last)
        let expectedAnswers = candidates.map { candidate in
            candidate.key == firstKey
                ? "--inbox-route \(candidate.key)=health.md"
                : "--inbox-route \(candidate.key)="
        }
        let expectedOrder = expectedAnswers.joined(separator: " ")
        XCTAssertTrue(submit.contains(expectedOrder))
        XCTAssertTrue(submit.contains("--require-inbox-route-choice"))
    }

    func testChoiceRequiredRefusalOpensCardWhenPreviewHadNoCandidates() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("inbox-route-choice-required.json"), to: responseFile)
        let model = makeModel(
            record: record,
            responseFile: responseFile,
            dryRunResponse: routeCapabilityWithoutCandidates()
        )
        model.plainDraft = "@mac_inbox:route-task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        XCTAssertEqual(model.previewInboxRoute?.candidateCount, 0)

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        try await waitUntil { model.inboxRouteChoiceVisible }

        XCTAssertFalse(model.isSubmitting)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.plainDraft, "@mac_inbox:route-task")
        XCTAssertEqual(captureCallCount(try recordText(record)), 2)
        XCTAssertTrue(try recordText(record).contains("--require-inbox-route-choice"))
    }

    func testOldBobWithoutRouteCapabilitySeesNeitherRouteFlag() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(oldBobResponse(dryRun: false), to: responseFile)
        let model = makeModel(
            record: record,
            responseFile: responseFile,
            dryRunResponse: oldBobResponse(dryRun: true)
        )
        model.plainDraft = "ordinary capture"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        try await waitUntil { !model.isSubmitting }

        let calls = try recordText(record)
        XCTAssertFalse(calls.contains("--require-inbox-route-choice"))
        XCTAssertFalse(calls.contains("--inbox-route"))
    }

    func testRefusedDestinationReopensCandidateAndRetainsAnswers() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("inbox-route-refused.json"), to: responseFile)
        let model = makeModel(record: record, responseFile: responseFile)
        model.plainDraft = "@mac_inbox:route-task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        model.selectInboxRouteDestination("health.md")
        model.confirmInboxRouteChoice()
        try await waitUntil { !model.isSubmitting }

        XCTAssertTrue(model.inboxRouteChoiceVisible)
        XCTAssertEqual(model.inboxRouteChoice?.cursor, 0)
        XCTAssertNotNil(model.inboxRouteChoice?.refusalMessage)
        XCTAssertEqual(
            model.inboxRouteChoice?.answers["mac_inbox.md#^route-task"],
            .move(destination: "health.md")
        )
        XCTAssertTrue(model.statusText.contains("inbox"))
    }

    func testStaleRouteClosesCardAndKeepsDraftForFreshChoice() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("inbox-route-stale.json"), to: responseFile)
        let model = makeModel(record: record, responseFile: responseFile)
        model.plainDraft = "@mac_inbox:route-task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        model.selectInboxRouteDestination("health.md")
        model.confirmInboxRouteChoice()
        try await waitUntil { !model.isSubmitting }

        XCTAssertFalse(model.inboxRouteChoiceVisible)
        XCTAssertEqual(model.plainDraft, "@mac_inbox:route-task")
        XCTAssertEqual(
            model.statusText,
            "Inbox tasks changed since the preview; press Return to choose again"
        )
    }

    func testPullInPrecedesRouteAndEscapeReturnsToItWithoutWriting() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("inbox-route-choice-required.json"), to: responseFile)
        let model = makeModel(
            record: record,
            responseFile: responseFile,
            dryRunResponse: pullInAndRoutePreview()
        )
        model.plainDraft = "!dev:prereq\n\n@mac_inbox:route-task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        XCTAssertTrue(model.pullInChoiceVisible)
        XCTAssertFalse(model.inboxRouteChoiceVisible)
        let selectedOffer = try XCTUnwrap(model.pullInChoice?.effectiveSelectionKeys.first)
        model.confirmPullInChoice()
        try await waitUntil { model.inboxRouteChoiceVisible }

        XCTAssertFalse(model.pullInChoiceVisible)
        XCTAssertEqual(captureCallCount(try recordText(record)), 2)
        model.backInboxRouteChoice()

        XCTAssertTrue(model.pullInChoiceVisible)
        XCTAssertFalse(model.inboxRouteChoiceVisible)
        XCTAssertEqual(model.pullInChoice?.effectiveSelectionKeys, [selectedOffer])
        XCTAssertEqual(captureCallCount(try recordText(record)), 2)
    }

    func testNotePullFromInboxUsesTheExistingRouteChoiceAfterPicking() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("note-pull-inbox-choice.json"), to: responseFile)
        let model = makeModel(
            record: record,
            responseFile: responseFile,
            dryRunResponse: notePullInboxPreview()
        )
        model.plainDraft = "@mac_inbox"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        let pullChoice = try XCTUnwrap(model.pullInChoice)
        XCTAssertTrue(pullChoice.isOnlyNotePull)
        XCTAssertEqual(pullChoice.selectableKeys, ["mac_inbox.md#^route-task"])
        model.confirmPullInChoice()
        try await waitUntil { model.inboxRouteChoiceVisible }

        XCTAssertFalse(model.pullInChoiceVisible)
        XCTAssertEqual(model.inboxRouteChoice?.currentCandidate?.key, "mac_inbox.md#^route-task")
        let write = try XCTUnwrap(captureBlocks(try recordText(record)).last)
        XCTAssertTrue(write.contains("--pull-in mac_inbox.md#^route-task"), write)
        XCTAssertTrue(write.contains("--require-inbox-route-choice"), write)

        model.backInboxRouteChoice()
        XCTAssertTrue(model.pullInChoiceVisible)
        XCTAssertEqual(model.pullInChoice?.effectiveSelectionKeys, ["mac_inbox.md#^route-task"])
    }

    func testRouteAfterPullInResubmitsBothChoicesAndReusesSeed() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("inbox-route-choice-required.json"), to: responseFile)
        let model = makeModel(
            record: record,
            responseFile: responseFile,
            dryRunResponse: pullInAndRoutePreview()
        )
        model.plainDraft = "!dev:prereq\n\n@mac_inbox:route-task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        let selectedOffer = try XCTUnwrap(model.pullInChoice?.effectiveSelectionKeys.first)
        model.confirmPullInChoice()
        try await waitUntil { model.inboxRouteChoiceVisible }

        try write(fixture("inbox-route-moved.json"), to: responseFile)
        model.selectInboxRouteDestination("health.md")
        model.confirmInboxRouteChoice()
        try await waitUntil { !model.isSubmitting }

        let calls = try recordText(record)
        let captureCalls = captureBlocks(calls)
        XCTAssertEqual(captureCalls.count, 3)
        let routeSubmit = try XCTUnwrap(captureCalls.last)
        XCTAssertTrue(
            routeSubmit.contains(
                "--pull-in \(selectedOffer) --inbox-route mac_inbox.md#^route-task=health.md "
                    + "--require-inbox-route-choice"
            )
        )
        XCTAssertLessThan(
            try XCTUnwrap(routeSubmit.range(of: "--pull-in")).lowerBound,
            try XCTUnwrap(routeSubmit.range(of: "--inbox-route")).lowerBound
        )
        let seeds = captureCalls.compactMap { block in
            block.components(separatedBy: "BOB_PRIORITY_ROLL_SEED=").dropFirst()
                .first?.components(separatedBy: "\n").first
        }
        XCTAssertEqual(seeds.count, 3)
        XCTAssertEqual(seeds[1], seeds[2])
    }

    func testVerdictCommitKeepsChoicesThroughInboxRouteConfirmation() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("inbox-route-choice-required.json"), to: responseFile)
        let model = makeModel(
            record: record,
            responseFile: responseFile,
            dryRunResponse: pullInAndRoutePreviewWithClose()
        )
        model.plainDraft = "!dev:prereq\n\n@mac_inbox:route-task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        let offer = try XCTUnwrap(model.pullInChoice?.selectableKeys.first)
        model.beginPullInCancelForRow(offer)
        model.updatePullInReasonText("parked")
        model.confirmPullInReason()
        var opened: [URL] = []
        model.captureSuccessNotifier = { _, _, _ in }
        model.noteOpener = { url, completion in
            opened.append(url)
            completion(nil)
        }
        model.panelDismisser = {}
        model.confirmPullInChoice(openAfterCapture: true)
        try await waitUntil { model.inboxRouteChoiceVisible }

        XCTAssertEqual(model.plainDraft, "!dev:prereq\n\n@mac_inbox:route-task")
        XCTAssertEqual(opened, [])
        try write(fixture("inbox-route-moved.json"), to: responseFile)
        model.selectInboxRouteDestination("health.md")
        model.confirmInboxRouteChoice()
        try await waitUntil { !model.isSubmitting }

        let routeSubmit = try XCTUnwrap(captureBlocks(try recordText(record)).last)
        XCTAssertTrue(routeSubmit.contains("--pull-in none"), routeSubmit)
        XCTAssertTrue(routeSubmit.contains("--cancel-offer \(offer)=parked"), routeSubmit)
        XCTAssertTrue(
            routeSubmit.contains("--inbox-route mac_inbox.md#^route-task=health.md"),
            routeSubmit)
        let seeds = captureBlocks(try recordText(record)).compactMap { block in
            block.components(separatedBy: "BOB_PRIORITY_ROLL_SEED=").dropFirst()
                .first?.components(separatedBy: "\n").first
        }
        XCTAssertGreaterThanOrEqual(seeds.count, 2)
        XCTAssertEqual(seeds.dropFirst().first, seeds.last)
        XCTAssertEqual(opened.count, 1)
        XCTAssertEqual(opened[0].host, "bob-open-notes")
    }

    func testRouteBackRestoresPullInVerdictsWithoutHighlightFallback() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("inbox-route-choice-required.json"), to: responseFile)
        let model = makeModel(
            record: record,
            responseFile: responseFile,
            dryRunResponse: pullInAndRoutePreviewWithClose()
        )
        model.plainDraft = "!dev:prereq\n\n@mac_inbox:route-task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        let offer = try XCTUnwrap(model.pullInChoice?.selectableKeys.first)
        model.beginPullInCancelForRow(offer)
        model.updatePullInReasonText("parked")
        model.confirmPullInReason()
        XCTAssertEqual(model.pullInChoice?.effectiveSelectionKeys, [])
        model.confirmPullInChoice()
        try await waitUntil { model.inboxRouteChoiceVisible }
        XCTAssertEqual(captureCallCount(try recordText(record)), 2)

        model.backInboxRouteChoice()
        let restored = try XCTUnwrap(model.pullInChoice)
        XCTAssertTrue(model.pullInChoiceVisible)
        XCTAssertFalse(model.inboxRouteChoiceVisible)
        XCTAssertEqual(restored.stagedCancelReason(offer), "parked")
        XCTAssertEqual(restored.effectiveSelectionKeys, [])
        XCTAssertTrue(restored.canCommit)
        XCTAssertEqual(captureCallCount(try recordText(record)), 2)
    }

    private func makeModel(
        record: URL,
        responseFile: URL,
        dryRunResponse: String? = nil,
        writeExit: String = "0"
    ) -> CapturePanelModel {
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "BOB_DIR": "/tmp/inbox-route-test-\(UUID().uuidString)",
            "FAKE_BOB_RECORD_PATH": record.path,
            "FAKE_BOB_CAPTURE_WRITE_STDOUT_FILE": responseFile.path,
            "FAKE_BOB_CAPTURE_WRITE_EXIT": writeExit,
        ]
        if let dryRunResponse {
            environment["FAKE_BOB_CAPTURE_DRY_RUN_STDOUT"] = dryRunResponse
        }
        return CapturePanelModel(
            processClient: BobProcessClient(executablePath: fakeBobPath(), environment: environment),
            debounceNanoseconds: 0
        )
    }

    private func fakeBobPath() -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func fixture(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func addingCopyCapability(to json: String) throws -> String {
        var payload = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        )
        payload["dry_run"] = true
        payload["copy_text"] = ["supported": true]
        return try encodeJSON(payload)
    }

    private func addingCopyResult(
        to json: String,
        text: String,
        path: String,
        blockID: String
    ) throws -> String {
        var payload = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        )
        payload["copy_text"] = [
            "supported": true,
            "template": "the ^{block_id} task in the {path} file",
            "texts": [
                [
                    "item": 0,
                    "text": text,
                    "relative_path": path,
                    "block_id": blockID,
                ]
            ],
        ]
        return try encodeJSON(payload)
    }

    private func encodeJSON(_ payload: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        return try XCTUnwrap(String(data: data, encoding: .utf8))
    }

    private func write(_ text: String, to url: URL) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func recordText(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    private func captureCallCount(_ record: String) -> Int {
        captureBlocks(record).count
    }

    private func captureBlocks(_ record: String) -> [String] {
        record.components(separatedBy: "argv=")
            .dropFirst()
            .filter { $0.hasPrefix("capture ") }
    }

    private func waitUntil(
        timeout: TimeInterval = 3,
        condition: @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTFail("Timed out waiting for model state")
    }

    private func routeCapabilityWithoutCandidates() -> String {
        #"""
        {"ok":true,"dry_run":true,"routed":false,"route":null,"route_label":"","relative_target":"day.md","target":"/tmp/day.md","text":"@mac_inbox:route-task","task_line":"- [ ] #task Route me","kind":"task_complete","created":"2026-10-24","placement":"updated","inbox_route":{"supported":true,"candidate_count":0,"routed_count":0,"kept_count":0,"candidates":[]}}
        """#
    }

    private func oldBobResponse(dryRun: Bool) -> String {
        #"""
        {"ok":true,"dry_run":\#(dryRun ? "true" : "false"),"routed":true,"route_label":"cash.md","relative_target":"cash.md","target":"/tmp/bob/cash.md","text":"Task","task_line":"- [ ] #task Task","kind":"task","created":"2026-10-24","placement":"inserted"}
        """#
    }

    func testRouteBackRestoresJumpPinWithoutWriting() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("inbox-route-choice-required.json"), to: responseFile)
        let model = makeModel(
            record: record,
            responseFile: responseFile,
            dryRunResponse: pullInAndRoutePreviewWithJump()
        )
        model.plainDraft = "!dev:prereq\n\n@mac_inbox:route-task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        let offer = try XCTUnwrap(model.pullInChoice?.selectableKeys.first)
        model.toggleJumpForRow(offer)
        XCTAssertEqual(model.pullInChoice?.jumpKey, offer)
        model.confirmPullInChoice()
        try await waitUntil { model.inboxRouteChoiceVisible }
        XCTAssertEqual(captureCallCount(try recordText(record)), 2)

        model.backInboxRouteChoice()
        let restored = try XCTUnwrap(model.pullInChoice)
        XCTAssertTrue(model.pullInChoiceVisible)
        XCTAssertFalse(model.inboxRouteChoiceVisible)
        XCTAssertEqual(restored.jumpKey, offer)
        XCTAssertEqual(restored.effectiveSelectionKeys, [])
        XCTAssertTrue(restored.canCommit)
        XCTAssertEqual(
            restored.footerSummaryText,
            "Choose offers · ↗ “Dependent”")
        XCTAssertEqual(captureCallCount(try recordText(record)), 2)
    }

    func testPinnedRouteSubmitSendsJumpOfferAndOpensJumpURL() async throws {
        let record = temporaryURL()
        let responseFile = temporaryURL()
        try write(fixture("inbox-route-choice-required.json"), to: responseFile)
        let model = makeModel(
            record: record,
            responseFile: responseFile,
            dryRunResponse: pullInAndRoutePreviewWithJump()
        )
        model.plainDraft = "!dev:prereq\n\n@mac_inbox:route-task"
        model.preview()
        try await waitUntil { !model.isPreviewing }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)

        let offer = try XCTUnwrap(model.pullInChoice?.selectableKeys.first)
        model.toggleJumpForRow(offer)
        model.confirmPullInChoice()
        try await waitUntil { model.inboxRouteChoiceVisible }
        let firstWrite = try XCTUnwrap(captureBlocks(try recordText(record)).last)
        XCTAssertTrue(firstWrite.contains("--jump-offer \(offer)"), firstWrite)
        XCTAssertTrue(firstWrite.contains("--pull-in none"), firstWrite)

        var opened: [URL] = []
        model.noteOpener = { url, completion in
            opened.append(url)
            completion(nil)
        }
        model.panelDismisser = {}
        try write(pullInJumpRouteSuccess(offer: offer), to: responseFile)
        model.selectInboxRouteDestination("health.md")
        model.confirmInboxRouteChoice()
        try await waitUntil { !model.isSubmitting }

        let routeSubmit = try XCTUnwrap(captureBlocks(try recordText(record)).last)
        XCTAssertTrue(routeSubmit.contains("--jump-offer \(offer)"), routeSubmit)
        XCTAssertTrue(
            routeSubmit.contains("--inbox-route mac_inbox.md#^route-task=health.md"),
            routeSubmit)
        XCTAssertEqual(opened.count, 1)
        let url = try XCTUnwrap(opened.first)
        XCTAssertEqual(url.host, "bob-open-notes")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first(where: { $0.name == "count" })?.value, "1")
        XCTAssertEqual(items.first(where: { $0.name == "path1" })?.value, "/tmp/dev.md")
        XCTAssertEqual(items.first(where: { $0.name == "line1" })?.value, "6")
    }

    private func pullInJumpRouteSuccess(offer: String) -> String {
        """
        {"ok":true,"dry_run":false,"routed":true,"route":"mac_inbox","route_label":"mac_inbox.md","relative_target":"mac_inbox.md","target":"/tmp/bob-mac-capture-inbox-route/vault/mac_inbox.md","text":"","task_line":"- [*] #task Route me","kind":"pomodoro_link","created":"2026-10-24","placement":"linked","open_notes":[{"path":"/tmp/day.md","relative_path":"day.md","role":"note","label":"day"}],"jump":{"key":"\(offer)","n":1,"label":"Dependent","outcome":"left","landing":{"path":"/tmp/dev.md","relative_path":"dev.md","role":"note","label":"dev","line":6,"ref":"6:abcdef12","block_id":"dep"}}}
        """
    }

    private func pullInAndRoutePreviewWithJump() -> String {
        #"""
        {"ok":true,"dry_run":true,"routed":false,"route":null,"route_label":"","relative_target":"dev.md","target":"/tmp/dev.md","text":"!dev:prereq","task_line":"- [x] #task Prereq ^prereq","kind":"task_complete","created":"2026-10-24","placement":"updated","pull_in":{"supported":true,"offer_count":1,"choice":null,"picked_count":0,"close":{"supported":true,"done_count":0,"cancelled_count":0},"jump":{"supported":true}},"task_complete":{"raw":"!dev:prereq","unblocked":[{"note_path":"dev.md","block_id":"dep","line":6,"text":"Dependent","previous_status_symbol":"?","previous_status_name":"Blocked","status_symbol":" ","status_name":"Ready","not_linked":"not_selected","offer":{"key":"dev.md#^dep","n":1,"group":"hand_off","destination":{"day_file":"20261024.md","entry_name":"WORK","entry_role":"current"},"close":{"complete":true,"cancel":true,"complete_consequence":"Completes Dependent","cancel_consequence":"Cancels Dependent","unblocks":0}}}]},"inbox_route":{"supported":true,"candidate_count":1,"routed_count":0,"kept_count":0,"candidates":[{"key":"mac_inbox.md#^route-task","n":1,"note_path":"mac_inbox.md","inbox":"mac_inbox","block_id":"route-task","line":6,"text":"Route me","previous_status_symbol":" ","previous_status_name":"Ready","status_symbol":"*","status_name":"Next","outcome":"pending"}],"destinations":[{"relative_path":"health.md","route":"health","label":"health","kind":"area","blocked":false}]}}
        """#
    }

    private func pullInAndRoutePreviewWithClose() -> String {
        #"""
        {"ok":true,"dry_run":true,"routed":false,"route":null,"route_label":"","relative_target":"dev.md","target":"/tmp/dev.md","text":"!dev:prereq","task_line":"- [x] #task Prereq ^prereq","kind":"task_complete","created":"2026-10-24","placement":"updated","pull_in":{"supported":true,"offer_count":1,"choice":null,"picked_count":0,"close":{"supported":true,"done_count":0,"cancelled_count":0}},"task_complete":{"raw":"!dev:prereq","unblocked":[{"note_path":"dev.md","block_id":"dep","line":6,"text":"Dependent","previous_status_symbol":"?","previous_status_name":"Blocked","status_symbol":" ","status_name":"Ready","not_linked":"not_selected","offer":{"key":"dev.md#^dep","n":1,"group":"hand_off","destination":{"day_file":"20261024.md","entry_name":"WORK","entry_role":"current"},"close":{"complete":true,"cancel":true,"complete_consequence":"Completes Dependent","cancel_consequence":"Cancels Dependent","unblocks":0}}}]},"inbox_route":{"supported":true,"candidate_count":1,"routed_count":0,"kept_count":0,"candidates":[{"key":"mac_inbox.md#^route-task","n":1,"note_path":"mac_inbox.md","inbox":"mac_inbox","block_id":"route-task","line":6,"text":"Route me","previous_status_symbol":" ","previous_status_name":"Ready","status_symbol":"*","status_name":"Next","outcome":"pending"}],"destinations":[{"relative_path":"health.md","route":"health","label":"health","kind":"area","blocked":false}]}}
        """#
    }

    private func pullInAndRoutePreview() -> String {
        #"""
        {"ok":true,"dry_run":true,"routed":false,"route":null,"route_label":"","relative_target":"dev.md","target":"/tmp/dev.md","text":"!dev:prereq","task_line":"- [x] #task Prereq ^prereq","kind":"task_complete","created":"2026-10-24","placement":"updated","pull_in":{"supported":true,"offer_count":1,"choice":null,"picked_count":0},"task_complete":{"raw":"!dev:prereq","unblocked":[{"note_path":"dev.md","block_id":"dep","line":6,"text":"Dependent","previous_status_symbol":"?","previous_status_name":"Blocked","status_symbol":" ","status_name":"Ready","not_linked":"not_selected","offer":{"key":"dev.md#^dep","n":1,"group":"hand_off","destination":{"day_file":"20261024.md","entry_name":"WORK","entry_role":"current"}}}]},"inbox_route":{"supported":true,"candidate_count":1,"routed_count":0,"kept_count":0,"candidates":[{"key":"mac_inbox.md#^route-task","n":1,"note_path":"mac_inbox.md","inbox":"mac_inbox","block_id":"route-task","line":6,"text":"Route me","previous_status_symbol":" ","previous_status_name":"Ready","status_symbol":"*","status_name":"Next","outcome":"pending"}],"destinations":[{"relative_path":"health.md","route":"health","label":"health","kind":"area","blocked":false}]}}
        """#
    }

    private func notePullInboxPreview() -> String {
        #"""
        {"ok":true,"dry_run":true,"routed":true,"route":"mac_inbox","route_label":"mac_inbox","relative_target":"mac_inbox.md","target":"/tmp/mac_inbox.md","text":"","task_line":"","kind":"note_pull","created":"2026-10-05","placement":"created","note_pull":{"note":"mac_inbox.md","route":"mac_inbox","successors":[{"note_path":"mac_inbox.md","block_id":"route-task","line":6,"text":"Route me","previous_status_symbol":" ","previous_status_name":"Ready","status_symbol":"*","status_name":"Next","inbox":true,"not_linked":"not_selected","trigger":"note_pull","offer":{"key":"mac_inbox.md#^route-task","n":1,"group":"note_pull","selected":false,"destination":{"day_file":"20261005.md","entry_name":"WORK","entry_role":"implicit","fallback":true}}}],"folded":{}},"pull_in":{"supported":true,"offer_count":1,"choice":null,"picked_count":0,"groups":[{"group":"note_pull","note":"mac_inbox.md","copy":{"title":"Pull from ‹mac_inbox›","tag":"ready in mac_inbox","glyph":"note_pull"}}],"copy":{"title":"Pull from ‹mac_inbox›","capsule":"Pull in","glyph":"note_pull"}},"inbox_route":{"supported":true,"candidate_count":0,"routed_count":0,"kept_count":0,"candidates":[],"destinations":[{"relative_path":"health.md","route":"health","label":"health","kind":"area","blocked":false}]}}
        """#
    }
}
