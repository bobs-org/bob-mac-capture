import XCTest

@testable import CaptureCore

final class KeepStatusPresentationTests: XCTestCase {
    private let locale = Locale(identifier: "en_US_POSIX")
    private let utc = TimeZone(identifier: "UTC")!

    private func keepFixture(_ name: String) throws -> KeepStatusSnapshot {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        let decoded: KeepStatusSnapshot = try JSONDecoder().decode(
            KeepStatusSnapshot.self,
            from: Data(contentsOf: url)
        )
        // Fixtures validate on their observation day: stamp the
        // app-local read day so the mark paints. Cross-midnight tests
        // below stamp a different read day explicitly.
        if let day = decoded.localDay {
            return decoded.withReadDay(day)
        }
        // Auth/unverified fixtures may lack a parsable observation;
        // validate today so Bob's `show` still paints sign-in.
        return decoded.withReadDay("2026-10-31")
    }

    private func validated(_ snapshot: KeepStatusSnapshot, readDay: String) -> KeepStatusSnapshot {
        snapshot.withReadDay(readDay)
    }

    private func agendaFixture(_ name: String) throws -> CaptureAgendaSnapshot {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        return try JSONDecoder().decode(
            CaptureAgendaSnapshot.self,
            from: Data(contentsOf: url)
        )
    }

    private func walksOn(_ today: String, label: String) throws
        -> WalkAttentionSnapshot
    {
        let json = """
            {
              "schema_version": 1,
              "date": "\(today)",
              "walks": [{
                "family": "s",
                "available": true,
                "attention": true,
                "tier": "next",
                "label": "\(label)",
                "counts": {"walk": 1, "commitments": 1}
              }]
            }
            """
        return try JSONDecoder().decode(
            WalkAttentionSnapshot.self,
            from: Data(json.utf8))
    }

    func testFreshMarkPresentsWithCountAndLabel() throws {
        let keep = try keepFixture("keep-status-fresh.json")
        let today = try XCTUnwrap(keep.localDay)
        let mark = try XCTUnwrap(
            CaptureAgendaPresentation.makeKeepMark(
                keep: keep, today: today, timeZone: utc))
        XCTAssertEqual(mark.tone, .fresh)
        XCTAssertEqual(mark.count, 3)
        XCTAssertEqual(mark.label, "3 Google Keep notes to pull")
    }

    func testSigninMarkPresentsWithoutCount() throws {
        let keep = try keepFixture("keep-status-signin.json")
        let today = try XCTUnwrap(keep.localDay)
        let mark = try XCTUnwrap(
            CaptureAgendaPresentation.makeKeepMark(
                keep: keep, today: today, timeZone: utc))
        XCTAssertEqual(mark.tone, .signin)
        XCTAssertNil(mark.count)
        XCTAssertEqual(mark.label, "Google Keep sign-in expired")
    }

    func testHiddenSnapshotsPresentNothing() throws {
        for name in [
            "keep-status-unverified.json",
            "keep-status-unconfigured.json",
            "keep-status-older-bob.json",
        ] {
            let keep = try keepFixture(name)
            let today = keep.localDay ?? "2026-10-31"
            XCTAssertNil(
                CaptureAgendaPresentation.makeKeepMark(
                    keep: keep, today: today, timeZone: utc),
                name)
        }
        XCTAssertNil(
            CaptureAgendaPresentation.makeKeepMark(
                keep: nil, today: "2026-10-31", timeZone: utc))
    }

    func testDateGuardEmptiesAnotherDay() throws {
        let keep = try keepFixture("keep-status-fresh.json")
        _ = try XCTUnwrap(keep.localDay)
        XCTAssertNil(
            CaptureAgendaPresentation.makeKeepMark(
                keep: keep, today: "1999-01-01", timeZone: utc))
    }

    func testFreshHelpAppendsCheckedAndPullHint() throws {
        let keep = try keepFixture("keep-status-fresh.json")
        let today = try XCTUnwrap(keep.localDay)
        let mark = try XCTUnwrap(
            CaptureAgendaPresentation.makeKeepMark(
                keep: keep, today: today, timeZone: utc))
        let lines = try XCTUnwrap(keep.indicator).lines
        XCTAssertEqual(Array(mark.help.prefix(lines.count)), lines)
        XCTAssertTrue(mark.help.contains { $0.hasPrefix("Checked ") })
        XCTAssertEqual(mark.help.last, "Run bob gkeep pull to bring them in")
    }

    func testStaleHelpAppendsPullHintWithoutChecked() throws {
        let keep = try keepFixture("keep-status-stale-offline.json")
        let today = try XCTUnwrap(keep.localDay)
        let mark = try XCTUnwrap(
            CaptureAgendaPresentation.makeKeepMark(
                keep: keep, today: today, timeZone: utc))
        let lines = try XCTUnwrap(keep.indicator).lines
        XCTAssertEqual(Array(mark.help.prefix(lines.count)), lines)
        XCTAssertFalse(mark.help.contains { $0.hasPrefix("Checked ") })
        XCTAssertEqual(mark.help.last, "Run bob gkeep pull to bring them in")
    }

    func testSigninHelpIsBobsLines() throws {
        let keep = try keepFixture("keep-status-signin.json")
        let today = try XCTUnwrap(keep.localDay)
        let mark = try XCTUnwrap(
            CaptureAgendaPresentation.makeKeepMark(
                keep: keep, today: today, timeZone: utc))
        XCTAssertEqual(mark.help, try XCTUnwrap(keep.indicator).lines)
    }

    func testPresentationThreadsMarkIntoTitleRow() throws {
        let keep = try keepFixture("keep-status-fresh.json")
        let today = try XCTUnwrap(keep.localDay)
        let presentation = CaptureAgendaPresentation(
            snapshot: try agendaFixture("agenda-empty.json"),
            today: today,
            locale: locale,
            keep: keep)
        XCTAssertEqual(presentation.keepMark?.tone, .fresh)
        XCTAssertEqual(presentation.titleRow.keepMark?.tone, .fresh)
        XCTAssertEqual(presentation.titleRow.keepMark?.count, 3)
    }

    func testPresentationHidesMarkAnotherDay() throws {
        let keep = try keepFixture("keep-status-fresh.json")
        let presentation = CaptureAgendaPresentation(
            snapshot: try agendaFixture("agenda-empty.json"),
            today: "1999-01-01",
            locale: locale,
            keep: keep)
        XCTAssertNil(presentation.keepMark)
        XCTAssertNil(presentation.titleRow.keepMark)
    }

    func testAccessibilityLabelAppendsKeepAfterWalks() throws {
        let keep = try keepFixture("keep-status-fresh.json")
        let today = try XCTUnwrap(keep.localDay)
        let keepLabel = try XCTUnwrap(keep.indicator?.label)
        let walksLabel = "Review: 1 due"
        let presentation = CaptureAgendaPresentation(
            snapshot: try agendaFixture("agenda-empty.json"),
            today: today,
            locale: locale,
            walks: try walksOn(today, label: walksLabel),
            keep: keep)
        let spoken = try XCTUnwrap(presentation.titleRow.accessibilityLabel)
        let walksRange = try XCTUnwrap(spoken.range(of: walksLabel))
        let keepRange = try XCTUnwrap(spoken.range(of: keepLabel))
        XCTAssertTrue(walksRange.lowerBound < keepRange.lowerBound)
    }

    func testRowKeyChangesWhenMarkChanges() throws {
        let keep = try keepFixture("keep-status-fresh.json")
        let today = try XCTUnwrap(keep.localDay)
        let agenda = try agendaFixture("agenda-empty.json")
        let plain = CaptureAgendaPresentation(
            snapshot: agenda, today: today, locale: locale)
        let marked = CaptureAgendaPresentation(
            snapshot: agenda, today: today, locale: locale, keep: keep)
        XCTAssertNotEqual(plain.titleRow.key, marked.titleRow.key)
        XCTAssertEqual(marked.titleRow.key.keepMark?.tone, .fresh)
        XCTAssertTrue(marked.titleRow.key.hasAccessory)
    }

    func testLoadingThreadsMark() throws {
        let keep = try keepFixture("keep-status-fresh.json")
        let today = try XCTUnwrap(keep.readDay)
        let loading = CaptureAgendaPresentation.loading(
            today: today, keep: keep)
        XCTAssertEqual(loading.keepMark?.tone, .fresh)
        XCTAssertEqual(loading.titleRow.keepMark?.tone, .fresh)
    }

    func testFreshObservedYesterdayStillPaintsWhenReadToday() throws {
        let decoded = try keepFixture("keep-status-fresh.json")
        let observed = try XCTUnwrap(decoded.localDay)
        // Observation yesterday, validated today: Bob's `show` wins.
        let reread = validated(decoded, readDay: "2026-11-01")
        XCTAssertNotEqual(observed, "2026-11-01")
        let mark = try XCTUnwrap(
            CaptureAgendaPresentation.makeKeepMark(
                keep: reread, today: "2026-11-01", timeZone: utc))
        XCTAssertEqual(mark.tone, .fresh)
        XCTAssertEqual(mark.count, 3)
    }

    func testStaleObservedYesterdayStillPaintsWhenReadToday() throws {
        let decoded = try keepFixture("keep-status-stale-offline.json")
        let reread = validated(decoded, readDay: "2026-11-01")
        let mark = try XCTUnwrap(
            CaptureAgendaPresentation.makeKeepMark(
                keep: reread, today: "2026-11-01", timeZone: utc))
        XCTAssertEqual(mark.tone, .stale)
        XCTAssertEqual(mark.count, 2)
    }

    func testSigninWithOldObservationPaintsWhenReadToday() throws {
        let decoded = try keepFixture("keep-status-signin.json")
        let reread = validated(decoded, readDay: "2026-11-01")
        let mark = try XCTUnwrap(
            CaptureAgendaPresentation.makeKeepMark(
                keep: reread, today: "2026-11-01", timeZone: utc))
        XCTAssertEqual(mark.tone, .signin)
        XCTAssertNil(mark.count)
    }

    func testUnvalidatedReadNeverPaints() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/keep-status-fresh.json")
        let decoded: KeepStatusSnapshot = try JSONDecoder().decode(
            KeepStatusSnapshot.self, from: Data(contentsOf: url))
        XCTAssertNil(decoded.readDay)
        XCTAssertNil(
            CaptureAgendaPresentation.makeKeepMark(
                keep: decoded, today: decoded.localDay ?? "2026-10-31",
                timeZone: utc))
    }
}
