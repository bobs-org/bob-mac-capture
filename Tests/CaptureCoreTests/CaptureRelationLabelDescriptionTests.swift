import Foundation
import XCTest

@testable import CaptureCore

/// What relation labels mean: row lines, the naming question's rules, drafts
/// that spell an undescribed label, and `bob relations describe`. The
/// `relation-describe-*` fixtures are real answers recorded by
/// `Scripts/generate-relation-describe-fixtures.sh`.
final class CaptureRelationLabelDescriptionTests: XCTestCase {
    // MARK: - Rows

    func testCatalogRowsShowTheirMeaningOnLineTwo() throws {
        let rows = try completion("owner-catalog").candidates
        XCTAssertTrue(CaptureRelationLabelRowDetail.isSupported(catalog: rows, hidden: []))
        XCTAssertEqual(
            rows.compactMap(\.label),
            ["follow-up of", "superseded by", "duplicate of", "implemented by", "see"])
        XCTAssertEqual(
            rows.map { CaptureRelationLabelRowDetail.detail(for: $0, ghost: nil)?.text },
            [
                "It continues the other task's work.",
                "The other task replaces it, so nobody needs to do it.",
                "The same work written down twice; the other task is the one to keep.",
                "The other task does the work it asked for.",
                "No description yet",
            ])
        XCTAssertEqual(
            rows.map { CaptureRelationLabelRowDetail.detail(for: $0, ghost: nil)?.style },
            [.description, .description, .description, .description, .missing])
    }

    func testLineTwoPutsAPendingHideAndAPlainRefusalFirst() throws {
        let described = CaptureCompletionCandidate(
            replacement: "|see", label: "see", description: "Read it.")
        XCTAssertEqual(
            CaptureRelationLabelRowDetail.detail(for: described, ghost: "hidden everywhere"),
            CaptureRelationLabelRowDetail(text: "hidden everywhere", style: .state))
        let refused = CaptureCompletionCandidate(
            replacement: "", label: "see", description: "Read it.", disabledReason: "Not here")
        XCTAssertEqual(
            CaptureRelationLabelRowDetail.detail(for: refused, ghost: nil),
            CaptureRelationLabelRowDetail(text: "Not here", style: .state))

        // A new task cannot be cancelled. The slot under the list says so.
        let cancels = try XCTUnwrap(
            completion("catalog").candidates.first { $0.label == "superseded by" })
        XCTAssertNotNil(cancels.disabledReason)
        XCTAssertEqual(
            CaptureRelationLabelRowDetail.detail(for: cancels, ghost: nil)?.style, .description)
    }

    func testHiddenRowsDecodeTheirMeaningAndMayHaveNone() throws {
        let hidden = try decode(
            CaptureRelationLabelsResponse.self, "relation-describe-hidden"
        ).labels
        XCTAssertEqual(hidden.map(\.name), ["chat about", "polishes"])
        XCTAssertEqual(
            hidden.map(\.description),
            [nil, "It cleans up small rough edges the other task left behind."])
        XCTAssertEqual(hidden.map(\.undescribed), [false, false])
        XCTAssertTrue(CaptureRelationLabelRowDetail.isSupported(catalog: [], hidden: hidden))
        XCTAssertNil(
            CaptureRelationLabelRowDetail.detail(
                for: CaptureCompletionCandidate(replacement: "|x", label: "x"), ghost: nil))
    }

    func testOlderBobSendsNoMeaningsAndNeverAsks() throws {
        let rows = try decode(
            CaptureCompletionResponse.self, "relation-label-complete-to"
        ).candidates
        XCTAssertFalse(rows.isEmpty)
        XCTAssertFalse(CaptureRelationLabelRowDetail.isSupported(catalog: rows, hidden: []))
        let hidden = try decode(CaptureRelationLabelsResponse.self, "relations-list-hidden").labels
        XCTAssertFalse(hidden.isEmpty)
        XCTAssertFalse(CaptureRelationLabelRowDetail.isSupported(catalog: rows, hidden: hidden))
        let typed = try XCTUnwrap(
            decode(CaptureCompletionResponse.self, "relation-label-complete-typed-new")
                .candidates.first { $0.typed })
        XCTAssertFalse(typed.needsDescription)
        XCTAssertNil(typed.didYouMean)
    }

    func testMalformedDescriptionFieldsDegrade() throws {
        let row = try JSONDecoder().decode(
            CaptureCompletionCandidate.self,
            from: Data(
                #"{"replacement":"|x","label":"x","undescribed":"no","needs_description":3,"did_you_mean":{"label":"y"},"label_description":[]}"#
                    .utf8))
        XCTAssertFalse(row.undescribed)
        XCTAssertFalse(row.needsDescription)
        XCTAssertNil(row.didYouMean)
        XCTAssertNil(row.labelDescription)
    }

    // MARK: - The naming question

    func testTypedRowsSayWhetherToAskAndWhatToOffer() throws {
        func typed(_ name: String) throws -> CaptureCompletionCandidate {
            try XCTUnwrap(completion(name).candidates.first { $0.typed })
        }
        let new = try typed("new")
        XCTAssertTrue(new.needsDescription)
        XCTAssertNil(new.didYouMean)
        XCTAssertEqual(new.hideReplacement, #"||"builds on""#)

        let near = try XCTUnwrap(typed("near").didYouMean)
        XCTAssertEqual(near.label, "follow-up of")
        XCTAssertEqual(near.key, "follow-up of")
        XCTAssertEqual(near.replacement, #"|"follow-up of""#)
        XCTAssertFalse(near.flipsDirection)

        let inverse = try XCTUnwrap(typed("inverse").didYouMean)
        XCTAssertEqual(inverse.label, "superseded by")
        XCTAssertTrue(inverse.flipsDirection)

        XCTAssertFalse(try typed("flipped-typed").needsDescription)
    }

    func testSentenceIsMeasuredTheWayBobMeasuresIt() {
        let tidy = CaptureRelationLabelSentence("  It \t starts\nlate. ")
        XCTAssertEqual(tidy.text, "It starts late.")
        XCTAssertEqual(tidy.length, 15)
        XCTAssertEqual(tidy.accessibilityCount, "15 of 140 characters")
        XCTAssertTrue(tidy.canSave)

        let blank = CaptureRelationLabelSentence(" \u{00A0}\n")
        XCTAssertTrue(blank.isEmpty)
        XCTAssertFalse(blank.canSave)
        // Two scalars that draw as one character.
        XCTAssertEqual(CaptureRelationLabelSentence("e\u{301}").length, 2)

        func level(_ count: Int) -> CaptureRelationLabelSentence.Level {
            CaptureRelationLabelSentence(String(repeating: "a", count: count)).level
        }
        XCTAssertEqual([100, 101, 140, 141].map(level), [.fits, .long, .long, .tooLong])
        let over = CaptureRelationLabelSentence(String(repeating: "a", count: 143))
        XCTAssertFalse(over.canSave)
        XCTAssertEqual(over.limitMessage, "3 over the 140-character limit")
        XCTAssertNil(tidy.limitMessage)
    }

    // MARK: - Labels typed into a draft

    func testPreviewNamesEachUndescribedLabelOnceAndDropsTheAmberRow() throws {
        let asks = try preview("new")
        XCTAssertEqual(CaptureUndescribedRelation.labels(in: asks), ["builds on"])
        XCTAssertEqual(CapturePreviewWarningRow.leftoverRows(for: asks), [])
        XCTAssertEqual(CaptureUndescribedRelation.labels(in: try preview("new-described")), [])
        XCTAssertEqual(CaptureUndescribedRelation.labels(in: try preview("once")), [])

        var raw = try XCTUnwrap(
            JSONSerialization.jsonObject(with: fixtureData("relation-describe-preview-new"))
                as? [String: Any])
        raw["warnings"] =
            ["Builds  on", "builds on", "needs"].map {
                ["code": "relation_label_undescribed", "label": $0, "message": "none"]
            } + ["something else"]
        let twice = try JSONDecoder().decode(
            CaptureCommandSuccess.self, from: JSONSerialization.data(withJSONObject: raw))
        XCTAssertEqual(CaptureUndescribedRelation.labels(in: twice), ["Builds  on", "needs"])
        XCTAssertEqual(
            CapturePreviewWarningRow.leftoverRows(for: twice).map(\.text), ["something else"])
    }

    func testDraftPositionsSplitTheTokenFromItsLabel() throws {
        let new = try parse("new")
        let found = try XCTUnwrap(CaptureUndescribedRelation.first(label: "Builds On", in: new))
        XCTAssertEqual(found.label, "builds on")
        XCTAssertEqual(found.direction, "to")
        XCTAssertEqual(text(found.tokenRange, new), "~tasks:target")
        XCTAssertEqual(text(found.labelRange, new), #"|"builds on""#)
        XCTAssertNil(CaptureUndescribedRelation.first(label: "other", in: new))
        XCTAssertNil(CaptureUndescribedRelation.first(label: "builds on", in: try parse("once")))

        // Bob files a multi-task draft's relations under its items.
        let list = try parse("list")
        XCTAssertTrue(list.relations.isEmpty)
        let inList = try XCTUnwrap(CaptureUndescribedRelation.first(label: "builds on", in: list))
        XCTAssertEqual(text(inList.tokenRange, list), "~^one")
        XCTAssertEqual(text(inList.labelRange, list), #"|"builds on""#)

        // An unquoted label and a `~~` token.
        let bare = CaptureParseResponse(
            ok: true, schemaVersion: 1, input: "Hø ~~a:b|needs now", body: "Hø", mode: "task",
            route: nil, section: nil, blockID: nil, needs: [], spans: [], diagnostics: [],
            relations: [
                CaptureParseRelationshipMarker(
                    raw: "~~a:b|needs", range: CaptureRange(start: 4, end: 15),
                    direction: "from", label: "needs",
                    labelRange: CaptureRange(start: 10, end: 15))
            ])
        let from = try XCTUnwrap(CaptureUndescribedRelation.first(label: "needs", in: bare))
        XCTAssertEqual(from.direction, "from")
        XCTAssertEqual(text(from.tokenRange, bare), "~~a:b")
        XCTAssertEqual(text(from.labelRange, bare), "|needs")
    }

    func testRefusalNamesItsLabel() throws {
        func failure(_ json: String) throws -> CaptureCommandFailure {
            try JSONDecoder().decode(CaptureCommandFailure.self, from: Data(json.utf8))
        }
        XCTAssertEqual(
            try failure(
                #"{"ok":false,"error":"no","code":"relation_label_undescribed","label":"builds on"}"#
            ).undescribedRelationLabel, "builds on")
        XCTAssertNil(
            try failure(#"{"ok":false,"error":"no","code":"relation_label_undescribed"}"#)
                .undescribedRelationLabel)
        XCTAssertNil(
            try failure(#"{"ok":false,"error":"no","code":"other","label":"builds on"}"#)
                .undescribedRelationLabel)
    }

    // MARK: - Hover text

    func testRelationRowsCarryTheMeaningForHoverAndVoiceOver() throws {
        let described = CaptureRelationshipPresentation(capture: try preview("near"))
        let row = try XCTUnwrap(described.rows.first { $0.text.contains("follow-up of") })
        XCTAssertEqual(row.labelDescription, "It continues the other task's work.")
        XCTAssertEqual(
            row.accessibilityLabel, "\(row.text), It continues the other task's work.")

        let new = CaptureRelationshipPresentation(capture: try preview("new"))
        let bare = try XCTUnwrap(new.rows.first { $0.text.contains("builds on") })
        XCTAssertNil(bare.labelDescription)
        XCTAssertEqual(bare.accessibilityLabel, bare.text)
    }

    func testAlreadyLinkedBadgeCarriesTheMeaning() throws {
        let index = DependencyPickerIndex(
            candidates: try completion("picker").candidates, direction: .linksTo)
        let rows = Array(index.presentation(filter: "").rowsByID.values)
        let linked = try XCTUnwrap(rows.first { $0.displayText == "Target" })
        XCTAssertEqual(linked.badgeText, "Already linked · superseded by")
        XCTAssertEqual(
            linked.badgeHelp, "The other task replaces it, so nobody needs to do it.")
        XCTAssertTrue(
            linked.accessibilityLabel.hasSuffix(
                "accepting changes nothing. The other task replaces it, so nobody needs to do it."),
            linked.accessibilityLabel)
        XCTAssertEqual(rows.filter { $0.badgeHelp != nil }.count, 1)
    }

    func testRenamePreviewSaysWhatHappensToTheDescription() throws {
        XCTAssertFalse(
            try decode(CaptureRelationRenameResponse.self, "relation-describe-rename")
                .descriptionNote.isEmpty)
        XCTAssertEqual(
            try decode(CaptureRelationRenameResponse.self, "relations-rename-dry-run")
                .descriptionNote, "")
    }

    // MARK: - Saving

    func testDescribeSendsTheSentenceAfterTheFlags() async throws {
        let record = FileManager.default.temporaryDirectory
            .appendingPathComponent("relation-describe-\(UUID().uuidString).log")
        defer {
            try? FileManager.default.removeItem(at: record)
            try? FileManager.default.removeItem(atPath: record.path + ".described")
        }
        let saved = try await client(["FAKE_BOB_RECORD_PATH": record.path])
            .describeRelationLabel("builds on", sentence: "-- It starts late.")
        XCTAssertEqual(saved, .described)
        let recorded = try String(contentsOf: record, encoding: .utf8)
        XCTAssertTrue(
            recorded.contains(
                "argv=relations describe --via bob-mac-capture --format json"
                    + " -- builds on -- It starts late.\n"),
            recorded)
    }

    func testDescribeAnswers() async throws {
        let unchanged = try await client(["FAKE_BOB_RELATIONS_DESCRIBE": "unchanged"])
            .describeRelationLabel("builds on", sentence: "Same.")
        XCTAssertEqual(unchanged, .described)

        let refused = try await client(["FAKE_BOB_RELATIONS_DESCRIBE": "refuse"])
            .describeRelationLabel("recurred from", sentence: "Mine.")
        XCTAssertEqual(
            refused,
            .refused(
                code: "reserved_label",
                message: "“recurred from” is written by bob and already has a fixed description"))

        do {
            _ = try await client(["FAKE_BOB_RELATIONS_DESCRIBE": "skew"])
                .describeRelationLabel("builds on", sentence: "Mine.")
            XCTFail("an older bob has no describe command")
        } catch BobClientError.unsupportedCommand(let command) {
            XCTAssertEqual(command, "relations describe")
        }
    }

    // MARK: - Helpers

    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures", isDirectory: true)

    private func client(_ environment: [String: String]) -> BobProcessClient {
        BobProcessClient(
            executablePath: Self.fixtures.appendingPathComponent("fake-bob").path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
                .merging(environment) { $1 })
    }

    private func decode<Value: Decodable>(_ type: Value.Type, _ name: String) throws -> Value {
        try JSONDecoder().decode(type, from: fixtureData(name))
    }

    private func fixtureData(_ name: String) throws -> Data {
        try Data(contentsOf: Self.fixtures.appendingPathComponent("\(name).json"))
    }

    private func completion(_ name: String) throws -> CaptureCompletionResponse {
        try decode(CaptureCompletionResponse.self, "relation-describe-complete-\(name)")
    }

    private func parse(_ name: String) throws -> CaptureParseResponse {
        try decode(CaptureParseResponse.self, "relation-describe-parse-\(name)")
    }

    private func preview(_ name: String) throws -> CaptureCommandSuccess {
        try decode(CaptureCommandSuccess.self, "relation-describe-preview-\(name)")
    }

    private func text(_ range: CaptureRange, _ parse: CaptureParseResponse) -> String {
        String(decoding: Array(parse.input.utf8)[range.start..<range.end], as: UTF8.self)
    }
}
