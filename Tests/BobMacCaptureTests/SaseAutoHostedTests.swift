import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// `%o:a` and `%sa` with capacity pacing on, through real key routing and a
/// native text view. `fake-bob` replays replies recorded from a real Bob
/// (`Tests/Fixtures/sase-auto`). In each draft `|` marks the caret.
@MainActor
final class SaseAutoHostedTests: XCTestCase {
    private static let tagged = "Fix it %o:agent\n  %sase:"
    private static let short = "Fix it \n  %sase:"
    private var tagged: String { Self.tagged }
    private var short: String { Self.short }

    nonisolated(unsafe) private var scratch: [URL] = []

    override func tearDownWithError() throws {
        for url in scratch { try? FileManager.default.removeItem(at: url) }
        scratch = []
    }

    // MARK: - Backspace, ⌘Z, and Escape

    func testBackspaceAfterTheTagTakesOneStepAtATime() async throws {
        let hosted = try await expandedTag()
        defer { hosted.close() }
        try await settle()
        XCTAssertNil(hosted.model.completionResponse, "nothing is left to choose")

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.shown, tagged + "|")
        hosted.sync()
        await waitUntil { self.menuIsOpen(hosted, self.tagged) }
        XCTAssertEqual(hosted.model.selectedCompletionIndex, 0, "Return still means the default")
        let menu = try XCTUnwrap(hosted.model.placeMenuPresentation())
        XCTAssertEqual(menu.rows.map(\.label), ["athena", "apollo", "hypnos", "auto"])
        XCTAssertEqual(menu.footer, "⏎ default · ⌫ keep %o:agent")
        try await settle()
        XCTAssertEqual(hosted.shown, tagged + "|", "auto must not come back")

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        hosted.sync()
        XCTAssertEqual(hosted.shown, "Fix it %o:agent|")
        XCTAssertNil(hosted.model.completionResponse)
        try await settle()
        XCTAssertEqual(hosted.shown, "Fix it %o:agent|")
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testBackspaceAfterTheShortcutTakesOneStepAtATime() async throws {
        for (before, after, menu) in [
            ("Fix it %s|", short + "auto |", short + "|"),
            ("Fix it %s|\n- detail", short + "auto |\n- detail", short + "|\n- detail"),
            ("Fix it %s| \n- detail", short + "auto |\n- detail", short + "| \n- detail"),
            ("Fix it\n- %s|", "Fix it\n  %sase:auto |", "Fix it\n  %sase:|"),
        ] {
            let hosted = try makeHosted(before)
            defer { hosted.close() }
            hosted.type("a")
            await waitUntil(before) { hosted.shown == after }
            try await settle()
            XCTAssertNil(hosted.model.completionResponse, before)

            XCTAssertTrue(hosted.controller.perform(.deleteBackward), before)
            XCTAssertEqual(hosted.shown, menu, before)
            hosted.sync()
            await waitUntil(before) {
                hosted.model.completionResponse?.context == "sase_machine"
            }
            XCTAssertEqual(hosted.shown, menu, before)

            XCTAssertTrue(hosted.controller.perform(.deleteBackward), before)
            let literal = before.replacingOccurrences(of: "%s|", with: "%sa|")
            XCTAssertEqual(hosted.shown, literal, before)
            hosted.sync()
            try await settle()
            XCTAssertEqual(hosted.shown, literal, "must not expand again: \(before)")
        }
    }

    func testUndoTakesBackTheSameSteps() async throws {
        for (label, steps) in [
            ("tag", [tagged + "|", "Fix it %o:agent|", "Fix it %o:a|"]),
            ("shortcut", [short + "|", "Fix it %sa|"]),
        ] {
            let hosted =
                label == "tag" ? try await expandedTag() : try await expandedShortcut()
            defer { hosted.close() }
            for (index, step) in steps.enumerated() {
                hosted.textView.undoManager?.undo()
                XCTAssertEqual(hosted.shown, step, "\(label) step \(index)")
                hosted.sync()
                if index == 0 {
                    await waitUntil(label) {
                        hosted.model.completionResponse?.context == "sase_machine"
                    }
                }
                try await settle()
                XCTAssertEqual(hosted.shown, step, "\(label) stays at step \(index)")
            }
        }
    }

    func testBackspaceStillWorksAfterOneUndo() async throws {
        let tag = try await expandedTag()
        defer { tag.close() }
        tag.textView.undoManager?.undo()
        tag.sync()
        XCTAssertTrue(tag.controller.perform(.deleteBackward))
        XCTAssertEqual(tag.shown, "Fix it %o:agent|")

        let shortcut = try await expandedShortcut()
        defer { shortcut.close() }
        shortcut.textView.undoManager?.undo()
        shortcut.sync()
        XCTAssertTrue(shortcut.controller.perform(.deleteBackward))
        XCTAssertEqual(shortcut.shown, "Fix it %sa|")
    }

    func testEscapeAfterTheTagRemovesTheWholeLine() async throws {
        let hosted = try await expandedTag()
        defer { hosted.close() }
        XCTAssertTrue(hosted.controller.perform(.escape))
        XCTAssertEqual(hosted.shown, "Fix it %o:agent|")
        XCTAssertEqual(hosted.model.plainDraft, "Fix it %o:agent")
        hosted.sync()
        try await settle()
        XCTAssertEqual(hosted.shown, "Fix it %o:agent|")
        XCTAssertNil(hosted.model.completionResponse)
        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.shown, tagged + "auto |", "one press, so one ⌘Z")
    }

    func testEscapeAfterTheShortcutKeepsTheDraft() async throws {
        let hosted = try await expandedShortcut()
        defer { hosted.close() }
        XCTAssertFalse(hosted.model.removeExpansionLead())
        XCTAssertTrue(hosted.controller.perform(.escape))
        XCTAssertEqual(hosted.model.plainDraft, short + "auto ")
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    // MARK: - Typing on

    func testTypingOnAfterTheTag() async throws {
        for mirroring in [true, false] {
            for (keys, result) in [
                (" ", ""), (" #plan", "#plan"), ("  ", " "), ("#plan", "#plan"),
                ("gent", ""), ("gent #plan", "#plan"), ("gent#plan", "#plan"),
                ("get the logs", "get the logs"), ("gen", "gen"), (" gent", "gent"),
            ] {
                let hosted = try await expandedTag()
                defer { hosted.close() }
                hosted.type(keys, mirroringEachKey: mirroring)
                XCTAssertEqual(
                    hosted.shown, tagged + "auto \(result)|", "\(keys) mirroring=\(mirroring)")
            }
        }
    }

    func testTypingOnAfterTheShortcut() async throws {
        for (keys, result) in [
            (" ", "auto |"), (" #plan", "auto #plan|"), ("#plan", "auto #plan|"),
            ("search", "auto search|"), ("se: #plan", " #plan|"),
        ] {
            let hosted = try await expandedShortcut()
            defer { hosted.close() }
            hosted.type(keys)
            XCTAssertEqual(hosted.shown, short + result, keys)
        }
    }

    func testFinishingTheShortcutByHand() async throws {
        for after in ["", "\n- detail", " \n- detail"] {
            let menu = try makeHosted("Fix it %s|" + after)
            defer { menu.close() }
            menu.type("a")
            await waitUntil(after) { menu.text.contains("%sase:auto ") }
            menu.type("se:")
            XCTAssertEqual(menu.shown, short + "|" + after)
            await waitUntil(after) {
                menu.model.completionResponse?.context == "sase_machine"
            }
            XCTAssertEqual(menu.shown, short + "|" + after, "auto must not come back")

            let clear = try makeHosted("Fix it %s|" + after)
            defer { clear.close() }
            clear.type("a")
            await waitUntil(after) { clear.text.contains("%sase:auto ") }
            clear.type("se!")
            XCTAssertEqual(clear.shown, "Fix it \n  %sase!|" + after)
        }
    }

    func testFinishingTheTagIsOneUndoStepAndBackspaceStillWorks() async throws {
        let hosted = try await expandedTag()
        defer { hosted.close() }
        hosted.type("gen")
        XCTAssertEqual(hosted.shown, tagged + "auto gen|")
        hosted.type("t")
        XCTAssertEqual(hosted.shown, tagged + "auto |")
        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.shown, tagged + "|")
    }

    func testMovingTheCaretEndsIt() async throws {
        let hosted = try await expandedTag()
        defer { hosted.close() }
        hosted.moveCaret(to: 3)
        hosted.moveCaret(to: hosted.text.utf16.count)
        XCTAssertFalse(hosted.model.takeBackSaseAutoFill())
        XCTAssertFalse(hosted.model.removeExpansionLead())
        XCTAssertEqual(hosted.shown, tagged + "auto |")
    }

    // MARK: - Return

    func testReturnAfterTheTagIsSwallowedThenSaves() async throws {
        let hosted = try await expandedTag()
        defer { hosted.close() }
        hosted.model.setTypeExpansionAppliedAtForTests(ProcessInfo.processInfo.systemUptime)
        XCTAssertNil(hosted.route("\r", keyCode: 36))
        try await settle()
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
        XCTAssertEqual(hosted.shown, tagged + "auto |")

        hosted.model.setTypeExpansionAppliedAtForTests(0)
        await waitUntil { hosted.model.latestParse?.input == hosted.text }
        XCTAssertNil(hosted.route("\r", keyCode: 36))
        await waitUntil { !hosted.writes.isEmpty }
        XCTAssertTrue(hosted.record.contains("-- " + tagged + "auto "), hosted.record)
    }

    func testReturnAfterTheShortcutSaves() async throws {
        let hosted = try await expandedShortcut()
        defer { hosted.close() }
        await waitUntil { hosted.model.latestParse?.input == hosted.text }
        XCTAssertNil(hosted.route("\r", keyCode: 36))
        await waitUntil { !hosted.writes.isEmpty }
        XCTAssertTrue(hosted.record.contains("-- " + short + "auto "), hosted.record)
    }

    func testReturnPressedBeforeBobAnswersTheTagNeverSaves() async throws {
        let hosted = try makeHosted("Fix it %o:|", slowDraft: "Fix it %o:a")
        defer { hosted.close() }
        hosted.type("a")
        XCTAssertNil(hosted.route("\r", keyCode: 36))
        XCTAssertTrue(hosted.model.heldTypeExpansionReturnForTesting)
        await waitUntil { hosted.shown == self.tagged + "auto |" }
        XCTAssertFalse(hosted.model.heldTypeExpansionReturnForTesting)
        try await settle()
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
        XCTAssertEqual(hosted.shown, tagged + "auto |")
    }

    func testReturnPressedBeforeBobAnswersTheShortcutSaves() async throws {
        let hosted = try makeHosted(
            "Fix it %s|", environment: ["FAKE_BOB_REWRITE_DELAY_SECONDS": "0.15"])
        defer { hosted.close() }
        hosted.type("a")
        XCTAssertNil(hosted.route("\r", keyCode: 36))
        XCTAssertEqual(hosted.shown, "Fix it %sa|")
        await waitUntil { !hosted.writes.isEmpty }
        XCTAssertTrue(hosted.record.contains("-- " + short + "auto "), hosted.record)
    }

    // MARK: - No fill

    func testWithoutAUsableFillTheMenuOpensAsBefore() async throws {
        for damage in ["none", "type", "text"] {
            let tag = try makeHosted("Fix it %o:|", mode: damage)
            defer { tag.close() }
            tag.type("a")
            await waitUntil(damage) { self.menuIsOpen(tag, self.tagged) }
            XCTAssertEqual(tag.shown, tagged + "|", damage)
            XCTAssertTrue(tag.controller.perform(.deleteBackward), damage)
            XCTAssertEqual(tag.shown, "Fix it %o:agent|", damage)
            tag.textView.undoManager?.undo()
            XCTAssertEqual(tag.shown, tagged + "|", "no empty undo step: \(damage)")

            let shortcut = try makeHosted("Fix it %s|", mode: damage)
            defer { shortcut.close() }
            shortcut.type("a")
            await waitUntil(damage) { self.menuIsOpen(shortcut, self.short) }
            XCTAssertEqual(shortcut.shown, short + "|", damage)
            shortcut.textView.undoManager?.undo()
            XCTAssertEqual(shortcut.shown, "Fix it %sa|", "no empty undo step: \(damage)")
        }
    }

    // MARK: - Existing tasks

    func testTheTagWaitsForProofThatATaskHasNoRecipe() async throws {
        let hosted = try makeHosted(
            "@work+plain %o:|", slowDraft: "@work+plain %o:agent")
        defer { hosted.close() }
        hosted.type("a")
        await waitUntil { hosted.shown == "@work+plain %o:agent|" }
        // The tag takes its own letters until the line lands.
        hosted.type("gen")
        XCTAssertEqual(hosted.shown, "@work+plain %o:agent|")
        await waitUntil { hosted.shown == "@work+plain %o:agent\n  %sase:auto |" }
        hosted.type("t")
        XCTAssertEqual(hosted.shown, "@work+plain %o:agent\n  %sase:auto |")
        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.shown, "@work+plain %o:agent\n  %sase:|")
    }

    func testTheShortcutFillsOnATaskProvenToHaveNoRecipe() async throws {
        for slowly in [true, false] {
            let hosted = try await reportedTask("plain", state: .absent)
            defer { hosted.close() }
            for key in ["%", "s", "a"] {
                hosted.type(key)
                guard slowly, key != "a" else { continue }
                // `%` and `%s` clear the preview, but not what it proved.
                await waitUntil(key) {
                    hosted.model.latestParse?.input == hosted.text
                        && hosted.model.analysisSettledForTesting
                }
            }
            await waitUntil("slowly=\(slowly)") {
                hosted.shown == "@work+plain \n  %sase:auto |"
            }
        }
    }

    func testTheShortcutNeverMovesAStoredRecipe() async throws {
        let hosted = try await reportedTask("routed", state: .present)
        defer { hosted.close() }
        hosted.type("%sa")
        await waitUntil { self.menuIsOpen(hosted, "@work+routed \n  %sase:") }
        XCTAssertNil(hosted.model.selectedCompletionIndex, "Return cannot move the task")
        try await settle()
        XCTAssertEqual(hosted.shown, "@work+routed \n  %sase:|")
    }

    func testTheShortcutNeverAddsAutoLaterOnAnUnreportedTask() async throws {
        let hosted = try makeHosted("@work+plain %s|")
        defer { hosted.close() }
        hosted.type("a")
        await waitUntil { self.menuIsOpen(hosted, "@work+plain \n  %sase:") }
        XCTAssertNil(hosted.model.selectedCompletionIndex)
        try await settle()
        XCTAssertEqual(hosted.shown, "@work+plain \n  %sase:|")
    }

    // MARK: - Preview and menu

    func testThePreviewNamesTheMachineAndBobsReason() async throws {
        let hosted = try await expandedTag()
        defer { hosted.close() }
        await waitUntil { hosted.model.previewState.heldSuccess?.machinePick != nil }
        let success = try XCTUnwrap(hosted.model.previewState.heldSuccess)
        let line = try XCTUnwrap(hosted.model.saseMachinePreviewLine(for: success, ordinal: 1))
        XCTAssertEqual(line.accessibilityLabel, "runs on apollo, auto · 40% free")
        XCTAssertEqual(line.hue, .orange)
    }

    func testRenderTheMenuAndThePreviewLine() throws {
        let menu = CapturePlaceMenuPresentation(
            response: try fixture("complete-tag-menu"), selectedIndex: 0)
        let capture: CaptureCommandSuccess = try fixture("preview-tag-auto")
        let line = try XCTUnwrap(
            SaseMachinePreviewLine(
                capture: capture, ordinal: 1, parse: try fixture("parse-tag-auto"), hues: [:]))
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            try RenderFixtureWriter.writeHosted(
                CapturePlaceMenuView(presentation: menu, selectedIndex: 0, onSelect: { _ in }),
                name: "sase-auto-menu", size: CGSize(width: 520, height: 180),
                appearance: appearance)
            try RenderFixtureWriter.writeHosted(
                SaseMachinePreviewLineView(line: line).padding(12),
                name: "sase-auto-preview-line", size: CGSize(width: 360, height: 40),
                appearance: appearance)
        }
    }

    // MARK: - Helpers

    private func expandedTag() async throws -> HostedCaptureEditor {
        let hosted = try makeHosted("Fix it %o:|")
        hosted.type("a")
        await waitUntil { hosted.shown == self.tagged + "auto |" }
        return hosted
    }

    private func expandedShortcut() async throws -> HostedCaptureEditor {
        let hosted = try makeHosted("Fix it %s|")
        hosted.type("a")
        await waitUntil { hosted.shown == self.short + "auto |" }
        return hosted
    }

    /// A bare target whose dry run has reported its recipe.
    private func reportedTask(
        _ task: String, state: CaptureSaseBlockRecord.State
    ) async throws -> HostedCaptureEditor {
        let hosted = try makeHosted("@work+\(task) |")
        hosted.sync()
        await waitUntil(task) {
            hosted.model.previewState.heldSuccess?.existingSaseBlock?.state == state
                && hosted.model.analysisSettledForTesting
        }
        return hosted
    }

    private func menuIsOpen(_ hosted: HostedCaptureEditor, _ draft: String) -> Bool {
        hosted.model.plainDraft == draft
            && hosted.model.completionResponse?.context == "sase_machine"
    }

    private func fixture<T: Decodable>(_ name: String) throws -> T {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sase-auto/\(name).json")
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }

    private func makeHosted(
        _ marked: String, mode: String = "1", slowDraft: String? = nil,
        environment extra: [String: String] = [:]
    ) throws -> HostedCaptureEditor {
        var environment = ["FAKE_BOB_SASE_AUTO": mode]
        environment["FAKE_BOB_SASE_AUTO_SLOW_DRAFT"] = slowDraft
        environment.merge(extra) { $1 }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sase-auto-\(UUID().uuidString).record")
        scratch.append(url)
        return try HostedCaptureEditor(marked, recordURL: url, environment: environment)
    }

    /// Lets a late reply land before asserting that nothing changed.
    private func settle() async throws {
        try await Task.sleep(nanoseconds: 300_000_000)
    }

    private func waitUntil(
        _ label: String = "", timeout: TimeInterval = 6, file: StaticString = #filePath,
        line: UInt = #line, _ condition: () -> Bool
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
