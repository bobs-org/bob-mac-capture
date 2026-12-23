import Foundation
import XCTest

@testable import CaptureCore

/// Line-owned `%c` on the Mac: Bob's per-site `clips[]`, block-row `clip`
/// provenance, and the batch `clip_sha256` decode additively; the Clip card
/// names each site's target, groups several sites into one card, dedupes
/// saved files by path, and drops text Bob's rows already show in place;
/// block rows a clip site wrote carry the clip band and glyph. Fixtures come
/// from `Scripts/generate-directive-fixtures.sh` (real-bob `clip-*.json`).
final class CaptureClipDestinationTests: XCTestCase {
    private let sitesDigest = "c7dba9c05499fa7e42a1c90283ba5c88c1d76f79f29b4fadd05c507d955f6a7f"

    // MARK: - Decoding

    func testClipSitesDecodeInDraftOrderWithBobsTargets() throws {
        let success = try decodeFixture("clip-sites-lines.json")

        XCTAssertEqual(success.clipSHA256, sitesDigest)
        XCTAssertEqual(success.clips.map(\.site), [0, 1])
        XCTAssertEqual(success.clips.map(\.target), ["under “Fix issue”", "under “detail”"])
        XCTAssertEqual(
            success.clips.map(\.anchor),
            [
                CaptureClipAnchor(line: 1, kind: "task", text: "Fix issue"),
                CaptureClipAnchor(line: 2, kind: "note", text: "detail"),
            ])
        XCTAssertEqual(success.clips.map(\.clip.lines), [["\t- hello-clip"], ["\t\t- hello-clip"]])
        // The legacy aggregate keeps every line in draft order.
        XCTAssertEqual(success.clip?.lines, ["\t- hello-clip", "\t\t- hello-clip"])
    }

    func testUnreadSitesCarryNoDigest() throws {
        let success = try decodeFixture("clip-sites-not-read.json")

        XCTAssertNil(success.clipSHA256)
        XCTAssertEqual(success.clips.map(\.clip.status), ["not_read", "not_read"])
        XCTAssertEqual(success.clips.map(\.clip.count), [1, 3])
    }

    func testBlockRowsCarryClipProvenance() throws {
        let success = try decodeFixture("clip-block-rows.json")

        XCTAssertEqual(success.clips.map(\.site), [1])
        XCTAssertEqual(success.clips.first?.anchor?.kind, "requirement")
        let lines = try XCTUnwrap(success.taskBlocks.first?.lines)
        XCTAssertEqual(
            lines.map(\.clip),
            [
                nil, nil,
                CaptureBlockLineClip(item: 0, site: 1),
                CaptureBlockLineClip(item: 0, site: 1),
            ])
        XCTAssertEqual(CaptureClipPresentation.blockClipItems(in: success), [0])
    }

    func testOlderBobOmitsEveryClipSiteField() throws {
        let success = try decodeFixture("clip-history.json")

        XCTAssertTrue(success.clips.isEmpty)
        XCTAssertNil(success.clipSHA256)
        XCTAssertTrue(CaptureClipPresentation.blockClipItems(in: success).isEmpty)
    }

    func testMalformedClipFieldsDegradeIndependently() throws {
        let success = try decodeJSON(
            """
            {"ok":true,"dry_run":true,"routed":false,"route":null,"route_label":"",
            "relative_target":"mac_inbox.md","target":"/tmp/vault/mac_inbox.md","text":"jot idea",
            "task_line":"- [ ] #task jot idea","kind":"task","created":"2026-10-30",
            "scheduled":null,"placement":"inserted","clip_sha256":"--not-a-digest",
            "clip":{"status":"read","mode":"inline","lines":["\\t- a"],"attachments":[],"entries":[]},
            "clips":[{"site":"zero"},{"site":0,"anchor":7,"clip":{"status":"read","mode":"inline",
            "lines":["\\t- a"],"attachments":[],"entries":[]}}],
            "task_blocks":[{"relative_target":"dev.md","route":"dev","line":1,"block_id":"x",
            "text":"X","status_symbol":" ","status_name":"Unknown","created":false,
            "lines":[{"text":"- [ ] X","depth":0,"change":"unchanged","clip":{"item":"bad"}},
            {"text":"\\t- a","depth":1,"change":"added","clip":{"item":0,"site":0}}]}]}
            """)

        XCTAssertNil(success.clipSHA256, "a malformed digest never reaches argv")
        XCTAssertEqual(success.clips.count, 1, "the malformed site drops alone")
        XCTAssertNil(success.clips.first?.anchor)
        XCTAssertEqual(success.clips.first?.target, "")
        XCTAssertEqual(
            success.taskBlocks.first?.lines.map(\.clip),
            [nil, CaptureBlockLineClip(item: 0, site: 0)])
    }

    // MARK: - Clip card

    func testSeveralSitesShareOneGroupedCard() throws {
        let card = try XCTUnwrap(
            CaptureClipPresentation(capture: decodeFixture("clip-sites-lines.json")))

        XCTAssertEqual(card.headerText, "Clipboard · 2 places")
        XCTAssertEqual(
            card.destinations.map(\.text),
            ["1 line → under “Fix issue”", "1 line → under “detail”"])
        XCTAssertEqual(card.childLines, ["\t- hello-clip", "\t\t- hello-clip"])
        XCTAssertFalse(card.isHistory)
        XCTAssertFalse(card.showsPlaceholder)
        XCTAssertEqual(
            card.accessibilitySummary,
            "Clipboard · 2 places: 1 line, under “Fix issue”; 1 line, under “detail”")
    }

    func testSharedImageShowsOneThumbnail() throws {
        let card = try XCTUnwrap(
            CaptureClipPresentation(capture: decodeFixture("clip-sites-image.json")))

        XCTAssertEqual(
            card.destinations.map(\.text),
            ["1 image → under “Fix issue”", "1 image → under “detail”"])
        XCTAssertEqual(card.attachmentRows.map(\.savedPath), ["img/shot.png"])
        XCTAssertTrue(card.attachmentRows.allSatisfy(\.isImage))
    }

    func testDuplicateSavedPathsDedupeOnOneSite() throws {
        let success = try decodeJSON(
            """
            {"ok":true,"dry_run":true,"routed":false,"route":null,"route_label":"",
            "relative_target":"mac_inbox.md","target":"/tmp/vault/mac_inbox.md","text":"jot idea",
            "task_line":"- [ ] #task jot idea","kind":"task","created":"2026-10-30",
            "scheduled":null,"placement":"inserted",
            "clip":{"status":"read","mode":"attachments","lines":["\\t- ![[img/a.png|400]]"],
            "attachments":[
            {"source":"/tmp/a.png","saved":"img/a.png","kind":"image","reused":false},
            {"source":"/tmp/a-copy.png","saved":"img/a.png","kind":"image","reused":true}],
            "entries":[]}}
            """)
        let card = try XCTUnwrap(CaptureClipPresentation(capture: success))

        XCTAssertEqual(card.attachmentRows.map(\.source), ["/tmp/a.png"])
    }

    func testTextShownInPlaceKeepsProvenanceAndMedia() throws {
        let lines = try XCTUnwrap(
            CaptureClipPresentation(
                capture: decodeFixture("clip-sites-lines.json"), textShownInPlace: true))
        XCTAssertEqual(lines.headerText, "Clipboard · 2 places")
        XCTAssertEqual(lines.destinations.count, 2)
        XCTAssertTrue(lines.childLines.isEmpty)
        XCTAssertTrue(lines.topLevelChildLines.isEmpty)

        let image = try XCTUnwrap(
            CaptureClipPresentation(
                capture: decodeFixture("clip-attachments-image.json"), textShownInPlace: true))
        XCTAssertEqual(image.headerText, "Clipboard · 1 image → under “jot idea”")
        XCTAssertTrue(image.childLines.isEmpty)
        XCTAssertEqual(image.attachmentRows.map(\.savedPath), ["img/shot.png"])

        let snippet = try XCTUnwrap(
            CaptureClipPresentation(
                capture: decodeFixture("clip-snippet-heading.json"), textShownInPlace: true))
        XCTAssertTrue(snippet.childLines.isEmpty)
        XCTAssertEqual(
            snippet.snippets, [.init(destination: "file/clip-20261030-091500-heading.md")])
    }

    func testHistoryInPlaceKeepsDividersAndDropsEntryText() throws {
        let card = try XCTUnwrap(
            CaptureClipPresentation(
                capture: decodeFixture("clip-history-attachments.json"),
                textShownInPlace: true))

        XCTAssertEqual(card.historyEntries.map(\.dividerText), ["Entry 1 of 2", "Entry 2 of 2"])
        XCTAssertTrue(card.historyEntries.allSatisfy(\.lines.isEmpty))
        XCTAssertEqual(
            card.historyEntries[0].attachmentRows.map(\.savedPath), ["img/shot.png"],
            "the history entry keeps its own thumbnail")
    }

    func testUnreadSitesListEachTargetBesideThePlaceholder() throws {
        let card = try XCTUnwrap(
            CaptureClipPresentation(capture: decodeFixture("clip-sites-not-read.json")))

        XCTAssertTrue(card.showsPlaceholder)
        XCTAssertEqual(card.placeholderText, "Clipboard not read")
        XCTAssertEqual(card.headerText, "Clipboard · 2 places")
        XCTAssertEqual(
            card.destinations.map(\.text),
            ["1 clip → under “Fix issue”", "3 clips → under “detail”"])
        XCTAssertTrue(card.childLines.isEmpty)
    }

    func testSingleSiteNamesBobsTargetVerbatim() throws {
        // Bob owns the label; the Mac never rewrites it.
        let card = try XCTUnwrap(
            CaptureClipPresentation(capture: decodeFixture("clip-block-rows.json")))

        XCTAssertEqual(card.headerText, "Clipboard · 2 lines → notes on dev")
        XCTAssertTrue(card.destinations.isEmpty)
    }

    func testTextShownInPlaceFollowsRowsOnScreen() throws {
        let rows = try decodeFixture("clip-sites-lines.json")
        XCTAssertTrue(
            CaptureClipPresentation.textShownInPlace(
                capture: rows, itemIndex: 0, previewStackShown: true, blockClipItems: []))
        XCTAssertFalse(
            CaptureClipPresentation.textShownInPlace(
                capture: rows, itemIndex: 0, previewStackShown: false, blockClipItems: []),
            "a hidden stack shows nothing in place")

        let unread = try decodeFixture("clip-sites-not-read.json")
        XCTAssertFalse(
            CaptureClipPresentation.textShownInPlace(
                capture: unread, itemIndex: 0, previewStackShown: true, blockClipItems: []),
            "rows without clip lines show no clip text")

        let block = try decodeFixture("clip-block-rows.json")
        XCTAssertTrue(
            CaptureClipPresentation.textShownInPlace(
                capture: block, itemIndex: 0, previewStackShown: false,
                blockClipItems: CaptureClipPresentation.blockClipItems(in: block)))
        XCTAssertFalse(
            CaptureClipPresentation.textShownInPlace(
                capture: block, itemIndex: 1, previewStackShown: false,
                blockClipItems: CaptureClipPresentation.blockClipItems(in: block)),
            "provenance names its own batch item only")
    }

    // MARK: - Block rows

    func testTaskBlockClipRowsCarryTheBandAndOneGlyph() throws {
        let success = try decodeFixture("clip-block-rows.json")
        let block = try XCTUnwrap(success.taskBlocks.first)
        let presentation = CaptureTaskBlockPresentation(block: block, dryRun: true)

        XCTAssertEqual(presentation.rows.map(\.isClip), [false, false, true, true])
        XCTAssertEqual(presentation.rows.map(\.clipRunStart), [false, false, true, false])
        XCTAssertEqual(presentation.rows[2].spokenContent, "clipboard: - line a")
        XCTAssertTrue(
            presentation.accessibilitySummary.contains(
                "added clipboard: - line a; added clipboard: - line b"),
            presentation.accessibilitySummary)
    }

    func testAdjacentSitesEachOpenTheirOwnClipRun() {
        let first = CaptureBlockLineClip(item: 0, site: 0)
        let second = CaptureBlockLineClip(item: 0, site: 1)

        XCTAssertTrue(CaptureBlockDiffRow.startsClipRun(first, after: nil))
        XCTAssertFalse(CaptureBlockDiffRow.startsClipRun(first, after: first))
        XCTAssertTrue(CaptureBlockDiffRow.startsClipRun(second, after: first))
        XCTAssertFalse(CaptureBlockDiffRow.startsClipRun(nil, after: first))
        XCTAssertFalse(
            CaptureBlockDiffRow(
                content: "plain", depth: 0, change: .added, isHeadline: false, tokens: [],
                clipRunStart: true
            ).clipRunStart,
            "a row without provenance never carries the glyph")
    }

    func testClipChangedNoticeCopy() {
        XCTAssertEqual(CaptureClipChangedNotice.code, "clip_changed")
        XCTAssertEqual(
            CaptureClipChangedNotice.text,
            "Clipboard changed since the preview — review and capture again")
    }

    // MARK: - Helpers

    private enum FixtureError: Error {
        case expectedSuccess
    }

    private func decodeJSON(_ json: String) throws -> CaptureCommandSuccess {
        let decoded = try JSONDecoder().decode(CaptureCommandResponse.self, from: Data(json.utf8))
        guard case .success(let success) = decoded else {
            throw FixtureError.expectedSuccess
        }
        return success
    }

    private func decodeFixture(_ name: String) throws -> CaptureCommandSuccess {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let text = try String(contentsOf: fixtures.appendingPathComponent(name), encoding: .utf8)
        return try decodeJSON(text)
    }
}
