import Foundation
import XCTest

@testable import CaptureCore

final class CaptureRecordTests: XCTestCase {
    private func fixtureURL(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent(name)
    }

    private func decodeParse(_ name: String) throws -> CaptureParseResponse {
        let data = try Data(contentsOf: fixtureURL(name))
        return try JSONDecoder().decode(CaptureParseResponse.self, from: data)
    }

    private func decodeComplete(_ name: String) throws -> CaptureCompletionResponse {
        let data = try Data(contentsOf: fixtureURL(name))
        return try JSONDecoder().decode(CaptureCompletionResponse.self, from: data)
    }

    private func decodeTargets(_ name: String) throws -> CaptureTargetsResponse {
        let data = try Data(contentsOf: fixtureURL(name))
        return try JSONDecoder().decode(CaptureTargetsResponse.self, from: data)
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let root =
            source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return root.appendingPathComponent("Tests/Fixtures/fake-bob").path
    }

    func testParseIncompleteDecodesRecord() throws {
        let parse = try decodeParse("record-parse-incomplete.json")
        XCTAssertEqual(parse.mode, "record_note")
        XCTAssertEqual(parse.needs, ["record_value"])
        let record = try XCTUnwrap(parse.record)
        XCTAssertEqual(record.recordType, "restaurant")
        XCTAssertEqual(record.label, "Restaurant")
        XCTAssertEqual(record.dir, "eat")
        XCTAssertEqual(record.missing, ["status", "category", "location"])
        XCTAssertEqual(record.assistVersion, 1)
        XCTAssertEqual(
            record.fields.map(\.key).prefix(5),
            ["status", "section", "visibility", "category", "location"])
        XCTAssertEqual(record.fields[0].state, "missing")
        let companions = try XCTUnwrap(record.fields.first(where: { $0.key == "companions" }))
        XCTAssertEqual(companions.state, "default")
        XCTAssertEqual(companions.source, "default")
    }

    func testParseCompleteHasNoMissing() throws {
        let parse = try decodeParse("record-parse-complete.json")
        let record = try XCTUnwrap(parse.record)
        XCTAssertEqual(record.missing, [])
        XCTAssertTrue(record.fields.contains(where: { $0.state == "set" }))
    }

    func testParseRecordCarriesAlbumIdentity() throws {
        let parse = try decodeParse("record-parse-complete.json")
        let album = try XCTUnwrap(parse.record?.album)
        XCTAssertEqual(album.stem, "eat")
        XCTAssertEqual(album.title, "Restaurants")
        XCTAssertEqual(album.owner, "body")
        XCTAssertEqual(album.breadcrumb, ["body", "Restaurants"])
        XCTAssertEqual(album.ownerTrail, ["body"])
    }

    func testBareAlbumRefusalCarriesOneKeyRewrite() throws {
        let parse = try decodeParse("record-parse-bare-album.json")
        XCTAssertNil(parse.record, "a bare album route plans no record")
        let diagnostic = try XCTUnwrap(
            parse.diagnostics.first(where: { $0.code == "album_holds_no_tasks" }))
        XCTAssertEqual(diagnostic.severity, "error")
        XCTAssertTrue(diagnostic.message.contains("@eat/"), diagnostic.message)
        let rewrite = try XCTUnwrap(
            CaptureBareAlbumRefusal.rewrite(in: parse))
        XCTAssertEqual(rewrite.replacement, "@eat/")
        XCTAssertEqual(rewrite.start, 6)
        XCTAssertEqual(rewrite.end, 10)
        XCTAssertFalse(rewrite.label.isEmpty)
    }

    func testBareAlbumRefusalIgnoresOtherDiagnostics() throws {
        let parse = try decodeParse("record-parse-invalid.json")
        XCTAssertNil(CaptureBareAlbumRefusal.rewrite(in: parse))
        XCTAssertNil(CaptureBareAlbumRefusal.rewrite(in: nil))
    }

    func testParseInvalidMarksField() throws {
        let parse = try decodeParse("record-parse-invalid.json")
        let record = try XCTUnwrap(parse.record)
        let status = try XCTUnwrap(record.fields.first(where: { $0.key == "status" }))
        XCTAssertEqual(status.state, "invalid")
        XCTAssertTrue(parse.diagnostics.contains(where: { $0.code == "record_invalid_value" }))
    }

    func testParseOptionalEmptyIsNone() throws {
        let parse = try decodeParse("record-parse-optional-empty.json")
        let record = try XCTUnwrap(parse.record)
        let companions = try XCTUnwrap(record.fields.first(where: { $0.key == "companions" }))
        XCTAssertEqual(companions.state, "none")
        XCTAssertNil(companions.value)
    }

    func testParseExplicitStem() throws {
        let parse = try decodeParse("record-parse-explicit-stem.json")
        let record = try XCTUnwrap(parse.record)
        XCTAssertEqual(record.stem, "custom-stem")
        XCTAssertEqual(record.stemSource, "explicit")
    }

    func testParseUnicodePreservesOffsets() throws {
        let parse = try decodeParse("record-parse-unicode.json")
        let record = try XCTUnwrap(parse.record)
        XCTAssertEqual(record.title, "Café Møø")
        XCTAssertTrue(parse.spans.contains(where: { $0.kind == "record_route" }))
    }

    func testParseMixedItems() throws {
        let parse = try decodeParse("record-parse-mixed.json")
        XCTAssertGreaterThanOrEqual(parse.items.count, 2)
        XCTAssertTrue(parse.items.contains(where: { $0.record != nil }))
    }

    func testMixedIncompleteFixtureKeepsEachRecordScopedToItsItem() throws {
        let parse = try decodeParse("record-parse-mixed-incomplete.json")
        XCTAssertEqual(parse.input.utf8.count, 89)
        XCTAssertEqual(parse.items.count, 2)
        XCTAssertEqual(parse.items[0].record?.missing, [])
        XCTAssertEqual(parse.items[1].range.start, 73)
        XCTAssertEqual(parse.items[1].record?.missing, ["status", "category", "location"])
    }

    func testParseOldBobDecodesWithoutRecord() throws {
        let parse = try decodeParse("record-parse-old-bob.json")
        XCTAssertNil(parse.record)
        XCTAssertEqual(parse.schemaVersion, 1)
    }

    func testGeneratedRecordParseFixturesHaveDisjointSpans() throws {
        let fixtures = fixtureURL(".").deletingLastPathComponent()
        let names = try FileManager.default.contentsOfDirectory(
            at: fixtures,
            includingPropertiesForKeys: nil
        )
        .map(\.lastPathComponent)
        .filter { $0.hasPrefix("record-parse-") && $0.hasSuffix(".json") }
        .sorted()
        var checked = 0
        for name in names {
            if name.contains("old-bob") {
                continue
            }
            if name == "record-parse-mixed-incomplete.json" {
                continue
            }
            let parse = try decodeParse(name)
            XCTAssertNotNil(
                validatedSpanRanges(in: parse.input, spans: parse.spans),
                "\(name) spans must be sorted and disjoint"
            )
            checked += 1
        }
        XCTAssertGreaterThan(checked, 10, "expected generated record-parse fixtures")
    }

    func testRecordValuePreservesScalars() throws {
        let data = Data(
            """
            {
              "key": "vis",
              "label": "Visited",
              "kind": "date",
              "required": false,
              "list": false,
              "state": "set",
              "value": "2026-10-30",
              "display": "2026-10-30",
              "source": "typed",
              "range": {"start": 10, "end": 20}
            }
            """.utf8
        )
        let field = try JSONDecoder().decode(CaptureRecordField.self, from: data)
        XCTAssertEqual(field.value, .string("2026-10-30"))

        let numberField = try JSONDecoder().decode(
            CaptureRecordField.self,
            from: Data(
                """
                {"key":"y","label":"Y","kind":"number","required":false,
                 "list":false,"state":"set","value":0}
                """.utf8
            )
        )
        XCTAssertEqual(numberField.value, .number(0))

        let falseField = try JSONDecoder().decode(
            CaptureRecordField.self,
            from: Data(
                """
                {"key":"f","label":"F","kind":"text","required":false,
                 "list":false,"state":"set","value":false}
                """.utf8
            )
        )
        XCTAssertEqual(falseField.value, .bool(false))

        let listField = try JSONDecoder().decode(
            CaptureRecordField.self,
            from: Data(
                """
                {"key":"c","label":"C","kind":"link","required":false,
                 "list":true,"state":"set","value":["[[kelly]]","[[sam]]"]}
                """.utf8
            )
        )
        XCTAssertEqual(
            listField.value,
            .list([.string("[[kelly]]"), .string("[[sam]]")])
        )

        let nullField = try JSONDecoder().decode(
            CaptureRecordField.self,
            from: Data(
                """
                {"key":"u","label":"U","kind":"url","required":false,
                 "list":false,"state":"none","value":null}
                """.utf8
            )
        )
        XCTAssertNil(nullField.value)
    }

    func testRecordUnknownStateAndKindStayNeutral() throws {
        let field = try JSONDecoder().decode(
            CaptureRecordField.self,
            from: Data(
                """
                {"key":"x","label":"X","kind":"future_kind","required":false,
                 "list":false,"state":"future_state"}
                """.utf8
            )
        )
        XCTAssertEqual(field.kind, "future_kind")
        XCTAssertEqual(field.state, "future_state")
        let row = CaptureRecordRow(field: field)
        XCTAssertEqual(row.stateLabel, "none")
        XCTAssertFalse(row.isOptionalHidden)
    }

    func testRecordMalformedOptionalMetadataDegrades() throws {
        let data = Data(
            """
            {
              "ok": true,
              "schema_version": 1,
              "input": "Ramen Nagi @eat/",
              "body": "Ramen Nagi",
              "mode": "record_note",
              "needs": [],
              "spans": [],
              "diagnostics": [],
              "record": {
                "type": 42,
                "missing": "nope",
                "fields": "nope"
              }
            }
            """.utf8
        )
        let parse = try JSONDecoder().decode(CaptureParseResponse.self, from: data)
        XCTAssertNotNil(parse.record)
        XCTAssertEqual(parse.record?.recordType, "")
        XCTAssertEqual(parse.record?.missing, [])
        XCTAssertEqual(parse.record?.fields, [])
    }

    func testCompletionNamedFieldDecodesMetaAndEdit() throws {
        let response = try decodeComplete("record-complete-named-visited.json")
        XCTAssertEqual(response.context, "record_value")
        let meta = try XCTUnwrap(response.record)
        XCTAssertEqual(meta.recordType, "restaurant")
        XCTAssertEqual(meta.field, "visited")
        XCTAssertEqual(
            meta.fieldDescription,
            "The most recent day we ate here; move it forward after each visit.")
        XCTAssertEqual(meta.assistVersion, 1)
        let edit = try XCTUnwrap(meta.edit)
        XCTAssertEqual(edit.replacement, "\n- visited:: ")
        XCTAssertFalse(edit.continuation.nextMissingField)
        XCTAssertFalse(response.candidates.isEmpty)
        for row in response.candidates {
            XCTAssertNotNil(row.recordContinuation)
        }
    }

    func testCompletionValueCaretRows() throws {
        let response = try decodeComplete("record-complete-value-caret.json")
        XCTAssertEqual(response.context, "record_value")
        let first = try XCTUnwrap(response.candidates.first)
        XCTAssertNotNil(first.recordValue)
        XCTAssertNotNil(first.display)
        XCTAssertNotNil(first.cursorAfter)
        XCTAssertNotNil(first.recordContinuation)
    }

    func testChoiceDescriptionMetadataDecodesAndRemainsOptional() throws {
        let described = try JSONDecoder().decode(
            CaptureCompletionCandidate.self,
            from: Data(
                """
                {"replacement":"glossary","record_value":"glossary","label":"📚 Glossary","description":"Terms and definitions maintained as a memory web.","depth":2,"detail":"in 🧱 What is SASE? › 🧠 Memory"}
                """.utf8
            )
        )
        XCTAssertEqual(described.description, "Terms and definitions maintained as a memory web.")
        XCTAssertEqual(described.depth, 2)
        XCTAssertEqual(described.detail, "in 🧱 What is SASE? › 🧠 Memory")

        let older = try JSONDecoder().decode(
            CaptureCompletionCandidate.self,
            from: Data("{\"replacement\":\"liked\"}".utf8)
        )
        XCTAssertNil(older.description)
        XCTAssertNil(older.depth)

        let meta = try JSONDecoder().decode(
            CaptureRecordCompletionMeta.self,
            from: Data("{\"field\":\"section\",\"field_description\":\"Pick the section whose argument the zettel makes.\"}".utf8)
        )
        XCTAssertEqual(meta.fieldDescription, "Pick the section whose argument the zettel makes.")

        let oldMeta = try JSONDecoder().decode(CaptureRecordCompletionMeta.self, from: Data("{}".utf8))
        XCTAssertNil(oldMeta.fieldDescription)
    }

    func testDescribedChoiceFixturesCoverFlatNestedAndMixedSchemas() throws {
        let flat = try decodeComplete("record-complete-choice-flat.json")
        XCTAssertEqual(flat.context, "record_value")
        XCTAssertEqual(flat.record?.field, "status")
        XCTAssertEqual(
            flat.record?.fieldDescription,
            "Choose whether this place is a plan or one we enjoyed."
        )
        XCTAssertTrue(flat.candidates.allSatisfy { !($0.description ?? "").isEmpty })
        XCTAssertTrue(flat.candidates.allSatisfy { $0.depth == nil || $0.depth == 0 })

        let outline = try decodeComplete("record-complete-choice-outline.json")
        XCTAssertEqual(outline.context, "record_value")
        XCTAssertTrue(outline.candidates.contains { $0.depth == 2 })
        XCTAssertTrue(outline.candidates.allSatisfy { !($0.description ?? "").isEmpty })

        let caret = try decodeComplete("record-complete-choice-outline-caret.json")
        XCTAssertEqual(caret.context, "record_value")
        XCTAssertEqual(caret.record?.field, "section")
        XCTAssertTrue(caret.candidates.contains { $0.depth == 2 })

        let filtered = try decodeComplete("record-complete-choice-outline-filtered.json")
        XCTAssertEqual(filtered.context, "record_value")
        let child = try XCTUnwrap(filtered.candidates.first { $0.depth == 2 })
        XCTAssertEqual(child.detail, "in 🧱 What is SASE? › 🧠 Memory")

        let mixed = try decodeComplete("record-complete-choice-mixed.json")
        XCTAssertEqual(mixed.context, "record_value")
        XCTAssertEqual(mixed.candidates.first?.description, "Available to everyone with the link.")
        XCTAssertNil(
            mixed.candidates.first { $0.replacement.hasSuffix("private") }?.description
        )

        let old = try decodeComplete("record-complete-choice-old-bob.json")
        XCTAssertEqual(old.context, "record_value")
        XCTAssertNil(old.record?.fieldDescription)
        XCTAssertTrue(old.candidates.allSatisfy { $0.description == nil && $0.depth == nil })
    }

    func testCompletionFieldRowsCarryFlags() throws {
        let response = try decodeComplete("record-complete-field.json")
        XCTAssertEqual(response.context, "record_field")
        let status = try XCTUnwrap(response.candidates.first(where: { $0.key == "status" }))
        XCTAssertTrue(status.recordRequired)
        XCTAssertFalse(status.recordList)
        XCTAssertEqual(
            status.description, "Choose whether this place is a plan or one we enjoyed.")
        let companions = try XCTUnwrap(
            response.candidates.first(where: { $0.key == "companions" }))
        XCTAssertTrue(companions.recordList)
        XCTAssertTrue(companions.recordDefaulted)
        XCTAssertEqual(
            companions.description,
            "Who we went with, as note links on top of the Kelly default.")
        let visibility = try XCTUnwrap(
            response.candidates.first(where: { $0.key == "visibility" }))
        XCTAssertNil(visibility.description)
        XCTAssertNotNil(status.recordContinuation)
    }

    func testRecordFieldCandidateDescriptionDecodeToleratesWrongTypes() throws {
        let fixture = try Data(contentsOf: fixtureURL("record-complete-field.json"))
        let baseline = try JSONDecoder().decode(CaptureCompletionResponse.self, from: fixture)
        let expected = try XCTUnwrap(baseline.candidates.first { $0.key == "status" })

        let malformedDescriptions: [Any] = [42, ["x": 1]]
        for malformedDescription in malformedDescriptions {
            var payload = try XCTUnwrap(
                JSONSerialization.jsonObject(with: fixture) as? [String: Any]
            )
            var candidates = try XCTUnwrap(payload["candidates"] as? [[String: Any]])
            let index = try XCTUnwrap(
                candidates.firstIndex { $0["key"] as? String == "status" }
            )
            candidates[index]["description"] = malformedDescription
            payload["candidates"] = candidates

            let data = try JSONSerialization.data(withJSONObject: payload)
            let response = try JSONDecoder().decode(CaptureCompletionResponse.self, from: data)
            XCTAssertEqual(response.context, "record_field")
            let candidate = try XCTUnwrap(response.candidates.first { $0.key == "status" })
            XCTAssertNil(candidate.description)
            XCTAssertEqual(candidate.replacement, expected.replacement)
            XCTAssertEqual(candidate.key, expected.key)
            XCTAssertEqual(candidate.label, expected.label)
            XCTAssertEqual(candidate.kind, expected.kind)
            XCTAssertEqual(candidate.recordRequired, expected.recordRequired)
            XCTAssertEqual(candidate.recordList, expected.recordList)
            XCTAssertEqual(candidate.recordContinuation, expected.recordContinuation)
            XCTAssertEqual(candidate.cursorAfter, expected.cursorAfter)
        }
    }

    func testCompletionRouteRecordRow() throws {
        let response = try decodeComplete("record-complete-route.json")
        let eat = try XCTUnwrap(response.candidates.first(where: { $0.kind == "record" }))
        XCTAssertEqual(eat.route, "eat/")
        XCTAssertEqual(eat.replacement, "eat/")
        XCTAssertEqual(eat.recordType, "restaurant")
        XCTAssertEqual(eat.emoji, "🍽️")
        XCTAssertEqual(eat.count, 9)
        XCTAssertEqual(eat.title, "Restaurants")
        XCTAssertEqual(eat.summary, "Restaurants we have tried or want to try.")
        XCTAssertEqual(eat.owner, "body")
        XCTAssertEqual(eat.breadcrumb, ["body", "Restaurants"])
        let continuation = try XCTUnwrap(eat.recordContinuation)
        XCTAssertFalse(continuation.nextMissingField)
    }

    func testCompletionSectionCreateRow() throws {
        let response = try decodeComplete("record-complete-section-create.json")
        let create = try XCTUnwrap(response.candidates.first(where: { $0.kind == "record_create" }))
        XCTAssertEqual(create.recordType, "restaurant")
        XCTAssertNotNil(create.recordContinuation)
    }

    func testCompletionOldBobDecodesWithoutRecord() throws {
        let response = try decodeComplete("record-complete-old-bob.json")
        XCTAssertNil(response.record)
        XCTAssertEqual(response.candidates.count, 1)
        XCTAssertNil(response.candidates.first?.recordContinuation)
    }

    func testTargetsDecodeRecordMetadata() throws {
        let targets = try decodeTargets("record-targets.json")
        let eat = try XCTUnwrap(targets.targets.first(where: { $0.kind == "record" }))
        XCTAssertEqual(eat.recordType, "restaurant")
        XCTAssertEqual(eat.emoji, "🍽️")
        XCTAssertNotNil(eat.count)
        XCTAssertEqual(eat.title, "Restaurants")
        XCTAssertEqual(eat.summary, "Restaurants we have tried or want to try.")
        XCTAssertEqual(eat.owner, "body")
        XCTAssertEqual(eat.breadcrumb, ["body", "Restaurants"])
    }

    func testTargetsOldBobDecodesWithoutRecord() throws {
        let targets = try decodeTargets("record-targets-old-bob.json")
        XCTAssertTrue(targets.targets.allSatisfy { $0.recordType == nil })
    }

    func testPresentationVisibleAndMore() throws {
        let parse = try decodeParse("record-parse-incomplete.json")
        let presentation = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: parse.input.utf8.count))
        XCTAssertEqual(presentation.firstMissingFieldKey, "status")
        XCTAssertTrue(presentation.visibleRows.contains(where: { $0.key == "status" }))
        XCTAssertTrue(presentation.hiddenOptionalRows.contains(where: { $0.key == "url" }))
        XCTAssertFalse(presentation.displayedRows.contains(where: { $0.key == "url" }))
        let more = CaptureRecordPresentation(
            record: presentation.record,
            itemIndex: presentation.itemIndex,
            rows: presentation.rows,
            activeFieldKey: presentation.activeFieldKey,
            selectedRowKey: presentation.selectedRowKey,
            showsMore: true
        )
        XCTAssertTrue(more.displayedRows.contains(where: { $0.key == "url" }))
    }

    func testPresentationEmptyOptionalCaretExpandsMore() throws {
        let parse = try decodeParse("record-parse-optional-empty.json")
        XCTAssertTrue(parse.items.isEmpty, "single-record drafts use the top-level record")
        let presentation = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: parse.input.utf8.count))

        XCTAssertEqual(presentation.activeFieldKey, "companions")
        XCTAssertEqual(presentation.selectedRowKey, "companions")
        XCTAssertFalse(presentation.showsMore)
        XCTAssertTrue(presentation.isMoreExpanded)
        XCTAssertEqual(presentation.displayedRows, presentation.rows)
        XCTAssertEqual(presentation.displayedRows.filter { $0.key == "companions" }.count, 1)
        XCTAssertEqual(
            presentation.hiddenOptionalRows.map(\.key),
            ["section", "visibility", "occasion", "rating", "companions", "visited", "url"])
        XCTAssertEqual(
            presentation.moreLabel,
            "More (section, visibility, occasion, rating, companions, visited, url)")
    }

    func testPresentationLeavingEmptyOptionalCaretFoldsMore() throws {
        let parse = try decodeParse("record-parse-optional-empty.json")
        let status = try XCTUnwrap(parse.record?.fields.first(where: { $0.key == "status" }))
        let cursor = try XCTUnwrap(status.range).start
        let presentation = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: cursor))

        XCTAssertEqual(presentation.activeFieldKey, "status")
        XCTAssertEqual(presentation.selectedRowKey, "status")
        XCTAssertFalse(presentation.showsMore)
        XCTAssertFalse(presentation.isMoreExpanded)
        XCTAssertEqual(presentation.displayedRows, presentation.visibleRows)
        XCTAssertFalse(presentation.displayedRows.contains(where: { $0.key == "companions" }))
        XCTAssertEqual(
            presentation.moreLabel,
            "More (section, visibility, occasion, rating, companions, visited, url)")

        let expanded = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: cursor, showsMore: true))
        XCTAssertTrue(expanded.isMoreExpanded)
        XCTAssertEqual(expanded.displayedRows, expanded.rows)
    }

    func testPresentationActiveOptionalExpandsRowsInSchemaOrder() throws {
        let parse = try decodeParse("record-parse-incomplete.json")
        let record = try XCTUnwrap(parse.record)
        for showsMore in [false, true] {
            let presentation = CaptureRecordPresentation(
                record: record, activeFieldKey: "url", showsMore: showsMore)
            XCTAssertTrue(presentation.isMoreExpanded)
            XCTAssertEqual(presentation.showsMore, showsMore)
            XCTAssertEqual(presentation.displayedRows, presentation.rows)
            XCTAssertEqual(presentation.displayedRows.map(\.key), record.fields.map(\.key))
            XCTAssertEqual(presentation.displayedRows.filter { $0.key == "url" }.count, 1)
        }
    }

    func testPresentationFirstMiddleLastIntents() throws {
        let first = try decodeComplete("record-complete-next-missing-first.json")
        let firstValue = try XCTUnwrap(first.candidates.first?.recordValue)
        XCTAssertEqual(first.record?.field, "status")
        XCTAssertTrue(firstValue == "to_try" || firstValue == "liked")

        let middle = try decodeComplete("record-complete-next-missing-middle.json")
        XCTAssertEqual(middle.record?.field, "category")

        let last = try decodeComplete("record-complete-next-missing-last.json")
        XCTAssertEqual(last.record?.field, "location")
        XCTAssertNil(last.candidates.first?.recordContinuation)
    }

    func testPresentationTabAndReturnIntents() throws {
        let parse = try decodeParse("record-parse-incomplete.json")
        let presentation = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: parse.input.utf8.count))
        let tab = try XCTUnwrap(presentation.tabIntent)
        if case .requestField(let key, let nextMissing, _) = tab {
            XCTAssertEqual(key, "status")
            XCTAssertTrue(nextMissing)
        } else {
            XCTFail("Expected tab request")
        }
        let ret = presentation.returnIntent
        if case .requestField(let key, _, let needs) = ret {
            XCTAssertEqual(key, "status")
            XCTAssertNotNil(needs)
        } else {
            XCTFail("Expected return request")
        }
    }

    func testFocusStableAcrossRefresh() throws {
        let parse = try decodeParse("record-parse-incomplete.json")
        let presentation = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: parse.input.utf8.count))
        let state = CaptureRecordFocusState(
            draft: "Ramen Nagi @eat/",
            generation: 1,
            sequence: 1,
            clientIdentity: "bob",
            itemIndex: presentation.itemIndex,
            fieldKey: "category",
            showsMore: false,
            selectedRowKey: "category"
        )
        let refreshed = try XCTUnwrap(
            state.refreshed(
                with: presentation,
                draft: "Ramen Nagi @eat/",
                generation: 2,
                sequence: 2,
                clientIdentity: "bob"
            ))
        XCTAssertEqual(refreshed.fieldKey, "category")
        XCTAssertEqual(refreshed.selectedRowKey, "category")
    }

    func testFocusFieldRemovalClearsKey() throws {
        let parse = try decodeParse("record-parse-incomplete.json")
        let presentation = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: parse.input.utf8.count))
        let state = CaptureRecordFocusState(
            draft: "Ramen Nagi @eat/",
            generation: 1,
            sequence: 1,
            clientIdentity: "bob",
            fieldKey: "gone",
            selectedRowKey: "gone"
        )
        let refreshed = try XCTUnwrap(
            state.refreshed(
                with: presentation,
                draft: "Ramen Nagi @eat/",
                generation: 2,
                sequence: 2,
                clientIdentity: "bob"
            ))
        XCTAssertNotEqual(refreshed.fieldKey, "gone")
    }

    func testFocusDoesNotCarryAcrossItemsOfTheSameRecordType() throws {
        let parse = try decodeParse("record-parse-incomplete.json")
        let base = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: parse.input.utf8.count))
        let firstItem = CaptureRecordPresentation(
            record: base.record,
            itemIndex: 0,
            rows: base.rows,
            activeFieldKey: "category",
            selectedRowKey: "category"
        )
        let secondItem = CaptureRecordPresentation(
            record: base.record,
            itemIndex: 1,
            rows: base.rows,
            activeFieldKey: "status",
            selectedRowKey: "status"
        )
        let state = CaptureRecordFocusState(
            draft: "two restaurant items",
            generation: 1,
            sequence: 1,
            clientIdentity: "bob",
            itemIndex: firstItem.itemIndex,
            fieldKey: "category",
            showsMore: true,
            selectedRowKey: "category"
        )

        let refreshed = try XCTUnwrap(
            state.refreshed(
                with: secondItem,
                draft: "two restaurant items",
                generation: 2,
                sequence: 2,
                clientIdentity: "bob"
            ))

        XCTAssertEqual(refreshed.fieldKey, "status")
        XCTAssertEqual(refreshed.selectedRowKey, "status")
        XCTAssertFalse(refreshed.showsMore)
    }

    func testFocusRejectsStaleSequence() throws {
        let parse = try decodeParse("record-parse-incomplete.json")
        let presentation = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: parse.input.utf8.count))
        let state = CaptureRecordFocusState(
            draft: "Ramen Nagi @eat/",
            generation: 2,
            sequence: 5,
            clientIdentity: "bob"
        )
        XCTAssertNil(
            state.refreshed(
                with: presentation,
                draft: "Ramen Nagi @eat/",
                generation: 1,
                sequence: 6,
                clientIdentity: "bob"
            ))
        XCTAssertNil(
            state.refreshed(
                with: presentation,
                draft: "Ramen Nagi @eat/",
                generation: 2,
                sequence: 4,
                clientIdentity: "bob"
            ))
        XCTAssertNil(
            state.refreshed(
                with: presentation,
                draft: "Ramen Nagi @eat/",
                generation: 2,
                sequence: 6,
                clientIdentity: "other"
            ))
    }

    func testCaptureCompletePassesNextMissingArgv() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_CAPTURE_COMPLETE_FIXTURE": "record-complete-next-missing-first.json",
            ]
        )
        let draft = "Ramen Nagi @eat/"
        let response = try await client.captureComplete(
            draft,
            cursor: draft.utf8.count,
            nextMissingField: true
        )
        XCTAssertEqual(response.context, "record_value")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("--next-missing-field"))
        XCTAssertFalse(record.contains("--record-field"))
    }

    func testCaptureCompletePassesNamedFieldArgv() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_CAPTURE_COMPLETE_FIXTURE": "record-complete-named-visited.json",
            ]
        )
        let draft = "Ramen Nagi @eat/"
        let response = try await client.captureComplete(
            draft,
            cursor: draft.utf8.count,
            recordField: "visited"
        )
        XCTAssertEqual(response.record?.field, "visited")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("--record-field visited"))
    }

    func testCaptureCompleteUnsupportedRecordFieldMapsOldBob() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDERR": "error: unexpected argument '--record-field' found",
                "FAKE_BOB_EXIT": "2",
            ]
        )
        do {
            _ = try await client.captureComplete(
                "Ramen Nagi @eat/",
                cursor: 16,
                recordField: "visited"
            )
            XCTFail("Expected unsupportedOption")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertEqual(option, "--record-field")
        } catch {
            XCTFail("Expected unsupportedOption, got \(error)")
        }
    }

    func testCaptureCompleteUnsupportedNextMissingMapsOldBob() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDERR": "error: unexpected argument '--next-missing-field' found",
                "FAKE_BOB_EXIT": "2",
            ]
        )
        do {
            _ = try await client.captureComplete(
                "Ramen Nagi @eat/",
                cursor: 16,
                nextMissingField: true
            )
            XCTFail("Expected unsupportedOption")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertEqual(option, "--next-missing-field")
        } catch {
            XCTFail("Expected unsupportedOption, got \(error)")
        }
    }

    func testRouteCachePreservesRecordRow() throws {
        let targets = try decodeTargets("record-targets.json")
        let eat = try XCTUnwrap(targets.targets.first(where: { $0.kind == "record" }))
        XCTAssertEqual(
            CaptureRecordRouteCache.insertion(for: eat, itemLeading: false),
            "eat/ "
        )
        XCTAssertEqual(CaptureRecordRouteCache.insertion(for: eat, itemLeading: true), "eat/")
        XCTAssertEqual(
            CaptureRecordRouteCache.label(for: eat),
            "🍽️ New restaurant · 10"
        )
        let continuation = try XCTUnwrap(
            CaptureRecordRouteCache.continuation(
                for: eat,
                replacementStart: 1,
                itemLeading: false
            ))
        XCTAssertTrue(continuation.nextMissingField)
        XCTAssertEqual(continuation.cursor, 1 + "eat/ ".utf8.count)
        let itemLeading = try XCTUnwrap(
            CaptureRecordRouteCache.continuation(
                for: eat,
                replacementStart: 1,
                itemLeading: true
            ))
        XCTAssertFalse(itemLeading.nextMissingField)
        XCTAssertEqual(itemLeading.cursor, 1 + "eat/".utf8.count)

        let inbox = try XCTUnwrap(targets.targets.first(where: { $0.kind == "inbox" }))
        XCTAssertEqual(
            CaptureRecordRouteCache.insertion(for: inbox, itemLeading: true),
            "mac_inbox"
        )
        XCTAssertEqual(CaptureRecordRouteCache.label(for: inbox), inbox.label)
        XCTAssertNil(
            CaptureRecordRouteCache.continuation(
                for: inbox,
                replacementStart: 1,
                itemLeading: true
            )
        )
    }

    func testRowAccessibilityLabelAndStateSymbols() throws {
        let missing = CaptureRecordRow(
            key: "status",
            label: "Status",
            kind: "choices",
            required: true,
            state: "missing"
        )
        XCTAssertEqual(missing.accessibilityLabel, "Status, required, missing")
        XCTAssertEqual(missing.stateSymbolName, "circle.inset.filled")

        let optionalMissing = CaptureRecordRow(
            key: "note",
            label: "Note",
            required: false,
            state: "missing"
        )
        XCTAssertEqual(optionalMissing.accessibilityLabel, "Note, optional, missing")
        XCTAssertEqual(optionalMissing.stateSymbolName, "circle")

        let set = CaptureRecordRow(
            key: "category",
            label: "Category",
            required: true,
            state: "set"
        )
        XCTAssertEqual(set.accessibilityLabel, "Category, required, set")
        XCTAssertEqual(set.stateSymbolName, "checkmark.circle.fill")

        let invalid = CaptureRecordRow(
            key: "status",
            label: "Status",
            required: true,
            state: "invalid"
        )
        XCTAssertEqual(invalid.accessibilityLabel, "Status, required, invalid")
        XCTAssertEqual(invalid.stateSymbolName, "exclamationmark.circle.fill")

        let defaulted = CaptureRecordRow(
            key: "companions",
            label: "Companions",
            required: false,
            state: "default",
            source: "default"
        )
        XCTAssertEqual(defaulted.accessibilityLabel, "Companions, optional, default")
        XCTAssertEqual(defaulted.stateSymbolName, "checkmark.circle")

        let none = CaptureRecordRow(
            key: "url",
            label: "Url",
            required: false,
            state: "none"
        )
        XCTAssertEqual(none.accessibilityLabel, "Url, optional, none")
        XCTAssertEqual(none.stateSymbolName, "circle.dashed")

        let unknown = CaptureRecordRow(
            key: "x",
            label: "X",
            required: false,
            state: "future_state"
        )
        XCTAssertEqual(unknown.accessibilityLabel, "X, optional, none")
        XCTAssertEqual(unknown.stateSymbolName, "circle.dashed")
    }

    func testPresentationHeaderPathNotesAndFooterComeFromBob() throws {
        let incomplete = try decodeParse("record-parse-incomplete.json")
        let presentation = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: incomplete, cursor: incomplete.input.utf8.count)
        )
        XCTAssertEqual(presentation.headerTitle, "New restaurant")
        XCTAssertEqual(presentation.headerPath, "eat/ramen_nagi.md")
        XCTAssertEqual(presentation.notesLabel, "0 notes")
        XCTAssertEqual(
            presentation.moreLabel,
            "More (section, visibility, occasion, rating, visited, url)"
        )
        XCTAssertEqual(
            presentation.footerHint,
            "⇥ next field · ⏎ Needs Status · Esc back to draft"
        )

        let complete = try decodeParse("record-parse-complete.json")
        let ready = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: complete, cursor: complete.input.utf8.count)
        )
        XCTAssertEqual(ready.headerTitle, "New restaurant")
        XCTAssertEqual(ready.footerHint, "⇥ next field · ⏎ create · Esc back to draft")
        XCTAssertTrue(ready.hiddenOptionalRows.contains(where: { $0.key == "url" }))

        let untitled = CaptureRecord(
            action: "update",
            label: "Restaurant",
            path: nil,
            notes: 1,
            fields: []
        )
        let update = CaptureRecordPresentation(record: untitled)
        XCTAssertEqual(update.headerTitle, "Restaurant")
        XCTAssertNil(update.headerPath)
        XCTAssertEqual(update.notesLabel, "+1 note")
        XCTAssertEqual(update.moreLabel, "More")
        XCTAssertEqual(update.footerHint, "⇥ next field · ⏎ accept · Esc back to draft")
    }

    func testRecordMatchingUsesTheOwningItemNeverTheFirstRecordGlobally() throws {
        let parse = try decodeParse("record-parse-mixed-incomplete.json")
        let firstValue = try XCTUnwrap(
            parse.spans.first { $0.kind == "record_field_value" && $0.key == "status" }
        )
        let first = try XCTUnwrap(CaptureRecordPresentation.record(matching: firstValue, in: parse))
        XCTAssertEqual(first.missing, [])
        XCTAssertEqual(first.fields.first { $0.key == "status" }?.state, "set")
        XCTAssertEqual(
            CaptureRecordPresentation.field(matching: firstValue, in: first)?.state,
            "set"
        )

        let secondRoute = CaptureSpan(start: 84, end: 89, kind: "record_route")
        let second = try XCTUnwrap(
            CaptureRecordPresentation.record(matching: secondRoute, in: parse)
        )
        XCTAssertEqual(second.missing, ["status", "category", "location"])
        XCTAssertEqual(parse.record?.missing, [])

        let outside = CaptureSpan(start: 200, end: 210, kind: "record_field_value", key: "status")
        XCTAssertNil(CaptureRecordPresentation.record(matching: outside, in: parse))
    }

    func testFieldMatchingFallsBackToRangeWhenSpanKeyIsAbsent() throws {
        let parse = try decodeParse("record-parse-complete.json")
        let record = try XCTUnwrap(parse.record)
        let keyed = CaptureSpan(start: 28, end: 33, kind: "record_field_value", key: "status")
        XCTAssertEqual(CaptureRecordPresentation.field(matching: keyed, in: record)?.key, "status")

        let unkeyed = CaptureSpan(start: 47, end: 52, kind: "record_field_value")
        XCTAssertEqual(
            CaptureRecordPresentation.field(matching: unkeyed, in: record)?.key,
            "category"
        )
    }

    func testCompletionSurfaceAgreesWithRenderedContexts() throws {
        let value = try decodeComplete("record-complete-next-missing-first.json")
        XCTAssertEqual(
            CaptureRecordCompletionSurface.make(
                context: value.context,
                candidateCount: value.candidates.count,
                snapshotCurrent: true,
                isRecordCompletion: true
            ),
            .cardValue
        )
        let field = try decodeComplete("record-complete-field.json")
        XCTAssertEqual(
            CaptureRecordCompletionSurface.make(
                context: field.context,
                candidateCount: field.candidates.count,
                snapshotCurrent: true,
                isRecordCompletion: true
            ),
            .cardField
        )
        let target = try decodeComplete("record-complete-target-create.json")
        XCTAssertEqual(target.context, "record_target")
        XCTAssertFalse(target.candidates.isEmpty)
        XCTAssertEqual(
            CaptureRecordCompletionSurface.make(
                context: target.context,
                candidateCount: target.candidates.count,
                snapshotCurrent: true,
                isRecordCompletion: true
            ),
            .genericFallback
        )
        XCTAssertEqual(
            CaptureRecordCompletionSurface.make(
                context: target.context,
                candidateCount: target.candidates.count,
                snapshotCurrent: false,
                isRecordCompletion: true
            ),
            .none
        )
        XCTAssertTrue(
            CaptureRecordCompletionSurface.make(
                context: value.context,
                candidateCount: value.candidates.count,
                snapshotCurrent: true,
                isRecordCompletion: true
            ).listVisibleOnCard
        )
        XCTAssertTrue(
            CaptureRecordCompletionSurface.make(
                context: target.context,
                candidateCount: target.candidates.count,
                snapshotCurrent: true,
                isRecordCompletion: true
            ).showsGenericFallback
        )

        let recordRef = try decodeComplete("record-complete-record-ref.json")
        let recordRefSurface = CaptureRecordCompletionSurface.make(
            context: recordRef.context,
            candidateCount: recordRef.candidates.count,
            snapshotCurrent: true,
            isRecordCompletion: true
        )
        XCTAssertEqual(recordRefSurface, .recordRefList)
        XCTAssertTrue(recordRefSurface.showsGenericFallback)
        XCTAssertTrue(recordRefSurface.tabAcceptsVisibleList)
        XCTAssertFalse(recordRefSurface.listVisibleOnCard)
        XCTAssertEqual(
            CaptureRecordCompletionSurface.make(
                context: recordRef.context,
                candidateCount: recordRef.candidates.count,
                snapshotCurrent: false,
                isRecordCompletion: true
            ),
            .none
        )
    }

    func testEditorListsOwnTheSlotWithoutARecordCompletionSnapshot() throws {
        for action in ["create", "update"] {
            let response = try decodeComplete("record-complete-\(action)-note.json")
            XCTAssertEqual(response.context, "wikilink_note")
            XCTAssertNil(response.record)
            XCTAssertFalse(response.candidates.isEmpty)
            let surface = CaptureRecordCompletionSurface.make(
                context: response.context,
                candidateCount: response.candidates.count,
                snapshotCurrent: false,
                isRecordCompletion: false,
                editorListVisible: true
            )
            XCTAssertEqual(surface, .editorList)
            XCTAssertTrue(surface.showsGenericFallback)
            XCTAssertTrue(surface.tabAcceptsVisibleList)
            XCTAssertFalse(surface.listVisibleOnCard)
            XCTAssertEqual(
                CaptureRecordCompletionSurface.make(
                    context: response.context,
                    candidateCount: response.candidates.count,
                    snapshotCurrent: true,
                    isRecordCompletion: false
                ),
                .none
            )
        }
        XCTAssertTrue(CaptureRecordCompletionSurface.cardField.tabAcceptsVisibleList)
        XCTAssertTrue(CaptureRecordCompletionSurface.cardValue.tabAcceptsVisibleList)
        XCTAssertFalse(CaptureRecordCompletionSurface.genericFallback.tabAcceptsVisibleList)
        XCTAssertFalse(CaptureRecordCompletionSurface.none.tabAcceptsVisibleList)
        // A stale record list cannot become an editor list.
        XCTAssertEqual(
            CaptureRecordCompletionSurface.make(
                context: "record_value",
                candidateCount: 2,
                snapshotCurrent: false,
                isRecordCompletion: true,
                editorListVisible: true
            ),
            .none
        )
    }

    func testFooterMessageTreatsReadyAsOrdinaryHint() {
        let hint = "⇥ next field · ⏎ Needs Status · Esc back to draft"
        let ready = CaptureRecordFooterMessage.copy(
            statusText: "Ready",
            statusIsRefusal: false,
            errorDiagnostic: nil,
            footerHint: hint
        )
        XCTAssertEqual(ready.text, hint)
        XCTAssertFalse(ready.isRefusal)
        XCTAssertTrue(CaptureRecordFooterMessage.isOrdinaryStatus("Target cache stale"))
        XCTAssertTrue(CaptureRecordFooterMessage.isOrdinaryStatus("Capturing\u{2026}"))
        XCTAssertTrue(CaptureRecordFooterMessage.isSupersedable("Needs Status"))

        for status in ["Restored canceled draft", "Inserted ✅ Watched", "Similar tasks changed"] {
            let informational = CaptureRecordFooterMessage.copy(
                statusText: status,
                statusIsRefusal: false,
                errorDiagnostic: nil,
                footerHint: hint
            )
            XCTAssertEqual(informational.text, hint, status)
            XCTAssertFalse(informational.isRefusal, status)
        }

        let needs = CaptureRecordFooterMessage.copy(
            statusText: "Needs Status",
            statusIsRefusal: true,
            errorDiagnostic: nil,
            footerHint: hint
        )
        XCTAssertEqual(needs.text, "Needs Status")
        XCTAssertTrue(needs.isRefusal)

        let diagnosticOverInfo = CaptureRecordFooterMessage.copy(
            statusText: "Restored canceled draft",
            statusIsRefusal: false,
            errorDiagnostic: "status is not a valid value",
            footerHint: hint
        )
        XCTAssertEqual(diagnosticOverInfo.text, "status is not a valid value")
        XCTAssertTrue(diagnosticOverInfo.isRefusal)
    }

    func testARootFieldShowsItsListAsAnAreaFieldDoes() {
        for kind in ["choices", "area", "root"] {
            XCTAssertTrue(CaptureRecordRow(key: "k", label: "K", kind: kind).picksFromList, kind)
        }
        XCTAssertFalse(CaptureRecordRow(key: "k", label: "K", kind: "text").picksFromList)
    }

    func testValueModePrefersDisplayOverChoiceCapsules() throws {
        let liked = try decodeParse("record-parse-status-liked.json")
        let likedStatus = try XCTUnwrap(
            liked.record?.fields.first { $0.key == "status" }.map(CaptureRecordRow.init(field:))
        )
        XCTAssertEqual(likedStatus.state, "set")
        XCTAssertEqual(likedStatus.display, "Liked")
        XCTAssertEqual(likedStatus.choices.count, 2)
        XCTAssertEqual(
            likedStatus.valueMode(hasCandidates: false, hasDiagnostic: false),
            .display
        )
        XCTAssertEqual(
            likedStatus.valueMode(hasCandidates: true, hasDiagnostic: false),
            .candidates
        )

        let missing = try decodeParse("record-parse-incomplete.json")
        let missingStatus = try XCTUnwrap(
            missing.record?.fields.first { $0.key == "status" }.map(CaptureRecordRow.init(field:))
        )
        XCTAssertEqual(missingStatus.state, "missing")
        XCTAssertNil(missingStatus.display)
        XCTAssertEqual(
            missingStatus.valueMode(hasCandidates: false, hasDiagnostic: false),
            .choices
        )

        let invalid = try decodeParse("record-parse-invalid.json")
        let invalidStatus = try XCTUnwrap(
            invalid.record?.fields.first { $0.key == "status" }.map(CaptureRecordRow.init(field:))
        )
        XCTAssertEqual(invalidStatus.state, "invalid")
        XCTAssertNil(invalidStatus.display)
        XCTAssertEqual(
            invalidStatus.valueMode(hasCandidates: false, hasDiagnostic: true),
            .choices
        )

        let defaultLink = CaptureRecordRow(
            key: "wiki",
            label: "Wiki",
            kind: "link",
            state: "default",
            display: "[[abby]]",
            source: "default"
        )
        XCTAssertEqual(
            defaultLink.valueMode(hasCandidates: false, hasDiagnostic: false),
            .display
        )

        let changed = CaptureRecordRow(
            key: "status",
            label: "Status",
            kind: "choices",
            state: "set",
            display: "✅ Watched",
            beforeDisplay: "🔖 To watch",
            choices: [
                CaptureRecordChoice(value: "to_watch", label: "To watch"),
                CaptureRecordChoice(value: "watched", label: "Watched"),
            ]
        )
        XCTAssertEqual(
            changed.valueMode(hasCandidates: false, hasDiagnostic: false),
            .changed
        )
        XCTAssertEqual(
            changed.valueMode(hasCandidates: true, hasDiagnostic: true),
            .candidates
        )
    }

    func testRouteAdornmentsUseOwningItemEmojiAndSkipMissingMetadata() throws {
        let two = try decodeParse("record-parse-two-records.json")
        let adornments = CaptureRecordRouteAdornment.all(in: two)
        XCTAssertEqual(adornments.map(\.emoji), ["🍽️", "🎙️"])
        XCTAssertEqual(adornments.count, 2)

        let unicode = try decodeParse("record-parse-unicode.json")
        let cafe = try XCTUnwrap(CaptureRecordRouteAdornment.all(in: unicode).first)
        XCTAssertEqual(cafe.start, ("Café Møø " as String).utf8.count)
        XCTAssertEqual(cafe.emoji, "🍽️")
        let origin = try XCTUnwrap(
            CaptureMonospaceGlyphOrigin.wrappingOrigin(
                utf8Offset: cafe.start,
                in: unicode.input,
                charsPerLine: 80
            )
        )
        XCTAssertEqual(origin.line, 0)
        XCTAssertEqual(origin.column, ("Café Møø " as String).count)

        var noEmoji = try decodeParse("record-parse-incomplete.json")
        noEmoji = CaptureParseResponse(
            ok: noEmoji.ok,
            schemaVersion: noEmoji.schemaVersion,
            input: noEmoji.input,
            body: noEmoji.body,
            mode: noEmoji.mode,
            spans: noEmoji.spans,
            record: CaptureRecord(
                action: noEmoji.record?.action ?? "create",
                recordType: noEmoji.record?.recordType ?? "",
                label: noEmoji.record?.label ?? "",
                emoji: nil,
                dir: noEmoji.record?.dir ?? "",
                fields: noEmoji.record?.fields ?? []
            )
        )
        XCTAssertTrue(CaptureRecordRouteAdornment.all(in: noEmoji).isEmpty)
    }

    func testWrappingOriginRejectsMidCharacterAndWrapsLines() {
        let cafe = "Café Møø @eat/"
        // é occupies UTF-8 bytes 3-4; offset 4 is mid-character.
        XCTAssertNil(
            CaptureMonospaceGlyphOrigin.wrappingOrigin(
                utf8Offset: 4,
                in: cafe,
                charsPerLine: 80
            )
        )
        let origin = CaptureMonospaceGlyphOrigin.wrappingOrigin(
            utf8Offset: 11,
            in: "Ramen Nagi @eat/",
            charsPerLine: 8
        )
        XCTAssertEqual(origin, CaptureMonospaceGlyphOrigin(line: 1, column: 3))
        let newline = CaptureMonospaceGlyphOrigin.wrappingOrigin(
            utf8Offset: 17,
            in: "Ramen Nagi @eat/\n- ",
            charsPerLine: 80
        )
        XCTAssertEqual(newline, CaptureMonospaceGlyphOrigin(line: 1, column: 0))
    }

    func testCurrentValueNamedEditKeepsTheTypedSpelling() throws {
        let response = try decodeComplete("record-complete-named-status-current.json")
        XCTAssertEqual(response.context, "record_value")
        XCTAssertEqual(response.record?.field, "status")
        let edit = try XCTUnwrap(response.record?.edit)
        XCTAssertEqual(edit.replacement, "liked")
        XCTAssertFalse(edit.continuation.nextMissingField)
    }

    func testCategoryManyHasAtLeastSevenValues() throws {
        let response = try decodeComplete("record-complete-category-many.json")
        XCTAssertEqual(response.context, "record_value")
        XCTAssertGreaterThanOrEqual(response.candidates.count, 7)
        XCTAssertEqual(response.record?.field, "category")
        XCTAssertTrue(
            response.candidates.contains { $0.recordValue == "Cafe" },
            "category suggestions still include Cafe")
    }

    func testRecordAssistMapsCreateRouteWithoutNextMissingToTarget() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_ASSIST": "1",
            ]
        )
        let draft = "Ramen Nagi @eat/"
        let target = try await client.captureComplete(draft, cursor: draft.utf8.count)
        XCTAssertEqual(target.context, "record_target")
        XCTAssertFalse(target.candidates.isEmpty)
        let firstMissing = try await client.captureComplete(
            draft,
            cursor: draft.utf8.count,
            nextMissingField: true
        )
        XCTAssertEqual(firstMissing.context, "record_value")
        XCTAssertEqual(firstMissing.record?.field, "status")
        let fieldDraft = "Ramen Nagi @eat/\n- "
        let fields = try await client.captureComplete(
            fieldDraft,
            cursor: fieldDraft.utf8.count
        )
        XCTAssertEqual(fields.context, "record_field")
    }

    func testRecordRefStringGroupAndGroupKeyDoNotDropTheCandidateList() throws {
        let plus = try decodeComplete("record-complete-record-ref.json")
        XCTAssertEqual(plus.context, "record_ref")
        XCTAssertEqual(plus.initialSelection, "none")
        XCTAssertTrue(plus.opensWithoutSelection)
        XCTAssertEqual(plus.candidates.count, 8)
        XCTAssertEqual(plus.candidates.first?.stem, "burger_joint")
        XCTAssertTrue(plus.candidates.contains(where: { $0.stem == "ninja_sushi" }))

        let response = try decodeComplete("record-complete-record-ref-exact.json")
        XCTAssertEqual(response.context, "record_ref")
        XCTAssertEqual(response.initialSelection, "none")
        XCTAssertTrue(response.opensWithoutSelection)
        XCTAssertNil(response.picker)
        XCTAssertNil(response.autoApply)
        XCTAssertEqual(response.candidates.count, 1)
        let candidate = try XCTUnwrap(response.candidates.first)
        XCTAssertEqual(candidate.recordGroup?.key, "liked")
        XCTAssertEqual(candidate.recordGroup?.label, "Liked")
        XCTAssertEqual(candidate.group, "Liked")
        XCTAssertEqual(candidate.groupKey, "liked")
        XCTAssertEqual(candidate.replacement, "+ninja_sushi")
        XCTAssertEqual(candidate.title, "Ninja Sushi")
        XCTAssertFalse(candidate.alreadyLinked)
        XCTAssertEqual(
            CaptureRecordCompletionSurface.make(
                context: response.context,
                candidateCount: response.candidates.count,
                snapshotCurrent: true,
                isRecordCompletion: true
            ),
            .recordRefList
        )
    }

    func testRecordRefMixedGroupObjectAndStringStillDecodes() throws {
        let response = try decodeComplete("record-complete-record-ref-group-mixed.json")
        XCTAssertEqual(response.candidates.count, 2)
        XCTAssertEqual(response.candidates[0].recordGroup?.key, "__needs__")
        XCTAssertEqual(response.candidates[0].group, "__needs__")
        XCTAssertNil(response.candidates[1].recordGroup)
        XCTAssertEqual(response.candidates[1].group, "all")
    }

    func testParseRecordLinksStayOffDisplayedRows() throws {
        let parse = try decodeParse("record-parse-record-ref.json")
        let record = try XCTUnwrap(parse.record)
        XCTAssertEqual(record.links.map(\.stem), ["ninja_sushi"])
        XCTAssertEqual(record.links.first?.title, "Ninja Sushi")
        XCTAssertEqual(record.links.first?.path, "eat/ninja_sushi.md")
        let span = try XCTUnwrap(parse.spans.first { $0.kind == "record_ref" })
        XCTAssertEqual(span.state, "resolved")
        XCTAssertEqual(span.path, "eat/ninja_sushi.md")
        let presentation = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: parse.input.utf8.count)
        )
        XCTAssertEqual(
            presentation.displayedRows.map(\.key),
            ["status", "category", "location"]
        )
        XCTAssertFalse(presentation.displayedRows.contains(where: { $0.key == "links" }))
        let links = try XCTUnwrap(presentation.linksRow)
        XCTAssertEqual(links.display, "🔗 Links → ⚓ Ninja Sushi")
        XCTAssertEqual(links.successCopy, "🔗 1 link → Ninja Sushi")
        XCTAssertFalse(links.refused)
    }

    func testParseRecordRefUnknownDiagnosticBecomesRefusalChips() throws {
        let parse = try decodeParse("record-parse-record-ref-unknown.json")
        let presentation = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: parse.input.utf8.count)
        )
        XCTAssertEqual(presentation.displayedRows.map(\.key), ["status", "category", "location"])
        let links = try XCTUnwrap(presentation.linksRow)
        XCTAssertTrue(links.refused)
        XCTAssertEqual(
            links.chips,
            ["no record `missing_record` in this album Write `\\+missing_record` to keep it as text"]
        )
        XCTAssertEqual(links.display, "🔗 Links")
    }

    func testRecordLinkDiagnosticsStayWithTheirRecordItem() throws {
        let base = try decodeParse("record-parse-record-ref-unknown.json")
        let record = try XCTUnwrap(base.record)
        let input = String(repeating: "x", count: 80)
        let first = CaptureParseItem(
            index: 0,
            range: CaptureRange(start: 0, end: 30),
            lineStart: 0,
            lineEnd: 0,
            body: "first",
            mode: "record_update",
            record: record
        )
        let second = CaptureParseItem(
            index: 1,
            range: CaptureRange(start: 40, end: 70),
            lineStart: 1,
            lineEnd: 1,
            body: "second",
            mode: "record_update",
            record: record
        )
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: input,
            body: input,
            mode: "record_update",
            diagnostics: [
                CaptureDiagnostic(
                    severity: "error",
                    code: "record_ref_first",
                    message: "first refusal",
                    range: CaptureRange(start: 10, end: 20)
                ),
                CaptureDiagnostic(
                    severity: "error",
                    code: "record_ref_second",
                    message: "second refusal",
                    range: CaptureRange(start: 50, end: 60)
                ),
            ],
            items: [first, second]
        )

        let firstLinks = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: 15)?.linksRow)
        XCTAssertEqual(firstLinks.chips, ["first refusal"])
        let secondLinks = try XCTUnwrap(
            CaptureRecordPresentation.make(parse: parse, cursor: 55)?.linksRow)
        XCTAssertEqual(secondLinks.chips, ["second refusal"])
    }

    func testRecordLinksCopyUsesBobTextVerbatim() {
        XCTAssertEqual(
            CaptureRecordLinksCopy.cardDisplay(titles: ["Pizza", "Café Møø"]),
            "🔗 Links → ⚓ Pizza, ⚓ Café Møø"
        )
        let links = [CaptureRecordLink(stem: "pizza", path: "eat/pizza.md", title: "Pizza")]
        let row = CaptureRecordLinksCopy.makeRow(
            links: links,
            linksCopy: "Bob says this exact copy",
            diagnostics: []
        )
        XCTAssertEqual(row?.successCopy, "Bob says this exact copy")
        let noCopy = CaptureRecordLinksCopy.makeRow(links: links, diagnostics: [])
        XCTAssertNil(noCopy?.successCopy)
    }

    func testRuleFilledParseDecodesRuleBy() throws {
        let parse = try decodeParse("record-parse-rule-filled.json")
        let record = try XCTUnwrap(parse.record)
        let category = try XCTUnwrap(record.fields.first(where: { $0.key == "category" }))
        XCTAssertEqual(category.source, "rule")
        let origin = try XCTUnwrap(category.ruleBy)
        XCTAssertEqual(origin.field, "status")
        XCTAssertEqual(origin.fieldLabel, "Status")
        XCTAssertEqual(origin.choice, "liked")
        XCTAssertEqual(origin.choiceLabel, "Liked")
        let location = try XCTUnwrap(record.fields.first(where: { $0.key == "location" }))
        XCTAssertEqual(location.source, "rule")
        XCTAssertTrue(location.required)
        XCTAssertEqual(location.ruleBy?.choiceLabel, "Liked")
        let categoryRow = CaptureRecordRow(field: category)
        XCTAssertEqual(categoryRow.ruleAttribution, "from Liked")
        XCTAssertTrue(categoryRow.required)
        XCTAssertEqual(categoryRow.state, "set")
        XCTAssertFalse(categoryRow.isConditionallyRequired)
        let locationRow = CaptureRecordRow(field: location)
        XCTAssertEqual(locationRow.ruleAttribution, "from Liked")
        XCTAssertTrue(locationRow.isConditionallyRequired)
    }

    func testOldBobParseOmitsRuleBy() throws {
        let parse = try decodeParse("record-parse-incomplete.json")
        let record = try XCTUnwrap(parse.record)
        XCTAssertTrue(record.fields.allSatisfy { $0.ruleBy == nil })
        let rows = record.fields.map(CaptureRecordRow.init(field:))
        XCTAssertTrue(rows.allSatisfy { !$0.isRuleFilled })
        XCTAssertTrue(rows.allSatisfy { $0.ruleAttribution == nil })
        XCTAssertTrue(rows.allSatisfy { !$0.isConditionallyRequired })
    }

    func testRuleRowAttributionAndConditionalRequirement() {
        let origin = CaptureRuleOrigin(
            field: "status",
            fieldLabel: "Status",
            choice: "liked",
            choiceLabel: "Liked"
        )
        let filled = CaptureRecordRow(
            key: "category",
            label: "Category",
            state: "set",
            display: "Day hike",
            source: "rule",
            ruleBy: origin
        )
        XCTAssertTrue(filled.isRuleFilled)
        XCTAssertEqual(filled.ruleAttribution, "from Liked")
        XCTAssertFalse(filled.isConditionallyRequired)

        let conditional = CaptureRecordRow(
            key: "location",
            label: "Location",
            required: true,
            state: "missing",
            source: "rule",
            ruleBy: origin
        )
        XCTAssertEqual(conditional.ruleAttribution, "from Liked")
        XCTAssertTrue(conditional.isConditionallyRequired)

        let unattributed = CaptureRecordRow(
            key: "category",
            label: "Category",
            state: "set",
            display: "Day hike",
            source: "rule"
        )
        XCTAssertTrue(unattributed.isRuleFilled)
        XCTAssertNil(unattributed.ruleAttribution)
        XCTAssertFalse(unattributed.isConditionallyRequired)

        let typed = CaptureRecordRow(
            key: "status",
            label: "Status",
            required: true,
            state: "set",
            display: "Liked",
            source: "typed",
            ruleBy: origin
        )
        XCTAssertFalse(typed.isRuleFilled)
        XCTAssertNil(typed.ruleAttribution)
        XCTAssertFalse(typed.isConditionallyRequired)
    }

    func testRuleEffectGlossLine() {
        XCTAssertEqual(
            CaptureRuleGloss.line(for: [
                CaptureRecordRuleEffect(
                    effect: "set",
                    field: "category",
                    fieldLabel: "Category",
                    display: "Day hike"
                ),
                CaptureRecordRuleEffect(
                    effect: "require",
                    field: "location",
                    fieldLabel: "Location"
                ),
            ]),
            "→ Day hike · ✦ Location"
        )
        XCTAssertNil(CaptureRuleGloss.line(for: []))
        XCTAssertNil(
            CaptureRuleGloss.line(for: [
                CaptureRecordRuleEffect(effect: "unknown", field: "x", fieldLabel: "X")
            ])
        )
        XCTAssertNil(
            CaptureRecordRuleEffect(
                effect: "set",
                field: "category",
                fieldLabel: "Category"
            ).gloss
        )
    }

    func testChoiceCandidatesDecodeRuleEffects() throws {
        let response = try decodeComplete("record-complete-rule-effects.json")
        let liked = try XCTUnwrap(response.candidates.first { $0.recordValue == "liked" })
        XCTAssertEqual(liked.ruleEffects.count, 2)
        XCTAssertEqual(liked.ruleEffects[0].effect, "set")
        XCTAssertEqual(liked.ruleEffects[0].field, "category")
        XCTAssertEqual(liked.ruleEffects[0].fieldLabel, "Category")
        XCTAssertEqual(liked.ruleEffects[0].display, "Day hike")
        XCTAssertEqual(liked.ruleEffects[1].effect, "require")
        XCTAssertEqual(liked.ruleEffects[1].field, "location")

        let old = try decodeComplete("record-complete-choice-flat.json")
        XCTAssertTrue(old.candidates.allSatisfy { $0.ruleEffects.isEmpty })
    }

    func testAreaCandidatesDecodeHueAndBreadcrumb() throws {
        let response = try decodeComplete("record-complete-area.json")
        XCTAssertEqual(response.record?.field, "area")
        let dev = try XCTUnwrap(response.candidates.first { $0.recordValue == "[[dev]]" })
        XCTAssertEqual(dev.kind, "area")
        XCTAssertEqual(dev.hue, .green)
        XCTAssertNil(dev.detail)
        let love = try XCTUnwrap(response.candidates.first { $0.recordValue == "[[love]]" })
        XCTAssertEqual(love.hue, .green)
        XCTAssertEqual(love.detail, "Dev › Love")
        XCTAssertEqual(love.depth, 2)

        let filtered = try decodeComplete("record-complete-area-filtered.json")
        XCTAssertEqual(filtered.candidates.map(\.recordValue), ["[[love]]"])
    }
}
