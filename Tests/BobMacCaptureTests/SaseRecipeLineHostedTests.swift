import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Grammar-66 SASE recipe-line flows in a live editor: both `%sa` edit shapes,
/// exact Backspace and ⌘Z, held keys, `%o:a` lead taken back, preload and
/// Shift-Return, footer `invalid_sase_block` rewrite, and malformed replies.
/// `fake-bob` replays real grammar-66 replies recorded in
/// `Tests/Fixtures/sase-recipe-line`. In each draft `|` marks the caret.
@MainActor
final class SaseRecipeLineHostedTests: XCTestCase {
    private static let head = "Fix @work:demo %o:agent "
    private static let note = "\n- detail"
    private var head: String { Self.head }
    private var note: String { Self.note }

    nonisolated(unsafe) private var scratch: [URL] = []

    override func tearDownWithError() throws {
        for url in scratch { try? FileManager.default.removeItem(at: url) }
        scratch = []
    }

    // MARK: - Both edit shapes, Backspace, and ⌘Z

    func testFirstLineAndChildBulletExpandAndRestoreExactly() async throws {
        let cases: [(config: String, before: String, after: String)] = [
            ("one", head + "%s|" + note, head + "\n  %sase: |" + note),
            ("one", head + "%s| " + note, head + "\n  %sase: |" + note),
            ("two", head + "%s|" + note, head + "\n  %sase:|" + note),
            ("two", head + "%s| " + note, head + "\n  %sase:| " + note),
            ("one", "Fix it\n%s|" + note, "Fix it\n  %sase: |" + note),
            ("one", "Fix it\n- %s|" + note, "Fix it\n  %sase: |" + note),
            ("two", "Fix it\n- %s|" + note, "Fix it\n  %sase:|" + note),
        ]
        for item in cases {
            for undo in [false, true] {
                let label = "\(item.config) \(item.before.debugDescription) undo=\(undo)"
                let hosted = try makeHosted(item.before, config: item.config)
                defer { hosted.close() }
                hosted.type("a")
                await waitUntil(label) { hosted.shown == item.after }

                if undo {
                    hosted.textView.undoManager?.undo()
                    hosted.textView.undoManager?.redo()
                    XCTAssertEqual(hosted.shown, item.after, "redo: \(label)")
                    hosted.textView.undoManager?.undo()
                } else {
                    XCTAssertTrue(hosted.controller.perform(.deleteBackward), label)
                }
                let literal = item.before.replacingOccurrences(of: "%s|", with: "%sa|")
                XCTAssertEqual(hosted.shown, literal, label)
                hosted.sync()
                try await settle()
                XCTAssertEqual(hosted.shown, literal, "must not re-expand: \(label)")
            }
        }
    }

    // MARK: - Held keys behind Bob's reply

    func testHeldKeysReplayOntoTheNewRecipeLine() async throws {
        for (keys, expected) in [
            ("sa#plan", head + "\n  %sase: #plan|" + note),
            ("sase: #plan", head + "\n  %sase: #plan|" + note),
            ("sase!", head + "\n  %sase!|" + note),
        ] {
            let hosted = try makeHosted(
                head + "%|" + note,
                config: "one",
                environment: ["FAKE_BOB_REWRITE_DELAY_SECONDS": "0.15"]
            )
            defer { hosted.close() }
            hosted.type(keys)
            XCTAssertEqual(hosted.shown, head + "%sa|" + note, "keys wait: \(keys)")
            await waitUntil(keys) { hosted.shown == expected }
        }
    }

    // MARK: - `%o:a` recipe-line lead and taking it back

    func testAgentTagLeadOpensMachineMenuOnNewLineAndCanBeTakenBack() async throws {
        // Backspace, Escape, and ⌘Z each remove just the recipe line and leave `%o:agent`.
        for action in ["backspace", "escape", "undo"] {
            let hosted = try makeHosted("Fix it %o:|", config: "two")
            defer { hosted.close() }
            hosted.type("a")
            await waitUntil(action) {
                hosted.shown == "Fix it %o:agent\n  %sase:|"
                    && hosted.model.completionResponse?.context == "sase_machine"
            }

            switch action {
            case "backspace":
                XCTAssertTrue(hosted.controller.perform(.deleteBackward))
                XCTAssertNil(hosted.model.completionResponse, action)
            case "escape":
                XCTAssertTrue(hosted.controller.perform(.escape))
                XCTAssertNil(hosted.model.completionResponse, action)
            default:
                hosted.textView.undoManager?.undo()
            }
            hosted.sync()
            XCTAssertEqual(hosted.text, "Fix it %o:agent", action)
            await waitUntil("dismissed: \(action)") { hosted.model.completionResponse == nil }
            try await settle()
            XCTAssertEqual(hosted.text, "Fix it %o:agent", "must not re-chain: \(action)")
            XCTAssertNil(hosted.model.completionResponse, action)
        }

        // Letter `p` picks apollo on the new line, and `#` triggers `space_sase_recipe`.
        let hosted = try makeHosted("Fix it %o:|", config: "two")
        defer { hosted.close() }
        hosted.type("a")
        await waitUntil("machine menu") {
            hosted.shown == "Fix it %o:agent\n  %sase:|"
                && hosted.model.completionResponse?.context == "sase_machine"
        }
        hosted.type("p")
        await waitUntil("pick apollo") { hosted.text == "Fix it %o:agent\n  %sase:apollo " }

        let sigilHosted = try makeHosted("Fix it %o:|", config: "two")
        defer { sigilHosted.close() }
        sigilHosted.type("a")
        await waitUntil("machine menu for sigil") {
            sigilHosted.shown == "Fix it %o:agent\n  %sase:|"
                && sigilHosted.model.completionResponse?.context == "sase_machine"
        }
        sigilHosted.type("#")
        await waitUntil("space_sase_recipe") { sigilHosted.text == "Fix it %o:agent\n  %sase: #" }
    }

    // MARK: - Grammar-66 preload and Shift-Return

    func testGrammar66PreloadWritesRecipeLineAndShiftReturnPromotesToFence() async throws {
        let hosted = try makeHosted("@work+preview|", config: "two")
        defer { hosted.close() }
        await waitUntil("settled preview") {
            hosted.model.latestParse?.input == "@work+preview"
                && hosted.model.previewState.heldSuccess?.existingSaseBlock?.state == .present
        }
        let edit = try XCTUnwrap(hosted.model.sasePreloadEdit())
        let preloaded = (hosted.text as NSString).replacingCharacters(
            in: edit.replacementRange, with: edit.replacementText)
        XCTAssertEqual(preloaded, "@work+preview\n  %sase:apollo +demo #plan")

        hosted.textView.string = preloaded
        hosted.textView.setSelectedRange(
            NSRange(location: "@work+preview\n  %sase:apollo +demo ".utf16.count, length: 0))
        hosted.sync()
        await waitUntil("filled parse") { hosted.model.latestParse?.input == preloaded }
        let promote = try XCTUnwrap(hosted.model.saseShiftReturnEdit())
        let fenced = (hosted.text as NSString).replacingCharacters(
            in: promote.replacementRange, with: promote.replacementText)
        XCTAssertEqual(fenced, "@work+preview\n```sase @apollo\n+demo \n#plan\n```")
    }

    // MARK: - Footer `invalid_sase_block` diagnostic rewrite

    func testFooterSaseBlockRewriteFixesBulletInOneUndoStepAndEditDismissesIt() async throws {
        let refused = "Fix it\n- %sase: #plan\n- detail"
        let fixed = "Fix it\n  %sase: #plan\n- detail"
        let hosted = try makeHosted(refused + "|", config: "one")
        defer { hosted.close() }
        hosted.sync()
        await waitUntil("saseBlockRewrite offered") {
            hosted.model.saseBlockRewrite != nil && hosted.model.analysisSettledForTesting
        }
        let rewrite = try XCTUnwrap(hosted.model.saseBlockRewrite)
        XCTAssertEqual(rewrite.label, "Make recipe line")
        XCTAssertEqual(rewrite.replacement, "  ")

        // Applying the footer fix repairs the bullet in one undo step.
        XCTAssertTrue(hosted.model.applyDiagnosticRewrite(rewrite))
        XCTAssertEqual(hosted.text, fixed)
        XCTAssertEqual(hosted.model.plainDraft, fixed)
        await waitUntil("fresh clean parse") { hosted.model.latestParse?.input == fixed }
        XCTAssertNil(hosted.model.saseBlockRewrite)

        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.text, refused, "one ⌘Z must restore the bullet")

        // Editing the draft dismisses the fix immediately.
        hosted.sync()
        await waitUntil("rewrite restored after undo") { hosted.model.saseBlockRewrite != nil }
        hosted.type("x")
        XCTAssertNil(hosted.model.saseBlockRewrite)
    }

    // MARK: - Malformed grammar-66 replies leave the draft alone

    func testMalformedRecipeLineRepliesLeaveDraftAlone() async throws {
        for bad in ["two-newlines", "other-text", "wrong-cursor", "removes-task"] {
            let hosted = try makeHosted(
                head + "%s|" + note,
                config: "one",
                environment: ["FAKE_BOB_SASE_RECIPE_BAD_REPLY": bad]
            )
            defer { hosted.close() }
            hosted.type("a")
            await waitUntil(bad) { hosted.calls("capture-rewrite").count == 1 }
            try await settle()
            XCTAssertEqual(hosted.shown, head + "%sa|" + note, bad)
        }
    }

    // MARK: - Helpers

    private func makeHosted(
        _ marked: String,
        config: String,
        environment extra: [String: String] = [:]
    ) throws -> HostedCaptureEditor {
        var environment = ["FAKE_BOB_SASE_RECIPE_LINE": config]
        environment.merge(extra) { $1 }
        return try HostedCaptureEditor(
            marked, recordURL: scratchURL("record"), environment: environment)
    }

    private func scratchURL(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sase-recipe-line-\(UUID().uuidString).\(name)")
        scratch.append(url)
        return url
    }

    private func settle() async throws {
        try await Task.sleep(nanoseconds: 300_000_000)
    }

    private func waitUntil(
        _ label: String = "",
        timeout: TimeInterval = 6,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("Not met before timeout: \(label)", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}
