import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Hosted line-owned `%c`: submit echoes the digest of the clipboard the user
/// previewed, Bob's `clip_changed` refusal keeps the panel and draft, refreshes
/// the preview, and shows one quiet notice, and the grouped Clip card plus the
/// clip-tinted block rows render in both appearances. Bob authors every
/// preview below; fake-bob serves them from real-bob fixtures or inline
/// refusal JSON.
@MainActor
final class CaptureClipDestinationsHostedTests: XCTestCase {
    private let clipDraft = "jot idea %c"
    private let inlineDigest = "9d89b7c4f41b58fa0a24e8d3a8a4b3fa5ef2fb872800752b9096d16c69a0c431"
    private let clipChanged =
        #"{"ok":false,"error":"clipboard changed after preview","code":"clip_changed"}"#

    func testClipChangedKeepsTheDraftAndRefreshesQuietly() async throws {
        let recordURL = temporaryURL()
        let model = try makeModel(
            recordURL: recordURL,
            environment: [
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": fixture("clip-inline.json"),
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": clipChanged,
                "FAKE_BOB_CAPTURE_WRITE_EXIT": "2",
            ]
        )
        model.plainDraft = clipDraft
        model.editorTextDidChange(cursorUTF8Offset: clipDraft.utf8.count)
        await waitUntil { self.isPreviewReady(model) && !model.isPreviewing }
        XCTAssertEqual(model.previewResults.first?.clip?.lines, ["\t- hello-clip"])
        XCTAssertEqual(previewCallCount(recordURL), 1)

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { model.visibleClipChangedNotice != nil }

        // Submit carried the previewed digest; Bob wrote nothing and the
        // refusal reads quietly, never as a red error with Retry.
        let record = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertTrue(
            record.contains(
                "argv=capture --format json --expect-clip-sha256 \(inlineDigest)"),
            record)
        XCTAssertEqual(model.visibleClipChangedNotice, CaptureClipChangedNotice.text)
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.errorCode)
        XCTAssertFalse(model.codedRefusalShowsInPreviewPane)
        XCTAssertEqual(model.plainDraft, clipDraft, "the draft is never lost")

        // The preview refreshes against the new clipboard.
        await waitUntil { self.previewCallCount(recordURL) >= 2 && self.isPreviewReady(model) }
        XCTAssertEqual(model.plainDraft, clipDraft)
        XCTAssertEqual(model.visibleClipChangedNotice, CaptureClipChangedNotice.text)

        // Editing the draft retires the notice.
        let edited = clipDraft + " now"
        model.plainDraft = edited
        model.editorTextDidChange(cursorUTF8Offset: edited.utf8.count)
        XCTAssertNil(model.visibleClipChangedNotice)
    }

    func testUnreadPreviewSubmitsWithoutADigest() async throws {
        let recordURL = temporaryURL()
        let model = try makeModel(
            recordURL: recordURL,
            environment: [
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": fixture("clip-not-read.json"),
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": clipChanged,
                "FAKE_BOB_CAPTURE_WRITE_EXIT": "2",
            ]
        )
        model.plainDraft = clipDraft
        model.editorTextDidChange(cursorUTF8Offset: clipDraft.utf8.count)
        await waitUntil { self.isPreviewReady(model) && !model.isPreviewing }
        XCTAssertNil(model.previewResults.first?.clipSHA256)

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil {
            !model.isSubmitting && self.recordContains(recordURL, "argv=capture --format json")
        }

        let record = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertFalse(record.contains("--expect-clip-sha256"), record)
    }

    func testGroupedCardAndClipRowsRenderInBothAppearances() throws {
        for name in ["clip-sites-image.json", "clip-block-rows.json", "clip-sites-not-read.json"] {
            let success = try decodeSuccess(fixture(name))
            let model = CapturePanelModel()
            model.previewResults = success.normalizedCaptures
            model.previewState = .ready(success)
            model.plainDraft = clipDraft
            model.clipChangedNotice = CaptureClipChangedNotice(draft: clipDraft)
            XCTAssertEqual(model.visibleClipChangedNotice, CaptureClipChangedNotice.text)

            for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                let pane = PreviewPane(model: model, preview: model.previewPresentation)
                    .frame(width: 760)
                    .environment(\.colorScheme, appearance == .darkAqua ? .dark : .light)
                let renderer = ImageRenderer(content: pane)
                renderer.scale = 2
                XCTAssertNotNil(renderer.nsImage, "\(name) must render (\(appearance.rawValue))")

                let card = try XCTUnwrap(CaptureClipPresentation(capture: success))
                let cardRenderer = ImageRenderer(
                    content: ClipCardView(clip: card)
                        .frame(width: 520)
                        .environment(\.colorScheme, appearance == .darkAqua ? .dark : .light)
                )
                XCTAssertNotNil(
                    cardRenderer.nsImage, "\(name) card must render (\(appearance.rawValue))")
            }
        }
    }

    func testCardSpeaksEveryTargetForVoiceOver() throws {
        let card = try XCTUnwrap(
            CaptureClipPresentation(capture: decodeSuccess(fixture("clip-sites-image.json"))))
        XCTAssertEqual(
            card.accessibilitySummary,
            "Clipboard · 2 places: 1 image, under “Fix issue”; 1 image, under “detail”")
    }

    // MARK: - Helpers

    private func makeModel(
        recordURL: URL? = nil,
        environment: [String: String] = [:]
    ) throws -> CapturePanelModel {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        var env = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
        ]
        if let recordURL {
            env["FAKE_BOB_RECORD_PATH"] = recordURL.path
        }
        for (key, value) in environment {
            env[key] = value
        }
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: env
        )
        return model
    }

    private func fakeBobPath() throws -> String {
        let path = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
        guard FileManager.default.isExecutableFile(atPath: path) else {
            throw NSError(domain: "CaptureClipDestinationsHostedTests", code: 1)
        }
        return path
    }

    private func fixture(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent(name)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func decodeSuccess(_ json: String) throws -> CaptureCommandSuccess {
        let decoded = try JSONDecoder().decode(
            CaptureCommandResponse.self, from: Data(json.utf8))
        guard case .success(let success) = decoded else {
            throw NSError(domain: "CaptureClipDestinationsHostedTests", code: 1)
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

    private func previewCallCount(_ recordURL: URL) -> Int {
        (try? String(contentsOf: recordURL, encoding: .utf8))?
            .components(separatedBy: "\n")
            .filter { $0.hasPrefix("argv=capture --dry-run") }
            .count ?? 0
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
