import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Hosted `%c` preview rows and the single coded refusal: live and explicit
/// previews prefer Bob's `preview_rows` over the stitched stack, and a
/// preview or submit failure carrying Bob's `code` shows once in the preview
/// pane with Copy Diagnostic and no Retry. Transport failures keep the red
/// block with Retry. Bob authors every parse and preview below; fake-bob
/// serves them from real-bob fixtures or inline refusal JSON.
@MainActor
final class CapturePreviewRowsHostedTests: XCTestCase {
    private let clipDraft = "jot idea %c"
    private let refusal =
        #"{"ok":false,"code":"multi_note_marker","error":"mock clip refusal for preview pane tests"}"#

    func testLivePreviewPrefersBobsPreviewRows() async throws {
        let recordURL = temporaryURL()
        let model = try makeModel(
            recordURL: recordURL,
            environment: ["FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": fixture("clip-inline.json")]
        )
        model.plainDraft = clipDraft
        model.editorTextDidChange(cursorUTF8Offset: clipDraft.utf8.count)
        await waitUntil { self.isPreviewReady(model) }

        let success = try XCTUnwrap(model.previewResults.first)
        XCTAssertEqual(success.previewRows.map(\.role), ["parent", "clip"])
        XCTAssertEqual(
            success.previewBlockLines,
            ["- [ ] #task jot idea [created::2026-10-30]", "\t- hello-clip"]
        )
        let presented = CapturePreviewRowPresentation.present(rows: success.previewRows)
        XCTAssertEqual(
            presented.map(\.style),
            [.parent, .clip(runStart: true)]
        )
        XCTAssertEqual(
            presented.map(\.spokenText),
            [
                "- [ ] #task jot idea [created::2026-10-30]",
                "clipboard: \t- hello-clip",
            ]
        )
    }

    func testCodedRefusalShowsOnceInLivePreview() async throws {
        let model = try makeModel(environment: [
            "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": refusal,
            "FAKE_BOB_CAPTURE_DRY_RUN_EXIT": "1",
        ])
        model.plainDraft = clipDraft
        model.editorTextDidChange(cursorUTF8Offset: clipDraft.utf8.count)
        await waitUntil { self.isPreviewFailed(model) }

        assertSingleCodedRefusal(model)
    }

    func testCodedRefusalShowsOnceInExplicitPreview() async throws {
        let model = try makeModel(environment: [
            "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": refusal,
            "FAKE_BOB_CAPTURE_DRY_RUN_EXIT": "1",
        ])
        model.plainDraft = clipDraft
        model.preview()
        await waitUntil { self.isPreviewFailed(model) }

        assertSingleCodedRefusal(model)
        XCTAssertFalse(model.isPreviewing)
    }

    func testCodedRefusalShowsOnceOnSubmit() async throws {
        let model = try makeModel(environment: [
            "FAKE_BOB_CAPTURE_WRITE_STDOUT": refusal,
            "FAKE_BOB_CAPTURE_WRITE_EXIT": "1",
        ])
        model.plainDraft = clipDraft
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { self.isPreviewFailed(model) }

        assertSingleCodedRefusal(model)
    }

    func testCodedRefusalHelperNeedsBothCodeAndFailedPane() {
        let model = CapturePanelModel()

        model.errorMessage = "boom"
        model.errorCode = nil
        model.previewState = .failed("boom")
        XCTAssertFalse(model.codedRefusalShowsInPreviewPane)

        model.errorCode = "multi_note_marker"
        XCTAssertTrue(model.codedRefusalShowsInPreviewPane)

        model.previewState = .idle
        XCTAssertFalse(model.codedRefusalShowsInPreviewPane)

        model.errorMessage = nil
        model.errorCode = nil
        XCTAssertFalse(model.codedRefusalShowsInPreviewPane)
    }

    func testPreviewPaneRendersRowsAndRefusalInBothAppearances() throws {
        let rowsModel = CapturePanelModel()
        let rows = try decodeSuccess(fixture("clip-inline.json"))
        rowsModel.previewResults = [rows]
        rowsModel.previewState = .ready(rows)

        let refusalModel = CapturePanelModel()
        refusalModel.errorMessage = "mock clip refusal for preview pane tests"
        refusalModel.errorCode = "multi_note_marker"
        refusalModel.previewState = .failed("mock clip refusal for preview pane tests")

        for model in [rowsModel, refusalModel] {
            for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                let pane = PreviewPane(model: model, preview: model.previewPresentation)
                    .frame(width: 760)
                    .environment(
                        \.colorScheme,
                        appearance == .darkAqua ? .dark : .light
                    )
                let renderer = ImageRenderer(content: pane)
                renderer.scale = 2
                XCTAssertNotNil(
                    renderer.nsImage,
                    "preview pane must render (\(appearance.rawValue))"
                )
            }
        }
    }

    // MARK: - Helpers

    /// The coded refusal lands in the preview pane exactly once: the red
    /// sentence carries Bob's code, no stale card survives beside it, and the
    /// auxiliary block stays hidden so no Retry is offered.
    private func assertSingleCodedRefusal(
        _ model: CapturePanelModel,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(model.errorCode, "multi_note_marker", file: file, line: line)
        XCTAssertEqual(
            model.errorMessage, "mock clip refusal for preview pane tests",
            file: file, line: line
        )
        XCTAssertTrue(model.previewResults.isEmpty, file: file, line: line)
        XCTAssertTrue(
            model.codedRefusalShowsInPreviewPane, file: file, line: line
        )
        if case .failed(let message) = model.previewState {
            XCTAssertEqual(
                message, "mock clip refusal for preview pane tests", file: file, line: line
            )
        } else {
            XCTFail("coded refusal must set a failed preview state", file: file, line: line)
        }
    }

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
            throw NSError(domain: "CapturePreviewRowsHostedTests", code: 1)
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
            throw NSError(domain: "CapturePreviewRowsHostedTests", code: 1)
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

    private func isPreviewFailed(_ model: CapturePanelModel) -> Bool {
        if case .failed = model.previewState { return true }
        return false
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
