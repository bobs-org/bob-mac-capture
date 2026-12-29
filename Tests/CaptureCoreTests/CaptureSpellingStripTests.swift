import Foundation
import XCTest

@testable import CaptureCore

final class CaptureSpellingStripTests: XCTestCase {
    private let draft = "Ask teh dentist abuot teh crown wich"
    private let fixes = [
        "teh": ["the"], "abuot": ["about", "abbot", "abut", "abide"], "wich": [],
    ]

    private func typos(_ words: [String]) -> [CaptureSpellingWord] {
        var from = draft.startIndex
        return words.map { word in
            let range = draft.range(of: word, range: from..<draft.endIndex)!
            from = range.upperBound
            let start = draft.utf8.distance(from: draft.startIndex, to: range.lowerBound)
            return CaptureSpellingWord(
                text: word, bytes: start..<(start + word.utf8.count), range: range)
        }
    }

    private func strip(
        _ words: [String] = ["teh", "abuot", "teh", "wich"], caret: Int = 31
    ) throws -> CaptureSpellingStrip {
        try XCTUnwrap(
            CaptureSpellingStrip(
                draft: draft, typos: typos(words), caretUTF8: caret, suggestions: suggest))
    }

    private func suggest(_ word: String) -> [String] { fixes[word] ?? [] }

    /// Every word the strip visits from `caret`, once around.
    private func visited(from caret: Int) throws -> [Int] {
        var strip = try strip(caret: caret)
        return strip.typos.map { _ in
            defer { XCTAssertTrue(strip.goToNextTypo(suggestions: suggest)) }
            return strip.word.bytes.lowerBound
        }
    }

    func testItLooksBackFromTheCaretFirst() throws {
        XCTAssertEqual(try visited(from: 31), [22, 16, 4, 32])
        XCTAssertEqual(try visited(from: 36), [32, 22, 16, 4])
        XCTAssertEqual(try visited(from: 0), [4, 16, 22, 32])
        // The word at the caret counts, from its first letter to past its last.
        XCTAssertEqual(try visited(from: 16), [16, 4, 22, 32])
        XCTAssertEqual(try visited(from: 21), [16, 4, 22, 32])
    }

    func testNextWrapsAndCounts() throws {
        var strip = try strip(["teh", "abuot"])
        XCTAssertEqual(strip.word.text, "abuot")
        XCTAssertEqual(strip.position, "1 of 2")
        strip.moveSelection(by: 1)
        XCTAssertTrue(strip.goToNextTypo(suggestions: suggest))
        XCTAssertEqual(strip.word.text, "teh")
        XCTAssertEqual(strip.position, "2 of 2")
        XCTAssertEqual(strip.fix(), "the")
        XCTAssertTrue(strip.goToNextTypo(suggestions: suggest))
        XCTAssertEqual(strip.position, "1 of 2")
        XCTAssertEqual(strip.fix(), "about", "each word starts at its first fix")
    }

    func testWithoutTyposThereIsNoStrip() {
        XCTAssertNil(
            CaptureSpellingStrip(draft: draft, typos: [], caretUTF8: 0, suggestions: suggest))
    }

    func testAtMostThreeFixesAndNeverTheTypoItself() throws {
        XCTAssertEqual(try strip(["abuot"]).fixes, ["about", "abbot", "abut"])
        let odd = CaptureSpellingStrip(
            draft: draft, typos: typos(["teh"]), caretUTF8: 9,
            suggestions: { _ in ["teh", "", "the", "the", "ten"] })
        XCTAssertEqual(odd?.fixes, ["the", "ten"])
        XCTAssertEqual(
            CaptureSpellingStrip.fixes(
                for: "abuot", from: ["", "abuot", "about", "about", "abbot", "abut", "abide"]),
            ["about", "abbot", "abut"])
    }

    func testTheSelectionWrapsAndNumbersPickAFix() throws {
        var strip = try strip(["abuot"])
        XCTAssertEqual(strip.fix(1), "about")
        XCTAssertEqual(strip.fix(3), "abut")
        XCTAssertNil(strip.fix(4))
        strip.moveSelection(by: -1)
        XCTAssertEqual(strip.fix(), "abut")
        XCTAssertEqual(strip.spokenSelection, "abut, 3 of 3")
        strip.moveSelection(by: 1)
        XCTAssertEqual(strip.fix(), "about")
    }

    func testANarrowRowAlwaysShowsTheSelectedFix() throws {
        var strip = try strip(["abuot"])
        XCTAssertEqual(strip.shownFixes(limit: 3).map(\.key), ["↩", "2", "3"])
        XCTAssertEqual(strip.shownFixes(limit: 2).map(\.text), ["about", "abbot"])
        strip.moveSelection(by: 2)
        XCTAssertEqual(strip.shownFixes(limit: 3).map(\.key), ["1", "2", "↩"])
        XCTAssertEqual(strip.shownFixes(limit: 2).map(\.text), ["about", "abut"])
        XCTAssertEqual(strip.shownFixes(limit: 1).map(\.text), ["abut"])
        XCTAssertEqual(strip.shownFixes(limit: 1).map(\.number), [3])
    }

    func testWithoutSuggestionsThereIsNothingToSelect() throws {
        var strip = try strip(["wich"])
        strip.moveSelection(by: 1)
        XCTAssertNil(strip.fix())
        XCTAssertEqual(strip.shownFixes(limit: 3), [])
        XCTAssertEqual(strip.status, "⌘; next · esc close")
        XCTAssertEqual(strip.spoken, "wich, no suggestions, typo 1 of 1")
    }

    func testLearningAWordTakesItsFixesAwayAndUndoBringsThemBack() throws {
        var strip = try strip(["abuot"])
        strip.moveSelection(by: 1)
        strip.toggleLearned()
        XCTAssertNil(strip.fix())
        XCTAssertNil(strip.fix(1))
        XCTAssertNil(strip.washedWord)
        XCTAssertNil(strip.status)
        XCTAssertEqual(strip.spoken, "abuot, learned for every Mac app. 0 to undo")
        strip.toggleLearned()
        XCTAssertEqual(strip.fix(), "abbot")
        XCTAssertEqual(strip.washedWord?.text, "abuot")
    }

    func testNextLeavesALearnedWordOutEverywhere() throws {
        // Visits 22 (teh), 16 (abuot), 4 (teh), 32 (wich).
        var strip = try strip()
        strip.toggleLearned()
        XCTAssertTrue(strip.goToNextTypo(suggestions: suggest))
        XCTAssertFalse(strip.isLearned)
        XCTAssertEqual(strip.word.text, "abuot")
        XCTAssertEqual(strip.position, "1 of 2")
        XCTAssertTrue(strip.goToNextTypo(suggestions: suggest))
        strip.toggleLearned()
        XCTAssertTrue(strip.goToNextTypo(suggestions: suggest))
        XCTAssertEqual(strip.word.text, "abuot")
        strip.toggleLearned()
        XCTAssertFalse(strip.goToNextTypo(suggestions: suggest))
        XCTAssertEqual(strip.word.text, "abuot", "a refused step changes nothing")
    }

    func testTheCaretKeepsItsPlaceInTheText() {
        let word = NSRange(location: 4, length: 5)
        func caret(_ caret: Int, _ length: Int) -> Int {
            CaptureSpellingStrip.caret(caret, afterReplacing: word, length: length)
        }
        XCTAssertEqual(caret(0, 3), 0)
        XCTAssertEqual(caret(4, 3), 4)
        XCTAssertEqual(caret(6, 3), 7, "inside the word goes to its end")
        XCTAssertEqual(caret(9, 3), 7)
        XCTAssertEqual(caret(20, 3), 18)
        XCTAssertEqual(caret(20, 9), 24)
    }

    func testTheStatusLineIsSpokenInWords() throws {
        let strip = try strip(["teh", "abuot"])
        XCTAssertEqual(strip.status, "↩ fix · ⌘; next · esc close")
        XCTAssertEqual(
            strip.spokenStatus,
            "Return to fix, Command-semicolon for the next typo, Escape to close")
        XCTAssertEqual(
            strip.spoken, "abuot, 3 fixes: about, abbot, abut. about selected, typo 1 of 2")
    }
}
