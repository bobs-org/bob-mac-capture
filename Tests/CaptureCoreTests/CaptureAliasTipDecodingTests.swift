import Foundation
import XCTest

@testable import CaptureCore

final class CaptureAliasTipDecodingTests: XCTestCase {
    private func decode(_ json: String) throws -> CaptureRewriteResponse {
        try JSONDecoder().decode(CaptureRewriteResponse.self, from: Data(json.utf8))
    }

    private func fixture(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(
            contentsOf: root.appendingPathComponent("Tests/Fixtures/\(name)"),
            encoding: .utf8
        )
    }

    private func tipJSON(where phrase: String? = "after a word") -> String {
        let whereFragment: String
        if let phrase {
            whereFragment = ", \"where\": \"\(phrase)\""
        } else {
            whereFragment = ""
        }
        return """
            {"ok": true, "schema_version": 1, \
            "input": "Buy milk @", "text": "Buy milk @", \
            "changed": false, "cursor": 10, "edits": [], \
            "sigil_alias_tip": {"id": "route_after_text", \
            "sigil": "@", "keys": ["."], \
            "range": {"start": 9, "end": 10}\(whereFragment)}}
            """
    }

    func testTipObjectDecodesWithWherePhrase() throws {
        let response = try decode(tipJSON())
        XCTAssertTrue(response.reportsSigilAliasTips)
        XCTAssertEqual(
            response.sigilAliasTip,
            CaptureSigilAliasTip(
                id: "route_after_text",
                sigil: "@",
                keys: ["."],
                range: CaptureRange(start: 9, end: 10),
                positionPhrase: "after a word"
            )
        )
    }

    func testTipWithoutWhereDecodesNilPhrase() throws {
        let response = try decode(tipJSON(where: nil))
        XCTAssertTrue(response.reportsSigilAliasTips)
        XCTAssertEqual(response.sigilAliasTip?.positionPhrase, nil)
    }

    func testExplicitNullMarksTipCapableBob() throws {
        let response = try decode(
            """
            {"ok": true, "schema_version": 1, \
            "input": "Buy milk @", "text": "Buy milk @", \
            "changed": false, "cursor": 10, "edits": [], \
            "sigil_alias_tip": null}
            """
        )
        XCTAssertTrue(response.reportsSigilAliasTips)
        XCTAssertNil(response.sigilAliasTip)
    }

    func testAbsentKeyMarksLegacyBob() throws {
        let response = try decode(
            """
            {"ok": true, "schema_version": 1, \
            "input": "Buy milk @", "text": "Buy milk @", \
            "changed": false, "cursor": 10, "edits": []}
            """
        )
        XCTAssertFalse(response.reportsSigilAliasTips)
        XCTAssertNil(response.sigilAliasTip)
    }

    func testAliasObjectDecodes() throws {
        let response = try decode(
            """
            {"ok": true, "schema_version": 1, \
            "input": "Buy milk .", "text": "Buy milk @", \
            "changed": true, "cursor": 10, "rule": "expand_sigil_alias", \
            "edits": [{"range": {"start": 9, "end": 10}, "replacement": "@"}], \
            "alias": {"id": "route_after_text", "key": ".", "sigil": "@"}}
            """
        )
        XCTAssertEqual(
            response.alias,
            CaptureRewriteAlias(id: "route_after_text", key: ".", sigil: "@")
        )
        XCTAssertFalse(response.reportsSigilAliasTips)
    }

    func testRouteItemStartRewriteFixtureDecodes() throws {
        let response = try decode(fixture("capture-rewrite-sigil-alias-route-item-start.json"))
        XCTAssertEqual(response.input, ".")
        XCTAssertEqual(response.text, "@")
        XCTAssertEqual(response.cursor, 1)
        XCTAssertEqual(response.alias?.id, "route_item_start")
        XCTAssertEqual(response.alias?.key, ".")
        XCTAssertEqual(response.alias?.sigil, "@")
    }

    func testItemStartSlashFixtureDecodesTheHashAlias() throws {
        let response = try decode(fixture("capture-rewrite-slash-alias-item-start.json"))
        XCTAssertEqual(response.text, "#")
        XCTAssertEqual(response.cursor, 1)
        XCTAssertEqual(
            response.alias,
            CaptureRewriteAlias(id: "hash_item_start", key: "/", sigil: "#")
        )
    }

    func testLineStartBackslashFixturesDecodeTheDirectiveAlias() throws {
        let drafts = [
            "capture-rewrite-backslash-alias-item-start.json": "%",
            "capture-rewrite-backslash-alias-item-start-separated-suffix.json": "% stranded",
            "capture-rewrite-backslash-alias-continuation.json": "jot idea\n%",
        ]
        for (name, text) in drafts {
            let response = try decode(fixture(name))
            XCTAssertEqual(response.text, text, name)
            XCTAssertEqual(
                response.alias,
                CaptureRewriteAlias(id: "directive_menu", key: "\\", sigil: "%"),
                name
            )
        }
    }

    func testOlderBobItemStartBackslashFixtureDecodesTheHashAlias() throws {
        let response = try decode(
            fixture("capture-rewrite-backslash-alias-item-start-old-bob.json"))
        XCTAssertEqual(response.text, "#")
        XCTAssertEqual(
            response.alias,
            CaptureRewriteAlias(id: "hash_item_start", key: "\\", sigil: "#")
        )
    }

    func testGrammar43HashItemStartRewriteFixtureDecodesDotKey() throws {
        let response = try decode(fixture("capture-rewrite-dot-alias-item-start.json"))
        XCTAssertEqual(response.input, ".")
        XCTAssertEqual(response.text, "#")
        XCTAssertEqual(response.cursor, 1)
        XCTAssertEqual(response.alias?.id, "hash_item_start")
        XCTAssertEqual(response.alias?.key, ".")
        XCTAssertEqual(response.alias?.sigil, "#")
    }

    func testHashItemStartTipFixtureDecodesSlashKey() throws {
        let response = try decode(fixture("capture-rewrite-alias-tip-hash-item-start-slash.json"))
        XCTAssertEqual(response.sigilAliasTip?.id, "hash_item_start")
        XCTAssertEqual(response.sigilAliasTip?.sigil, "#")
        XCTAssertEqual(response.sigilAliasTip?.keys, ["/"])
        XCTAssertEqual(response.sigilAliasTip?.positionPhrase, "at an item start")
        XCTAssertEqual(CaptureAliasLesson.host(for: "hash_item_start"), .completionList)
    }

    func testItemStartDirectiveTipFixtureNamesTheItemStart() throws {
        let response = try decode(
            fixture("capture-rewrite-alias-tip-directive-item-start.json"))
        XCTAssertEqual(response.sigilAliasTip?.id, "directive_menu")
        XCTAssertEqual(response.sigilAliasTip?.keys, ["\\"])
        XCTAssertEqual(response.sigilAliasTip?.positionPhrase, "at an item start")
    }

    func testGrammar43HashItemStartTipFixtureDecodesDotKey() throws {
        let response = try decode(fixture("capture-rewrite-alias-tip-hash-item-start.json"))
        XCTAssertEqual(response.sigilAliasTip?.id, "hash_item_start")
        XCTAssertEqual(response.sigilAliasTip?.sigil, "#")
        XCTAssertEqual(response.sigilAliasTip?.keys, ["."])
        XCTAssertEqual(response.sigilAliasTip?.positionPhrase, "at an item start")
    }

    func testUnknownTipIDDecodesAndMapsToNilLesson() throws {
        let response = try decode(
            """
            {"ok": true, "schema_version": 1, \
            "input": "Buy milk @", "text": "Buy milk @", \
            "changed": false, "cursor": 10, "edits": [], \
            "sigil_alias_tip": {"id": "future_lesson", \
            "sigil": "@", "keys": ["."], \
            "range": {"start": 9, "end": 10}}}
            """
        )
        XCTAssertTrue(response.reportsSigilAliasTips)
        XCTAssertEqual(response.sigilAliasTip?.id, "future_lesson")
        XCTAssertNil(CaptureAliasLesson.host(for: "future_lesson"))
    }

    func testExplicitNullRoundTripsThroughEncoder() throws {
        let response = CaptureRewriteResponse(
            ok: true,
            schemaVersion: 1,
            input: "Buy milk @",
            text: "Buy milk @",
            changed: false,
            cursor: 10,
            reportsSigilAliasTips: true
        )
        let data = try JSONEncoder().encode(response)
        let raw = String(data: data, encoding: .utf8) ?? ""
        XCTAssertTrue(raw.contains("\"sigil_alias_tip\":null"))
        let decoded = try JSONDecoder().decode(CaptureRewriteResponse.self, from: data)
        XCTAssertTrue(decoded.reportsSigilAliasTips)
        XCTAssertNil(decoded.sigilAliasTip)
    }

    func testLessonHosts() {
        XCTAssertEqual(
            CaptureAliasLesson.host(for: "route_after_text"),
            .completionList
        )
        XCTAssertEqual(CaptureAliasLesson.host(for: "hash_menu"), .completionList)
        XCTAssertEqual(CaptureAliasLesson.host(for: "hash_item_start"), .completionList)
        XCTAssertEqual(
            CaptureAliasLesson.host(for: "directive_menu"),
            .completionList
        )
        XCTAssertEqual(
            CaptureAliasLesson.host(for: "block_id_after_route"),
            .picker
        )
        XCTAssertEqual(CaptureAliasLesson.host(for: "relation"), .picker)
        XCTAssertEqual(CaptureAliasLesson.host(for: "dependency"), .picker)
        XCTAssertEqual(CaptureAliasLesson.host(for: "blocked_task"), .picker)
        XCTAssertTrue(CaptureAliasLesson.isKnown(id: "parent_task"))
        XCTAssertEqual(CaptureAliasLesson.host(for: "parent_task"), .picker)
        XCTAssertTrue(CaptureAliasLesson.isKnown(id: "record_ref"))
        XCTAssertEqual(CaptureAliasLesson.host(for: "record_ref"), .completionList)
        XCTAssertFalse(CaptureAliasLesson.isKnown(id: "nope"))
    }
}
