import Foundation
import XCTest

@testable import CaptureCore

/// One draft, one fake Bob and one fake server, driven by hand.
private struct Harness {
    var machine = SaseCompletionMachine()
    let fence: Bool
    var project: String?
    var version = 0
    private(set) var request: SaseCompletionMachine.Request?

    init(_ marked: String = "|", fence: Bool = false, ready: Bool = true) throws {
        self.fence = fence
        try put(marked, .other)
        settle()
        if ready {
            machine.serverReady(triggers: ["#", "%", "+", ":", "(", "/"])
            settle()
        }
    }

    func parse(_ text: String) -> CaptureParseResponse {
        fence ? saseFenceParse(text) : saseTailParse(text)
    }

    /// Recipe text with `|` at the caret, as one editor change.
    mutating func put(_ marked: String, _ cause: SaseCompletionRules.Cause) throws {
        let input = try SaseMarkedInput(marked, fence: fence)
        machine.edited(to: input.draft, caretUTF16: input.caretUTF16, cause: cause)
    }

    /// Bob's parse and the server's sync both land.
    mutating func settle() {
        parsed()
        bind()
    }

    mutating func parsed() {
        machine.parsed(parse(recipe), caretUTF16: machine.caretUTF16)
    }

    mutating func bind() {
        version += 1
        machine.bound([
            1: .init(
                item: 1, uri: SaseLspDocument.uri(item: 1, project: project), project: project,
                text: recipe, version: version)
        ])
        request = machine.nextRequest()
    }

    /// The recipe inside the live draft.
    var recipe: String {
        guard fence else { return String(machine.draft.dropFirst("Draft %sase: ".count)) }
        return machine.draft.components(separatedBy: "\n").dropFirst().dropLast()
            .map { String($0.dropFirst()) }.joined(separator: "\n")
    }

    @discardableResult
    mutating func answer(
        _ labels: [String]?, from start: Int = 0, after wait: Duration = .zero
    ) throws -> SaseCompletionEdit? {
        let request = try XCTUnwrap(request)
        let position = request.snapshot.input.position
        let items = try labels?.map { label in
            try saseItem([
                "label": label,
                "textEdit": saseEdit(position.line, start, position.character, label),
            ])
        }
        return machine.received(
            items, for: request.snapshot, at: ContinuousClock.now.advanced(by: wait))
    }

    /// Type one marked state after another and let Bob and the server see each.
    mutating func type(_ states: String...) throws {
        for state in states {
            try put(state, .typed)
            settle()
        }
    }

    var labels: [String] { machine.rows.map(\.item.label) }
    var selected: String? {
        machine.menu.map { $0.rows[$0.selectedIndex].primaryText }
    }
}

final class SaseCompletionMachineTests: XCTestCase {
    func testAnEditForeseesTheRequestItsParseWillMake() throws {
        for fence in [false, true] {
            var it = try Harness(fence: fence)
            XCTAssertNil(it.machine.expectedRequest, "nothing was typed")
            for marked in ["%|", "%m|", "%m:|"] {
                try it.put(marked, .typed)
                let expected = try XCTUnwrap(it.machine.expectedRequest, marked)
                XCTAssertEqual(expected.document.version, it.version, "the one this edit replaces")
                it.parsed()
                XCTAssertNil(it.machine.expectedRequest, "Bob has read it")
                it.bind()
                let request = try XCTUnwrap(it.request, marked)
                XCTAssertEqual(expected.reason, request.reason)
                XCTAssertEqual(expected.caretUTF16, it.machine.caretUTF16)
                try it.answer(["%model"])
            }
            for (marked, cause) in [
                ("%m: |", .typed), ("%m: %|", .other),
            ] as [(String, SaseCompletionRules.Cause)] {
                try it.put(marked, cause)
                XCTAssertNil(it.machine.expectedRequest, marked)
                it.settle()
            }
        }
    }

    func testTypingATriggerAsksOnceForBothRecipeForms() throws {
        for fence in [false, true] {
            var it = try Harness(fence: fence)
            XCTAssertNil(it.request)
            try it.put("#|", .typed)
            XCTAssertNil(it.machine.nextRequest(), "waits for Bob")
            it.parsed()
            XCTAssertNil(it.machine.nextRequest(), "waits for the document")
            it.bind()
            XCTAssertEqual(it.request?.reason, .automatic("#"))
            it.settle()
            XCTAssertNotNil(it.request, "a new version asks again")
            try it.answer(["#paint", "#patch"])
            XCTAssertNil(it.machine.nextRequest(), "each input asks once")
            XCTAssertNil(it.machine.menu, "a bare # only warms the next key")

            try it.put("#p|", .typed)
            XCTAssertEqual(it.labels, ["#paint", "#patch"], "cached rows show before Bob answers")
            it.settle()
            XCTAssertEqual(it.request?.snapshot.input.position.character, 2)
        }
    }

    func testNothingButTypingStartsASession() throws {
        for cause in [SaseCompletionRules.Cause.other, .deleted] {
            var it = try Harness("#pai|")
            try it.put("#pa|", cause)
            it.settle()
            XCTAssertNil(it.request, "\(cause)")
            XCTAssertFalse(it.machine.hasSession)
        }
        var it = try Harness("#pa|")
        it.settle()
        it.machine.moved(to: it.machine.caretUTF16.map { $0 - 1 })
        XCTAssertNil(it.machine.nextRequest(), "a loaded or walked token stays quiet")
    }

    func testDeletingOnlyRefreshesASessionInTheSameToken() throws {
        var it = try Harness()
        try it.type("#|", "#p|")
        try it.answer(["#paint", "#patch"])
        try it.type("#pai|")
        try it.answer(["#paint"])
        try it.put("#p|", .deleted)
        XCTAssertEqual(it.labels, ["#paint"])
        it.settle()
        XCTAssertEqual(it.request?.reason, .automatic("#"))
        try it.answer(["#paint", "#patch"])
        XCTAssertEqual(it.labels, ["#paint", "#patch"])

        try it.put("#|", .deleted)
        XCTAssertNil(it.machine.menu)
        it.settle()
        XCTAssertNotNil(it.request, "still warms the next key")
        try it.put("|", .deleted)
        XCTAssertFalse(it.machine.hasSession)
    }

    func testASessionOutlivesNoRowsAndAFailedReply() throws {
        for reply in [[], nil] as [[String]?] {
            var it = try Harness()
            try it.type("#p|")
            try it.answer(["#paint"])
            try it.type("#pa|")
            XCTAssertEqual(it.labels, ["#paint"])
            try it.answer(reply)
            XCTAssertNil(it.machine.menu)
            XCTAssertEqual(it.machine.action(for: .tab), .host)
            XCTAssertNil(it.machine.nextRequest(), "a failure is not retried")
            try it.type("#pai|")
            try it.answer(["#paint"])
            XCTAssertEqual(it.labels, ["#paint"])
        }
    }

    func testWhitespaceAndAnotherTokenDropTheRows() throws {
        var it = try Harness()
        try it.type("#p|")
        try it.answer(["#paint"])
        try it.put("#p |", .typed)
        XCTAssertNil(it.machine.menu)
        XCTAssertFalse(it.machine.hasSession)
        try it.type("#p %|")
        XCTAssertEqual(it.request?.reason, .automatic("%"))
        XCTAssertNil(it.machine.menu)
    }

    func testAnEchoKeepsTheSessionAndARealMoveEndsIt() throws {
        var it = try Harness()
        try it.type("#p|")
        try it.answer(["#paint"])
        let caret = it.machine.caretUTF16
        it.machine.moved(to: caret)
        it.machine.edited(to: it.machine.draft, caretUTF16: caret, cause: .other)
        XCTAssertEqual(it.labels, ["#paint"])
        it.machine.moved(to: caret.map { $0 - 1 })
        XCTAssertNil(it.machine.menu)
        it.machine.moved(to: caret)
        XCTAssertNil(it.machine.nextRequest())
    }

    func testALateReplyNeverLandsOnNewerText() throws {
        var it = try Harness()
        try it.type("#p|")
        let old = try XCTUnwrap(it.request)
        try it.put("#pa|", .typed)
        _ = it.machine.received([try saseItem(["label": "#old"])], for: old.snapshot)
        XCTAssertNil(it.machine.menu)
        // Undo back to the same text is still another input.
        try it.put("#p|", .deleted)
        it.settle()
        _ = it.machine.received([try saseItem(["label": "#old"])], for: old.snapshot)
        XCTAssertNil(it.machine.menu)
        XCTAssertNotNil(it.request)
    }

    func testTabAcceptsACurrentRowAndWaitsOnAHeldOne() throws {
        for fence in [false, true] {
            var it = try Harness(fence: fence)
            try it.type("#p|")
            try it.answer(["#paint", "#patch"])
            it.machine.moveSelection(by: 1)
            guard case .edit(let edit) = it.machine.accept() else { return XCTFail("no edit") }
            XCTAssertEqual(edit.replacementText, "#patch")

            try it.put("#pa|", .typed)
            XCTAssertEqual(it.selected, "#patch", "the choice survives typing")
            XCTAssertEqual(it.machine.action(for: .tab), .wait)
            guard case .waiting = it.machine.accept() else { return XCTFail("did not wait") }
            guard case .waiting = it.machine.accept() else { return XCTFail("second Tab leaked") }
            it.settle()
            let late = try it.answer(["#paint", "#patch"])
            XCTAssertEqual(late?.replacementText, "#patch")
            XCTAssertEqual(late?.replacementRange.length, 3)
            XCTAssertFalse(it.machine.isAcceptWaiting)
        }
    }

    func testAWaitingAcceptEndsWithoutAnEdit() throws {
        func waiting() throws -> Harness {
            var it = try Harness()
            try it.type("#p|")
            try it.answer(["#paint", "#patch"])
            try it.put("#pa|", .typed)
            _ = it.machine.accept()
            XCTAssertTrue(it.machine.isAcceptWaiting)
            return it
        }
        var it = try waiting()
        it.settle()
        XCTAssertNil(try it.answer(["#patch"]), "the row is gone")
        XCTAssertFalse(it.machine.isAcceptWaiting)

        it = try waiting()
        it.settle()
        XCTAssertNil(try it.answer(["#paint"], after: .milliseconds(300)), "too late")
        XCTAssertEqual(it.labels, ["#paint"])

        it = try waiting()
        it.settle()
        XCTAssertNil(try it.answer(nil), "the request failed")
        XCTAssertNil(it.machine.menu)

        let changes: [(String, (inout Harness) throws -> Void)] = [
            ("edit", { try $0.put("#pai|", .typed) }),
            ("caret", { $0.machine.moved(to: $0.machine.caretUTF16.map { $0 - 1 }) }),
            ("row", { $0.machine.moveSelection(by: 1) }),
            ("dismiss", { $0.machine.dismiss() }),
            ("blur", { $0.machine.end() }),
            ("restart", { $0.machine.serverLost(isRestarting: true) }),
            (
                "rebind",
                {
                    $0.project = "demo"
                    $0.settle()
                }
            ),
            ("timer", { $0.machine.releaseAccept() }),
        ]
        for (name, change) in changes {
            var it = try waiting()
            try change(&it)
            XCTAssertFalse(it.machine.isAcceptWaiting, name)
        }
    }

    func testReturnSubmitsAFinishedRowEvenWhileItRefreshes() throws {
        var it = try Harness()
        try it.type("%m:opa|")
        try it.answer(["opal"], from: 3)
        XCTAssertEqual(it.machine.action(for: .returnKey), .accept)
        try it.put("%m:opal|", .typed)
        XCTAssertEqual(it.machine.action(for: .returnKey), .host)
        XCTAssertEqual(it.machine.action(for: .tab), .wait)
        it.settle()
        try it.answer(["opal"], from: 3)
        XCTAssertEqual(it.machine.action(for: .returnKey), .host)
        XCTAssertEqual(it.machine.action(for: .tab), .accept)
    }

    func testEscapeSilencesOneTokenUntilTheCaretLeavesIt() throws {
        var it = try Harness()
        try it.type("#p|")
        try it.answer(["#paint"])
        it.machine.dismiss()
        try it.type("#pa|")
        XCTAssertNil(it.request)
        it.machine.requestExplicitly()
        XCTAssertEqual(it.machine.nextRequest()?.reason, .explicit)

        it.machine.dismiss()
        try it.type("#pa |", "#pa #|")
        XCTAssertEqual(it.request?.reason, .automatic("#"))

        it.machine.dismiss()
        try it.put("#pa |", .deleted)
        try it.type("#pa #|")
        XCTAssertNotNil(it.request, "deleting the token lifts the silence")
    }

    func testCtrlSpaceAsksAnywhereInARecipe() throws {
        for marked in ["|", "#|", "notes|", "two words |"] {
            var it = try Harness(marked)
            it.machine.requestExplicitly()
            let request = try XCTUnwrap(it.machine.nextRequest(), marked)
            XCTAssertEqual(request.reason, .explicit)
            _ = it.machine.received(
                [try saseItem(["label": "#paint", "insertText": "#paint"])], for: request.snapshot)
            XCTAssertEqual(it.selected, "#paint", marked)
            it.machine.requestExplicitly()
            XCTAssertNotNil(it.machine.nextRequest(), "a second press asks again")
        }
    }

    func testAColdStartAnswersOnlyTheLatestInput() throws {
        var it = try Harness(ready: false)
        XCTAssertFalse(it.machine.awaitsStart)
        try it.type("#|")
        XCTAssertFalse(it.machine.awaitsStart, "a bare # says nothing")
        try it.type("#p|")
        XCTAssertTrue(it.machine.awaitsStart)
        XCTAssertNil(it.request)
        it.machine.serverReady(triggers: ["#"])
        XCTAssertFalse(it.machine.awaitsStart)
        XCTAssertEqual(it.machine.nextRequest()?.reason, .automatic("#"))

        // `%` is worth a word, but only the server decides whether it triggers.
        it = try Harness(ready: false)
        try it.type("%|")
        XCTAssertTrue(it.machine.awaitsStart)
        it.machine.serverReady(triggers: ["#"])
        XCTAssertNil(it.machine.nextRequest())

        it = try Harness(ready: false)
        it.machine.requestExplicitly()
        XCTAssertTrue(it.machine.awaitsStart)
        it.settle()
        it.machine.serverReady(triggers: ["#"])
        XCTAssertEqual(it.machine.nextRequest()?.reason, .explicit)

        it = try Harness(ready: false)
        try it.type("#p|")
        it.machine.moved(to: 0)
        XCTAssertFalse(it.machine.awaitsStart)
        it.machine.serverReady(triggers: ["#"])
        XCTAssertNil(it.machine.nextRequest())
    }

    func testARebindOrRestartKeepsTheChosenRowButNotItsRows() throws {
        var it = try Harness()
        try it.type("#p|")
        try it.answer(["#paint", "#patch", "#print"])
        it.machine.moveSelection(by: 2)
        it.project = "demo"
        it.settle()
        XCTAssertNil(it.machine.menu)
        try it.answer(["#paint", "#patch", "#print"])
        XCTAssertEqual(it.selected, "#print")

        it.machine.serverLost(isRestarting: true)
        XCTAssertNil(it.machine.menu)
        it.machine.serverReady(triggers: ["#"])
        it.bind()
        try it.answer(["#paint", "#print"])
        XCTAssertEqual(it.selected, "#print")

        it.machine.serverLost(isRestarting: false)
        XCTAssertFalse(it.machine.hasSession)
    }

    func testTypingBeforeBobKnowsTheRecipeIsRemembered() throws {
        var it = try Harness()
        it.machine.edited(to: "", caretUTF16: 0, cause: .other)
        let input = try SaseMarkedInput("#p|")
        it.machine.edited(to: input.draft, caretUTF16: input.caretUTF16, cause: .typed)
        XCTAssertNil(it.machine.nextRequest())
        it.settle()
        XCTAssertEqual(it.request?.reason, .automatic("#"))

        it.machine.edited(to: "plain #p", caretUTF16: 8, cause: .typed)
        it.machine.parsed(saseParse("plain #p"), caretUTF16: 8)
        XCTAssertFalse(it.machine.hasSession, "no recipe, no session")
    }

    func testDocumentationBelongsToOneBinding() throws {
        var it = try Harness()
        try it.type("#p|")
        try it.answer(["#paint"])
        let resolve = try XCTUnwrap(it.machine.nextResolve())
        it.project = "demo"
        it.settle()
        try it.answer(["#paint"])
        it.machine.resolved(resolve, documentation: "Old project.")
        XCTAssertNil(it.machine.menu?.documentation)
        let current = try XCTUnwrap(it.machine.nextResolve())
        it.machine.resolved(current, documentation: "Pick a palette.")
        XCTAssertEqual(it.machine.menu?.documentation, "Pick a palette.")
        XCTAssertNil(it.machine.nextResolve())
        try it.type("#pa|")
        XCTAssertEqual(it.machine.menu?.documentation, "Pick a palette.")
    }

    func testProjectedPayloadsEqualBobsNextParse() throws {
        let edits = [
            ("🙂 #p|", "🙂 #pa|"), ("🙂 |#p", "🙂|#p"), ("|", "é|"), ("a|a", "aa|a"),
            ("🙂|x", "🙃|x"), ("one #two| three", "one #| three"),
        ]
        for fence in [false, true] {
            for (old, new) in edits {
                let before = try SaseMarkedInput(old, fence: fence)
                let after = try SaseMarkedInput(new, fence: fence)
                XCTAssertEqual(
                    SasePayload.projected(
                        [before.payload], from: before.draft, to: after.draft,
                        caretUTF16: after.caretUTF16),
                    [after.payload], "\(old) to \(new)")
            }
        }
        let before = try SaseMarkedInput("one\n#p|\ntwo", fence: true)
        let after = try SaseMarkedInput("one\n#🙂|\ntwo", fence: true)
        XCTAssertEqual(
            SasePayload.projected(
                [before.payload], from: before.draft, to: after.draft,
                caretUTF16: after.caretUTF16),
            [after.payload])
    }

    func testOnlyBobSaysWhatALargerEditMeans() throws {
        let tail = try SaseMarkedInput("#p|")
        for (draft, caret) in [
            ("Draft %sase: #p\n", tail.caretUTF16 + 1), ("Drat %sase: #p", 3),
            ("Draft %sase: #p", 99), ("Other %sase: #p", tail.caretUTF16),
        ] {
            XCTAssertNil(
                SasePayload.projected(
                    [tail.payload], from: tail.draft, to: draft, caretUTF16: caret), draft)
        }
    }
}
