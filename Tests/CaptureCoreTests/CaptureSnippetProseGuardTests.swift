import Foundation
import XCTest

@testable import CaptureCore

final class CaptureSnippetProseGuardTests: XCTestCase {
    private func word(_ trigger: String = "demo") -> SnipstopExportEntry {
        SnipstopExportEntry(
            trigger: trigger,
            canonical: "demo",
            match: .word,
            text: "for example",
            stopsUTF16: [],
            exitUTF16: 11,
            directTab: true
        )
    }

    private func suffix(_ trigger: String = "--") -> SnipstopExportEntry {
        SnipstopExportEntry(
            trigger: trigger,
            canonical: "--",
            match: .suffix,
            text: "—",
            stopsUTF16: [],
            exitUTF16: 1,
            directTab: true
        )
    }

    private func allows(
        _ text: String,
        trigger: String,
        entry: SnipstopExportEntry,
        parse: CaptureParseResponse? = nil
    ) -> Bool {
        let ns = text as NSString
        let range = ns.range(of: trigger, options: .backwards)
        precondition(range.location != NSNotFound, "missing trigger \(trigger) in \(text)")
        return CaptureSnippetProseGuard.allows(
            text: text, triggerRange: range, entry: entry, parse: parse)
    }

    private func parse(
        input: String,
        mode: String = "note",
        spans: [CaptureSpan] = [],
        items: [CaptureParseItem] = [],
        pomodoroShift: PomodoroShiftSpec? = nil
    ) -> CaptureParseResponse {
        CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: input,
            body: input,
            mode: mode,
            spans: spans,
            items: items,
            pomodoroShift: pomodoroShift
        )
    }

    func testRecipeTintDoesNotVetoTailSnippetsOrLiftTheFenceGuard() {
        let tail = "Draft %sase: demo"
        let tailStart = "Draft %sase: ".utf8.count
        let tailParse = CaptureParseResponse(
            ok: true, schemaVersion: 1, grammar: 52, input: tail,
            body: "Draft", mode: "task",
            spans: [
                CaptureSpan(
                    start: tailStart, end: tail.utf8.count, kind: "sase_block_payload",
                    sasePayloadSource: .init(
                        lineStart: 0, structuralPrefix: "", lineEnding: ""))
            ])
        XCTAssertTrue(allows(tail, trigger: "demo", entry: word(), parse: tailParse))
        XCTAssertFalse(allows(tail, trigger: "%sase", entry: word("%sase"), parse: tailParse))

        let fence = "Draft\n```sase\ndemo\n```"
        let lineStart = "Draft\n```sase\n".utf8.count
        let fenceParse = CaptureParseResponse(
            ok: true, schemaVersion: 1, grammar: 52, input: fence,
            body: "Draft", mode: "task",
            spans: [
                CaptureSpan(
                    start: lineStart, end: lineStart + "demo".utf8.count,
                    kind: "sase_block_payload",
                    sasePayloadSource: .init(
                        lineStart: lineStart, structuralPrefix: "", lineEnding: "\n"))
            ])
        XCTAssertTrue(allows(fence, trigger: "demo", entry: word(), parse: fenceParse))
        XCTAssertFalse(
            allows(fence, trigger: "```sase", entry: word("```sase"), parse: fenceParse))
    }

    func testPositiveProseCases() {
        XCTAssertTrue(allows("demo", trigger: "demo", entry: word()))
        XCTAssertTrue(allows("Demo", trigger: "Demo", entry: word("Demo")))
        XCTAssertTrue(allows("wait--", trigger: "--", entry: suffix()))
        XCTAssertTrue(allows("foo --", trigger: "--", entry: suffix()))
        XCTAssertTrue(allows("café--", trigger: "--", entry: suffix()))
        XCTAssertTrue(allows("--later", trigger: "--", entry: suffix()))
        XCTAssertTrue(allows("🧭 demo", trigger: "demo", entry: word()))
        XCTAssertTrue(allows("👩‍💻 demo", trigger: "demo", entry: word()))
        XCTAssertTrue(allows("(demo", trigger: "demo", entry: word()))
        XCTAssertTrue(allows("\"demo", trigger: "demo", entry: word()))
        XCTAssertTrue(allows("[demo", trigger: "demo", entry: word()))
        XCTAssertTrue(allows("foo [demo]", trigger: "demo", entry: word()))
    }

    func testNegativeLexicalCases() {
        XCTAssertFalse(allows("--", trigger: "--", entry: suffix()))
        XCTAssertFalse(allows("--3", trigger: "--", entry: suffix()))
        XCTAssertFalse(allows("---", trigger: "--", entry: suffix()))
        XCTAssertFalse(allows("[[My demo]]", trigger: "demo", entry: word()))
        XCTAssertFalse(allows("[[My demo", trigger: "demo", entry: word()))
        XCTAssertFalse(allows("[[demo", trigger: "demo", entry: word()))
        XCTAssertFalse(allows("((My demo", trigger: "demo", entry: word()))
        XCTAssertFalse(allows("🧭 @demo", trigger: "demo", entry: word()))
        XCTAssertFalse(allows("#demo", trigger: "demo", entry: word()))
        XCTAssertFalse(allows("%demo", trigger: "demo", entry: word()))
        XCTAssertFalse(allows("/demo", trigger: "demo", entry: word()))
        XCTAssertFalse(allows("foo/demo", trigger: "demo", entry: word()))
        XCTAssertFalse(allows("`demo`", trigger: "demo", entry: word()))
        XCTAssertFalse(
            allows("demofoo", trigger: "demo", entry: word()),
            "right boundary is a letter")
        XCTAssertFalse(
            allows("foodemo", trigger: "demo", entry: word()),
            "left boundary is a letter")
        XCTAssertFalse(allows("  --  ", trigger: "--", entry: suffix()))
        XCTAssertFalse(allows("Parent\n--", trigger: "--", entry: suffix()))
    }

    func testFencedCodeVetoes() {
        let text = "```\ndemo"
        XCTAssertFalse(allows(text, trigger: "demo", entry: word()))
    }

    func testLayerBSemanticSpanVeto() {
        let text = "🧭 @demo"
        // 🧭 is 4 UTF-8 bytes; space is 1; `@demo` is UTF-8 [5, 10) → UTF-16 3.
        let span = CaptureSpan(start: 5, end: 10, kind: "route")
        XCTAssertFalse(
            allows(
                text, trigger: "demo", entry: word(),
                parse: parse(input: text, spans: [span])))
        XCTAssertFalse(
            allows(
                text, trigger: "demo", entry: word(),
                parse: parse(input: "stale", spans: [span])),
            "Layer A still vetoes @demo when parse is stale")
        // Layer A already vetoes `@demo`. A matching parse with a prose-safe
        // token plus a non-neutral span is the Layer B path.
        let prose = "see demo"
        let overlapping = CaptureSpan(start: 4, end: 8, kind: "route")
        XCTAssertFalse(
            allows(
                prose, trigger: "demo", entry: word(),
                parse: parse(input: prose, spans: [overlapping])))
        let malformed = CaptureSpan(start: 99, end: 120, kind: "route")
        XCTAssertTrue(
            allows(
                prose, trigger: "demo", entry: word(),
                parse: parse(input: prose, spans: [malformed])),
            "malformed byte offsets are ignored")
        XCTAssertTrue(
            allows(
                prose, trigger: "demo", entry: word(),
                parse: parse(
                    input: prose,
                    spans: [CaptureSpan(start: 4, end: 8, kind: "bogus-kind")])),
            "neutral spans do not veto")
    }

    func testLayerBPomodoroShiftVeto() {
        XCTAssertFalse(
            allows(
                "wait--", trigger: "--", entry: suffix(),
                parse: parse(input: "wait--", mode: "pomodoro_shift")))
        XCTAssertFalse(
            allows(
                "wait--", trigger: "--", entry: suffix(),
                parse: parse(
                    input: "wait--",
                    pomodoroShift: PomodoroShiftSpec(raw: "--", later: true, units: 1))))
        let item = CaptureParseItem(
            index: 0,
            range: CaptureRange(start: 0, end: 6),
            lineStart: 0,
            lineEnd: 1,
            body: "wait--",
            mode: "pomodoro_shift"
        )
        XCTAssertFalse(
            allows(
                "wait--", trigger: "--", entry: suffix(),
                parse: parse(input: "wait--", items: [item])))
    }
}
