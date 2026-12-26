import Foundation
import XCTest

@testable import CaptureCore

/// File-under parent-picker rules: Return-triggered offer for a queued
/// default, inbox rows hidden, last-used non-inbox parent first, typing
/// filters with aliases included, and ` @<route>` splices at UTF-8 offsets.
final class CaptureRefFileUnderTests: XCTestCase {
    private func target(
        _ route: String,
        kind: String = "project",
        aliases: [String] = []
    ) -> CaptureTarget {
        CaptureTarget(
            route: route,
            name: route,
            label: "\(route).md",
            kind: kind,
            relativePath: "\(route).md",
            projectNameAliases: aliases
        )
    }

    private var targets: [CaptureTarget] {
        [
            target("mac_inbox", kind: "inbox"),
            target("bob", aliases: ["bob-cli"]),
            target("sase"),
        ]
    }

    // MARK: - Return offer

    func testOffersQueuedDefaultForABareURLThatWillQueue() {
        XCTAssertTrue(
            CaptureRefFileUnder.shouldOfferQueuedDefault(
                kind: "ref",
                placement: "queued",
                refParentSource: "default",
                itemCount: 1,
                verdict: "not_found"
            )
        )
        XCTAssertTrue(CaptureRefFileUnder.shouldOfferRefusal(code: "ref_parent_required"))
        XCTAssertFalse(CaptureRefFileUnder.shouldOfferRefusal(code: "inbox_route_choice_required"))
    }

    func testOffersQueuedDefaultForLegacyAndUnknownVerdicts() {
        for verdict in ["legacy", "unknown"] {
            XCTAssertTrue(
                CaptureRefFileUnder.shouldOfferQueuedDefault(
                    kind: "ref",
                    placement: "queued",
                    refParentSource: "default",
                    itemCount: 1,
                    verdict: verdict
                ),
                "verdict \(verdict)"
            )
        }
    }

    func testNeverOffersForLibraryHits() {
        for verdict in ["in_library", "in_intake", "clipping", "duplicate"] {
            XCTAssertFalse(
                CaptureRefFileUnder.shouldOfferQueuedDefault(
                    kind: "ref",
                    placement: "queued",
                    refParentSource: "default",
                    itemCount: 1,
                    verdict: verdict
                ),
                "verdict \(verdict)"
            )
        }
    }

    func testNeverOffersWithoutADefaultParent() {
        for source: String? in ["explicit", "global", nil] {
            XCTAssertFalse(
                CaptureRefFileUnder.shouldOfferQueuedDefault(
                    kind: "ref",
                    placement: "queued",
                    refParentSource: source,
                    itemCount: 1,
                    verdict: "not_found"
                ),
                "source \(source ?? "nil")"
            )
        }
    }

    func testNeverOffersForNonRefKindsOrBatches() {
        XCTAssertFalse(
            CaptureRefFileUnder.shouldOfferQueuedDefault(
                kind: "task",
                placement: "queued",
                refParentSource: "default",
                itemCount: 1,
                verdict: "not_found"
            )
        )
        XCTAssertFalse(
            CaptureRefFileUnder.shouldOfferQueuedDefault(
                kind: "ref",
                placement: "queued",
                refParentSource: "default",
                itemCount: 2,
                verdict: "not_found"
            )
        )
        XCTAssertFalse(
            CaptureRefFileUnder.shouldOfferQueuedDefault(
                kind: "ref",
                placement: "queued",
                refParentSource: "default",
                itemCount: 1,
                verdict: nil
            )
        )
    }

    // MARK: - Ordering

    func testLastUsedParentComesFirstWithoutMacInbox() {
        let ordered = CaptureRefFileUnder.orderedTargets(targets, lastUsedParent: "sase")

        XCTAssertEqual(ordered.map(\.route), ["sase", "bob"])
    }

    func testFirstNonInboxTargetLeadsWithoutALastUsedParent() {
        let ordered = CaptureRefFileUnder.orderedTargets(targets, lastUsedParent: nil)

        XCTAssertEqual(ordered.map(\.route), ["bob", "sase"])
    }

    func testUnknownLastUsedParentFallsBackToCacheOrder() {
        let ordered = CaptureRefFileUnder.orderedTargets(targets, lastUsedParent: "gone")

        XCTAssertEqual(ordered.map(\.route), ["bob", "sase"])
    }

    func testStaleInboxLastUsedParentIsIgnored() {
        let ordered = CaptureRefFileUnder.orderedTargets(
            targets, lastUsedParent: "mac_inbox")

        XCTAssertEqual(ordered.map(\.route), ["bob", "sase"])
        XCTAssertNil(
            CaptureRefFileUnder.rememberedParent(lastUsed: "mac_inbox", targets: targets)
        )
    }

    func testParentPickerHidesInboxRowsWithAndWithoutIsInbox() {
        let gkeep = CaptureTarget(
            route: "gkeep_inbox",
            name: "gkeep_inbox",
            label: "gkeep_inbox.md",
            kind: "area",
            relativePath: "gkeep_inbox.md",
            isInbox: true
        )
        let health = CaptureTarget(
            route: "health",
            name: "health",
            label: "health.md",
            kind: "area",
            relativePath: "health.md",
            isInbox: false
        )
        let oldBobAreaInbox = CaptureTarget(
            route: "gmail_inbox",
            name: "gmail_inbox",
            label: "gmail_inbox.md",
            kind: "area",
            relativePath: "gmail_inbox.md"
        )
        let candidates = targets + [gkeep, health, oldBobAreaInbox]

        XCTAssertEqual(
            CaptureRefFileUnder.parentPickerEligibleTargets(candidates).map(\.route),
            ["bob", "sase", "health", "gmail_inbox"]
        )
        XCTAssertEqual(
            CaptureRefFileUnder.eligibleTargets(candidates).map(\.route),
            ["mac_inbox", "bob", "sase", "gkeep_inbox", "health", "gmail_inbox"]
        )
        XCTAssertEqual(
            CaptureRefFileUnder.rankedTargets(candidates, query: "").map(\.route),
            ["bob", "sase", "health", "gmail_inbox"]
        )
        XCTAssertEqual(
            CaptureRefFileUnder.orderedTargets(candidates, lastUsedParent: "dev_notes").map(
                \.route),
            ["bob", "sase", "health", "gmail_inbox"]
        )
        XCTAssertNil(CaptureRefFileUnder.aliasOwner(candidates, query: "dev-notebook"))
    }

    func testFileUnderAllowsOnlyAreasAndProjects() {
        let candidates = targets + [
            target("dev_notes", kind: "notebook", aliases: ["dev-notebook"]),
            target("restaurants", kind: "record"),
            target("future", kind: "future-kind"),
        ]

        XCTAssertEqual(
            CaptureRefFileUnder.eligibleTargets(candidates).map(\.route),
            ["mac_inbox", "bob", "sase"]
        )
        XCTAssertEqual(
            CaptureRefFileUnder.rankedTargets(candidates, query: "").map(\.route),
            ["bob", "sase"]
        )
        XCTAssertEqual(
            CaptureRefFileUnder.orderedTargets(candidates, lastUsedParent: "dev_notes").map(
                \.route),
            ["bob", "sase"]
        )
        XCTAssertNil(CaptureRefFileUnder.aliasOwner(candidates, query: "dev-notebook"))
    }

    func testSuppliedRankingRetainsRecordsForTypedRoutes() {
        let candidates = targets + [
            target("movies/", kind: "record"),
            target("dev_notes", kind: "notebook"),
            target("future", kind: "future-kind"),
        ]

        // Typed `@` route completion ranks every supplied target so record
        // rows survive; File under keeps its restricted wrapper.
        XCTAssertEqual(
            CaptureRefFileUnder.rankedSuppliedTargets(candidates, query: "").map(\.route),
            ["mac_inbox", "bob", "sase", "movies/", "dev_notes", "future"]
        )
        XCTAssertEqual(
            CaptureRefFileUnder.rankedSuppliedTargets(candidates, query: "mo").map(\.route),
            ["movies/"]
        )
        XCTAssertEqual(
            CaptureRefFileUnder.rankedTargets(candidates, query: "mo").map(\.route),
            []
        )
    }

    // MARK: - Filtering with aliases

    func testEmptyQueryKeepsInputOrder() {
        let ranked = CaptureRefFileUnder.rankedTargets(targets, query: "")

        XCTAssertEqual(ranked.map(\.route), ["bob", "sase"])
    }

    func testRankedTargetsPreservesInputOrderInsideBuckets() {
        let clippy = target("clippy")
        let ranked = CaptureRefFileUnder.rankedTargets(
            [clippy] + targets,
            query: "c"
        )

        // `clippy` leads by canonical route prefix; `bob` (alias containment)
        // follows. Inbox rows never rank.
        XCTAssertEqual(ranked.map(\.route), ["clippy", "bob"])
    }

    func testAliasMatchesRankAfterPrefixRouteMatches() {
        let clippy = target("clippy")
        let ranked = CaptureRefFileUnder.rankedTargets(
            targets + [clippy],
            query: "cli"
        )

        // `clippy` matches by canonical route prefix; `bob` only by alias
        // containment, so the canonical match ranks first.
        XCTAssertEqual(ranked.map(\.route), ["clippy", "bob"])
        XCTAssertTrue(CaptureRefFileUnder.matches(target: targets[1], query: "bob-cli"))
        XCTAssertFalse(CaptureRefFileUnder.matches(target: targets[2], query: "bob-cli"))
    }

    func testAliasQueryFindsTheCanonicalTarget() {
        let ranked = CaptureRefFileUnder.rankedTargets(targets, query: "bob-cli")

        XCTAssertEqual(ranked.map(\.route), ["bob"])
    }

    func testMatchingIsCaseInsensitive() {
        XCTAssertTrue(CaptureRefFileUnder.matches(target: targets[1], query: "BOB-CLI"))
        XCTAssertTrue(CaptureRefFileUnder.matches(target: targets[2], query: "SASE"))
    }

    func testAliasOwnerResolvesAnExactAlias() {
        XCTAssertEqual(
            CaptureRefFileUnder.aliasOwner(targets, query: "bob-cli")?.route,
            "bob"
        )
        XCTAssertNil(CaptureRefFileUnder.aliasOwner(targets, query: "bob"))
        XCTAssertNil(CaptureRefFileUnder.aliasOwner(targets, query: ""))
        XCTAssertNil(CaptureRefFileUnder.aliasOwner(targets, query: "nope"))
    }

    // MARK: - Insertion and display

    func testInsertionAppendsTheCanonicalRoute() {
        XCTAssertEqual(CaptureRefFileUnder.insertionText(route: "sase"), " @sase")
        XCTAssertEqual(CaptureRefFileUnder.insertionText(route: "bob"), " @bob")
    }

    func testDisplayNameShowsTheAlias() {
        XCTAssertEqual(
            CaptureRefFileUnder.displayName(for: targets[1]),
            "bob · aka bob-cli"
        )
        XCTAssertEqual(CaptureRefFileUnder.displayName(for: targets[2]), "sase")
    }

    // MARK: - Decoding

    func testTargetsWithoutAliasesDecodeAsEmpty() throws {
        let response = try JSONDecoder().decode(
            CaptureTargetsResponse.self,
            from: Data(
                """
                {"ok":true,"schema_version":1,"bob_dir":"/tmp/bob","count":1,"targets":[{"route":"today","name":"today","label":"today.md","kind":"inbox","is_default":true,"status":null,"relative_path":"today.md"}]}
                """.utf8
            )
        )

        XCTAssertEqual(response.targets.map(\.projectNameAliases), [[]])
    }

    func testTargetsWithAliasesDecode() throws {
        let response = try JSONDecoder().decode(
            CaptureTargetsResponse.self,
            from: Data(
                """
                {"ok":true,"schema_version":1,"bob_dir":"/tmp/bob","count":1,"targets":[{"route":"bob","name":"bob","label":"bob.md","kind":"project","is_default":false,"status":"wip","relative_path":"bob.md","project_name_aliases":["bob-cli"]}]}
                """.utf8
            )
        )

        XCTAssertEqual(response.targets.map(\.projectNameAliases), [["bob-cli"]])
    }

    func testIsInboxDecodesWhenPresentAndOmitsWhenAbsent() throws {
        let withFlag = try JSONDecoder().decode(
            CaptureTargetsResponse.self,
            from: Data(
                """
                {"ok":true,"schema_version":1,"bob_dir":"/tmp/bob","count":2,"targets":[{"route":"gkeep_inbox","name":"gkeep_inbox","label":"gkeep_inbox.md","kind":"area","relative_path":"gkeep_inbox.md","is_inbox":true},{"route":"bob","name":"bob","label":"bob.md","kind":"project","relative_path":"bob.md"}]}
                """.utf8
            )
        )

        XCTAssertEqual(withFlag.targets[0].isInbox, true)
        XCTAssertNil(withFlag.targets[1].isInbox)
    }

    func testRefParentRequiredPayloadDecodesAndMistypedInsertAtDegrades() throws {
        let decoded = try JSONDecoder().decode(
            CaptureCommandResponse.self,
            from: Data(
                """
                {
                  "ok": false,
                  "error": "example.com/essay would become a reference, which needs a home",
                  "code": "ref_parent_required",
                  "ref_parent_required": {
                    "items": [
                      {
                        "item": 1,
                        "url": "https://example.com/essay",
                        "display": "example.com/essay",
                        "verdict": "not_found",
                        "line": 1,
                        "insert_at": 25
                      },
                      {
                        "item": 2,
                        "url": "https://example.com/other",
                        "display": "example.com/other",
                        "verdict": "not_found",
                        "line": 3,
                        "insert_at": "nope"
                      }
                    ]
                  }
                }
                """.utf8
            )
        )
        guard case .failure(let failure) = decoded else {
            return XCTFail("expected failure")
        }
        XCTAssertEqual(failure.code, "ref_parent_required")
        let items = try XCTUnwrap(failure.refParentRequired?.items)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].insertAt, 25)
        XCTAssertNil(items[1].insertAt)
        let pickerItems = CaptureRefFileUnder.pickerItems(
            from: failure.refParentRequired ?? CaptureRefParentRequired())
        XCTAssertTrue(pickerItems[0].isPickable)
        XCTAssertFalse(pickerItems[1].isPickable)
        XCTAssertNotNil(CaptureRefFileUnder.pickerOffer(fromFailure: failure))

        // Offsets count the bytes Bob read, so they fit no other text.
        let link = "https://example.com/post"
        func offsets(sent: String, draft: String) -> [Int?]? {
            CaptureRefFileUnder.pickerOffer(fromFailure: failure, sent: sent, draft: draft)?
                .items.map(\.insertAt)
        }
        XCTAssertEqual(offsets(sent: link, draft: link), [25, nil])
        XCTAssertEqual(offsets(sent: link, draft: "\(link) "), [nil, nil])
        XCTAssertEqual(offsets(sent: "e\u{301} \(link)", draft: "e\u{301} \(link)"), [25, nil])
        XCTAssertEqual(offsets(sent: "e\u{301} \(link)", draft: "\u{E9} \(link)"), [nil, nil])
        XCTAssertEqual(offsets(sent: "\u{E9} \(link)", draft: "\u{E9} \(link)"), [nil, nil])
        XCTAssertEqual(
            CaptureRefFileUnder.pickerOffer(fromFailure: failure, sent: "x", draft: link)?.message,
            failure.error)
    }

    func testQueuedDefaultPickerItemSplicesAtEnd() throws {
        let success = try decodeCaptureSuccess(
            """
            {
              "ok": true,
              "dry_run": true,
              "routed": false,
              "route": null,
              "route_label": "",
              "relative_target": "",
              "target": "",
              "text": "https://example.com/post",
              "task_line": "",
              "kind": "ref",
              "created": "2026-10-07",
              "scheduled": null,
              "placement": "queued",
              "ref": {
                "url": "https://example.com/post",
                "cleaned_url": "https://example.com/post",
                "dedupe_key": "https://example.com/post",
                "display": "example.com/post",
                "route_hint": "article",
                "library": {"verdict": "not_found"},
                "parent": {"route": "mac_inbox", "label": "mac_inbox.md", "kind": "inbox", "source": "default"}
              }
            }
            """
        )
        let item = try XCTUnwrap(CaptureRefFileUnder.queuedDefaultPickerItem(from: success))
        XCTAssertTrue(item.spliceAtEnd)
        XCTAssertNil(item.insertAt)
        XCTAssertEqual(
            item.spliceOffset(in: success.text),
            success.text.utf8.count
        )
        XCTAssertEqual(
            CaptureRefFileUnder.pickerOffer(fromSuccess: [success])?.url,
            "https://example.com/post"
        )
    }

    // MARK: - UTF-8 splice

    func testSpliceInsertsAtUTF8CharacterBoundary() {
        let draft = "café"
        XCTAssertEqual(draft.utf8.count, 5)
        XCTAssertEqual(
            CaptureRefFileUnder.splice(insertion: " @sase", atUTF8Offset: 5, into: draft),
            "café @sase"
        )
        XCTAssertEqual(
            CaptureRefFileUnder.splice(insertion: " @sase", atUTF8Offset: 3, into: draft),
            "caf @saseé"
        )
        XCTAssertNil(CaptureRefFileUnder.splice(insertion: " @sase", atUTF8Offset: 4, into: draft))
    }

    func testSpliceDescendingKeepsEarlierOffsetsValid() {
        let draft = "https://a.com\nhttps://b.com"
        let spliced = CaptureRefFileUnder.spliceDescending(
            insertion: " @sase",
            atUTF8Offsets: [13, 27],
            into: draft
        )
        XCTAssertEqual(spliced, "https://a.com @sase\nhttps://b.com @sase")
    }

    func testMistypedRefParentDegradesToNil() throws {
        let success = try decodeCaptureSuccess(
            """
            {
              "ok": true,
              "dry_run": true,
              "routed": false,
              "route": null,
              "route_label": "",
              "relative_target": "",
              "target": "",
              "text": "https://example.com/post",
              "task_line": "",
              "kind": "ref",
              "created": "2026-10-07",
              "scheduled": null,
              "placement": "queued",
              "ref": {
                "url": "https://example.com/post",
                "cleaned_url": "https://example.com/post",
                "dedupe_key": "https://example.com/post",
                "display": "example.com/post",
                "route_hint": "article",
                "library": {"verdict": "not_found"},
                "parent": {"route": 42}
              }
            }
            """
        )

        XCTAssertNil(success.ref?.parent)
        let presentation = try XCTUnwrap(CaptureRefPresentation(capture: success))
        XCTAssertEqual(presentation.parentRoute, "")
        XCTAssertNil(presentation.queueSummary)
        XCTAssertEqual(presentation.statusText, "Would queue for clipping → reading queue")
    }

    func testReferenceEmptyQueryOmitsInboxesKeepsOtherKinds() {
        let inbox = target("mac_inbox", kind: "inbox")
        let newInbox = CaptureTarget(
            route: "gkeep_inbox",
            name: "gkeep_inbox",
            label: "gkeep_inbox.md",
            kind: "area",
            relativePath: "gkeep_inbox.md",
            isInbox: true
        )
        let area = CaptureTarget(
            route: "health",
            name: "health",
            label: "health.md",
            kind: "area",
            relativePath: "health.md",
            isInbox: false
        )
        let oldBobInbox = target("gmail_inbox", kind: "area")
        let project = target("sase")
        let notebook = target("notes", kind: "notebook")
        let record = target("eat/", kind: "record")
        let cached = [inbox, newInbox, area, oldBobInbox, project, notebook, record]

        // New Bob: `isInbox == true` rows drop; `isInbox == false` stays.
        XCTAssertEqual(
            CaptureRefFileUnder.referenceEmptyQueryTargets(cached).map(\.route),
            ["health", "gmail_inbox", "sase", "notes", "eat/"]
        )
        // Older Bob omits `is_inbox`: only `kind == "inbox"` drops.
        XCTAssertTrue(CaptureRefFileUnder.isReferenceHiddenInbox(inbox))
        XCTAssertTrue(CaptureRefFileUnder.isReferenceHiddenInbox(newInbox))
        XCTAssertFalse(CaptureRefFileUnder.isReferenceHiddenInbox(area))
        XCTAssertFalse(CaptureRefFileUnder.isReferenceHiddenInbox(oldBobInbox))
        XCTAssertFalse(CaptureRefFileUnder.isReferenceHiddenInbox(project))
    }

    func testReferenceEmptyQueryKeepsTypedInboxHatch() {
        // Typed `@mac` still finds the hatch: the empty-query filter is the
        // only place inboxes drop, so ranked targets keep them for prefixes.
        let cached = [
            target("mac_inbox", kind: "inbox"),
            target("sase"),
            target("bob"),
        ]
        XCTAssertEqual(
            CaptureRefFileUnder.rankedSuppliedTargets(cached, query: "mac").map(\.route),
            ["mac_inbox"]
        )
        XCTAssertEqual(
            CaptureRefFileUnder.rankedSuppliedTargets(
                CaptureRefFileUnder.referenceEmptyQueryTargets(cached), query: ""
            ).map(\.route),
            ["sase", "bob"]
        )
    }

    private enum CaptureFixtureError: Error {
        case expectedSuccess
    }

    private func decodeCaptureSuccess(_ json: String) throws -> CaptureCommandSuccess {
        let decoded = try JSONDecoder().decode(CaptureCommandResponse.self, from: Data(json.utf8))
        guard case .success(let success) = decoded else {
            throw CaptureFixtureError.expectedSuccess
        }
        return success
    }
}
