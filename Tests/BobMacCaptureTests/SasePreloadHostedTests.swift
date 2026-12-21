import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

@MainActor
final class SasePreloadHostedTests: XCTestCase {
    private let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString)

    private func withPanel(
        test: (CapturePanelModel) async throws -> Void
    ) async throws {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: directory) }
        let bob = BobProcessClient(
            executablePath: fixtures.appendingPathComponent("fake-bob").path,
            environment: [
                "HOME": directory.path, "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": directory.appendingPathComponent("bob.record").path,
            ])
        let model = CapturePanelModel(processClient: bob, debounceNanoseconds: 0)
        try await test(model)
    }

    private func waitFor(
        _ label: String, timeout: Duration = .seconds(6), _ check: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + timeout
        while !check() {
            guard ContinuousClock.now < deadline else {
                throw Timeout(label: label)
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func type(_ draft: String, in model: CapturePanelModel) {
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
    }

    func testBareTargetPreloadInsertsRecipeOnHeader() async throws {
        try await withPanel { model in
            let draft = "@work+preview"
            self.type(draft, in: model)
            try await self.waitFor("settled present preview") {
                model.latestParse?.input == draft
                    && model.previewState.heldSuccess?.existingSaseBlock?.state == .present
            }
            XCTAssertNil(
                model.saseEmptyTailPreloadEdit(
                    draft: draft, caretUTF16: draft.utf16.count))
            let edit = try XCTUnwrap(model.sasePreloadEdit())
            let result = (draft as NSString).replacingCharacters(
                in: edit.replacementRange, with: edit.replacementText)
            XCTAssertEqual(result, "@work+preview %sase: +demo #plan")
        }
    }
}

private struct Timeout: Error, CustomStringConvertible {
    let label: String
    var description: String { "timed out waiting for \(label)" }
}
