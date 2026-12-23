import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Hosted saved clips (`%c:<name>`): a draft with only saved clips previews
/// under `--no-clip` and ignores later copies, a mixed draft still follows the
/// clipboard and submits the digest the user previewed, and a stashed draft
/// comes back after a restart whether or not its clip still exists. fake-bob
/// serves replies recorded by `Scripts/generate-clip-fixtures.sh`.
@MainActor
final class CaptureSavedClipHostedTests: XCTestCase {
    private let pinnedDraft = "Fix issue %c:image-04de5360f61f4f82"
    private let missingDraft = "Fix issue %c:image-7f3a9c124028b51e"
    private let mixedDraft = "Fix issue %c:image-04de5360f61f4f82\n- detail %c"

    // MARK: - Saved clips only

    func testASavedClipPreviewsWithoutTheClipboardAndIgnoresLaterCopies() async throws {
        let recordURL = temporaryURL()
        let model = try makeModel(
            recordURL: recordURL,
            parse: "clip-pin-parse-pinned.json", preview: "clip-pin-capture-image.json")
        var counter = 100
        model.clipboardChangeCounter = { counter }
        model.plainDraft = pinnedDraft
        model.prepareForPresentation()
        guard await waitUntil(condition: { self.isPreviewReady(model) }) else { return }

        XCTAssertEqual(
            previewCalls(recordURL),
            ["argv=capture --dry-run --no-clip --format json -- \(pinnedDraft)"])
        let card = try XCTUnwrap(
            model.previewResults.first.flatMap(CaptureClipPresentation.init(capture:)))
        XCTAssertTrue(card.isPinned)
        XCTAssertFalse(card.showsPlaceholder)
        XCTAssertFalse(model.clipboardPollingForTests)

        counter = 101
        model.fireClipboardPollForTests()
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(previewCalls(recordURL).count, 1, "a later copy changes nothing")
        XCTAssertTrue(isPreviewReady(model))
    }

    func testAnUnexpandedStarNeverPollsTheClipboard() async throws {
        let recordURL = temporaryURL()
        let model = try makeModel(
            recordURL: recordURL,
            parse: "clip-pin-parse-pending.json", preview: "clip-pin-capture-image.json")
        model.clipboardChangeCounter = { 100 }
        model.plainDraft = "Fix issue %c*"
        model.prepareForPresentation()
        guard await waitUntil(condition: { !self.previewCalls(recordURL).isEmpty }) else { return }

        XCTAssertFalse(model.clipboardPollingForTests)
        XCTAssertTrue(previewCalls(recordURL).allSatisfy { $0.contains("--no-clip") })
    }

    // MARK: - Saved and live clips together

    func testAMixedDraftFollowsTheClipboardAndKeepsItsSavedClip() async throws {
        let recordURL = temporaryURL()
        let model = try makeModel(
            recordURL: recordURL,
            parse: "clip-pin-parse-mixed.json",
            environment: [
                "FAKE_BOB_CAPTURE_DRY_RUN_FIRST_FIXTURE": "clip-pin-capture-mixed.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_NEXT_FIXTURE": "clip-pin-capture-mixed-moved.json",
            ])
        var counter = 100
        model.clipboardChangeCounter = { counter }
        model.plainDraft = mixedDraft
        model.prepareForPresentation()
        guard await waitUntil(condition: { self.isPreviewReady(model) }) else { return }

        XCTAssertTrue(model.clipboardPollingForTests)
        XCTAssertTrue(
            previewCalls(recordURL).allSatisfy { !$0.contains("--no-clip") },
            "one live clip authorizes the read")
        XCTAssertEqual(liveLines(model), ["\t\t- hello-clip"])
        let saved = try XCTUnwrap(model.previewResults.first?.clips.first?.clip)

        counter = 101
        model.fireClipboardPollForTests()
        guard
            await waitUntil(condition: { self.liveLines(model) == ["\t\t- copied later"] })
        else { return }
        XCTAssertEqual(model.previewResults.first?.clips.first?.clip, saved)
        XCTAssertEqual(model.plainDraft, mixedDraft)
    }

    func testAMixedDraftRefusesToFileAnUnseenClipboard() async throws {
        let recordURL = temporaryURL()
        let previewed = try decodeSuccess(fixture("clip-pin-capture-mixed.json"))
        let digest = try XCTUnwrap(previewed.clipSHA256)
        let model = try makeModel(
            recordURL: recordURL,
            parse: "clip-pin-parse-mixed.json",
            environment: [
                "FAKE_BOB_CAPTURE_DRY_RUN_FIRST_FIXTURE": "clip-pin-capture-mixed.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_NEXT_FIXTURE": "clip-pin-capture-mixed-moved.json",
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": fixture("clip-pin-capture-mixed-changed.json"),
                "FAKE_BOB_CAPTURE_WRITE_EXIT": "2",
            ])
        model.plainDraft = mixedDraft
        model.editorTextDidChange(cursorUTF8Offset: mixedDraft.utf8.count)
        guard
            await waitUntil(condition: { self.isPreviewReady(model) && !model.isPreviewing })
        else { return }

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        guard
            await waitUntil(condition: { self.liveLines(model) == ["\t\t- copied later"] })
        else { return }

        let record = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertTrue(
            record.contains("argv=capture --format json --expect-clip-sha256 \(digest)"), record)
        XCTAssertEqual(model.visibleClipChangedNotice, CaptureClipChangedNotice.text)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.plainDraft, mixedDraft)
    }

    // MARK: - Stash, restart, restore

    func testAStashedDraftRestoresItsSavedClipAfterARestart() async throws {
        let stashURL = temporaryURL().appendingPathComponent("stash.json")
        try stashForRestart(pinnedDraft, stashURL: stashURL)

        let recordURL = temporaryURL()
        let model = try makeModel(
            recordURL: recordURL,
            parse: "clip-pin-parse-pinned.json", preview: "clip-pin-capture-image.json",
            stashURL: stashURL)
        model.restoreStashEntry(at: 0)
        guard await waitUntil(condition: { self.isPreviewReady(model) }) else { return }

        XCTAssertEqual(model.plainDraft, pinnedDraft)
        XCTAssertEqual(model.stashCount, 0)
        XCTAssertEqual(
            model.previewResults.first?.clip?.pinned?.name, "image-04de5360f61f4f82")
        XCTAssertTrue(previewCalls(recordURL).allSatisfy { $0.contains("--no-clip") })
        XCTAssertNil(model.errorMessage)
    }

    func testAStashedDraftRestoresItsTextWhenTheSavedClipIsGone() async throws {
        let stashURL = temporaryURL().appendingPathComponent("stash.json")
        try stashForRestart(missingDraft, stashURL: stashURL)

        let recordURL = temporaryURL()
        let refusal = try fixture("clip-pin-capture-missing.json")
        let model = try makeModel(
            recordURL: recordURL,
            parse: "clip-pin-parse-missing.json",
            environment: [
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": refusal,
                "FAKE_BOB_CAPTURE_DRY_RUN_EXIT": "1",
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": refusal,
                "FAKE_BOB_CAPTURE_WRITE_EXIT": "1",
            ],
            stashURL: stashURL)
        model.restoreStashEntry(at: 0)
        XCTAssertEqual(model.plainDraft, missingDraft, "the text comes back before any preview")
        guard await waitUntil(condition: { model.errorCode != nil }) else { return }

        XCTAssertEqual(model.plainDraft, missingDraft)
        XCTAssertEqual(model.errorCode, "clip_pin_unavailable")
        XCTAssertTrue(model.codedRefusalShowsInPreviewPane)
        guard case .failed(let message) = model.previewState else {
            return XCTFail("the preview shows Bob's refusal")
        }
        XCTAssertTrue(message.contains("`%c:image-7f3a9c124028b51e` can't be used"), message)
        XCTAssertTrue(
            message.hasSuffix("Copy again and replace the pin with `%c*`"), message)

        // Bob refuses the capture too, and the draft survives it.
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        guard
            await waitUntil(condition: {
                !model.isSubmitting && self.recordContains(recordURL, "argv=capture --format json")
            })
        else { return }
        XCTAssertEqual(model.plainDraft, missingDraft)

        // Stashing it again keeps the token for another try.
        model.stashDraftAndClose()
        XCTAssertEqual(model.stashEntries.map(\.text), [missingDraft])
    }

    // MARK: - Rendering

    func testTheRemedyFitsBelowALongFilePath() throws {
        let path =
            "/Users/someone/Library/Mobile Documents/com~apple~CloudDocs/Screenshots/"
            + "Screenshot 2026-12-22 at 2.02.15 PM - button overlaps the footer.png"
        let model = CapturePanelModel()
        let message =
            "capture item 1 starting on line 1: `%c:image-7f3a9c124028b51e` can't be used: "
            + "\(path) moved or became unreadable since the clip was saved. "
            + "Copy again and replace the pin with `%c*`"
        model.plainDraft = missingDraft
        model.errorCode = "clip_pin_unavailable"

        func height(_ message: String) throws -> CGFloat {
            model.previewState = .failed(message)
            let pane = PreviewPane(model: model, preview: model.previewPresentation)
                .frame(width: 480)
            return try XCTUnwrap(ImageRenderer(content: pane).nsImage).size.height
        }
        // One more line still makes the pane taller, so nothing was cut off.
        XCTAssertGreaterThan(try height("\(message)\nend"), try height(message))
    }

    func testSavedClipAndSnippetCardsRender() throws {
        for name in [
            "clip-pin-capture-image", "clip-pin-capture-mixed", "clip-pin-capture-two",
            "clip-file-capture-long", "clip-file-capture-history",
        ] {
            let success = try decodeSuccess(fixture("\(name).json"))
            let card = try XCTUnwrap(
                CaptureClipPresentation(capture: success, textShownInPlace: true))
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let renderer = ImageRenderer(
                    content: ClipCardView(clip: card)
                        .frame(width: 520)
                        .environment(\.colorScheme, appearance == .darkAqua ? .dark : .light))
                XCTAssertNotNil(renderer.nsImage, "\(name) (\(appearance.rawValue))")
            }
        }
    }

    func testRenderSavedClipCardsForReview() throws {
        for name in [
            "clip-pin-capture-mixed", "clip-pin-capture-two", "clip-file-capture-history",
        ] {
            let card = try XCTUnwrap(
                CaptureClipPresentation(
                    capture: decodeSuccess(fixture("\(name).json")), textShownInPlace: true))
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                try RenderFixtureWriter.write(
                    ClipCardView(clip: card).padding(12), name: name, width: 560,
                    appearance: appearance)
            }
        }
    }

    // MARK: - Helpers

    /// Quit with `draft` unsent, as a restart does.
    private func stashForRestart(_ draft: String, stashURL: URL) throws {
        let model = CapturePanelModel(
            canceledDraftStash: CanceledDraftStash(
                store: FileCanceledDraftStashStore(fileURL: stashURL)))
        model.plainDraft = draft
        XCTAssertNotNil(model.stashDraftForTermination())
    }

    private func makeModel(
        recordURL: URL,
        parse: String,
        preview: String? = nil,
        environment: [String: String] = [:],
        stashURL: URL? = nil
    ) throws -> CapturePanelModel {
        let fakeBob = fixturesURL.appendingPathComponent("fake-bob").path
        guard FileManager.default.isExecutableFile(atPath: fakeBob) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        var env = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_PARSE_FIXTURE": parse,
        ]
        if let preview {
            env["FAKE_BOB_CAPTURE_DRY_RUN_STDOUT"] = try fixture(preview)
        }
        env.merge(environment) { _, new in new }
        return CapturePanelModel(
            processClient: BobProcessClient(executablePath: fakeBob, environment: env),
            debounceNanoseconds: 0,
            canceledDraftStash: stashURL.map {
                CanceledDraftStash(store: FileCanceledDraftStashStore(fileURL: $0))
            })
    }

    private var fixturesURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
    }

    private func fixture(_ name: String) throws -> String {
        try String(contentsOf: fixturesURL.appendingPathComponent(name), encoding: .utf8)
    }

    private func decodeSuccess(_ json: String) throws -> CaptureCommandSuccess {
        let decoded = try JSONDecoder().decode(CaptureCommandResponse.self, from: Data(json.utf8))
        guard case .success(let success) = decoded else {
            throw CocoaError(.coderReadCorrupt)
        }
        return success
    }

    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func isPreviewReady(_ model: CapturePanelModel) -> Bool {
        if case .ready = model.previewState { return true }
        return false
    }

    /// What the mixed draft's live site would file.
    private func liveLines(_ model: CapturePanelModel) -> [String]? {
        model.previewResults.first?.clips.last?.clip.lines
    }

    /// The first line of each preview's arguments, which holds every flag.
    private func previewCalls(_ recordURL: URL) -> [String] {
        ((try? String(contentsOf: recordURL, encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
            .filter { $0.hasPrefix("argv=capture --dry-run") }
    }

    private func recordContains(_ recordURL: URL, _ needle: String) -> Bool {
        (try? String(contentsOf: recordURL, encoding: .utf8))?.contains(needle) ?? false
    }

    @discardableResult
    private func waitUntil(
        timeout: TimeInterval = 10,
        file: StaticString = #filePath,
        line: UInt = #line,
        condition: @escaping () -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return false
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return true
    }
}
