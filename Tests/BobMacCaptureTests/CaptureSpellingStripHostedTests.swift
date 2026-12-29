import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// The Command-semicolon strip over the live draft editor, driven through real
/// key routing.
@MainActor
final class CaptureSpellingStripHostedTests: CaptureSpellingHostedTestCase {
    private typealias Keys = CaptureSpellingStripRouterTests

    private let returnKey = Keys.key("\r", 36)
    private let zero = Keys.key("0", 29)
    private let escape = Keys.key("\u{1B}", 53)

    private func digit(_ number: Int, isARepeat: Bool = false) -> NSEvent {
        Keys.key("\(number)", [18, 19, 20][number - 1], isARepeat: isARepeat)
    }

    /// Whether the panel kept `event` from the text view.
    @discardableResult
    private func press(_ event: NSEvent, in live: LiveCapturePanel) -> Bool {
        live.controller.routeKeyDown(event) == nil
    }

    /// The sample draft in a live panel, with its caret at the end.
    private func withSample(
        _ body: (CapturePanelModel, LiveCapturePanel, CaptureParseResponse) async throws -> Void
    ) async throws {
        checker.typos["abuot"] = ["about", "abbot", "abut", "abide"]
        let model = try await quietModel()
        let live = try LiveCapturePanel(model)
        defer {
            model.closeRetainingDraft()
            live.close()
        }
        let sample = try parse("sample")
        try await type(sample.input, into: live, model)
        try await draw(sample, typos: dot("teh"), dot("abuot"), in: live, model)
        try await body(model, live, sample)
    }

    /// Presses Command-semicolon and answers for Bob until the strip is up.
    private func open(
        _ parse: CaptureParseResponse, in live: LiveCapturePanel, _ model: CapturePanelModel,
        line: UInt = #line
    ) async throws -> CaptureSpellingStrip {
        XCTAssertTrue(press(Keys.chord, in: live), line: line)
        try await waitUntil("the strip", line: line) {
            if model.spellingStrip != nil { return true }
            model.applyParseForTests(parse, draft: parse.input)
            return false
        }
        return try XCTUnwrap(model.spellingStrip, line: line)
    }

    /// The washed text in the live text view.
    private func washed(_ live: LiveCapturePanel) -> [String] {
        guard let storage = live.editor.textStorage else { return [] }
        var found: [String] = []
        storage.enumerateAttribute(
            .backgroundColor, in: NSRange(location: 0, length: storage.length)
        ) { value, range, _ in
            guard value != nil else { return }
            found.append((storage.string as NSString).substring(with: range))
        }
        return found
    }

    private func waitForWash(
        _ expected: [String], _ parse: CaptureParseResponse, in live: LiveCapturePanel,
        _ model: CapturePanelModel, line: UInt = #line
    ) async throws {
        try await waitUntil("the wash \(expected)", line: line) {
            if self.washed(live) == expected { return true }
            model.applyParseForTests(parse, draft: parse.input)
            return false
        }
    }

    // MARK: - Opening and moving

    func testItOpensAtTheNearestTypoAndStepsThroughTheRest() async throws {
        try await withSample { model, live, sample in
            let strip = try await open(sample, in: live, model)
            XCTAssertEqual(strip.word.text, "abuot")
            XCTAssertEqual(strip.fixes, ["about", "abbot", "abut"])
            XCTAssertEqual(strip.position, "1 of 2")
            XCTAssertEqual(model.spellingStatus, "↩ fix · ⌘; next · esc close")
            XCTAssertEqual(live.editor.string, sample.input)
            try await waitForWash(["abuot"], sample, in: live, model)
            XCTAssertEqual(DrawnUnderline.all(in: live.editor), [dot("teh"), dot("abuot")])

            XCTAssertTrue(press(Keys.key(";", 41, .command, isARepeat: true), in: live))
            XCTAssertEqual(model.spellingStrip?.word.text, "abuot", "a held chord stays put")
            XCTAssertTrue(press(Keys.chord, in: live))
            XCTAssertEqual(model.spellingStrip?.word.text, "teh")
            XCTAssertEqual(model.spellingStrip?.position, "2 of 2")
            try await waitForWash(["teh"], sample, in: live, model)
            XCTAssertTrue(press(Keys.chord, in: live))
            XCTAssertEqual(model.spellingStrip?.word.text, "abuot")
            // Suggestions are slow, so only the shown word asks for them.
            XCTAssertEqual(checker.suggested, ["abuot", "teh", "abuot"])
        }
    }

    func testTheStripAddsOneRowUnderTheDraft() async throws {
        try await withSample { model, live, sample in
            let window = try XCTUnwrap(live.editor.window)
            _ = try await open(sample, in: live, model)
            try await Task.sleep(nanoseconds: 300_000_000)
            let editor = live.editor.frame.size
            let opened = window.frame.height
            press(escape, in: live)
            let row = CaptureSpellingStripView.height + CapturePanelLayout.sectionSpacing
            try await waitUntil("the row to go") {
                abs(opened - window.frame.height - row) < 1.5
            }
            XCTAssertEqual(live.editor.frame.size, editor, "the draft keeps its size")
        }
    }

    func testTheWordAtTheCaretCountsWithoutADot() async throws {
        try await withSample { model, live, sample in
            live.editor.setSelectedRange(NSRange(location: 18, length: 0))
            try await waitUntil("the caret") { model.collapsedSelectionUTF8Offset() == 18 }
            try await draw(sample, typos: dot("teh"), in: live, model)
            let strip = try await open(sample, in: live, model)
            XCTAssertEqual(strip.word.text, "abuot")
            XCTAssertTrue(press(returnKey, in: live))
            XCTAssertEqual(
                live.editor.string, sample.input.replacingOccurrences(of: "abuot", with: "about"))
            XCTAssertEqual(
                live.editor.selectedRange(), NSRange(location: 21, length: 0),
                "a caret inside the word goes to its end")
        }
    }

    func testItWorksOnDemandWithTheMarksOff() async throws {
        try await withSample { model, live, sample in
            model.spellingEnabled = false
            XCTAssertNil(model.idleStatusMessage)
            let strip = try await open(sample, in: live, model)
            XCTAssertEqual(strip.position, "1 of 2")
            try await waitForWash(["abuot"], sample, in: live, model)
            XCTAssertEqual(marked(model), [])
            XCTAssertTrue(press(returnKey, in: live))
            XCTAssertTrue(live.editor.string.contains("about"))
        }
    }

    // MARK: - Fixes

    func testReturnFixesOnceAndOneUndoBringsTextAndCaretBack() async throws {
        try await withSample { model, live, sample in
            live.editor.setSelectedRange(NSRange(location: 31, length: 0))
            try await waitUntil("the caret") { model.collapsedSelectionUTF8Offset() == 31 }
            _ = try await open(sample, in: live, model)
            press(Keys.key("\u{F702}", 123, [.numericPad, .function]), in: live)
            XCTAssertEqual(model.spellingStrip?.fix(), "abut")
            XCTAssertTrue(press(returnKey, in: live))
            let fixed = sample.input.replacingOccurrences(of: "abuot", with: "abut")
            XCTAssertEqual(live.editor.string, fixed)
            XCTAssertEqual(model.plainDraft, fixed)
            XCTAssertEqual(live.editor.selectedRange(), NSRange(location: 30, length: 0))
            XCTAssertNil(model.spellingStrip, "it never goes to the next typo by itself")

            for _ in 0..<5 {
                XCTAssertTrue(press(Keys.key("\r", 36, isARepeat: true), in: live))
            }
            XCTAssertFalse(model.isSubmitting)
            XCTAssertEqual(live.editor.string, fixed, "a held Return only fixes")
            XCTAssertTrue(live.editor.window?.isVisible == true)

            try await Task.sleep(nanoseconds: 50_000_000)
            live.editor.undoManager?.undo()
            XCTAssertEqual(live.editor.string, sample.input)
            XCTAssertEqual(live.editor.selectedRange(), NSRange(location: 31, length: 0))
            try await waitUntil("the undone draft") { model.plainDraft == sample.input }
        }
    }

    func testTabAndTheNumbersFixTooAndNeverTypeThemselves() async throws {
        for (event, fix) in [
            (Keys.key("\t", 48), "about"), (digit(1), "about"), (digit(2), "abbot"),
            (digit(3), "abut"),
        ] {
            try await withSample { model, live, sample in
                _ = try await open(sample, in: live, model)
                XCTAssertTrue(press(event, in: live))
                let fixed = sample.input.replacingOccurrences(of: "abuot", with: fix)
                XCTAssertEqual(live.editor.string, fixed)
                XCTAssertNil(model.spellingStrip)
                let held = Keys.key(event.characters!, event.keyCode, isARepeat: true)
                XCTAssertTrue(press(held, in: live), "a held key does nothing more")
                XCTAssertEqual(live.editor.string, fixed)
            }
        }
    }

    func testAFreshPressAfterAFixTypesAgain() async throws {
        try await withSample { model, live, sample in
            _ = try await open(sample, in: live, model)
            XCTAssertTrue(press(digit(2), in: live))
            XCTAssertTrue(press(digit(2, isARepeat: true), in: live))
            XCTAssertFalse(press(digit(2), in: live))
        }
    }

    func testANumberWithoutAFixDoesNothing() async throws {
        try await withSample { model, live, sample in
            _ = try await open(sample, in: live, model)
            press(Keys.chord, in: live)
            XCTAssertEqual(model.spellingStrip?.fixes, ["the"])
            XCTAssertTrue(press(digit(2), in: live))
            XCTAssertEqual(model.spellingStrip?.word.text, "teh")
            XCTAssertEqual(live.editor.string, sample.input)
        }
    }

    func testControlNAndPMoveTheSelection() async throws {
        try await withSample { model, live, sample in
            _ = try await open(sample, in: live, model)
            XCTAssertTrue(press(Keys.key("\u{E}", 45, .control), in: live))
            XCTAssertEqual(model.spellingStrip?.fix(), "abbot")
            XCTAssertTrue(press(Keys.key("\u{E}", 45, .control, isARepeat: true), in: live))
            XCTAssertEqual(model.spellingStrip?.fix(), "abut")
            XCTAssertTrue(press(Keys.key("\u{10}", 35, .control), in: live))
            XCTAssertEqual(model.spellingStrip?.fix(), "abbot")
            XCTAssertTrue(press(Keys.key("\u{F703}", 124, [.numericPad, .function]), in: live))
            XCTAssertEqual(model.spellingStrip?.fix(), "abut")
        }
    }

    func testAChangedDraftIsLeftAlone() async throws {
        try await withSample { model, live, sample in
            _ = try await open(sample, in: live, model)
            // The text view is ahead of the model, as it is right after a key.
            let other = "Now " + sample.input
            model.readSaseEditor = {
                .init(
                    text: other, selection: NSRange(location: 0, length: 0), hasMarkedText: false)
            }
            XCTAssertTrue(press(returnKey, in: live))
            XCTAssertEqual(live.editor.string, sample.input)
            XCTAssertEqual(model.plainDraft, sample.input)
            XCTAssertNil(model.spellingStrip)
        }
    }

    func testWithoutSuggestionsReturnOnlyCloses() async throws {
        try await withSample { model, live, sample in
            checker.typos["abuot"] = []
            let strip = try await open(sample, in: live, model)
            XCTAssertEqual(strip.fixes, [])
            XCTAssertEqual(model.spellingStatus, "⌘; next · esc close")
            XCTAssertTrue(press(returnKey, in: live))
            XCTAssertNil(model.spellingStrip)
            XCTAssertEqual(live.editor.string, sample.input)
            XCTAssertTrue(press(Keys.key("\r", 36, isARepeat: true), in: live))
            XCTAssertFalse(model.isSubmitting)
        }
    }

    // MARK: - Learning

    func testZeroLearnsAWordAndZeroAgainTakesItBack() async throws {
        try await withSample { model, live, sample in
            _ = try await open(sample, in: live, model)
            XCTAssertTrue(press(zero, in: live))
            XCTAssertEqual(model.spellingStrip?.isLearned, true)
            XCTAssertNil(checker.typos["abuot"])
            XCTAssertNil(model.spellingStatus)
            XCTAssertTrue(press(Keys.key("0", 29, isARepeat: true), in: live))
            XCTAssertEqual(model.spellingStrip?.isLearned, true, "a held 0 learns once")
            try await draw(sample, typos: dot("teh"), in: live, model)
            try await waitForWash([], sample, in: live, model)

            XCTAssertTrue(press(zero, in: live))
            XCTAssertNotNil(checker.typos["abuot"])
            XCTAssertEqual(model.spellingStrip?.isLearned, false)
            XCTAssertEqual(model.spellingStrip?.fixes, ["about", "abbot", "abut"])
            try await draw(sample, typos: dot("teh"), dot("abuot"), in: live, model)
            try await waitForWash(["abuot"], sample, in: live, model)
            XCTAssertEqual(live.editor.string, sample.input)
        }
    }

    func testNextAfterLearningGoesOnUntilNothingIsLeft() async throws {
        try await withSample { model, live, sample in
            _ = try await open(sample, in: live, model)
            press(zero, in: live)
            press(Keys.chord, in: live)
            XCTAssertEqual(model.spellingStrip?.word.text, "teh")
            XCTAssertEqual(model.spellingStrip?.position, "1 of 1")
            press(zero, in: live)
            press(Keys.chord, in: live)
            XCTAssertNil(model.spellingStrip)
            XCTAssertEqual(model.spellingStatus, "No typos found")
        }
    }

    func testAnyOtherKeyClosesALearnedRowAndActsAsNormal() async throws {
        try await withSample { model, live, sample in
            _ = try await open(sample, in: live, model)
            press(zero, in: live)
            XCTAssertFalse(press(digit(1), in: live))
            XCTAssertNil(model.spellingStrip)
            XCTAssertNil(checker.typos["abuot"], "the word stays learned")
        }
    }

    // MARK: - Closing

    func testEscapeAndControlBracketCloseOnlyTheStrip() async throws {
        for (event, held) in [
            (escape, Keys.key("\u{1B}", 53, isARepeat: true)),
            (
                Keys.key("\u{1B}", 33, .control),
                Keys.key("\u{1B}", 33, .control, isARepeat: true)
            ),
        ] {
            try await withSample { model, live, sample in
                _ = try await open(sample, in: live, model)
                XCTAssertTrue(press(event, in: live))
                XCTAssertNil(model.spellingStrip)
                XCTAssertTrue(press(held, in: live))
                XCTAssertTrue(model.panelVisible, "a held key must not close the panel")
                XCTAssertEqual(live.editor.string, sample.input)
                try await waitForWash([], sample, in: live, model)
            }
        }
    }

    func testAnyOtherKeyClosesTheStripAndActsAsNormal() async throws {
        try await withSample { model, live, sample in
            for event in [
                Keys.key("q", 12), Keys.key("4", 21), Keys.key("z", 6, .command),
                Keys.key("\u{F701}", 125, [.numericPad, .function]),
            ] {
                _ = try await open(sample, in: live, model)
                XCTAssertFalse(press(event, in: live), "\(event)")
                XCTAssertNil(model.spellingStrip)
            }
        }
    }

    func testTypingCapturingHidingAndDiscardingCloseIt() async throws {
        let endings: [(String, (CapturePanelModel, LiveCapturePanel) -> Void)] = [
            ("typing", { $1.editor.insertText("x", replacementRange: NSRange()) }),
            ("capturing", { model, _ in model.submit(openAfterCapture: false) }),
            ("hiding", { model, _ in model.closeRetainingDraft() }),
            ("discarding", { model, _ in model.discardDraft() }),
        ]
        for (name, end) in endings {
            try await withSample { model, live, sample in
                _ = try await open(sample, in: live, model)
                end(model, live)
                try await waitUntil(name) { model.spellingStrip == nil }
            }
        }
    }

    // MARK: - Waiting and answers

    func testItWaitsForBobAndAnyOtherKeyStopsTheWait() async throws {
        let model = try await quietModel()
        let live = try LiveCapturePanel(model)
        defer {
            model.closeRetainingDraft()
            live.close()
        }
        let sample = try parse("sample")
        try await type(sample.input, into: live, model)
        XCTAssertTrue(press(Keys.chord, in: live))
        XCTAssertTrue(model.awaitsSpellingStrip)
        XCTAssertNil(model.spellingStatus)
        XCTAssertFalse(press(Keys.key("\u{F701}", 125, [.numericPad, .function]), in: live))
        XCTAssertFalse(model.awaitsSpellingStrip)
        model.applyParseForTests(sample, draft: sample.input)
        try await waitUntil("the checks") { self.checker.checked.contains("abuot") }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertNil(model.spellingStrip)

        let strip = try await open(sample, in: live, model)
        XCTAssertEqual(strip.position, "1 of 2")
        XCTAssertFalse(model.awaitsSpellingStrip)
    }

    func testItSaysSoWhenNothingIsWrongUntilTheNextKey() async throws {
        checker.typos = [:]
        let model = try await quietModel()
        let live = try LiveCapturePanel(model)
        defer {
            model.closeRetainingDraft()
            live.close()
        }
        XCTAssertTrue(press(Keys.chord, in: live))
        XCTAssertEqual(model.spellingStatus, "No typos found", "an empty draft")
        press(Keys.key("\u{F701}", 125, [.numericPad, .function]), in: live)
        XCTAssertNil(model.spellingStatus)

        let sample = try parse("sample")
        try await type(sample.input, into: live, model)
        XCTAssertTrue(press(Keys.chord, in: live))
        try await waitUntil("the answer") {
            if model.spellingStatus != nil { return true }
            model.applyParseForTests(sample, draft: sample.input)
            return false
        }
        XCTAssertEqual(model.spellingStatus, "No typos found")
        XCTAssertNil(model.spellingStrip)
    }

    func testAnOlderBobIsNotReadyRatherThanFreeOfTypos() async throws {
        let withoutList = try await quietModel(environment: ["FAKE_BOB_LEXICON_UNSUPPORTED": "1"])
        let withoutWords = try await quietModel()
        let old = try parse("sample") { $0["spelling"] = nil }
        for (model, reading) in [(withoutList, try parse("sample")), (withoutWords, old)] {
            model.plainDraft = reading.input
            model.applyParseForTests(reading, draft: reading.input)
            model.openSpellingStrip()
            XCTAssertEqual(model.spellingStatus, "Spelling is not ready yet")
            XCTAssertNil(model.spellingStrip)
        }
    }

    func testACompositionKeepsCommandSemicolon() async throws {
        try await withSample { model, live, sample in
            let end = (sample.input as NSString).length
            live.editor.setMarkedText(
                "é", selectedRange: NSRange(location: 1, length: 0),
                replacementRange: NSRange(location: end, length: 0))
            try await waitUntil("the composition") { live.editor.hasMarkedText() }
            XCTAssertFalse(press(Keys.chord, in: live))
            XCTAssertNil(model.spellingStrip)
            XCTAssertFalse(model.awaitsSpellingStrip)
            XCTAssertTrue(live.editor.hasMarkedText())
        }
    }
}
