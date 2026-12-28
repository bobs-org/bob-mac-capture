import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Red dots and their hint, mostly read from the live text view. The
/// `spelling-*.json` fixtures come from a real bob.
@MainActor
final class CaptureSpellingHostedTests: XCTestCase {
    private static let hint = "2 possible typos · ⌘; to fix"

    private let checker = FakeSpellingChecker(["teh": ["the"], "abuot": ["about"]])

    private func dot(_ word: String) -> DrawnUnderline {
        DrawnUnderline(text: word, pattern: [.single, .patternDot], color: .systemRed)
    }

    private func parse(
        _ name: String, edit: (inout [String: Any]) -> Void = { _ in }
    ) throws -> CaptureParseResponse {
        let url = CaptureSpellingStoreTests.fixtures
            .appendingPathComponent("spelling-\(name)-parse.json")
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        edit(&json)
        return try JSONDecoder().decode(
            CaptureParseResponse.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// The debounce outlasts the test, so only the test's own parses land.
    private func quietModel(environment: [String: String] = [:]) async throws -> CapturePanelModel {
        let client = BobProcessClient(
            executablePath: CaptureSpellingStoreTests.fixtures
                .appendingPathComponent("fake-bob").path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"].merging(environment) { $1 })
        let store = CaptureSpellingStore(checker: checker)
        let model = CapturePanelModel(
            processClient: client, debounceNanoseconds: 60_000_000_000, spellingStore: store)
        store.start()
        if environment.isEmpty { try await waitUntil("the list") { store.vaultWords != nil } }
        return model
    }

    private func waitUntil(
        _ what: String, line: UInt = #line, _ isTrue: () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !isTrue() {
            guard Date() < deadline else {
                XCTFail("timed out: \(what)", line: line)
                throw CancellationError()
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private func type(
        _ draft: String, into live: LiveCapturePanel, _ model: CapturePanelModel
    ) async throws {
        let all = NSRange(location: 0, length: (live.editor.string as NSString).length)
        live.editor.insertText(draft, replacementRange: all)
        try await waitUntil("the draft") { model.plainDraft == draft }
    }

    /// Applies `parse` until its typos are drawn. A caret report that SwiftUI
    /// sends late retires a parse, and here no other one follows.
    private func draw(
        _ parse: CaptureParseResponse, typos: DrawnUnderline..., in live: LiveCapturePanel,
        _ model: CapturePanelModel, line: UInt = #line
    ) async throws {
        try await waitUntil("the dots", line: line) {
            if DrawnUnderline.all(in: live.editor).filter({ $0.color == .systemRed }) == typos {
                return true
            }
            model.applyParseForTests(parse, draft: parse.input)
            return false
        }
    }

    private func marked(_ model: CapturePanelModel) -> [String] {
        CaptureEditorUnderline.misspelling.marked(in: model.attributedDraft)
    }

    // MARK: - Dots

    func testTyposGetRedDotsThatSurviveARepaintAndClearWhenFixed() async throws {
        let model = try await quietModel()
        let live = try LiveCapturePanel(model)
        defer {
            model.closeRetainingDraft()
            live.close()
        }
        let sample = try parse("sample")
        try await type(sample.input, into: live, model)
        try await draw(sample, typos: dot("teh"), dot("abuot"), in: live, model)
        XCTAssertEqual(model.spellingMarkCount, 2)
        XCTAssertEqual(model.idleStatusMessage, Self.hint)
        XCTAssertEqual(live.editor.string, sample.input)

        // Known answers paint with Bob's colors, in one pass.
        let asked = checker.checked.count
        model.applyParseForTests(sample, draft: sample.input)
        XCTAssertEqual(marked(model), ["teh", "abuot"])
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(DrawnUnderline.all(in: live.editor), [dot("teh"), dot("abuot")])
        XCTAssertEqual(checker.checked.count, asked)

        let fixed = try parse("fixed")
        try await type(fixed.input, into: live, model)
        model.applyParseForTests(fixed, draft: fixed.input)
        try await waitUntil("the dots to clear") {
            DrawnUnderline.all(in: live.editor).isEmpty
        }
        XCTAssertNil(model.idleStatusMessage)
        XCTAssertEqual(live.editor.string, fixed.input)
    }

    func testOnlyProseGetsDots() async throws {
        checker.typos.merge(["recieve": [], "seperate": [], "https": []]) { $1 }
        let model = try await quietModel()
        let live = try LiveCapturePanel(model)
        defer {
            model.closeRetainingDraft()
            live.close()
        }
        let syntax = try parse("syntax")
        try await type(syntax.input, into: live, model)
        try await draw(syntax, typos: dot("teh"), in: live, model)
        XCTAssertEqual(marked(model), ["teh"])
        XCTAssertEqual(model.spellingMarkCount, 1)
    }

    func testTheWordAtTheCaretIsLeftAlone() async throws {
        let model = try await quietModel()
        let sample = try parse("sample")
        model.plainDraft = sample.input
        // `teh` is 4..<7 and `abuot` 16..<21.
        for (caret, expected) in [
            (4, ["abuot"]), (7, ["abuot"]), (8, ["teh", "abuot"]), (18, ["teh"]),
        ] {
            model.applyParseForTests(sample, draft: sample.input, cursorUTF8: caret)
            try await waitUntil("the checks") { self.checker.checked.contains("abuot") }
            try await Task.sleep(nanoseconds: 30_000_000)
            model.applyParseForTests(sample, draft: sample.input, cursorUTF8: caret)
            XCTAssertEqual(marked(model), expected, "caret \(caret)")
            XCTAssertEqual(model.spellingMarkCount, expected.count)
        }
        checker.typos["den"] = []
        let typing = CaptureParseResponse(
            ok: true, schemaVersion: 1, grammar: sample.grammar, input: "Ask den", body: "Ask den",
            mode: "task", spelling: CaptureSpelling(words: [0..<3, 4..<7]))
        model.plainDraft = typing.input
        model.applyParseForTests(typing, draft: typing.input, cursorUTF8: 7)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertFalse(checker.checked.contains("den"), "half a word is not worth a check")
    }

    func testAWordThatIsAlreadyUnderlinedKeepsItsLine() async throws {
        let model = try await quietModel()
        let sample = try parse("sample") {
            $0["spans"] = [["start": 16, "end": 21, "kind": "ref_url"]]
        }
        model.plainDraft = sample.input
        model.applyParseForTests(sample, draft: sample.input)
        try await waitUntil("the dots") { model.spellingMarkCount == 1 }
        XCTAssertEqual(marked(model), ["teh"])
        XCTAssertEqual(CaptureEditorUnderline.link.marked(in: model.attributedDraft), ["abuot"])
    }

    func testALateAnswerMarksOnlyTheDraftOnScreen() async throws {
        let model = try await quietModel()
        let sample = try parse("sample")
        model.plainDraft = sample.input
        model.applyParseForTests(sample, draft: sample.input)
        XCTAssertEqual(marked(model), [], "the first answers are not in yet")
        model.plainDraft = "Something else that is quite long"
        try await waitUntil("the checks") { self.checker.checked.contains("abuot") }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(CaptureEditorUnderline.allMarked(in: model.attributedDraft), [])
        XCTAssertEqual(model.spellingMarkCount, 0)
    }

    // MARK: - Compositions and selections

    func testNothingPaintsDuringACompositionOrASelection() async throws {
        let model = try await quietModel()
        let live = try LiveCapturePanel(model)
        defer {
            model.closeRetainingDraft()
            live.close()
        }
        let sample = try parse("sample")
        try await type(sample.input, into: live, model)
        live.editor.setSelectedRange(NSRange(location: 0, length: 3))
        model.applyParseForTests(sample, draft: sample.input)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(DrawnUnderline.all(in: live.editor), [])
        XCTAssertEqual(live.editor.selectedRange(), NSRange(location: 0, length: 3))
        XCTAssertEqual(model.spellingMarkCount, 0)
        XCTAssertTrue(model.hasDeferredHighlighting)

        // A composition over other text, read as Bob would read it.
        let end = (sample.input as NSString).length
        live.editor.setSelectedRange(NSRange(location: end, length: 0))
        live.editor.setMarkedText(
            "é", selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        try await waitUntil("the composition") { live.editor.hasMarkedText() }
        model.applyParseForTests(sample, draft: model.plainDraft)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(live.editor.hasMarkedText(), "the composition goes on")
        XCTAssertFalse(DrawnUnderline.all(in: live.editor).contains(dot("teh")))
        XCTAssertEqual(model.spellingMarkCount, 0)
    }

    // MARK: - Setting, hint, and older bobs

    func testTheSettingTakesDotsAndHintDownAtOnceAndBringsThemBack() async throws {
        let model = try await quietModel()
        let sample = try parse("sample") {
            $0["spans"] = [["start": 0, "end": 3, "kind": "ref_url"]]
        }
        model.plainDraft = sample.input
        model.applyParseForTests(sample, draft: sample.input)
        try await waitUntil("the dots") { model.spellingMarkCount == 2 }
        model.spellingEnabled = false
        XCTAssertEqual(marked(model), [])
        XCTAssertNil(model.idleStatusMessage)
        XCTAssertEqual(
            CaptureEditorUnderline.link.marked(in: model.attributedDraft), ["Ask"],
            "other lines stay")
        model.applyParseForTests(sample, draft: sample.input)
        XCTAssertEqual(marked(model), [])
        model.spellingEnabled = true
        XCTAssertEqual(marked(model), ["teh", "abuot"])
        XCTAssertEqual(model.idleStatusMessage, Self.hint)
    }

    func testTheHintIsSpokenInWordsAndEndsWithTheDraft() async throws {
        let model = try await quietModel()
        let sample = try parse("sample")
        model.plainDraft = sample.input
        model.applyParseForTests(sample, draft: sample.input)
        try await waitUntil("the dots") { model.spellingMarkCount == 2 }
        XCTAssertEqual(
            model.spokenStatus(Self.hint), "2 possible typos, Command-semicolon to fix")
        XCTAssertEqual(model.spokenStatus("Ready"), "Ready")
        model.discardDraft()
        XCTAssertEqual(model.spellingMarkCount, 0)
        XCTAssertNil(model.idleStatusMessage)
    }

    func testAnOlderBobChangesNothing() async throws {
        let withoutWords = try await quietModel()
        let old = try parse("sample") { $0["spelling"] = nil }
        let withoutList = try await quietModel(environment: ["FAKE_BOB_LEXICON_UNSUPPORTED": "1"])
        for (model, reading) in [(withoutWords, old), (withoutList, try parse("sample"))] {
            model.plainDraft = reading.input
            model.applyParseForTests(reading, draft: reading.input)
            try await Task.sleep(nanoseconds: 100_000_000)
            XCTAssertEqual(CaptureEditorUnderline.allMarked(in: model.attributedDraft), [])
            XCTAssertNil(model.idleStatusMessage)
        }
        XCTAssertFalse(checker.checked.contains("teh"))
    }
}
