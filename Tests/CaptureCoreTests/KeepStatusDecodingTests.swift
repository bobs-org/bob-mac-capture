import XCTest

@testable import CaptureCore

final class KeepStatusDecodingTests: XCTestCase {
    private func fixture(_ name: String) throws -> KeepStatusSnapshot {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        return try JSONDecoder().decode(
            KeepStatusSnapshot.self,
            from: Data(contentsOf: url)
        )
    }

    private func decode(_ json: String) throws -> KeepStatusSnapshot {
        try JSONDecoder().decode(
            KeepStatusSnapshot.self,
            from: Data(json.utf8)
        )
    }

    func testFreshFixtureDecodesShownMark() throws {
        let snapshot = try fixture("keep-status-fresh.json")
        XCTAssertEqual(snapshot.schemaVersion, 1)
        XCTAssertTrue(snapshot.ok)
        XCTAssertTrue(snapshot.configured)
        XCTAssertEqual(snapshot.reason, "fresh")
        let indicator = try XCTUnwrap(snapshot.indicator)
        XCTAssertTrue(indicator.show)
        XCTAssertEqual(indicator.tone, .fresh)
        XCTAssertEqual(indicator.count, 3)
        XCTAssertEqual(indicator.reason, "fresh")
        XCTAssertEqual(indicator.label, "3 Google Keep notes to pull")
        XCTAssertEqual(
            indicator.lines,
            [
                "Google Keep · 3 notes to pull",
                "1 new · 1 link → reading queue · 1 archive-only",
                "1 pinned stays in Keep",
            ])
        XCTAssertNotNil(snapshot.checkedAt)
        XCTAssertNotNil(snapshot.nextCheckAt)
        XCTAssertNotNil(snapshot.localDay)
    }

    func testStaleOfflineFixtureDecodesShownMark() throws {
        let snapshot = try fixture("keep-status-stale-offline.json")
        let indicator = try XCTUnwrap(snapshot.indicator)
        XCTAssertTrue(indicator.show)
        XCTAssertEqual(indicator.tone, .stale)
        XCTAssertEqual(indicator.count, 2)
        XCTAssertEqual(indicator.reason, "stale")
        XCTAssertEqual(
            indicator.lines.first,
            "Google Keep · 2 notes to pull, as of 14:02")
        XCTAssertTrue(
            indicator.lines.contains(
                "Offline since 14:05 · next try about 14:32"))
    }

    func testSigninFixtureCarriesNoCount() throws {
        let snapshot = try fixture("keep-status-signin.json")
        let indicator = try XCTUnwrap(snapshot.indicator)
        XCTAssertTrue(indicator.show)
        XCTAssertEqual(indicator.tone, .signin)
        XCTAssertNil(indicator.count)
        XCTAssertEqual(indicator.reason, "signin")
        XCTAssertEqual(indicator.label, "Google Keep sign-in expired")
        XCTAssertEqual(
            indicator.lines,
            [
                "Google Keep sign-in expired",
                "Run bob gkeep login in a terminal",
            ])
    }

    func testUnverifiedFixtureHides() throws {
        let snapshot = try fixture("keep-status-unverified.json")
        XCTAssertTrue(snapshot.configured)
        XCTAssertTrue(snapshot.ok)
        let indicator = try XCTUnwrap(snapshot.indicator)
        XCTAssertFalse(indicator.show)
        XCTAssertNil(indicator.tone)
        XCTAssertNil(indicator.count)
        XCTAssertEqual(indicator.reason, "unverified")
        XCTAssertEqual(snapshot.reason, "unverified")
    }

    func testUnconfiguredFixtureHides() throws {
        let snapshot = try fixture("keep-status-unconfigured.json")
        XCTAssertFalse(snapshot.configured)
        let indicator = try XCTUnwrap(snapshot.indicator)
        XCTAssertFalse(indicator.show)
        XCTAssertEqual(indicator.reason, "unconfigured")
        XCTAssertEqual(snapshot.reason, "unconfigured")
    }

    func testOlderBobWithoutIndicatorMeansUnsupported() throws {
        let snapshot = try fixture("keep-status-older-bob.json")
        XCTAssertTrue(snapshot.configured)
        XCTAssertNil(snapshot.indicator)
        XCTAssertEqual(snapshot.reason, "unsupportedIndicator")
    }

    func testErrorDocumentDecodesWithOkFalse() throws {
        let snapshot = try fixture("keep-status-error.json")
        XCTAssertFalse(snapshot.ok)
    }

    func testUnknownToneDecodesAsHidden() throws {
        let snapshot = try decode(
            """
            {"schema_version":1,"ok":true,"configured":true,
             "keep":{"checked_at":"2026-10-31T14:26:00Z",
              "indicator":{"show":true,"tone":"urgent","count":3,
               "reason":"urgent","label":"3 notes","lines":[]}}}
            """)
        let indicator = try XCTUnwrap(snapshot.indicator)
        XCTAssertFalse(indicator.show)
        XCTAssertNil(indicator.tone)
        XCTAssertNil(indicator.count)
    }

    func testShowWithoutValidToneDecodesAsHidden() throws {
        let snapshot = try decode(
            """
            {"schema_version":1,"ok":true,"configured":true,
             "keep":{"checked_at":"2026-10-31T14:26:00Z",
              "indicator":{"show":true,"count":3,
               "reason":"fresh","label":"3 notes","lines":[]}}}
            """)
        XCTAssertFalse(try XCTUnwrap(snapshot.indicator).show)
    }

    func testNegativeCountDecodesAsHidden() throws {
        let snapshot = try decode(
            """
            {"schema_version":1,"ok":true,"configured":true,
             "keep":{"checked_at":"2026-10-31T14:26:00Z",
              "indicator":{"show":true,"tone":"fresh","count":-1,
               "reason":"fresh","label":"notes","lines":[]}}}
            """)
        XCTAssertFalse(try XCTUnwrap(snapshot.indicator).show)
    }

    func testUnknownKeysAreIgnored() throws {
        let snapshot = try decode(
            """
            {"schema_version":1,"ok":true,"configured":true,
             "extra":"future",
             "keep":{"checked_at":"2026-10-31T14:26:00Z",
              "next_check_at":"2026-10-31T14:56:00Z",
              "future_field":1,
              "indicator":{"show":true,"tone":"fresh","count":1,
               "reason":"fresh","label":"1 Google Keep note to pull",
               "lines":["Google Keep · 1 note to pull"],"future":true}}}
            """)
        XCTAssertEqual(try XCTUnwrap(snapshot.indicator).count, 1)
    }

    func testMissingOptionalFieldsDecodeWithDefaults() throws {
        let snapshot = try decode("{}")
        XCTAssertEqual(snapshot.schemaVersion, 1)
        XCTAssertTrue(snapshot.ok)
        XCTAssertFalse(snapshot.configured)
        XCTAssertNil(snapshot.indicator)
        XCTAssertNil(snapshot.checkedAt)
        XCTAssertNil(snapshot.localDay)
        XCTAssertNil(snapshot.readDay)
        XCTAssertEqual(snapshot.reason, "unconfigured")
    }

    func testDecodeLeavesReadDayNilForStoreStamping() throws {
        let snapshot = try fixture("keep-status-fresh.json")
        XCTAssertNil(snapshot.readDay)
        XCTAssertNotNil(snapshot.localDay)
        let stamped = snapshot.withReadDay("2026-10-31")
        XCTAssertEqual(stamped.readDay, "2026-10-31")
        XCTAssertEqual(stamped.localDay, snapshot.localDay)
    }
}
