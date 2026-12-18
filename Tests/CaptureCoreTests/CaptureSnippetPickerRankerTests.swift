import Foundation
import XCTest

@testable import CaptureCore

final class CaptureSnippetPickerRankerTests: XCTestCase {
    private func entry(
        trigger: String,
        canonical: String,
        text: String,
        description: String? = nil
    ) -> SnipstopExportEntry {
        SnipstopExportEntry(
            trigger: trigger,
            canonical: canonical,
            match: .word,
            text: text,
            stopsUTF16: [],
            exitUTF16: text.utf16.count,
            directTab: true,
            description: description
        )
    }

    private func catalog() -> [SnipstopExportEntry] {
        [
            entry(trigger: "demo", canonical: "demo", text: "for example"),
            entry(trigger: "Demo", canonical: "demo", text: "For example"),
            entry(trigger: "greet", canonical: "greet", text: "hello there"),
            entry(trigger: "a__b", canonical: "a__b", text: "literal"),
        ]
    }

    func testEmptyQueryReturnsCanonicalRowsSortedAlphabetically() {
        let rows = CaptureSnippetPickerRanker.rank(entries: catalog(), query: "")
        // Grouped by canonical: three canonical rows, not four spellings.
        XCTAssertEqual(rows.map(\.entry.canonical), ["a__b", "demo", "greet"])
        XCTAssertTrue(rows.allSatisfy { $0.match == nil })
    }

    func testGroupsAttachCapitalizedVariant() {
        let rows = CaptureSnippetPickerRanker.rank(entries: catalog(), query: "")
        let demo = rows.first { $0.entry.canonical == "demo" }
        XCTAssertEqual(demo?.capitalizedTrigger, "Demo")
        XCTAssertEqual(demo?.capitalizedText, "For example")
        let greet = rows.first { $0.entry.canonical == "greet" }
        XCTAssertNil(greet?.capitalizedTrigger)
    }

    func testExactBeatsPrefixBeatsBody() {
        var entries = catalog()
        entries.append(
            entry(
                trigger: "em",
                canonical: "em",
                text: "demo inside body"))
        let rows = CaptureSnippetPickerRanker.rank(entries: entries, query: "demo")
        XCTAssertEqual(rows.first?.entry.canonical, "demo")
        XCTAssertEqual(rows.first?.match, .exact)
        let bodyRow = rows.first { $0.entry.canonical == "em" }
        XCTAssertEqual(bodyRow?.match, .body)
        XCTAssertTrue(
            rows.firstIndex(where: { $0.entry.canonical == "em" })!
                > rows.firstIndex(where: { $0.entry.canonical == "demo" })!)
    }

    func testPrefixMatchesTriggerStart() {
        let rows = CaptureSnippetPickerRanker.rank(entries: catalog(), query: "dem")
        XCTAssertEqual(rows.map(\.entry.canonical), ["demo"])
        XCTAssertEqual(rows.first?.match, .prefix)
    }

    func testBodyMatchesTextAndDescription() {
        let rows = CaptureSnippetPickerRanker.rank(entries: catalog(), query: "hello")
        XCTAssertEqual(rows.map(\.entry.canonical), ["greet"])
        XCTAssertEqual(rows.first?.match, .body)
    }

    func testTiesBreakAlphabetically() {
        let entries = [
            entry(trigger: "greet", canonical: "greet", text: "hello"),
            entry(trigger: "demo", canonical: "demo", text: "hello"),
        ]
        let rows = CaptureSnippetPickerRanker.rank(entries: entries, query: "hello")
        XCTAssertEqual(rows.map(\.entry.canonical), ["demo", "greet"])
    }

    func testUppercaseQuerySelectsCapitalizedVariant() {
        let rows = CaptureSnippetPickerRanker.rank(entries: catalog(), query: "Demo")
        let row = try? XCTUnwrap(rows.first)
        XCTAssertEqual(row?.displayTrigger(for: "Demo"), "Demo")
        XCTAssertEqual(row?.displayEntry(for: "Demo").text, "For example")
        XCTAssertEqual(row?.displayTrigger(for: "demo"), "demo")
    }
}
