import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// The recipe menu through real key routing. `fake-bob` reads the recipe,
/// `fake-sase-lsp --catalog` answers with synthetic rows, and a submit only
/// reaches the fake's record. Most tests mirror a native text view by hand. The
/// last ones use the panel's own SwiftUI editor. In each draft `|` marks the caret.
@MainActor
final class SaseCompletionHostedTests: XCTestCase {
    private static let head = "Fix %sase: "
    private var hosted: Hosted!

    override func tearDown() {
        // XCTest calls this on the main thread.
        MainActor.assumeIsolated {
            hosted?.quit()
            hosted = nil
        }
    }

    // MARK: - What asks

    func testTypingAMacroShowsItsRowsAfterOneLetter() async throws {
        try await open(Self.head + "|")
        hosted.type("#")
        await wait("prefetch") { self.requests.count == 1 && self.isSettled }
        XCTAssertNil(menu, "a bare # stays quiet")
        XCTAssertFalse(hosted.model.completionVisible)
        hosted.type("p")
        await wait("rows") { self.labels == ["#paint", "#patch", "#print"] }
        hosted.type("ai")
        await wait("filtered") { self.labels == ["#paint"] && self.isSettled }
        hosted.press(.delete, times: 3)
        await wait("bare again") { self.hosted.text == Self.head + "#" && self.isSettled }
        XCTAssertNil(menu)
        hosted.type("p")
        await wait("rows again") { self.labels.count == 3 }
        XCTAssertTrue(
            requests.allSatisfy { $0 == ["triggerKind": "2", "triggerCharacter": "#"] },
            "\(requests)")
    }

    func testBothRecipeFormsOpenOnATrigger() async throws {
        for draft in ["Fix %sase: |", "Fix %sase: Use |", "Fix\n```sase\n|\n```"] {
            try await open(draft)
            hosted.type("%")
            await wait(draft) { self.labels == ["%effort", "%model"] }
            await hosted.close()
        }
    }

    func testNothingButTypingAsks() async throws {
        try await open("Fix %sase: Use #p|", settles: true)
        XCTAssertEqual(requests.count, 0, "a restored draft")

        hosted.moveCaret(to: 14)
        hosted.moveCaret(to: hosted.text.utf16.count)
        hosted.press(.left)
        await settle()

        // Paste, undo and redo reach the editor without a key of their own.
        hosted.edit { $0.insertText("#pa", replacementRange: $0.selectedRange()) }
        await settle()
        hosted.edit { $0.undoManager?.undo() }
        await settle()
        hosted.edit { $0.undoManager?.redo() }
        await settle()

        hosted.model.plainDraft = "Fix %sase: %"
        hosted.adoptModelDraft()
        hosted.model.editorTextDidChange(cursorUTF8Offset: 12)
        await settle()
        XCTAssertEqual(requests.count, 0)
        XCTAssertNil(menu)

        hosted.type("m")
        await wait("typing still asks") { self.labels == ["%model"] }
    }

    func testDeletingOnlyRefreshesAnOpenMenu() async throws {
        try await open("Fix %sase: #pai|", settles: true)
        hosted.press(.delete)
        await settle()
        XCTAssertEqual(requests.count, 0)
        hosted.type("i")
        await wait("rows") { self.labels == ["#paint"] && self.isSettled }
        hosted.press(.delete)
        await wait("wider") { self.labels == ["#paint", "#patch"] || self.labels == ["#paint"] }
        XCTAssertNotNil(menu)
    }

    func testFastKeysAheadOfBobShowOnlyTheLastAnswer() async throws {
        try await open(Self.head + "|", settles: true)
        hosted.holdBob()
        hosted.type("%")
        hosted.type("mod", mirroringEachKey: false)
        XCTAssertNil(menu)
        hosted.releaseBob()
        await wait("rows") { self.labels == ["%model"] }
        XCTAssertEqual(hosted.text, Self.head + "%mod")
        XCTAssertLessThanOrEqual(requests.count, 2)
    }

    func testAKeyTakenStraightBackLeavesTheServerInStep() async throws {
        // The first key's prefetch may reach the server after its own undoing.
        try await open("Fix %sase: Use #|", settles: true)
        for _ in 0..<5 {
            hosted.type("p")
            try await Task.sleep(for: .milliseconds(Int.random(in: 1...30)))
            hosted.press(.delete)
            await wait("settled") {
                self.isSettled && self.lastDocumentText == "Use #"
                    && self.store.recipes[1]?.document?.text == "Use #"
            }
        }
        hosted.type("pr")
        await wait("rows") { self.labels == ["#print"] }
    }

    func testAnEmptyAnswerOwnsNoKeyAndMoreTypingAsksAgain() async throws {
        try await open(Self.head + "|", settles: true)
        hosted.type("#zz")
        await wait("asked") { self.requests.count >= 1 && self.isSettled }
        XCTAssertNil(menu)
        hosted.press(.delete, times: 2)
        hosted.type("p")
        await wait("rows") { self.labels.count == 3 }
        hosted.type("zz")
        await wait("no match") { self.menu == nil && self.isSettled }
        hosted.press(.returnKey)
        await wait("submitted") { self.hosted.writes.count == 1 }
        XCTAssertEqual(hosted.writes.first?.hasSuffix("#pzz"), true)
    }

    // MARK: - Ctrl+Space and a slow start

    func testCtrlSpaceAnswersWithoutATrigger() async throws {
        try await open("Fix %sase: Read |", settles: true)
        hosted.press(.ctrlSpace)
        await wait("prose rows") { self.labels == ["~/demo/notes.md"] }
        XCTAssertEqual(requests, [["triggerKind": "1"]])
        hosted.press(.tab)
        XCTAssertEqual(hosted.text, "Fix %sase: Read ~/demo/notes.md")
    }

    func testAColdStartAnswersTheLatestInputAndSaysSo() async throws {
        try await open("Fix %sase: Use |", server: ["--slow-start", "1"], ready: false)
        hosted.type("%")
        await wait("notice") { self.hosted.model.saseIsStarting }
        XCTAssertFalse(hosted.model.completionVisible, "the notice owns no key")
        hosted.type("eff")
        await wait("rows", timeout: 10) { self.labels == ["%effort"] }
        XCTAssertFalse(hosted.model.saseIsStarting)
        XCTAssertEqual(spawns, 1)
    }

    func testAColdStartCanBeCanceled() async throws {
        try await open("Fix %sase: |", server: ["--slow-start", "1"], ready: false)
        await wait("parse") { self.store.isCaretInRecipe }
        hosted.press(.ctrlSpace)
        await wait("notice") { self.hosted.model.saseIsStarting }
        hosted.model.cancelHiddenSaseCompletion()
        XCTAssertFalse(hosted.model.saseIsStarting)
        await wait("ready", timeout: 10) { self.isReady }
        await settle()
        XCTAssertNil(menu)
        XCTAssertEqual(requests.count, 0)
    }

    // MARK: - Tab and clicks

    func testTabWaitsForTheAnswerToTheNewestKey() async throws {
        try await open(
            Self.head + "|", server: ["--slow-from", "3", "--slow-seconds", "0.3"], settles: true)
        store.setAcceptLimitForTesting(.seconds(5))
        hosted.type("#")
        await wait("prefetch") { self.requests.count == 1 && self.isSettled }
        hosted.type("p")
        await wait("rows") { self.labels.count == 3 && self.isSettled }
        hosted.type("ai")
        XCTAssertEqual(labels, ["#paint"], "held rows still fit the text")
        hosted.press(.tab)
        XCTAssertEqual(hosted.text, Self.head + "#pai", "consumed, not inserted")
        hosted.press(.tab)
        await wait("accepted") { self.hosted.text == Self.head + "#paint " }
        await settle()
        XCTAssertEqual(hosted.text, Self.head + "#paint ")
        XCTAssertEqual(hosted.writes.count, 0)
    }

    func testAWaitThatRunsOutChangesNothing() async throws {
        for key in [Key.tab, .ctrlReturn, .ctrlShiftReturn] {
            try await open(
                Self.head + "|", server: ["--slow-from", "2", "--slow-seconds", "0.7"],
                settles: true)
            store.setAcceptLimitForTesting(.milliseconds(60))
            hosted.type("%")
            await wait("rows") {
                self.labels.count == 2 && self.isSettled
                    && self.hosted.model.processClient?.copyTextCapabilityKnown == true
            }
            hosted.type("e")
            XCTAssertEqual(labels, ["%effort"])
            hosted.press(key)
            try await Task.sleep(for: .milliseconds(1_000))
            XCTAssertEqual(hosted.text, Self.head + "%e", "\(key)")
            XCTAssertEqual(hosted.writes.count, 0, "\(key)")
            await hosted.close()
        }
    }

    func testAKeyEscapeOrVanishedRowCancelsTheWait() async throws {
        for (label, cancel) in [
            ("key", { $0.type("x") }), ("escape", { $0.press(.escape) }),
            ("caret", { $0.press(.left) }),
        ] as [(String, (Hosted) -> Void)] {
            try await open(
                Self.head + "|", server: ["--slow-from", "2", "--slow-seconds", "0.15"],
                settles: true)
            store.setAcceptLimitForTesting(.seconds(5))
            hosted.type("%")
            await wait("rows") { self.labels.count == 2 }
            hosted.type("e")
            hosted.press(.ctrlReturn)
            cancel(hosted)
            let text = hosted.text
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertEqual(hosted.text, text, label)
            XCTAssertEqual(hosted.writes.count, 0, label)
            await hosted.close()
        }
    }

    func testAClickAcceptsThatRow() async throws {
        try await open(Self.head + "|", settles: true)
        hosted.type("#p")
        await wait("rows") { self.labels.count == 3 && self.isSettled }
        hosted.model.selectedCompletionIndex = 1
        hosted.model.acceptSelectedCompletion()
        XCTAssertEqual(hosted.text, Self.head + "#patch()")
        XCTAssertTrue(hosted.model.isSnippetSessionActive)
        XCTAssertEqual(hosted.shown, Self.head + "#patch(|)")
    }

    func testMovementSelectsAndSurvivesARefresh() async throws {
        try await open(Self.head + "|", settles: true)
        hosted.type("#")
        hosted.type("p")
        await wait("rows") { self.labels.count == 3 && self.isSettled }
        hosted.press(.ctrlN)
        hosted.press(.down)
        XCTAssertEqual(menu?.selectedIndex, 2)
        hosted.press(.ctrlP)
        hosted.press(.up)
        hosted.press(.up)
        XCTAssertEqual(menu?.selectedIndex, 2, "wraps")
        hosted.type("r")
        await wait("refresh") { self.labels == ["#print"] && self.isSettled }
        hosted.press(.tab)
        XCTAssertEqual(hosted.text, Self.head + "#print(name)")
    }

    // MARK: - Return

    func testReturnAcceptsAPartialRowAndSubmitsAFinishedOne() async throws {
        try await open(Self.head + "|", settles: true)
        hosted.type("%effort:h")
        await wait("rows") { self.labels == ["high"] && self.isSettled }
        hosted.press(.returnKey)
        XCTAssertEqual(hosted.text, Self.head + "%effort:high", "partial, so Return accepts")
        XCTAssertEqual(hosted.writes.count, 0)
        hosted.press(.returnKey)
        await wait("submitted") { self.hosted.writes.count == 1 }
        XCTAssertEqual(hosted.writes.first?.hasSuffix("%effort:high"), true)
    }

    func testReturnSubmitsATypedOutValueOnceEvenWhileItRefreshes() async throws {
        for server in [[], ["--slow-from", "4", "--slow-seconds", "0.3"]] {
            try await open("Fix %sase: %effort:|", server: server, settles: true)
            for key in "hig" {
                hosted.type(String(key))
                await wait("\(key)") { self.isSettled }
            }
            await wait("rows") { self.labels == ["high"] }
            hosted.type("h")
            XCTAssertEqual(labels, ["high"], "held through the refresh")
            hosted.press(.returnKey)
            XCTAssertNil(menu)
            await wait("submitted") { self.hosted.writes.count >= 1 }
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertEqual(hosted.writes.count, 1)
            XCTAssertEqual(hosted.writes.first?.hasSuffix("%effort:high"), true)
            await hosted.close()
        }
    }

    func testSubmitChordsAcceptAPartialRowThenSubmitOnce() async throws {
        for key in [Key.ctrlReturn, .commandReturn, .ctrlShiftReturn] {
            try await open(Self.head + "|", settles: true)
            hosted.type("%effort:h")
            await wait("rows") {
                self.labels == ["high"] && self.isSettled
                    && self.hosted.model.processClient?.copyTextCapabilityKnown == true
            }
            hosted.press(key)
            await wait("\(key) submitted") { self.hosted.writes.count == 1 }
            await settle()
            XCTAssertEqual(hosted.writes.count, 1, "\(key)")
            XCTAssertEqual(hosted.writes.first?.hasSuffix("%effort:high"), true, "\(key)")
            await hosted.close()
        }
    }

    func testShiftAndOptionReturnStillBreakTheLine() async throws {
        for key in [Key.shiftReturn, .optionReturn] {
            try await open("Fix\n```sase\n|\n```", settles: true)
            hosted.type("%e")
            await wait("rows") { self.labels == ["%effort"] }
            hosted.press(key)
            XCTAssertEqual(hosted.text, "Fix\n```sase\n%e\n\n```", "\(key)")
            await wait("closed") { self.menu == nil }
            XCTAssertEqual(hosted.writes.count, 0)
            await hosted.close()
        }
    }

    // MARK: - Closing

    func testEscapeSilencesOneTokenAndKeepsThePanel() async throws {
        for key in [Key.escape, .ctrlBracket] {
            try await open(Self.head + "|", settles: true)
            hosted.type("%e")
            await wait("rows") { self.labels == ["%effort"] && self.isSettled }
            hosted.press(key)
            XCTAssertNil(menu)
            XCTAssertEqual(hosted.text, Self.head + "%e")
            let asked = requests.count
            hosted.type("f")
            await settle()
            XCTAssertNil(menu, "\(key)")
            XCTAssertEqual(requests.count, asked, "\(key)")
            hosted.press(.ctrlSpace)
            await wait("explicit") { self.labels == ["%effort"] }
            hosted.press(key)
            hosted.type(" %")
            await wait("next token") { self.labels.count == 2 }
            await hosted.close()
        }
    }

    func testSpaceClosesWithoutAsking() async throws {
        try await open(Self.head + "|", settles: true)
        hosted.type("%e")
        await wait("rows") { self.labels == ["%effort"] && self.isSettled }
        let asked = requests.count
        hosted.type(" ")
        XCTAssertNil(menu)
        hosted.type("word")
        await settle()
        XCTAssertNil(menu)
        XCTAssertEqual(requests.count, asked)
    }

    func testMovingTheCaretOrHidingThePanelEndsTheMenu() async throws {
        try await open(Self.head + "|", settles: true)
        hosted.type("%e")
        await wait("rows") { self.labels == ["%effort"] && self.isSettled }
        hosted.press(.left)
        XCTAssertNil(menu)
        hosted.press(.right)
        await settle()
        XCTAssertNil(menu, "coming back asks nothing")
        hosted.type("f")
        await wait("rows") { self.labels == ["%effort"] }
        hosted.model.notePanelKeyActive(false)
        XCTAssertNil(menu)
        hosted.model.notePanelKeyActive(true)
        await settle()
        XCTAssertNil(menu)
        XCTAssertFalse(store.hasCompletionSession)
    }

    // MARK: - Go To over a recipe

    func testGoToClosesTheMenuAndEscapeGivesTheRecipeBack() async throws {
        for usesPanelEditor in [false, true] {
            try await open(Self.head + "|", settles: true, usesPanelEditor: usesPanelEditor)
            hosted.type("#p")
            await wait("rows") { self.labels.count == 3 && self.isSettled }
            // The reply to this key lands under the card.
            hosted.type("a")
            hosted.press(.ctrlShiftF)
            XCTAssertTrue(hosted.model.gotoCardIsOpen)
            XCTAssertNil(menu)
            await settle()
            XCTAssertNil(menu, "a late reply stays away")
            XCTAssertFalse(store.hasCompletionSession)
            hosted.press(.ctrlF)
            await settle()
            XCTAssertTrue(hosted.model.gotoCardIsOpen)

            hosted.press(.escape)
            XCTAssertFalse(hosted.model.gotoCardIsOpen)
            await settle()
            XCTAssertEqual(hosted.shown, Self.head + "#pa|")
            XCTAssertNil(menu, "closing the card asks nothing")
            hosted.type("i")
            await wait("typing asks again") { self.labels == ["#paint"] && self.isSettled }
            hosted.press(.tab)
            await wait("accepted") { self.hosted.model.plainDraft.hasPrefix(Self.head + "#paint") }
            XCTAssertEqual(hosted.writes.count, 0)
            await hosted.close()
        }
    }

    func testAKeySwiftUIReportsUnderTheCardStillCounts() async throws {
        try await open("Fix %sase: Use |", settles: true)
        hosted.typeThenGoTo("x")
        XCTAssertTrue(hosted.model.gotoCardIsOpen)
        hosted.press(.escape)
        await settle()
        XCTAssertEqual(hosted.shown, "Fix %sase: Use x|")
        hosted.moveCaret(to: 13)
        XCTAssertFalse(
            hosted.model.analysisSettledForTesting, "a click in the recipe is read at once")
        await settle()
    }

    // MARK: - The New snippet card over a recipe

    func testTheSnippetCardClosesTheMenuAndEscapeGivesTheRecipeBack() async throws {
        for usesPanelEditor in [false, true] {
            try await open(Self.head + "|", settles: true, usesPanelEditor: usesPanelEditor)
            let snipstop = FakeSnipstop()
            hosted.model.snippetCard.makeClient = { snipstop }
            hosted.type("#p")
            await wait("rows") { self.labels.count == 3 && self.isSettled }
            // The reply to this key lands under the card.
            hosted.type("a")
            hosted.press(.ctrlG)
            hosted.press(.letterT)
            XCTAssertTrue(hosted.model.snippetCardVisible)
            XCTAssertNil(menu)
            await settle()
            XCTAssertNil(menu, "a late reply stays away")
            XCTAssertFalse(store.hasCompletionSession)
            XCTAssertTrue(hosted.model.snippetCardVisible)

            hosted.press(.escape)
            XCTAssertFalse(hosted.model.snippetCardVisible)
            await settle()
            XCTAssertEqual(hosted.shown, Self.head + "#pa|")
            XCTAssertNil(menu, "closing the card asks nothing")
            hosted.type("i")
            await wait("typing asks again") { self.labels == ["#paint"] && self.isSettled }
            hosted.press(.tab)
            await wait("accepted") { self.hosted.model.plainDraft.hasPrefix(Self.head + "#paint") }
            XCTAssertEqual(hosted.writes.count, 0)
            await hosted.close()
        }
    }

    // MARK: - The panel's own editor

    func testBobsRepaintKeepsTheMenuOpenInTheRealEditor() async throws {
        try await open(Self.head + "|", settles: true, usesPanelEditor: true)
        hosted.type("%")
        await wait("rows") { self.labels == ["%effort", "%model"] && self.isSettled }
        var blanks = 0
        let watch = hosted.model.completion.$saseMenu.sink { if $0 == nil { blanks += 1 } }
        // Tokens and highlighting land well after the rows.
        try await Task.sleep(for: .milliseconds(300))
        for key in "mod" {
            hosted.type(String(key))
            await wait("\(key)") { self.labels == ["%model"] && self.isSettled }
        }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(labels, ["%model"])
        XCTAssertEqual(blanks, 0, "rows never blink")
        watch.cancel()
        hosted.press(.left)
        await wait("a real move closes") { self.menu == nil }
    }

    func testAcceptAndSubmitThroughTheRealEditor() async throws {
        try await open(Self.head + "|", settles: true, usesPanelEditor: true)
        hosted.type("#pat")
        await wait("rows") { self.labels == ["#patch"] && self.isSettled }
        hosted.press(.tab)
        await wait("accepted") { self.hosted.model.plainDraft == Self.head + "#patch()" }
        XCTAssertEqual(hosted.shown, Self.head + "#patch(|)")
        await settle()
        XCTAssertNil(menu)
        XCTAssertTrue(hosted.model.isSnippetSessionActive)
        hosted.press(.ctrlSpace)
        await settle()
        XCTAssertTrue(hosted.model.isSnippetSessionActive, "asking keeps the fields")
        await hosted.close()

        // SwiftUI reports the accepted row as a text change after the chord.
        try await open("Fix %sase: %effort:|", settles: true, usesPanelEditor: true)
        hosted.type("h")
        await wait("rows") { self.labels == ["high"] && self.isSettled }
        hosted.press(.ctrlReturn)
        await wait("submitted") { self.hosted.writes.count >= 1 }
        await settle()
        XCTAssertEqual(hosted.writes.count, 1)
        XCTAssertEqual(hosted.writes.first?.hasSuffix("%effort:high"), true)
    }

    // MARK: - Helpers

    private var menu: SaseCompletionMenuPresentation? { hosted.model.completion.saseMenu }
    private var labels: [String] { menu?.rows.map(\.primaryText) ?? [] }
    private var store: SaseLspStore { hosted.store }
    private var isReady: Bool {
        if case .ready = store.state { return true }
        return false
    }

    /// Nothing is on its way: no key, parse, document or reply.
    private var isSettled: Bool {
        hosted.model.analysisSettledForTesting && store.isCompletionSettledForTesting
    }

    private var trace: [[String: Any]] {
        ((try? Data(contentsOf: hosted.trace)) ?? Data()).split(separator: 10).compactMap {
            try? JSONSerialization.jsonObject(with: Data($0)) as? [String: Any]
        }
    }
    private var spawns: Int { trace.filter { $0["method"] as? String == "spawn" }.count }
    /// Each request's trigger context, in order.
    private var requests: [[String: String]] {
        trace.filter { $0["method"] as? String == "textDocument/completion" }.map { entry in
            let context = (entry["params"] as? [String: Any])?["context"] as? [String: Any]
            return (context ?? [:]).mapValues { "\($0)" }
        }
    }
    /// The text the server holds now.
    private var lastDocumentText: String? {
        trace.compactMap { entry -> String? in
            guard let params = entry["params"] as? [String: Any] else { return nil }
            switch entry["method"] as? String {
            case "textDocument/didOpen":
                return (params["textDocument"] as? [String: Any])?["text"] as? String
            case "textDocument/didChange":
                return (params["contentChanges"] as? [[String: Any]])?.first?["text"] as? String
            default: return nil
            }
        }.last
    }

    private func open(
        _ marked: String, server: [String] = [], settles: Bool = false, ready: Bool = true,
        usesPanelEditor: Bool = false
    ) async throws {
        hosted = try Hosted(
            marked, server: ["--catalog"] + server, usesPanelEditor: usesPanelEditor)
        if usesPanelEditor {
            await wait("panel editor") { self.hosted.adoptPanelEditor(marked) }
        }
        guard settles || (ready && marked.contains("sase")) else { return }
        await wait("server ready") { self.isReady && self.store.recipes[1]?.document != nil }
        await wait("settled") { self.isSettled }
    }

    /// Lets a late reply land before asserting that nothing changed.
    private func settle() async {
        await wait("settled") { self.isSettled }
        try? await Task.sleep(for: .milliseconds(120))
    }

    private func wait(
        _ label: String, timeout: TimeInterval = 6, file: StaticString = #filePath,
        line: UInt = #line, _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else {
                XCTFail(
                    "Not met before timeout: \(label). text=\(hosted.text.debugDescription) "
                        + "rows=\(labels) requests=\(requests.count) state=\(store.status) "
                        + "writes=\(hosted.writes.count)", file: file, line: line)
                return
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    private struct Key: Equatable, CustomStringConvertible {
        var description: String { name }
        let name: String
        let code: UInt16
        var characters = ""
        var modifiers: NSEvent.ModifierFlags = []

        static let tab = Key(name: "tab", code: 48, characters: "\t")
        static let escape = Key(name: "escape", code: 53, characters: "\u{1B}")
        static let ctrlBracket = Key(name: "^[", code: 33, characters: "[", modifiers: .control)
        static let ctrlSpace = Key(name: "^space", code: 49, characters: " ", modifiers: .control)
        static let ctrlN = Key(name: "^n", code: 45, characters: "n", modifiers: .control)
        static let ctrlP = Key(name: "^p", code: 35, characters: "p", modifiers: .control)
        static let ctrlF = Key(name: "^f", code: 3, characters: "\u{6}", modifiers: .control)
        static let ctrlShiftF = Key(
            name: "^shift-f", code: 3, characters: "\u{6}", modifiers: [.control, .shift])
        static let ctrlG = Key(name: "^g", code: 5, characters: "\u{7}", modifiers: .control)
        static let letterT = Key(name: "t", code: 17, characters: "t")
        static let delete = Key(name: "delete", code: 51, characters: "\u{7F}")
        static let left = Key(name: "left", code: 123, characters: "\u{F702}")
        static let right = Key(name: "right", code: 124, characters: "\u{F703}")
        static let down = Key(name: "down", code: 125, characters: "\u{F701}")
        static let up = Key(name: "up", code: 126, characters: "\u{F700}")
        static let returnKey = Key(name: "return", code: 36, characters: "\r")
        static let ctrlReturn = Key(
            name: "^return", code: 36, characters: "\r", modifiers: .control)
        static let commandReturn = Key(
            name: "cmd-return", code: 36, characters: "\r", modifiers: .command)
        static let ctrlShiftReturn = Key(
            name: "^shift-return", code: 36, characters: "\r", modifiers: [.control, .shift])
        static let shiftReturn = Key(
            name: "shift-return", code: 36, characters: "\r", modifiers: .shift)
        static let optionReturn = Key(
            name: "option-return", code: 36, characters: "\r", modifiers: .option)

        static func == (lhs: Key, rhs: Key) -> Bool { lhs.name == rhs.name }
    }

    @MainActor
    private final class Hosted {
        let model: CapturePanelModel
        let store: SaseLspStore
        let trace: URL
        private let controller: CapturePanelController
        private var textView = NSTextView()
        /// SwiftUI mirrors its own editor.
        private let usesPanelEditor: Bool
        private let panel: NSPanel
        private let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("sase-menu-\(UUID().uuidString)")
        private var record: URL { directory.appendingPathComponent("bob.record") }

        init(_ marked: String, server: [String], usesPanelEditor: Bool) throws {
            self.usesPanelEditor = usesPanelEditor
            let files = FileManager.default
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures")
            try files.createDirectory(at: directory, withIntermediateDirectories: false)
            trace = directory.appendingPathComponent("sase.trace")
            let sase = directory.appendingPathComponent("sase")
            try """
            #!/bin/sh
            exec /usr/bin/python3 -I "\(fixtures.path)/fake-sase-lsp" --trace "$0.trace" "$@"
            """.write(to: sase, atomically: true, encoding: .utf8)
            try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: sase.path)
            store = SaseLspStore(executableOverride: sase.path, arguments: server + ["lsp"])
            model = CapturePanelModel(
                processClient: BobProcessClient(
                    executablePath: fixtures.appendingPathComponent("fake-bob").path,
                    environment: [
                        "HOME": directory.path, "PATH": "/usr/bin:/bin",
                        "FAKE_BOB_SASE_RECIPES": "1", "FAKE_BOB_PARSE_GRAMMAR": "54",
                        "FAKE_BOB_RECORD_PATH": directory.appendingPathComponent("bob.record").path,
                        // Its dry run is what proves Bob can copy the task text.
                        "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": Self.preview,
                    ]),
                debounceNanoseconds: 0, saseLspStore: store)
            // A submit must not reach Obsidian or the pasteboard.
            model.noteOpener = { _, done in done(nil) }
            model.copyTextPasteboardWrite = { _ in true }
            controller = CapturePanelController(model: model)
            panel = controller.makePanelIfNeeded()
            textView.isEditable = true
            textView.allowsUndo = true
            let caret = (marked as NSString).range(of: "|").location
            textView.string = marked.replacingOccurrences(of: "|", with: "")
            textView.setSelectedRange(NSRange(location: caret, length: 0))
            model.plainDraft = textView.string
            if usesPanelEditor {
                // In a window, so SwiftUI updates, but out of anyone's way.
                panel.alphaValue = 0
                panel.ignoresMouseEvents = true
                panel.orderFrontRegardless()
                return
            }
            panel.contentView = textView
            XCTAssertTrue(panel.makeFirstResponder(textView))
            sync()
        }

        private static let preview = """
            {"ok":true,"dry_run":true,"routed":true,"route":"demo","route_label":"demo.md",\
            "relative_target":"demo.md","target":"/tmp/demo/demo.md","text":"Fix",\
            "task_line":"- [ ] #task Fix","kind":"task","created":"2026-08-14",\
            "placement":"inserted","copy_text":{"supported":true}}
            """

        /// True once SwiftUI has made its editor and it holds the draft.
        func adoptPanelEditor(_ marked: String) -> Bool {
            func editor(in view: NSView?) -> NSTextView? {
                if let text = view as? NSTextView, text.isEditable, !text.isFieldEditor {
                    return text
                }
                return view?.subviews.lazy.compactMap { editor(in: $0) }.first
            }
            guard let found = editor(in: panel.contentView),
                found.string == marked.replacingOccurrences(of: "|", with: "")
            else { return false }
            textView = found
            guard panel.makeFirstResponder(found) else { return false }
            found.setSelectedRange(
                NSRange(location: (marked as NSString).range(of: "|").location, length: 0))
            return true
        }

        func close() async { await quit()?.value }

        /// Hides the panel now. The server quits in the returned task.
        @discardableResult
        func quit() -> Task<Void, Never>? {
            guard FileManager.default.fileExists(atPath: directory.path) else { return nil }
            releaseBob()
            model.closeRetainingDraft()
            panel.orderOut(nil)
            return Task {
                await store.shutdown()
                try? FileManager.default.removeItem(at: directory)
            }
        }

        var text: String { textView.string }
        var shown: String {
            (text as NSString).replacingCharacters(in: textView.selectedRange(), with: "|")
        }
        /// Each real capture's draft. Previews are dry runs.
        var writes: [String] {
            ((try? String(contentsOf: record, encoding: .utf8)) ?? "").split(separator: "\n")
                .map(String.init)
                .filter { $0.hasPrefix("argv=capture --format json") && !$0.contains("--dry-run") }
        }

        func holdBob() {
            FileManager.default.createFile(atPath: record.path + ".hold", contents: nil)
        }
        func releaseBob() { try? FileManager.default.removeItem(atPath: record.path + ".hold") }

        /// One physical key per character. AppKit inserts what routing returns,
        /// and the editor binding mirrors it. SwiftUI may mirror several at once.
        func type(_ keys: String, mirroringEachKey: Bool = true) {
            for key in keys {
                send(
                    Key(
                        name: String(key), code: key == " " ? 49 : 11, characters: String(key),
                        modifiers: "#%:~".contains(key) ? .shift : []),
                    mirrors: mirroringEachKey)
            }
            if !mirroringEachKey { sync() }
        }

        func press(_ key: Key, times: Int = 1) {
            for _ in 0..<times { send(key, mirrors: true) }
        }

        /// Control-Shift-F before SwiftUI's text callback for the last key.
        func typeThenGoTo(_ key: String) {
            send(Key(name: key, code: 11, characters: key), mirrors: false)
            model.attributedDraft = AttributedString(text)
            mirrorSelection()
            press(.ctrlShiftF)
            model.editorTextDidChange(cursorUTF8Offset: caretUTF8)
        }

        /// A native edit no key explains.
        func edit(_ change: (NSTextView) -> Void) {
            change(textView)
            sync()
        }

        func moveCaret(to location: Int) {
            textView.setSelectedRange(NSRange(location: location, length: 0))
            mirrorSelection()
        }

        func adoptModelDraft() {
            textView.string = model.plainDraft
            textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
            sync()
        }

        private func send(_ key: Key, mirrors: Bool) {
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: key.modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                characters: key.characters, charactersIgnoringModifiers: key.characters,
                isARepeat: false, keyCode: key.code)!
            let before = (text, textView.selectedRange())
            if let routed = controller.routeKeyDown(event) {
                switch key.name {
                case "delete": textView.deleteBackward(nil)
                case "left": textView.moveLeft(nil)
                case "right": textView.moveRight(nil)
                default:
                    if key.modifiers.isDisjoint(with: [.control, .command]), key.code != 53 {
                        textView.insertText(
                            routed.characters ?? "", replacementRange: textView.selectedRange())
                    }
                }
            }
            guard mirrors else { return }
            if text != before.0 {
                sync()
            } else if textView.selectedRange() != before.1 {
                mirrorSelection()
            }
        }

        private var caretUTF8: Int? {
            utf8Offset(in: text, utf16Offset: textView.selectedRange().location)
        }

        /// SwiftUI reports the caret first, then the text.
        private func sync() {
            if usesPanelEditor { return }
            model.attributedDraft = AttributedString(text)
            mirrorSelection()
            model.editorTextDidChange(cursorUTF8Offset: caretUTF8)
        }

        private func mirrorSelection() {
            guard !usesPanelEditor, let caretUTF8,
                let index = attributedStringIndex(in: model.attributedDraft, utf8Offset: caretUTF8)
            else { return }
            model.editorSelection = AttributedTextSelection(insertionPoint: index)
            model.editorSelectionDidChange(cursorUTF8Offset: caretUTF8)
        }
    }
}
