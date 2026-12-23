import Foundation
import XCTest

@testable import CaptureCore

/// Clip modifiers on the Mac: which `%c` spans authorize a clipboard read, how
/// the Clip card names a saved clip (`%c:<name>`), and the text it shows for a
/// clip filed as a linked note (`%c!`). Fixtures come from
/// `Scripts/generate-clip-fixtures.sh`.
final class CaptureClipModifierTests: XCTestCase {
    // MARK: - Reading the clipboard

    func testOnlyLiveClipSpansReadTheClipboard() throws {
        for (name, source, reads) in [
            ("live", "live", true),
            ("live-file", "live", true),
            ("pinned", "pinned", false),
            ("pinned-file", "pinned", false),
            ("missing", "pinned", false),
            ("pending", "pending", false),
        ] {
            let parse = try parseFixture("clip-pin-parse-\(name).json")
            XCTAssertEqual(parse.spans.compactMap(\.clip?.source), [source], name)
            XCTAssertEqual(parse.readsLiveClipboard, reads, name)
            XCTAssertTrue(parse.reportsClipDirective, name)
        }
    }

    func testOneLiveClipBesideASavedOneReadsTheClipboard() throws {
        let parse = try parseFixture("clip-pin-parse-mixed.json")

        XCTAssertEqual(parse.spans.compactMap(\.clip?.source), ["pinned", "live"])
        XCTAssertTrue(parse.readsLiveClipboard)
    }

    func testAMalformedTokenReadsNothing() throws {
        let parse = try parseFixture("clip-pin-parse-malformed.json")

        XCTAssertTrue(parse.reportsClipDirective)
        XCTAssertTrue(parse.spans.allSatisfy { $0.clip == nil })
        XCTAssertFalse(parse.readsLiveClipboard)
    }

    func testAnOlderBobWithoutSourcesTreatsEveryClipAsLive() throws {
        XCTAssertTrue(try parseFixture("directive-parse-clip.json").readsLiveClipboard)
        XCTAssertTrue(try parseFixture("directive-parse-clip-count.json").readsLiveClipboard)
        for name in ["bare-percent", "escaped", "literal-percent", "unknown", "note"] {
            XCTAssertFalse(
                try parseFixture("directive-parse-\(name).json").readsLiveClipboard, name)
        }
    }

    func testAnUnknownOrUnreadableSourceNeverReadsTheClipboard() throws {
        for clip in [#"{"source":"cloud"}"#, #"{"source":7}"#, "[]"] {
            let parse = try decodeParse(
                """
                {"ok":true,"schema_version":1,"grammar":58,"input":"a %c","body":"a","mode":"task",
                "needs":[],"diagnostics":[],"spans":[{"start":2,"end":4,"kind":"directive",
                "directive":"clip","clip":\(clip)}]}
                """)
            XCTAssertEqual(parse.spans.count, 1, clip)
            XCTAssertFalse(parse.readsLiveClipboard, clip)
        }
    }

    // MARK: - Saved clips

    func testASavedImageNamesItsTimeAndTarget() throws {
        let card = try card("clip-pin-capture-image.json")

        XCTAssertTrue(card.isPinned)
        XCTAssertEqual(
            card.headerText, "Pinned 2:02 PM · 1 image → under “Fix issue” · task")
        XCTAssertEqual(
            card.accessibilitySummary, "Pinned 2:02 PM, 1 image, under “Fix issue” · task")
        XCTAssertEqual(card.attachmentRows.map(\.savedPath), ["img/shot.png"])
        XCTAssertFalse(card.showsPlaceholder, "a saved clip is read under --no-clip")
        XCTAssertTrue(card.destinations.isEmpty)
    }

    func testASavedClipFromAnotherDayNamesTheDate() throws {
        for (now, expected) in [
            ("2026-10-30T23:59:00Z", "Pinned 2:02 PM"),
            ("2026-10-31T00:01:00Z", "Pinned Oct 30, 2:02 PM"),
            ("2027-01-01T09:00:00Z", "Pinned Oct 30, 2026, 2:02 PM"),
        ] {
            let card = try card("clip-pin-capture-image.json", now: now)
            XCTAssertEqual(
                card.headerText, "\(expected) · 1 image → under “Fix issue” · task", now)
        }
    }

    func testTheSavedTimeFollowsTheTimeZone() throws {
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let card = try card("clip-pin-capture-image.json", timeZone: newYork)

        XCTAssertTrue(card.headerText.hasPrefix("Pinned 10:02 AM · "), card.headerText)
    }

    func testAnUnreadableSaveTimeStillReadsAsPinned() throws {
        let card = try card("clip-pin-capture-image.json") {
            $0.replacingOccurrences(of: "2026-10-30T14:02:00Z", with: "just now")
        }

        XCTAssertTrue(card.isPinned)
        XCTAssertEqual(card.headerText, "Pinned · 1 image → under “Fix issue” · task")
    }

    func testSavedHistoryValuesAreNoLongerTheLatest() throws {
        let card = try card("clip-pin-capture-history.json")

        XCTAssertEqual(
            card.headerText, "Pinned 2:02 PM · 3 clips → under “Fix issue” · task · command")
        XCTAssertEqual(
            card.accessibilitySummary,
            "Pinned 2:02 PM, 3 clips, under “Fix issue” · task · command: 3 lines")
        XCTAssertEqual(
            card.historyEntries.map(\.lines),
            [["\t- newest"], ["\t- ask bob @work"], ["\t- oldest"]])
    }

    func testAMixedItemLabelsEachDestination() throws {
        let card = try card("clip-pin-capture-mixed.json")

        XCTAssertFalse(card.isPinned, "one site still reads the clipboard")
        XCTAssertEqual(card.headerText, "Clipboard · 2 places")
        XCTAssertEqual(
            card.destinations.map(\.text),
            [
                "Pinned 2:02 PM · 1 image → under “Fix issue” · task",
                "Live · 1 line → under “detail” · note",
            ])
        XCTAssertEqual(
            card.accessibilitySummary,
            "Clipboard · 2 places: Pinned 2:02 PM, 1 image, under “Fix issue” · task; "
                + "Live, 1 line, under “detail” · note")
    }

    func testAnUnreadLiveSiteBesideASavedClipSaysSo() throws {
        let card = try card("clip-pin-capture-mixed-not-read.json")

        XCTAssertFalse(card.showsPlaceholder, "the saved clip was read")
        XCTAssertEqual(
            card.destinations.map(\.text),
            [
                "Pinned 2:02 PM · 1 image → under “Fix issue” · task",
                "Live · 1 clip not read → under “detail” · note",
            ])
        XCTAssertEqual(card.attachmentRows.map(\.savedPath), ["img/shot.png"])
    }

    func testAnItemWithOnlySavedClipsReadsAsPinned() throws {
        let card = try card("clip-pin-capture-two.json")

        XCTAssertTrue(card.isPinned)
        XCTAssertEqual(card.headerText, "Pinned · 2 places")
        XCTAssertEqual(
            card.destinations.map(\.text),
            [
                "Pinned 2:02 PM · 1 image → under “Fix issue” · task",
                "Pinned 2:02 PM · Snippet · 42 lines → under “detail” · note",
            ])
        XCTAssertEqual(card.snippets.map(\.preview?.remainingText), ["38 more lines"])
    }

    // MARK: - Text saved as a file

    func testALongSnippetShowsItsOpeningLinesAndTheRest() throws {
        let card = try card("clip-file-capture-long.json", textShownInPlace: true)

        XCTAssertFalse(card.isPinned)
        XCTAssertEqual(card.headerText, "Snippet · 42 lines → under “Fix issue” · task")
        XCTAssertTrue(card.childLines.isEmpty, "Bob's rows show the link")
        let snippet = try XCTUnwrap(card.snippets.first)
        XCTAssertEqual(card.snippets.count, 1)
        XCTAssertEqual(
            snippet.destination, "file/clip-20261030-141500-name-ready-status-age.md")
        XCTAssertEqual(
            snippet.preview?.lines,
            [
                "NAME            READY   STATUS    AGE",
                "worker-1        1/1     Running   1m",
                "worker-2        1/1     Running   2m",
                "worker-3        1/1     Running   3m",
            ])
        XCTAssertEqual(snippet.preview?.remainingText, "38 more lines")
        XCTAssertEqual(
            card.accessibilitySummary,
            "Clipboard snippet to file/clip-20261030-141500-name-ready-status-age.md, "
                + "under “Fix issue” · task. 42 lines: NAME READY STATUS AGE; "
                + "worker-1 1/1 Running 1m; worker-2 1/1 Running 2m; worker-3 1/1 Running 3m; "
                + "38 more lines")
    }

    func testAShortSnippetShowsItsWholeText() throws {
        let card = try card("clip-file-capture-short.json")
        let preview = try XCTUnwrap(card.snippets.first?.preview)

        XCTAssertEqual(card.headerText, "Snippet · 2 lines → under “Fix issue” · task")
        XCTAssertEqual(
            preview.lines,
            ["assertion failed: left == right", "    at tests/cli/capture/clip.rs:88"])
        XCTAssertNil(preview.remainingText)
        XCTAssertEqual(
            preview.spokenText,
            "2 lines: assertion failed: left == right; at tests/cli/capture/clip.rs:88")
    }

    func testASavedSnippetNamesItsTimeAndLength() throws {
        let card = try card("clip-pin-capture-file.json")

        XCTAssertEqual(
            card.headerText, "Pinned 2:02 PM · Snippet · 42 lines → under “Fix issue” · task")
        XCTAssertTrue(
            card.accessibilitySummary.hasPrefix(
                "Pinned 2:02 PM, snippet to file/clip-20261030-141500-name-ready-status-age.md"),
            card.accessibilitySummary)
        XCTAssertEqual(card.snippets.first?.preview?.lines.count, 4)
    }

    func testCountedSnippetsEachShowTheirText() throws {
        let card = try card("clip-file-capture-history.json", textShownInPlace: true)

        XCTAssertTrue(card.snippets.isEmpty, "each entry shows its own")
        XCTAssertEqual(
            card.historyEntries.map(\.modeText), ["snippet · 2 lines", "snippet · 42 lines"])
        XCTAssertEqual(
            card.historyEntries.map(\.snippet?.preview?.remainingText), [nil, "38 more lines"])
        XCTAssertTrue(
            card.accessibilitySummary.contains(
                ". Snippet to file/clip-20261030-141500-assertion-failed-left-right.md, "
                    + "2 lines: assertion failed: left == right; "),
            card.accessibilitySummary)
        XCTAssertTrue(
            card.accessibilitySummary.hasSuffix("; 38 more lines"), card.accessibilitySummary)
    }

    func testSitesSharingOneFileShowItsTextOnce() throws {
        let card = try card("clip-file-capture-sites.json")

        XCTAssertEqual(
            card.destinations.map(\.text),
            [
                "Snippet · 2 lines → under “Fix issue” · task",
                "Snippet · 2 lines → under “detail” · note",
            ])
        XCTAssertEqual(
            card.snippets.map(\.destination),
            ["file/clip-20261030-141500-assertion-failed-left-right.md"])
        XCTAssertEqual(
            card.accessibilitySummary.components(separatedBy: "assertion failed:").count, 2)
    }

    func testTabsKeepTheirColumnsAndBlankLinesKeepTheirRow() throws {
        let card = try card("clip-file-capture-short.json") {
            $0.replacingOccurrences(
                of: #"["assertion failed: left == right","    at tests/cli/capture/clip.rs:88"]"#,
                with: #"["a\tb","","longname\tb"]"#)
        }
        let preview = try XCTUnwrap(card.snippets.first?.preview)

        XCTAssertEqual(preview.lines, ["a       b", "", "longname        b"])
        XCTAssertEqual(preview.countText, "3 lines", "never fewer than the lines shown")
        XCTAssertNil(preview.remainingText)
        XCTAssertEqual(preview.spokenText, "3 lines: a b; longname b")
    }

    func testAnOlderBobWithoutPreviewsKeepsTheLinkCount() throws {
        let card = try card("clip-snippet-long.json")

        XCTAssertEqual(card.headerText, "Snippet · 1 line → under “jot idea”")
        XCTAssertEqual(card.snippets.count, 1)
        XCTAssertNil(card.snippets.first?.preview)
    }

    func testAMalformedPreviewOrPinKeepsTheClip() throws {
        let card = try card("clip-pin-capture-file.json") {
            $0.replacingOccurrences(of: #""total_lines":42"#, with: #""total_lines":"many""#)
                .replacingOccurrences(of: #""name":"text-"#, with: #""label":"text-"#)
        }

        XCTAssertFalse(card.isPinned)
        XCTAssertNil(card.snippets.first?.preview)
        XCTAssertEqual(card.headerText, "Snippet · 1 line → under “Fix issue” · task")
    }

    // MARK: - Helpers

    /// The card for a fixture, as it reads at 2:15 PM on the day it was saved.
    private func card(
        _ name: String,
        textShownInPlace: Bool = false,
        now: String = "2026-10-30T14:15:00Z",
        timeZone: TimeZone = TimeZone(secondsFromGMT: 0)!,
        editing: (String) -> String = { $0 }
    ) throws -> CaptureClipPresentation {
        let original = try fixture(name)
        let text = editing(original)
        let decoded = try JSONDecoder().decode(CaptureCommandResponse.self, from: Data(text.utf8))
        guard case .success(let success) = decoded else {
            throw CocoaError(.coderReadCorrupt)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_US")
        return try XCTUnwrap(
            CaptureClipPresentation(
                capture: success, textShownInPlace: textShownInPlace,
                now: XCTUnwrap(ISO8601DateFormatter().date(from: now)), calendar: calendar))
    }

    private func parseFixture(_ name: String) throws -> CaptureParseResponse {
        try decodeParse(fixture(name))
    }

    private func decodeParse(_ json: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(CaptureParseResponse.self, from: Data(json.utf8))
    }

    private func fixture(_ name: String) throws -> String {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        return try String(contentsOf: fixtures.appendingPathComponent(name), encoding: .utf8)
    }
}
