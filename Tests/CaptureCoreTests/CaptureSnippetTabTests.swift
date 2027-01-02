import Foundation
import XCTest

@testable import CaptureCore

/// The Tab and Shift-Tab rules of the capture panel: a snippet's fields are
/// walked only from inside that snippet. Nil means the key may indent instead.
final class CaptureSnippetTabTests: XCTestCase {
    /// A draft, its live snippet, and its selection, edited the way AppKit does.
    private struct Editor {
        var text: String
        var selection: NSRange
        var session = CaptureSnippetSession.empty()

        init(_ marked: String) {
            let caret = (marked as NSString).range(of: "‸").location
            text = marked.replacingOccurrences(of: "‸", with: "")
            selection = NSRange(location: caret, length: 0)
        }

        var marked: String {
            let text = NSMutableString(string: self.text)
            if selection.length > 0 { text.insert("›", at: NSMaxRange(selection)) }
            text.insert(selection.length > 0 ? "‹" : "‸", at: selection.location)
            return text as String
        }

        mutating func expand(_ trigger: String, _ template: String) {
            let plan = SnipstopExpansionPlanner.planRich(template: template, encoding: .utf16)
            let length = trigger.utf16.count
            let start = selection.location - length
            let range = NSRange(location: start, length: length)
            text = (text as NSString).replacingCharacters(in: range, with: plan.text)
            session.noteEdit(replacing: range, with: plan.text)
            session.expandRich(
                rangeStart: start, rangeEnd: start + plan.text.utf16.count, stops: plan.stops)
            let first = plan.stops.first
            selection = NSRange(
                location: start + (first?.location ?? plan.exit), length: first?.length ?? 0)
        }

        mutating func type(_ insertion: String) {
            let old = text
            text = (text as NSString).replacingCharacters(in: selection, with: insertion)
            selection = NSRange(
                location: selection.location + insertion.utf16.count, length: 0)
            session.reconcile(oldText: old, newText: text, caret: selection.location)
        }

        mutating func place(before needle: String) {
            selection = NSRange(
                location: (text as NSString).range(of: needle).location, length: 0)
        }

        mutating func endOfLine() {
            let text = text as NSString
            let rest = NSRange(
                location: selection.location, length: text.length - selection.location)
            let newline = text.range(of: "\n", range: rest)
            selection = NSRange(
                location: newline.location == NSNotFound ? text.length : newline.location,
                length: 0)
        }

        /// True when the key moved to a stop.
        mutating func tab() -> Bool { move(session.tab(selection: selection)) }
        mutating func shiftTab() -> Bool { move(session.shiftTab(selection: selection)) }

        private mutating func move(_ target: NSRange?) -> Bool {
            guard let target else { return false }
            selection = target
            return true
        }
    }

    private let cmd = "the `$1` command"
    private let fex = "for example, $1"
    private let rctx = "Review $1 for context and inspiration$2."

    // MARK: The reported keystrokes

    func testANewRowAfterASnippetIndents() {
        for next in ["", "\n- next"] {
            var editor = Editor("parent\n- cmd‸\(next)")
            editor.expand("cmd", cmd)
            editor.type("ls")
            editor.endOfLine()
            editor.type("\n- ")
            XCTAssertFalse(editor.tab())
            XCTAssertFalse(editor.session.isActive)
            XCTAssertEqual(editor.marked, "parent\n- the `ls` command\n- ‸\(next)")
        }
    }

    func testANewRowInAFieldThatEndsTheSnippetIndents() {
        for next in ["", "\n- next"] {
            for newline in ["\n- ", "\r\n- "] {
                var editor = Editor("parent\n- fex‸\(next)")
                editor.expand("fex", fex)
                editor.type("x")
                XCTAssertTrue(editor.session.isActive)
                editor.type(newline)
                XCTAssertFalse(editor.session.isActive)
                XCTAssertFalse(editor.tab())
            }
        }
    }

    func testClickingAnotherRowIndentsIt() {
        var editor = Editor("parent\n- rctx‸\n- next")
        editor.expand("rctx", rctx)
        editor.type("x")
        editor.place(before: "next")
        XCTAssertFalse(editor.tab())
        XCTAssertFalse(editor.session.isActive)
        XCTAssertEqual(
            editor.marked, "parent\n- Review x for context and inspiration.\n- ‸next")
    }

    func testShiftTabComesBackFromTheExit() {
        var editor = Editor("parent\n  - cmd‸")
        editor.expand("cmd", cmd)
        editor.type("ls")
        XCTAssertTrue(editor.tab())
        XCTAssertEqual(editor.marked, "parent\n  - the `ls` command‸")
        XCTAssertTrue(editor.shiftTab())
        XCTAssertEqual(editor.marked, "parent\n  - the `ls‸` command")
    }

    func testShiftTabReturnsToTheEndOfTypedText() {
        var editor = Editor("rctx‸")
        editor.expand("rctx", rctx)
        for character in "my notes" { editor.type(String(character)) }
        XCTAssertTrue(editor.tab())
        XCTAssertEqual(editor.marked, "Review my notes for context and inspiration‸.")
        XCTAssertTrue(editor.shiftTab())
        XCTAssertEqual(editor.marked, "Review my notes‸ for context and inspiration.")
    }

    func testANestedExitStopsInsideTheOuterField() {
        var editor = Editor("can‸")
        editor.expand("can", "Can you $1?")
        editor.type("cmd")
        editor.expand("cmd", cmd)
        editor.type("ls")
        XCTAssertTrue(editor.tab())
        XCTAssertEqual(editor.marked, "Can you the `ls` command‸?")
        XCTAssertEqual(editor.session.sessions.count, 2)
        XCTAssertTrue(editor.tab())
        XCTAssertEqual(editor.marked, "Can you the `ls` command?‸")
        XCTAssertFalse(editor.tab())
        XCTAssertFalse(editor.session.isActive)
    }

    // MARK: Leaving

    func testLeaveCountsBothEndsAsInside() {
        var editor = Editor("a cmd‸ b")
        editor.expand("cmd", cmd)
        let span = editor.session.sessions[0]
        for inside in [
            NSRange(location: span.start, length: 0), NSRange(location: span.end, length: 0),
            NSRange(location: span.start, length: span.end - span.start),
        ] {
            editor.session.leave(outside: inside)
            XCTAssertTrue(editor.session.isActive)
        }
        for outside in [
            NSRange(location: span.start - 1, length: 0),
            NSRange(location: span.end + 1, length: 0),
            NSRange(location: span.start, length: span.end - span.start + 1),
        ] {
            var session = editor.session
            session.leave(outside: outside)
            XCTAssertEqual(session, .empty())
        }
    }

    func testLeavingOnlyTheInnerSnippetResumesTheOuterOne() {
        var editor = Editor("rctx‸")
        editor.expand("rctx", rctx)
        editor.type("cmd")
        editor.expand("cmd", cmd)
        editor.type("ls")
        editor.place(before: "for context")
        editor.session.leave(outside: editor.selection)
        XCTAssertEqual(editor.session.sessions.count, 1)
        XCTAssertEqual(editor.session.currentStop?.stopIndex, 1)
        XCTAssertTrue(editor.tab())
        XCTAssertEqual(
            editor.marked, "Review the `ls` command for context and inspiration‸.")
    }

    func testTypingPastTheEndLeaves() {
        var editor = Editor("cmd‸")
        editor.expand("cmd", cmd)
        editor.type("ls")
        editor.endOfLine()
        editor.type(" now")
        XCTAssertFalse(editor.session.isActive)
    }

    func testTypingPastANestedExitResumesTheOuterField() {
        var editor = Editor("fex‸")
        editor.expand("fex", fex)
        editor.type("cmd")
        editor.expand("cmd", cmd)
        editor.type("ls")
        XCTAssertTrue(editor.tab())
        editor.type("s")
        XCTAssertEqual(editor.session.sessions.count, 1)
        XCTAssertEqual(editor.session.currentStop?.stopIndex, 1)
        XCTAssertEqual(editor.session.currentStop?.range, editor.selection)
    }

    // MARK: Stops that would not move

    func testStopsThatWouldNotMoveAreSkippedBothWays() {
        var editor = Editor("pair‸")
        editor.expand("pair", "$1$2 $3")
        XCTAssertEqual(editor.selection, NSRange(location: 0, length: 0))
        XCTAssertTrue(editor.tab())
        XCTAssertEqual(editor.session.currentStop?.stopIndex, 3)
        XCTAssertTrue(editor.shiftTab())
        XCTAssertEqual(editor.session.currentStop?.stopIndex, 2)
        let before = editor.session
        XCTAssertFalse(editor.shiftTab())
        XCTAssertEqual(editor.session, before)
    }

    func testShiftTabAtTheFirstFieldKeepsTheSession() {
        var editor = Editor("  - rctx‸")
        editor.expand("rctx", rctx)
        editor.type("x")
        let before = editor.session
        XCTAssertFalse(editor.shiftTab())
        XCTAssertEqual(editor.session, before)

        // The row then outdents, and the next field is two spaces earlier.
        editor.text.removeFirst(2)
        editor.selection.location -= 2
        editor.session.noteEdit(replacing: NSRange(location: 0, length: 2), with: "")
        XCTAssertTrue(editor.tab())
        XCTAssertEqual(editor.marked, "- Review x for context and inspiration‸.")
    }

    func testAnUntouchedFinalDefaultCollapsesToItsEnd() {
        var editor = Editor("hi‸")
        editor.expand("hi", "${1:hello}")
        XCTAssertEqual(editor.marked, "‹hello›")
        XCTAssertTrue(editor.tab())
        XCTAssertEqual(editor.marked, "hello‸")
        XCTAssertFalse(editor.session.isActive)

        editor = Editor("hi‸")
        editor.expand("hi", "${1:hello}")
        editor.type("bye")
        XCTAssertFalse(editor.tab())
        XCTAssertFalse(editor.session.isActive)
        XCTAssertNil(editor.session.tab(selection: editor.selection))
        XCTAssertNil(editor.session.shiftTab(selection: editor.selection))
    }

    // MARK: Placing an edit

    /// A snippet with stops around every repeated character that can confuse
    /// a diff, compared with the same snippet told exactly what changed.
    private func assertPlaces(
        _ old: String, replacing range: NSRange, with inserted: String, stops: [Int],
        caret: Int?? = .none, as known: NSRange? = nil, line: UInt = #line
    ) {
        var told = CaptureSnippetSession.empty()
        told.expandRich(
            rangeStart: 0, rangeEnd: old.utf16.count,
            stops: stops.enumerated().map {
                SnipstopPlannedStop(index: $0.offset + 1, location: $0.element, length: 0)
            })
        var guessed = told
        let new = (old as NSString).replacingCharacters(in: range, with: inserted)
        told.noteEdit(replacing: known ?? range, with: inserted)
        guessed.reconcile(
            oldText: old, newText: new,
            caret: caret ?? .some(range.location + inserted.utf16.count))
        XCTAssertEqual(guessed, told, line: line)
    }

    func testTheCaretPlacesARepeatedCharacter() {
        let at = { NSRange(location: $0, length: $1) }
        // A space before a space, and a newline before a newline.
        assertPlaces("ab cd", replacing: at(2, 0), with: " ", stops: [2, 3, 5])
        assertPlaces("ab\ncd", replacing: at(2, 0), with: "\n", stops: [2, 3, 5])
        assertPlaces("a\r\nb", replacing: at(1, 0), with: "\r\n", stops: [1, 3, 4])
        // Backspace and forward delete in repeated text.
        assertPlaces("aaaa b", replacing: at(1, 1), with: "", stops: [1, 2, 3, 6])
        assertPlaces("aaaa b", replacing: at(0, 2), with: "", stops: [0, 2, 3, 6])
        // Emoji are two units each.
        assertPlaces("🎉🎉 x", replacing: at(2, 0), with: "🎉", stops: [2, 4, 5])
        assertPlaces("🎉🎉 x", replacing: at(0, 2), with: "", stops: [2, 4, 5])
        // An ordinary replacement needs no caret.
        assertPlaces("say hi now", replacing: at(4, 2), with: "bye", stops: [4, 6, 10])
    }

    func testWithoutACaretTheRightmostPlaceWins() {
        assertPlaces(
            "ab cd", replacing: NSRange(location: 2, length: 0), with: " ", stops: [2, 3, 5],
            caret: .some(nil), as: NSRange(location: 3, length: 0))
        assertPlaces(
            "aaaa b", replacing: NSRange(location: 0, length: 1), with: "", stops: [1, 2, 3, 6],
            caret: .some(nil), as: NSRange(location: 3, length: 1))
    }

    func testAWildCaretStaysWhereTheEditCanBe() {
        assertPlaces(
            "ab cd", replacing: NSRange(location: 2, length: 0), with: " ", stops: [2, 3, 5],
            caret: 99, as: NSRange(location: 3, length: 0))
        assertPlaces(
            "ab cd", replacing: NSRange(location: 2, length: 0), with: " ", stops: [2, 3, 5],
            caret: 0, as: NSRange(location: 2, length: 0))
    }

    /// Every short edit of a repetitive draft lands where the caret says.
    func testRepetitiveEditsNeverDrift() {
        let old = "aa \n aa  \n\na"
        let length = old.utf16.count
        for start in 0...length {
            for removed in 0...min(2, length - start) {
                for inserted in ["", "a", " ", "\n", "aa", "a "] {
                    let range = NSRange(location: start, length: removed)
                    let new = (old as NSString).replacingCharacters(in: range, with: inserted)
                    // A replacement that keeps characters is a smaller edit.
                    guard removed == 0 || inserted.isEmpty, new != old else { continue }
                    assertPlaces(
                        old, replacing: range, with: inserted, stops: Array(0...length))
                }
            }
        }
    }

    func testCanonicallyEqualTextIsStillAnEdit() {
        let old = "caf\u{E9} x"
        let new = "cafe\u{301} x"
        XCTAssertEqual(old, new)
        var session = CaptureSnippetSession.empty()
        session.expandRich(
            rangeStart: 0, rangeEnd: 6,
            stops: [SnipstopPlannedStop(index: 1, location: 6, length: 0)])
        session.reconcile(oldText: old, newText: new)
        XCTAssertEqual(session.currentStop?.offset, 7)
    }

    // MARK: Several edits at once

    func testASpliceReportsTheEditsItMade() throws {
        let splice = CaptureDraftSplice(
            edits: [
                CaptureDraftEdit(start: 9, end: 11, replacement: "^req"),
                CaptureDraftEdit(start: 3, end: 3, replacement: " ^id"),
            ], finalCursor: nil)
        let applied = try XCTUnwrap(
            splice.applied(
                to: "one mid\n ^r1", token: CaptureRange(start: 9, end: 12), trailing: " "))
        XCTAssertEqual(applied.draft, "one ^id mid\n ^req ")
        XCTAssertEqual(
            applied.edits,
            [
                CaptureDraftEdit(start: 3, end: 3, replacement: " ^id"),
                CaptureDraftEdit(start: 9, end: 12, replacement: "^req "),
            ])
    }
}
