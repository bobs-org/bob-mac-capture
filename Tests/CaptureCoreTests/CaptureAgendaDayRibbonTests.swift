import XCTest

@testable import CaptureCore

final class CaptureAgendaDayRibbonTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        return try Data(contentsOf: url)
    }

    private func decodeFixture(_ name: String) throws -> CaptureAgendaSnapshot {
        try JSONDecoder().decode(
            CaptureAgendaSnapshot.self,
            from: fixture(name)
        )
    }

    private func ribbonFixture(_ name: String) throws -> CaptureAgendaDayRibbon {
        let snapshot = try decodeFixture(name)
        let span = try XCTUnwrap(snapshot.daySpan, name)
        return CaptureAgendaDayRibbon(
            daySpan: span,
            snapshotDate: snapshot.date ?? ""
        )
    }

    func testRunningFixtureDecodesWithMixedHueAndLabelledGap() throws {
        let snapshot = try decodeFixture("agenda-day-ribbon-running.json")
        let span = try XCTUnwrap(snapshot.daySpan)
        XCTAssertEqual(span.version, 1)
        XCTAssertEqual(span.state, .running)
        XCTAssertEqual(span.quality, .partial)
        XCTAssertNotNil(span.span)
        let sessions = span.segments.compactMap { segment -> CaptureAgendaDaySpan.SessionSegment? in
            if case .session(let session) = segment {
                return session
            }
            return nil
        }
        XCTAssertTrue(sessions.contains { $0.clock == "worked" && $0.hue == .aqua })
        XCTAssertTrue(sessions.contains { $0.isOffClock })
        let gaps = span.segments.compactMap { segment -> CaptureAgendaDaySpan.GapSegment? in
            if case .gap(let gap) = segment {
                return gap
            }
            return nil
        }
        XCTAssertTrue(gaps.contains { $0.labelled })
    }

    func testOpenGapTotalsAndHint() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-open-gap.json")
        XCTAssertTrue(ribbon.totalsText.contains("gaps"))
        XCTAssertTrue(ribbon.totalsText.contains("open"))
        XCTAssertNotNil(ribbon.daySpan.display.openHint)
        XCTAssertEqual(ribbon.accessibilityLabel, ribbon.daySpan.display.summary)
    }

    private func gapSegments(
        _ ribbon: CaptureAgendaDayRibbon
    ) -> [CaptureAgendaDaySpan.GapSegment] {
        ribbon.daySpan.segments.compactMap { segment -> CaptureAgendaDaySpan.GapSegment? in
            if case .gap(let gap) = segment {
                return gap
            }
            return nil
        }
    }

    func testSettledGapNotesDecodeAndAddNotedCountToTotals() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-noted.json")
        let gaps = gapSegments(ribbon)
        XCTAssertEqual(gaps.count, 2)
        XCTAssertEqual(gaps[0].notes.map(\.text), ["lunch", "school pickup"])
        XCTAssertEqual(
            gaps[0].notes.first,
            CaptureAgendaDaySpan.GapNote(
                at: "08:00",
                text: "lunch",
                line: 12,
                start: "08:00",
                end: "08:40",
                minutes: 40
            )
        )
        XCTAssertEqual(gaps[1].notes, [])
        XCTAssertEqual(ribbon.daySpan.gapNotes?.noted, 1)
        XCTAssertEqual(
            ribbon.daySpan.gapNotes?.display.summary,
            "◦ 1 of 2 noted · 1h 00m of 1h 20m"
        )
        XCTAssertEqual(ribbon.totalsText, "47% · 1h 20m gaps · ◦ 1 noted")
        // VoiceOver keeps reading Bob's sentence, which already counts
        // noted gaps.
        XCTAssertEqual(ribbon.accessibilityLabel, ribbon.daySpan.display.summary)
        XCTAssertTrue(ribbon.accessibilityLabel.hasSuffix("; 1 gap noted."))
    }

    func testOpenGapNotesDecodeAndAddNotedCountToTotals() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-open-gap-noted.json")
        XCTAssertEqual(ribbon.daySpan.live?.notes.map(\.text), ["email", "coffee"])
        XCTAssertEqual(ribbon.daySpan.gapNotes?.noted, 1)
        XCTAssertEqual(ribbon.totalsText, "67% · 30m gaps · ◦ 1 noted · ┄ 40m open")
        XCTAssertEqual(ribbon.accessibilityLabel, ribbon.daySpan.display.summary)
    }

    func testRibbonWithoutGapNotesKeepsTotals() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-open-gap.json")
        XCTAssertNil(ribbon.daySpan.gapNotes)
        XCTAssertEqual(ribbon.daySpan.live?.notes, [])
        XCTAssertTrue(gapSegments(ribbon).allSatisfy { $0.notes.isEmpty })
        XCTAssertEqual(ribbon.totalsText, "67% · 30m gaps · ┄ 40m open")
    }

    func testZeroNotedCountAddsNothingToTotals() throws {
        let span = CaptureAgendaDaySpan(
            gapNotes: CaptureAgendaDaySpan.GapNotes(noted: 0),
            display: CaptureAgendaDaySpan.Display(gaps: "1h 00m", coverage: "50%")
        )
        let ribbon = CaptureAgendaDayRibbon(daySpan: span, snapshotDate: "2026-08-28")
        XCTAssertEqual(ribbon.totalsText, "50% · 1h 00m gaps")
    }

    func testNoteSlicesFollowBobPartition() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-noted.json")
        let gap = try XCTUnwrap(gapSegments(ribbon).first)
        XCTAssertEqual(
            CaptureAgendaDayRibbon.noteSlices(gap.notes, gapStart: 480, gapEnd: 540),
            [480..<520, 520..<540]
        )
        XCTAssertEqual(
            CaptureAgendaDayRibbon.noteSlices(
                gapSegments(ribbon)[1].notes,
                gapStart: 570,
                gapEnd: 590
            ),
            []
        )
    }

    func testNoteSlicesShareSamePinClampAndFallBackToWholeGap() {
        typealias Note = CaptureAgendaDaySpan.GapNote
        let shared = [
            Note(at: "08:00", text: "lunch", start: "08:00", end: "08:40"),
            Note(at: "08:00", text: "errands", start: "08:00", end: "08:40"),
        ]
        XCTAssertEqual(
            CaptureAgendaDayRibbon.noteSlices(shared, gapStart: 480, gapEnd: 540),
            [480..<520]
        )
        XCTAssertEqual(
            CaptureAgendaDayRibbon.noteSlices([Note(text: "walk")], gapStart: 480, gapEnd: 540),
            [480..<540]
        )
        let outside = [
            Note(start: "07:00", end: "08:10"),
            Note(start: "09:30", end: "10:00"),
        ]
        XCTAssertEqual(
            CaptureAgendaDayRibbon.noteSlices(outside, gapStart: 480, gapEnd: 540),
            [480..<490]
        )
        XCTAssertEqual(
            CaptureAgendaDayRibbon.noteSlices(shared, gapStart: 540, gapEnd: 540),
            []
        )
    }

    func testOpenTailSliceFollowsLiveEdge() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-open-gap-noted.json")
        let notes = try XCTUnwrap(ribbon.daySpan.live?.notes)
        // Snapshot at 09:10; the edge has advanced to 09:25.
        XCTAssertEqual(
            CaptureAgendaDayRibbon.noteSlices(notes, gapStart: 510, gapEnd: 565, extendTail: true),
            [510..<530, 530..<565]
        )
        XCTAssertEqual(
            CaptureAgendaDayRibbon.noteSlices(notes, gapStart: 510, gapEnd: 565),
            [510..<530, 530..<550]
        )
        typealias Note = CaptureAgendaDaySpan.GapNote
        let sharedTail = [
            Note(at: "08:50", text: "coffee", start: "08:50", end: "09:10"),
            Note(at: "08:50", text: "chat", start: "08:50", end: "09:10"),
        ]
        XCTAssertEqual(
            CaptureAgendaDayRibbon.noteSlices(
                sharedTail,
                gapStart: 510,
                gapEnd: 565,
                extendTail: true
            ),
            [530..<565]
        )
    }

    func testNotStartedHidesRibbon() throws {
        let snapshot = try decodeFixture("agenda-day-ribbon-not-started.json")
        let span = try XCTUnwrap(snapshot.daySpan)
        XCTAssertFalse(span.isRibbonEligible(snapshotDate: snapshot.date, today: "2026-08-28"))
        let presentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-28"
        )
        XCTAssertNil(presentation.dayRibbonRow)
        XCTAssertFalse(presentation.dayRibbonNeedsTick)
    }

    func testAbsentDaySpanHidesRibbon() throws {
        let snapshot = try decodeFixture("agenda-day-ribbon-absent.json")
        XCTAssertNil(snapshot.daySpan)
        let presentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-28"
        )
        XCTAssertNil(presentation.dayRibbonRow)
    }

    func testMalformedRibbonBlockDoesNotFailAgenda() throws {
        let raw = """
        {"ok":true,"schema_version":1,"date":"2026-08-28","completed_summary":{"count":0,"minutes":0},"pomodoros":[],"warnings":[],"day_span":{"version":1,"date":"2026-08-28","state":"running","quality":"ok","span":{"start":"bad","end":"worse"},"tracked":{},"gaps":{},"segments":[{"kind":"bogus"}],"display":{},"warnings":"nope"}}
        """.data(using: .utf8)!
        // A malformed optional block decodes tolerantly: the snapshot
        // survives even when the ribbon block carries wrong shapes.
        let snapshot = try JSONDecoder().decode(CaptureAgendaSnapshot.self, from: raw)
        XCTAssertEqual(snapshot.date, "2026-08-28")
    }

    func testUnsupportedVersionHidesRibbon() throws {
        let raw = """
        {"ok":true,"schema_version":1,"date":"2026-08-28","completed_summary":{"count":0,"minutes":0},"pomodoros":[],"warnings":[],"day_span":{"version":99,"date":"2026-08-28","state":"running","quality":"ok","span":{"start":"07:30","end":"09:10","minutes":100},"tracked":{"minutes":90,"worked":0,"off_clock":90,"overlap":0},"gaps":{"minutes":10,"count":1,"numbered":1},"segments":[],"display":{"span":"1h 40m","tracked":"1h 30m","gaps":"10m","open":"–","coverage":"90%","summary":"s"},"warnings":[]}}
        """.data(using: .utf8)!
        let snapshot = try JSONDecoder().decode(CaptureAgendaSnapshot.self, from: raw)
        XCTAssertNil(snapshot.daySpan)
    }

    func testUnknownStatePreservesAgendaWithoutLive() throws {
        let raw = """
        {"ok":true,"schema_version":1,"date":"2026-08-28","completed_summary":{"count":0,"minutes":0},"pomodoros":[],"warnings":[],"day_span":{"version":1,"date":"2026-08-28","state":"napping","quality":"ok","span":{"start":"07:30","end":"09:10","minutes":100},"tracked":{"minutes":90,"worked":0,"off_clock":90,"overlap":0},"gaps":{"minutes":10,"count":1,"numbered":1},"segments":[],"live":{"kind":"napping","since":"08:10","minutes":5},"display":{"span":"1h 40m","tracked":"1h 30m","gaps":"10m","open":"5m","coverage":"90%","summary":"s"},"warnings":[]}}
        """.data(using: .utf8)!
        let snapshot = try JSONDecoder().decode(CaptureAgendaSnapshot.self, from: raw)
        let span = try XCTUnwrap(snapshot.daySpan)
        XCTAssertEqual(span.state, .other("napping"))
        let presentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-28"
        )
        XCTAssertNil(presentation.dayRibbonRow)
        XCTAssertFalse(presentation.dayRibbonNeedsTick)
    }

    func testMismatchedDayHidesRibbon() throws {
        let snapshot = try decodeFixture("agenda-day-ribbon-running.json")
        let presentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-29"
        )
        XCTAssertNil(presentation.dayRibbonRow)
    }

    func testSettledTotalsStableAcrossTicks() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-running.json")
        let first = ribbon.totalsText
        let later = ribbon.totalsText
        XCTAssertEqual(first, later)
        // Settled display strings stay unchanged until Bob refreshes.
        XCTAssertTrue(first.contains(ribbon.daySpan.display.gaps))
    }

    func testPartialReplacesCoverageWithAttention() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-partial.json")
        XCTAssertTrue(ribbon.isPartial)
        XCTAssertTrue(ribbon.totalsText.hasPrefix("◆"))
        XCTAssertFalse(ribbon.totalsText.contains(ribbon.daySpan.display.coverage))
    }

    func testForwardAndBackwardClocks() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-running.json")
        guard let asOf = ribbon.asOfDate else {
            XCTFail("missing as_of")
            return
        }
        let forward = asOf.addingTimeInterval(600)
        XCTAssertEqual(ribbon.elapsedMinutes(now: forward), 10)
        let backward = asOf.addingTimeInterval(-600)
        XCTAssertEqual(ribbon.elapsedMinutes(now: backward), 0)
        XCTAssertEqual(ribbon.advancedLiveMinutes(now: backward), ribbon.daySpan.live?.minutes ?? 0)
    }

    func testMissingAsOfDisablesTickButKeepsPaint() throws {
        let raw = try fixture("agenda-day-ribbon-running.json")
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        var span = try XCTUnwrap(dict["day_span"] as? [String: Any])
        span.removeValue(forKey: "as_of")
        dict["day_span"] = span
        let data = try JSONSerialization.data(withJSONObject: dict)
        let decoded = try JSONDecoder().decode(CaptureAgendaSnapshot.self, from: data)
        let presentation = CaptureAgendaPresentation(
            snapshot: decoded,
            today: "2026-08-28"
        )
        // Paint remains, but ticking disables without a valid as_of.
        XCTAssertNotNil(presentation.dayRibbonRow)
        XCTAssertFalse(presentation.dayRibbonNeedsTick)
    }

    func testRolloverHidesYesterdayRow() throws {
        let snapshot = try decodeFixture("agenda-day-ribbon-running.json")
        let presentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-29"
        )
        XCTAssertNil(presentation.dayRibbonRow)
    }

    func testOpenGapTintsAtFifteenMinutes() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-open-gap.json")
        // The fixture carries 40 settled open minutes, so the live
        // number is already past the 15-minute tint threshold.
        XCTAssertTrue(ribbon.isOpenTinted)
    }

    func testRunningVersusOpenGapWording() throws {
        let running = try ribbonFixture("agenda-day-ribbon-running.json")
        let open = try ribbonFixture("agenda-day-ribbon-open-gap.json")
        XCTAssertFalse(running.totalsText.contains("open"))
        XCTAssertTrue(open.totalsText.contains("open"))
        XCTAssertTrue(open.accessibilityValue(now: Date()).contains("Open gap"))
        XCTAssertTrue(running.accessibilityValue(now: Date()).contains("Running"))
    }

    func testRowOrderAndCompletedOnly() throws {
        let snapshot = try decodeFixture("agenda-day-ribbon-running.json")
        // The fixture carries no open pomodoros: a completed-only
        // same-day snapshot can still show a ribbon.
        XCTAssertTrue(snapshot.pomodoros.isEmpty)
        let presentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-28"
        )
        XCTAssertNotNil(presentation.dayRibbonRow)
        XCTAssertNotNil(presentation.dayRibbonCompactRow)
        let plan = CaptureAgendaFitPlanner.plan(
            presentation: presentation,
            heights: [:],
            budget: 10000,
            expanded: []
        )
        let kinds = plan.rows.map(\.kind)
        guard let ribbonIndex = kinds.firstIndex(of: .dayRibbon) else {
            XCTFail("missing ribbon row")
            return
        }
        XCTAssertEqual(kinds.first, .title)
        // Ribbon is fixed immediately after title and before headline.
        XCTAssertEqual(ribbonIndex, 1)
        if kinds.contains(.headline) {
            XCTAssertLessThan(ribbonIndex, kinds.firstIndex(of: .headline)!)
        }
    }

    func testFullToCompactBudgetingKeepsFoldOrder() throws {
        let snapshot = try decodeFixture("agenda-day-ribbon-running.json")
        let presentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-28"
        )
        let full = CaptureAgendaFitPlanner.plan(
            presentation: presentation,
            heights: [:],
            budget: 10000,
            expanded: []
        )
        let tight = CaptureAgendaFitPlanner.plan(
            presentation: presentation,
            heights: [:],
            budget: 10,
            expanded: []
        )
        // The compact form persists through later folds.
        XCTAssertTrue(full.rows.contains { $0.kind == .dayRibbon })
        XCTAssertTrue(tight.rows.contains { $0.kind == .dayRibbon })
    }

    func testMinutesAccepts2400AndRejectsBad() {
        XCTAssertEqual(CaptureAgendaDayRibbon.minutes("24:00"), 1440)
        XCTAssertNil(CaptureAgendaDayRibbon.minutes("24:01"))
        XCTAssertNil(CaptureAgendaDayRibbon.minutes("bad"))
        XCTAssertEqual(CaptureAgendaDayRibbon.minutes("08:10"), 490)
    }
}
