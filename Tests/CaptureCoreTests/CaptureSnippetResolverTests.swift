import Foundation
import XCTest

@testable import CaptureCore

final class CaptureSnippetResolverTests: XCTestCase {
    private func entry(
        trigger: String,
        canonical: String? = nil,
        match: SnipstopMatchMode,
        text: String,
        stops: [SnipstopPlannedStop] = [],
        exit: Int? = nil,
        directTab: Bool = true
    ) -> SnipstopExportEntry {
        SnipstopExportEntry(
            trigger: trigger,
            canonical: canonical ?? trigger,
            match: match,
            text: text,
            stopsUTF16: stops,
            exitUTF16: exit ?? text.utf16.count,
            directTab: directTab
        )
    }

    private func snapshot(
        entries: [SnipstopExportEntry]? = nil,
        tabMode: SnipstopCaptureTabMode = .all
    ) -> SnipstopCatalogSnapshot {
        let resolved =
            entries ?? [
                entry(trigger: "demo", match: .word, text: "for example"),
                entry(trigger: "Demo", canonical: "demo", match: .word, text: "For example"),
                entry(trigger: "--", match: .suffix, text: "—", exit: 1),
            ]
        return SnipstopCatalogSnapshot(
            entries: resolved,
            tabMode: tabMode,
            revision: "test",
            source: .snipstop
        )
    }

    private func resolve(
        _ text: String,
        caret: Int? = nil,
        snapshot: SnipstopCatalogSnapshot? = nil,
        parse: CaptureParseResponse? = nil
    ) -> CaptureSnippetEdit? {
        let ns = text as NSString
        return CaptureSnippetResolver.resolve(
            in: text,
            selectedRange: NSRange(location: caret ?? ns.length, length: 0),
            snapshot: snapshot ?? self.snapshot(),
            parse: parse
        )
    }

    func testPositiveProseCases() {
        XCTAssertEqual(resolve("demo")?.replacementText, "for example")
        XCTAssertEqual(resolve("Demo")?.replacementText, "For example")
        XCTAssertEqual(resolve("wait--")?.replacementText, "—")
        XCTAssertEqual(resolve("foo --")?.replacementText, "—")
        XCTAssertEqual(resolve("café--")?.replacementText, "—")
        XCTAssertEqual(resolve("--later", caret: 2)?.replacementText, "—")
        XCTAssertEqual(resolve("🧭 demo")?.replacementText, "for example")
        XCTAssertEqual(resolve("👩‍💻 demo")?.replacementText, "for example")
        XCTAssertEqual(resolve("Parent\nfollow up--")?.replacementText, "—")
        XCTAssertEqual(resolve("Parent\n--later", caret: 9)?.replacementText, "—")
    }

    func testNegativeLexicalAndEligibilityCases() {
        XCTAssertNil(resolve("--"), "bare -- is pomodoro_shift-protected")
        XCTAssertNil(resolve("--3", caret: 2))
        XCTAssertNil(resolve("---"))
        XCTAssertNil(resolve("[[My demo]]"))
        XCTAssertNil(resolve("[[My demo"))
        XCTAssertNil(resolve("((My demo"))
        XCTAssertNil(resolve("🧭 @demo"))
        XCTAssertNil(resolve("#demo"))
        XCTAssertNil(resolve("%demo"))
        XCTAssertNil(resolve("/demo"))
        XCTAssertNil(resolve("foo/demo"))
        XCTAssertNil(resolve("`demo`"))
        XCTAssertNil(resolve("demofoo", caret: 4))
        XCTAssertNil(resolve("foodemo"))
        XCTAssertNil(
            resolve("demo", caret: 4, snapshot: snapshot(tabMode: .off)),
            "tabMode off declines")
        XCTAssertNil(
            resolve(
                "demo",
                snapshot: snapshot(entries: [
                    entry(trigger: "demo", match: .word, text: "for example", directTab: false)
                ])),
            "directTab false declines")
        XCTAssertNil(
            CaptureSnippetResolver.resolve(
                in: "demo",
                selectedRange: NSRange(location: 0, length: 4),
                snapshot: snapshot(),
                parse: nil
            ),
            "non-collapsed selection")
    }

    func testStaleParseMismatchSkipsLayerB() {
        let text = "see demo"
        let span = CaptureSpan(start: 4, end: 8, kind: "route")
        let stale = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: "other",
            body: "other",
            mode: "note",
            spans: [span]
        )
        XCTAssertEqual(
            resolve(text, parse: stale)?.replacementText, "for example")
        let current = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: text,
            body: text,
            mode: "note",
            spans: [span]
        )
        XCTAssertNil(resolve(text, parse: current))
    }

    func testFallbackNSStringAPIProtectsBareShiftAndExpandsProse() {
        let fallback = SnipstopCatalogSnapshot.fallback.entries[0]
        XCTAssertNil(
            CaptureSnippetResolver.resolve(
                in: "--" as NSString,
                selectedRange: NSRange(location: 2, length: 0)))
        let edit = CaptureSnippetResolver.resolve(
            in: "wait--" as NSString,
            selectedRange: NSRange(location: 6, length: 0))
        XCTAssertEqual(
            edit,
            CaptureSnippetEdit(
                replacementRange: NSRange(location: 4, length: 2),
                replacementText: "—",
                resultingSelection: NSRange(location: 5, length: 0),
                entry: fallback,
                stopsUTF16: [],
                exitUTF16: 1
            )
        )
    }

    func testResultingSelectionUsesFirstStop() {
        let stops = [
            SnipstopPlannedStop(index: 1, location: 3, length: 5),
            SnipstopPlannedStop(index: 2, location: 9, length: 3),
        ]
        let snap = snapshot(entries: [
            entry(
                trigger: "demo", match: .word, text: "🧭 outer end", stops: stops,
                exit: 12)
        ])
        let edit = resolve("demo", snapshot: snap)
        XCTAssertEqual(
            edit?.resultingSelection, NSRange(location: 3, length: 5))
        XCTAssertEqual(edit?.stopsUTF16, stops)
        XCTAssertEqual(edit?.exitUTF16, 12)
    }

    func testLongerWordShadowFallsThroughToSuffix() {
        let snap = snapshot(entries: [
            entry(trigger: "foo--", match: .word, text: "foo", directTab: true),
            entry(trigger: "--", match: .suffix, text: "—", exit: 1, directTab: true),
        ])
        XCTAssertEqual(resolve("barfoo--", snapshot: snap)?.replacementText, "—")
    }

    func testAllowlistDisabledWordDoesNotHijackSuffix() {
        let snap = snapshot(entries: [
            entry(trigger: "foo--", match: .word, text: "foo", directTab: false),
            entry(trigger: "--", match: .suffix, text: "—", exit: 1, directTab: true),
        ])
        XCTAssertNil(resolve("foo--", snapshot: snap))
        XCTAssertEqual(resolve("barfoo--", snapshot: snap)?.replacementText, "—")
    }
}
