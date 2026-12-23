import Foundation
import XCTest

@testable import CaptureCore

/// The Obsidian plugin runs the same bytes through its own decisions.
final class SaseCompletionContractTests: XCTestCase {
    private struct Contract: Decodable {
        struct Case: Decodable {
            let before: String
            let cause: String
            let active: Bool
            let silenced: Bool?
            let request: String?
            let shows: Bool
        }
        struct Key: Decodable {
            let span: String?
            let insert: String?
            let pending: Bool
            let `return`: String
            let tab: String
        }
        struct Reply: Decodable {
            let current: Bool
            let matches: Int
            let elapsedMs: Int
            let apply: Bool
        }
        let triggers: [String]
        let cases: [Case]
        let keys: [Key]
        let replies: [Reply]
    }

    private func contract() throws -> Contract {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sase-completion-contract.json")
        return try JSONDecoder().decode(Contract.self, from: Data(contentsOf: url))
    }

    func testRequestAndVisibilityCases() throws {
        let contract = try contract()
        XCTAssertEqual(contract.cases.count, 24)
        for value in contract.cases {
            let decision = SaseCompletionRules.decide(
                before: value.before,
                cause: try XCTUnwrap(SaseCompletionRules.Cause(rawValue: value.cause)),
                active: value.active, silenced: value.silenced ?? false,
                triggers: contract.triggers)
            let request: SaseCompletionRequest? = value.request.map {
                $0 == "explicit" ? .explicit : .automatic($0)
            }
            XCTAssertEqual(decision, .init(request: request, shows: value.shows), "\(value)")
        }
    }

    func testReturnAndTabCases() throws {
        let contract = try contract()
        XCTAssertEqual(contract.keys.count, 8)
        for value in contract.keys {
            let selection = value.span.map {
                SaseCompletionRules.Selection(
                    live: $0, template: value.insert ?? "", isSnippet: true)
            }
            for (key, expected) in [
                (SaseCompletionRules.Key.returnKey, value.return), (.tab, value.tab),
            ] {
                let action = SaseCompletionRules.action(
                    for: key, selection: selection, pending: value.pending)
                XCTAssertEqual(action.rawValue, expected, "\(key) \(value)")
            }
        }
    }

    func testWaitingAcceptCases() throws {
        let contract = try contract()
        XCTAssertEqual(contract.replies.count, 5)
        let paint = try saseItem(["label": "#paint", "textEdit": saseEdit(0, 0, 3, "#paint ")])
        let other = try saseItem(["label": "#patch", "textEdit": saseEdit(0, 0, 3, "#patch ")])
        let live = try SaseMarkedInput("#pa|").snapshot(revision: 2, version: 2)
        let stale = try SaseMarkedInput("#p|").snapshot(revision: 1, version: 1)
        for value in contract.replies {
            let accept = SasePendingAccept(
                row: .init(paint), input: live.input, server: live.server, uri: live.document.uri)
            let outcome = accept.outcome(
                reply: value.current ? live : stale,
                items: [other] + Array(repeating: paint, count: value.matches), live: live,
                elapsed: .milliseconds(value.elapsedMs))
            XCTAssertEqual(outcome == .apply(1), value.apply, "\(value)")
            if !value.apply { XCTAssertEqual(outcome, value.current ? .cancel : .wait) }
        }
    }

    func testPlainTextSuffixAndAdditionalEditsDecideWhetherARowIsFinished() {
        func finished(
            _ live: String, _ template: String, snippet: Bool = false, extra: Bool = false
        ) -> Bool {
            SaseCompletionRules.Selection(
                live: live, template: template, isSnippet: snippet, hasAdditionalEdits: extra
            ).isFinished
        }
        XCTAssertTrue(finished("cost$0", "cost$0"))
        XCTAssertFalse(finished("cost", "cost$0"))
        XCTAssertTrue(finished("#paint", "#paint$1$0", snippet: true))
        XCTAssertFalse(finished("#paint", "#paint(${1:blue})$0", snippet: true))
        XCTAssertFalse(finished("#Paint", "#paint"))
        XCTAssertFalse(finished("#paint", "#paint  "))
        XCTAssertFalse(finished("#paints", "#paint"), "a changed suffix still needs accepting")
        XCTAssertFalse(finished("", "", extra: true))
        // Canonically equal text is still an edit.
        XCTAssertFalse(finished("caf\u{E9}", "cafe\u{301}"))
    }

    func testTokensAndTriggersUseTheTextAsWritten() {
        XCTAssertEqual(SaseCompletionRules.token(in: "🙂 %m:o"), "%m:o")
        XCTAssertEqual(SaseCompletionRules.token(in: "a\u{A0}#p"), "#p")
        XCTAssertEqual(SaseCompletionRules.token(in: "#p\t"), "")
        XCTAssertEqual(
            SaseCompletionRules.lastTrigger(in: "#a:b@c", triggers: ["#", ":", "@"]), "@")
        XCTAssertEqual(SaseCompletionRules.lastTrigger(in: "#\u{301}", triggers: ["#"]), "#")
        XCTAssertNil(SaseCompletionRules.lastTrigger(in: "#p", triggers: []))
        // Before the capabilities arrive nothing automatic can be asked.
        XCTAssertEqual(
            SaseCompletionRules.decide(before: "#p", cause: .typed, active: true, triggers: []),
            .quiet)
    }

    func testAnythingButTheSameInputCancelsAWaitingAccept() throws {
        let paint = try saseItem(["label": "#paint", "textEdit": saseEdit(0, 0, 3, "#paint ")])
        let input = try SaseMarkedInput("#pa|")
        let live = input.snapshot()
        let accept = SasePendingAccept(
            row: .init(paint), input: live.input, server: live.server, uri: live.document.uri)
        func outcome(_ now: SaseCompletionSnapshot) -> SasePendingAccept.Outcome {
            accept.outcome(reply: now, items: [paint], live: now, elapsed: .milliseconds(10))
        }
        XCTAssertEqual(outcome(live), .apply(0))
        XCTAssertEqual(outcome(input.snapshot(version: 2)), .apply(0), "a first sync of this input")
        // Another edit and its undo put the same text and caret back.
        XCTAssertEqual(outcome(input.snapshot(revision: 3, version: 3)), .cancel)
        XCTAssertEqual(outcome(input.snapshot(session: 2)), .cancel, "dismissed or hidden")
        XCTAssertEqual(outcome(input.snapshot(server: 2)), .cancel, "restarted")
        XCTAssertEqual(outcome(input.snapshot(version: 2, project: "demo")), .cancel, "rebound")
        XCTAssertEqual(outcome(try SaseMarkedInput("#|pa").snapshot()), .cancel, "caret moved")
        XCTAssertFalse(
            accept.survives(
                input: live.input, server: 1, uri: live.document.uri, elapsed: .milliseconds(251)))

        // Offsets move while the reply is out. A different insertion is another row.
        let moved = try saseItem(["label": "#paint", "textEdit": saseEdit(0, 4, 7, "#paint ")])
        let changed = try saseItem(["label": "#paint", "textEdit": saseEdit(0, 0, 3, "#paint(")])
        XCTAssertEqual(SaseCompletionIdentity(moved), accept.row)
        XCTAssertNotEqual(SaseCompletionIdentity(changed), accept.row)
    }
}
