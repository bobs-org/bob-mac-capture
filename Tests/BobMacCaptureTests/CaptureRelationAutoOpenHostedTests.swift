import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Relationship pickers (`~`, `~~`, `&`, `*`) auto-open only when the edit
/// writes the sigil (or an alias opens/flips it) and the token is not already
/// an exact open candidate. `|` is the caret.
@MainActor
final class CaptureRelationAutoOpenHostedTests: XCTestCase {
    nonisolated(unsafe) private var records: [URL] = []

    override func tearDownWithError() throws {
        for url in records { try? FileManager.default.removeItem(at: url) }
        records = []
    }

    // MARK: - Edits that must not open the picker

    func testTypingBeforeExistingLinkNeverOpensPickerOrChip() async throws {
        let cases: [(sigil: String, context: String)] = [
            ("~", "relation_to"),
            ("~~", "relation_from"),
            ("&", "task_dependency"),
            ("*", "blocked_task"),
        ]
        for (sigil, context) in cases {
            let hosted = try await settled("Fix|\(sigil)tasks:target")
            defer { hosted.close() }
            let model = hosted.model

            hosted.type(" ")
            let afterSpace = "Fix \(sigil)tasks:target"
            await waitUntil { model.analysisBaselineForTesting == afterSpace }
            XCTAssertEqual(hosted.shown, "Fix |\(sigil)tasks:target", sigil)
            XCTAssertEqual(completionCursors(hosted), ["4"], "\(sigil): \(hosted.record)")
            XCTAssertEqual(model.latestCompletionContextForTesting, context, sigil)
            XCTAssertEqual(model.latestCompletionResponseForTesting?.cursor, 4, sigil)
            XCTAssertFalse(model.pickerVisible, sigil)
            XCTAssertFalse(model.pickerChipVisible, sigil)

            hosted.type("the ")
            let afterWord = "Fix the \(sigil)tasks:target"
            await waitUntil { model.analysisBaselineForTesting == afterWord }
            XCTAssertEqual(hosted.shown, "Fix the |\(sigil)tasks:target", sigil)
            XCTAssertEqual(completionCursors(hosted), ["8"], "\(sigil): \(hosted.record)")
            XCTAssertEqual(model.latestCompletionContextForTesting, context, sigil)
            XCTAssertEqual(model.latestCompletionResponseForTesting?.cursor, 8, sigil)
            XCTAssertFalse(model.pickerVisible, sigil)
            XCTAssertFalse(model.pickerChipVisible, sigil)
        }
    }

    func testBackspaceAfterFinishedLinkShowsChipAndTabOpensPicker() async throws {
        let hosted = try await settled("New task ~tasks:target |")
        defer { hosted.close() }
        let model = hosted.model
        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)

        if hosted.route("\u{7f}", keyCode: 51) != nil {
            hosted.textView.deleteBackward(nil)
            hosted.sync()
        }
        await waitUntil { model.analysisBaselineForTesting == "New task ~tasks:target" }
        XCTAssertEqual(hosted.shown, "New task ~tasks:target|")
        XCTAssertEqual(completionCursors(hosted), ["22"], hosted.record)
        XCTAssertEqual(model.latestCompletionContextForTesting, "relation_to")
        XCTAssertEqual(model.latestCompletionResponseForTesting?.cursor, 22)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertTrue(model.pickerChipVisible)
        XCTAssertEqual(model.pickerChip?.source, .linksTo)

        XCTAssertNil(hosted.route("\t", keyCode: 48))
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.source, .linksTo)
        XCTAssertFalse(model.pickerChipVisible)
        await waitUntil {
            model.picker?.candidates.contains(where: { $0.replacement == "~tasks:source" }) == true
        }
    }

    func testTypingInsideLinkTargetShowsChipAndNoPicker() async throws {
        let hosted = try await settled("New task ~tasks:targ|et")
        defer { hosted.close() }
        let model = hosted.model
        XCTAssertFalse(model.pickerVisible)
        XCTAssertTrue(model.pickerChipVisible)

        hosted.type("x")
        await waitUntil { model.analysisBaselineForTesting == "New task ~tasks:targxet" }
        XCTAssertEqual(hosted.shown, "New task ~tasks:targx|et")
        XCTAssertEqual(completionCursors(hosted), ["21"], hosted.record)
        XCTAssertEqual(model.latestCompletionContextForTesting, "relation_to")
        XCTAssertEqual(model.latestCompletionResponseForTesting?.cursor, 21)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertTrue(model.pickerChipVisible)
        XCTAssertEqual(model.pickerChip?.source, .linksTo)
    }

    func testPastingFinishedOpenLinkShowsChipAndNoPicker() async throws {
        let hosted = try await settled("New task |")
        defer { hosted.close() }
        let model = hosted.model

        hosted.textView.insertText(
            "~tasks:target",
            replacementRange: hosted.textView.selectedRange()
        )
        hosted.sync()
        await waitUntil { model.analysisBaselineForTesting == "New task ~tasks:target" }
        XCTAssertEqual(hosted.shown, "New task ~tasks:target|")
        XCTAssertEqual(completionCursors(hosted), ["22"], hosted.record)
        XCTAssertEqual(model.latestCompletionContextForTesting, "relation_to")
        XCTAssertEqual(model.latestCompletionResponseForTesting?.cursor, 22)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertTrue(model.pickerChipVisible)
        XCTAssertEqual(model.pickerChip?.source, .linksTo)
    }

    func testCaretMoveBeforeSigilClearsChip() async throws {
        let hosted = try await settled("New task ~tasks:target|")
        defer { hosted.close() }
        let model = hosted.model
        XCTAssertFalse(model.pickerVisible)
        XCTAssertTrue(model.pickerChipVisible)

        hosted.moveCaret(to: 9)
        await waitUntil {
            !model.pickerChipVisible && model.latestCompletionResponseForTesting?.cursor == 9
        }
        XCTAssertEqual(hosted.shown, "New task |~tasks:target")
        XCTAssertTrue(completionCursors(hosted).contains("9"), hosted.record)
        XCTAssertEqual(model.latestCompletionContextForTesting, "relation_to")
        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)
    }

    // MARK: - Edits that still open the picker

    func testTypedTildeOpensLinksToPicker() async throws {
        let hosted = try await settled("New task |")
        defer { hosted.close() }
        let model = hosted.model

        hosted.type("~")
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(hosted.shown, "New task ~|")
        XCTAssertEqual(model.picker?.source, .linksTo)
        XCTAssertEqual(model.picker?.filterText, "")
    }

    func testSecondTildeWithNoPickerOpenOpensLinkedFromPicker() async throws {
        let hosted = try await settled("New task ~tasks:target|")
        defer { hosted.close() }
        let model = hosted.model

        // Deleting back to a bare `~` settles without opening the picker.
        hosted.textView.setSelectedRange(NSRange(location: 10, length: 12))
        hosted.textView.deleteBackward(nil)
        hosted.sync()
        await waitUntil { model.analysisBaselineForTesting == "New task ~" }
        XCTAssertEqual(hosted.shown, "New task ~|")
        XCTAssertFalse(model.pickerVisible)
        XCTAssertTrue(model.pickerChipVisible)

        hosted.type("~")
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(hosted.shown, "New task ~~|")
        XCTAssertEqual(model.picker?.source, .linkedFrom)
        XCTAssertEqual(model.picker?.filterText, "")
    }

    func testTildeBurstOpensPickerWithTypedTextInFilter() async throws {
        let hosted = try await settled("New task |")
        defer { hosted.close() }
        let model = hosted.model

        hosted.type("~ta", mirroringEachKey: false)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(hosted.shown, "New task ~ta|")
        XCTAssertEqual(model.picker?.source, .linksTo)
        XCTAssertEqual(model.picker?.filterText, "ta")
    }

    // MARK: - Helpers

    /// A hosted editor whose first analysis has landed, so the next key is the
    /// only edit since.
    private func settled(_ marked: String) async throws -> HostedCaptureEditor {
        let record = FileManager.default.temporaryDirectory
            .appendingPathComponent("relation-auto-open-\(UUID().uuidString)")
        records.append(record)
        let hosted = try HostedCaptureEditor(marked, recordURL: record, environment: [:])
        hosted.sync()
        await waitUntil { hosted.model.analysisBaselineForTesting == hosted.text }
        return hosted
    }

    /// The cursors asked about the draft on screen.
    private func completionCursors(_ hosted: HostedCaptureEditor) -> [String] {
        hosted.record.components(separatedBy: "argv=").compactMap { call in
            guard call.hasPrefix("capture-complete "),
                call.contains(" -- \(hosted.text)\nHOME="),
                let cursor = call.range(of: "--cursor ")
            else { return nil }
            return String(call[cursor.upperBound...].prefix { $0 != " " })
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
}
