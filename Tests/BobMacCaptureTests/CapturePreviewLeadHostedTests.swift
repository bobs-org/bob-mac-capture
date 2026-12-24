import CaptureCore
import XCTest

@testable import BobMacCapture

/// Bob reads and previews a key while the main thread is still busy with it.
/// `fake-bob` can be slow, and its log shows what was asked and when.
@MainActor
final class CapturePreviewLeadHostedTests: XCTestCase {
    nonisolated(unsafe) private var directory = URL(fileURLWithPath: "/")

    private var recordURL: URL { directory.appendingPathComponent("record.log") }
    private var termURL: URL { directory.appendingPathComponent("terminated") }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("preview-lead-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Ahead of the main thread

    func testBobPreviewsAKeyWhileTheMainThreadIsBusy() async throws {
        let model = makeModel()
        type("Call bank", in: model)
        // This test holds the main thread, as SwiftUI does while it draws.
        XCTAssertTrue(holdMainThread { self.previews == ["Call bank"] }, record)
        XCTAssertNil(model.latestParse, "nothing is applied off the main thread")
        XCTAssertNotEqual(model.previewOutputsDraft, "Call bank")

        await waitUntil { self.isSettled(model, on: "Call bank") }
        XCTAssertEqual(model.latestParse?.input, "Call bank")
        XCTAssertEqual(parses, ["Call bank"], "the early answers are the ones used")
        XCTAssertEqual(previews, ["Call bank"])
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip "), record)
    }

    func testTheClipboardWaitsForTheAcceptedParse() async throws {
        let model = makeModel()
        type("jot idea %c", in: model)
        XCTAssertTrue(holdMainThread { !self.parses.isEmpty }, record)
        XCTAssertFalse(holdMainThread(for: 0.4) { !self.previews.isEmpty }, record)

        await waitUntil { self.isSettled(model, on: "jot idea %c") }
        XCTAssertEqual(previews, ["jot idea %c"])
        XCTAssertFalse(record.contains("--no-clip"), record)
    }

    func testAPickerKeepsItsDraftFromBeingPreviewed() async throws {
        let model = makeModel()
        type("+bank", in: model)
        XCTAssertTrue(holdMainThread { !self.parses.isEmpty }, record)
        XCTAssertFalse(holdMainThread(for: 0.4) { !self.previews.isEmpty }, record)
        await waitUntil { model.pickerVisible }
        XCTAssertEqual(previews, [])
    }

    func testADraftThatARewriteMayReplaceIsNotReadEarly() async throws {
        let release = directory.appendingPathComponent("release")
        let hosted = try HostedCaptureEditor(
            "Fix issue %c|", recordURL: recordURL,
            environment: [
                "FAKE_BOB_CLIP_EXPAND": "1", "FAKE_BOB_REWRITE_RELEASE_PATH": release.path,
            ])
        defer { hosted.close() }
        await waitUntil { self.isSettled(hosted.model, on: "Fix issue %c") }
        hosted.type("*")
        XCTAssertTrue(hosted.model.rewriteInFlightForTesting)
        XCTAssertFalse(
            holdMainThread(for: 0.4) { (self.parses + self.previews).contains("Fix issue %c*") },
            record)
        try Data().write(to: release)
        await waitUntil { hosted.text.hasPrefix("Fix issue\n") }
        await waitUntil { self.isSettled(hosted.model, on: hosted.text) }
        XCTAssertFalse((parses + previews).contains("Fix issue %c*"), record)
    }

    /// A key reports its caret around its text, and SwiftUI can report the text
    /// that the model already scheduled.
    func testOneDraftCostsOneParseHoweverOftenItIsReported() async throws {
        let model = makeModel()
        model.plainDraft = "Call"
        model.editorSelectionDidChange(cursorUTF8Offset: 4)
        model.editorTextDidChange(cursorUTF8Offset: 4)
        model.editorTextDidChange(cursorUTF8Offset: 4)
        model.editorSelectionDidChange(cursorUTF8Offset: 4)
        await waitUntil { self.isSettled(model, on: "Call") }
        XCTAssertEqual(parses, ["Call"])
        XCTAssertEqual(previews, ["Call"])

        // Once shown, the same text is read afresh.
        model.editorTextDidChange(cursorUTF8Offset: 4)
        await waitUntil { self.previews.count == 2 && self.isSettled(model, on: "Call") }
        XCTAssertEqual(parses, ["Call", "Call"])
    }

    // MARK: - Slow answers and bursts

    func testABurstAsksForItsFirstAndLastKeyAndPreviewsTheLast() async throws {
        let model = makeModel(["FAKE_BOB_DELAY_SECONDS": "0.3"])
        type("C", in: model)
        await waitUntil { self.parses == ["C"] }
        for draft in ["Ca", "Cal", "Call"] {
            type(draft, in: model)
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        await waitUntil { self.isSettled(model, on: "Call") }
        XCTAssertEqual(parses, ["C", "Call"], "one in flight, and only the newest behind it")
        XCTAssertEqual(previews, ["Call"], "nobody waits for an older preview")
        XCTAssertFalse(FileManager.default.fileExists(atPath: termURL.path), "no parse is killed")
    }

    func testAnOlderPreviewNeverReplacesANewerDraft() async throws {
        let model = makeModel(["FAKE_BOB_CAPTURE_DRY_RUN_DELAY_SECONDS": "0.4"])
        type("Call", in: model)
        XCTAssertTrue(holdMainThread { self.previews == ["Call"] }, record)
        type("Call bank", in: model)
        await waitUntil {
            XCTAssertNotEqual(model.previewOutputsDraft, "Call")
            return self.isSettled(model, on: "Call bank")
        }
        XCTAssertEqual(previews, ["Call", "Call bank"])
    }

    func testClearingTheDraftEndsEveryParse() async throws {
        let model = makeModel(["FAKE_BOB_DELAY_SECONDS": "3"])
        type("C", in: model)
        await waitUntil { self.parses == ["C"] }
        type("Call", in: model)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertFalse(FileManager.default.fileExists(atPath: termURL.path), "a key kills nothing")
        type("", in: model)
        await waitUntil(timeout: 2) { FileManager.default.fileExists(atPath: self.termURL.path) }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(parses, ["C"], "the parse that waited never starts")
        XCTAssertEqual(previews, [])
        XCTAssertNil(model.latestParse)
    }

    /// Two keys can reach Bob's queue out of order. The one on screen asks once
    /// more when the queue let it go.
    func testADraftThatLostItsPlaceInLineIsReadAgain() async throws {
        let model = makeModel(["FAKE_BOB_DELAY_SECONDS": "0.3"])
        let client = try XCTUnwrap(model.processClient)
        type("C", in: model)
        await waitUntil { self.parses == ["C"] }
        type("Call", in: model)
        try await Task.sleep(nanoseconds: 60_000_000)
        let other = Task { _ = try? await client.captureParse("elsewhere") }
        await waitUntil { self.isSettled(model, on: "Call") }
        await other.value
        XCTAssertEqual(parses, ["C", "elsewhere", "Call"])
        XCTAssertEqual(model.latestParse?.input, "Call")
    }

    // MARK: - The early request itself

    func testAnEarlyPreviewAnswersOnlyTheSameRequest() async throws {
        let client = makeClient()
        func plan(_ draft: String) throws -> CaptureLivePreviewPlan {
            try XCTUnwrap(
                CaptureLivePreviewPlan(
                    parse: CaptureParseResponse(
                        ok: true, schemaVersion: 1, grammar: CaptureGrammarGate.minimumRevision,
                        input: draft, body: draft, mode: "task"),
                    draft: draft, need: nil))
        }
        let composed = try plan("caf\u{E9}")
        let lead = CapturePreviewLead(client: client, seed: "1")
        XCTAssertNil(lead.task(for: composed, seed: "1", client: client), "not asked yet")
        lead.start(composed)
        XCTAssertNotNil(lead.task(for: composed, seed: "1", client: client))
        XCTAssertNil(lead.task(for: composed, seed: "2", client: client))
        XCTAssertNil(lead.task(for: composed, seed: "1", client: makeClient()))
        XCTAssertNil(lead.task(for: try plan("cafe\u{301}"), seed: "1", client: client))
        lead.cancel()
        XCTAssertNil(lead.task(for: composed, seed: "1", client: client), "canceled")
        let late = CapturePreviewLead(client: client, seed: "1")
        late.cancel()
        late.start(composed)
        XCTAssertNil(late.task(for: composed, seed: "1", client: client))
    }

    // MARK: - Helpers

    private func makeClient(_ extra: [String: String] = [:]) -> BobProcessClient {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
        return BobProcessClient(
            executablePath: fixtures.appendingPathComponent("fake-bob").path,
            environment: [
                "HOME": "/tmp", "PATH": "/usr/bin:/bin", "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_TERM_PATH": termURL.path,
            ].merging(extra) { $1 })
    }

    private func makeModel(_ extra: [String: String] = [:]) -> CapturePanelModel {
        CapturePanelModel(processClient: makeClient(extra), debounceNanoseconds: 0)
    }

    private func type(_ draft: String, in model: CapturePanelModel) {
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
    }

    private var record: String { (try? String(contentsOf: recordURL, encoding: .utf8)) ?? "" }
    private var parses: [String] { drafts(after: "argv=capture-parse --format json -- ") }
    private var previews: [String] { drafts(after: "argv=capture --dry-run ") }

    private func drafts(after call: String) -> [String] {
        record.split(separator: "\n").filter { $0.hasPrefix(call) }.map { line in
            line.range(of: " -- ").map { String(line[$0.upperBound...]) } ?? ""
        }
    }

    private func isSettled(_ model: CapturePanelModel, on draft: String) -> Bool {
        guard case .ready = model.previewState else { return false }
        return !model.isPreviewing && model.previewOutputsDraft == draft
    }

    /// Whether `isTrue` came true while nothing else ran on the main thread.
    private func holdMainThread(for limit: TimeInterval = 8, _ isTrue: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(limit)
        while !isTrue() {
            guard Date() < deadline else { return false }
            Thread.sleep(forTimeInterval: 0.005)
        }
        return true
    }

    private func waitUntil(
        timeout: TimeInterval = 10, line: UInt = #line, _ isTrue: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !isTrue() {
            guard Date() < deadline else {
                XCTFail("timed out\n\(record)", line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}
