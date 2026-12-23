import Foundation
import XCTest

@testable import CaptureCore

final class SaseCompletionKeystrokesTests: XCTestCase {
    private typealias Step = SaseCompletionKeystrokes.Step

    /// `|` marks the caret, or both ends of a selection.
    private func parse(_ marked: String) -> (text: String, selection: NSRange) {
        let parts = marked.components(separatedBy: "|")
        let start = parts[0].utf16.count
        return (
            parts.joined(),
            NSRange(location: start, length: parts.count == 3 ? parts[1].utf16.count : 0)
        )
    }

    private func steps(
        _ keys: [(String?, String)], from old: String? = nil, to marked: String
    ) -> [Step] {
        var strokes = SaseCompletionKeystrokes()
        for (typed, before) in keys {
            let state = parse(before)
            strokes.note(typed: typed, text: state.text, selection: state.selection)
        }
        let after = parse(marked)
        return strokes.steps(
            from: old ?? keys.first.map { parse($0.1).text } ?? "", to: after.text,
            caretUTF16: after.selection.length == 0 ? after.selection.location : nil)
    }

    func testOneKeyExplainsExactlyItsOwnEdit() {
        for (typed, before, after) in [
            ("#", "🙂 |", "🙂 #|"), ("p", "a|b", "ap|b"), ("x", "a|bc|d", "ax|d"),
            (" ", "#p|", "#p |"),
        ] {
            XCTAssertEqual(steps([(typed, before)], to: after).map(\.cause), [.typed], after)
        }
        for (before, after) in [
            ("#pa|", "#p|"), ("one two|", "one |"), ("a|b", "a|"), ("a|bc|d", "a|d"), ("🙂|", "|"),
        ] {
            XCTAssertEqual(steps([(nil, before)], to: after).map(\.cause), [.deleted], before)
        }
    }

    func testFastKeysInOneChangeKeepTheirOrder() {
        XCTAssertEqual(
            steps([("#", "|"), ("p", "#|")], to: "#p|"),
            [
                Step(text: "#", caretUTF16: 1, cause: .typed),
                Step(text: "#p", caretUTF16: 2, cause: .typed),
            ])
        XCTAssertEqual(
            steps([("#", "|"), ("p", "#|"), (nil, "#p|")], to: "#|").map(\.cause),
            [.typed, .typed, .deleted])
        XCTAssertEqual(
            steps([(nil, "|"), ("#", "|")], to: "#|").map(\.cause), [.typed],
            "an ignored key changes nothing")
    }

    func testAnyOtherChangeIsNotTyping() {
        for (keys, after) in [
            ([], "#p|"), ([("p", "#|")], "#paint|"), ([("p", "#|")], "|#p"),
            ([("\"", "|")], "“|"), ([(nil, "one two|")], "two|"), ([(nil, "ab|c|")], "b|c"),
            ([("p", "#|"), ("a", "#p|")], "#pb|"),
        ] as [([(String?, String)], String)] {
            XCTAssertEqual(steps(keys, to: after).map(\.cause), [.other], after)
        }
        XCTAssertEqual(
            steps([("p", "#|")], from: "elsewhere", to: "#p|").map(\.cause), [.other],
            "a draft the session never saw")
    }

    func testKeysAreSpentOnce() {
        var strokes = SaseCompletionKeystrokes()
        strokes.note(typed: "#", text: "", selection: NSRange(location: 0, length: 0))
        XCTAssertEqual(strokes.steps(from: "", to: "#", caretUTF16: 1).map(\.cause), [.typed])
        XCTAssertEqual(strokes.steps(from: "", to: "#", caretUTF16: 1).map(\.cause), [.other])
    }
}
