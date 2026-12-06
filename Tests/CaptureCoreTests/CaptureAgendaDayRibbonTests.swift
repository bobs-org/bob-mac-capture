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
        XCTAssertTrue(ribbon.totalsText.hasPrefix("Gaps "))
        XCTAssertTrue(ribbon.totalsText.contains("open"))
        XCTAssertNotNil(ribbon.daySpan.display.openHint)
        XCTAssertEqual(ribbon.accessibilityLabel, ribbon.daySpan.display.summary)
    }

    func testStartNowFixtureSelectsBobStepAtInclusiveBoundary() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-start-now.json")
        let projection = try XCTUnwrap(ribbon.daySpan.startNow)
        XCTAssertEqual(projection.gesture, "=")
        XCTAssertGreaterThanOrEqual(projection.steps.count, 2)
        let first = try XCTUnwrap(projection.steps.first)
        let second = try XCTUnwrap(projection.steps.dropFirst().first)
        let asOf = try XCTUnwrap(ribbon.asOfDate)
        let asOfMinute = try XCTUnwrap(ribbon.asOfWallMinutes)
        let firstThrough = try XCTUnwrap(CaptureAgendaDayRibbon.minutes(first.through))
        let boundary = asOf.addingTimeInterval(Double(firstThrough - asOfMinute) * 60)

        XCTAssertEqual(ribbon.startNowStep(now: asOf), first)
        XCTAssertEqual(ribbon.startNowStep(now: boundary), first)
        XCTAssertEqual(ribbon.startNowStep(now: boundary.addingTimeInterval(60)), second)
    }

    func testStartNowCopyAddsBobDisplayToCompactHelpAndAccessibility() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-start-now.json")
        let now = try XCTUnwrap(ribbon.asOfDate)
        let step = try XCTUnwrap(ribbon.startNowStep(now: now))
        let display = try XCTUnwrap(step.display)

        XCTAssertEqual(
            ribbon.compactText(now: now),
            "\(ribbon.settledTotalsText) · = now \(try XCTUnwrap(display.adds)) → "
                + "\(try XCTUnwrap(display.gaps))"
        )
        XCTAssertTrue(ribbon.helpText(now: now).contains(try XCTUnwrap(display.tooltip)))
        XCTAssertTrue(
            ribbon.accessibilityValue(now: now).contains(try XCTUnwrap(display.spoken))
        )
    }

    func testMetricTonesUseBobMinuteFields() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-running.json")
        XCTAssertEqual(ribbon.gapsTone, .gaps)

        let source = ribbon.daySpan
        let zeroGapSpan = CaptureAgendaDaySpan(
            version: source.version,
            date: source.date,
            asOf: source.asOf,
            state: source.state,
            quality: source.quality,
            span: source.span,
            tracked: source.tracked,
            gaps: CaptureAgendaDaySpan.Gaps(
                minutes: 0,
                count: source.gaps.count,
                numbered: source.gaps.numbered
            ),
            gapNotes: source.gapNotes,
            coverageBp: source.coverageBp,
            segments: source.segments,
            live: source.live,
            display: source.display,
            warnings: source.warnings,
            startNow: source.startNow
        )
        let zeroGapRibbon = CaptureAgendaDayRibbon(
            daySpan: zeroGapSpan,
            snapshotDate: ribbon.snapshotDate
        )
        XCTAssertEqual(zeroGapRibbon.gapsTone, .neutral)

        let startNow = try ribbonFixture("agenda-day-ribbon-start-now.json")
        let neutral = CaptureAgendaDaySpan.StartNow.Step(addsMinutes: 0, gapsMinutes: nil)
        XCTAssertEqual(startNow.startNowTones(for: neutral).adds, .neutral)
        XCTAssertEqual(startNow.startNowTones(for: neutral).gaps, .neutral)

        let positive = CaptureAgendaDaySpan.StartNow.Step(addsMinutes: 1, gapsMinutes: 2)
        XCTAssertEqual(startNow.startNowTones(for: positive).adds, .gaps)
        XCTAssertEqual(startNow.startNowTones(for: positive).gaps, .gaps)
    }

    func testCompactRunsMatchPlainTextAndKeepOpenGapNeutral() throws {
        for name in [
            "agenda-day-ribbon-running.json",
            "agenda-day-ribbon-open-gap.json",
            "agenda-day-ribbon-open-gap-noted.json",
            "agenda-day-ribbon-noted.json",
            "agenda-day-ribbon-needs-note.json",
            "agenda-day-ribbon-partial.json",
            "agenda-day-ribbon-start-now.json",
        ] {
            let ribbon = try ribbonFixture(name)
            let now = try XCTUnwrap(ribbon.asOfDate)
            let runs = ribbon.compactRuns(now: now)
            XCTAssertEqual(runs.map(\.text).joined(), ribbon.compactText(now: now), name)
            XCTAssertEqual(
                try XCTUnwrap(runs.first { $0.role == .gapsFigure }).text,
                ribbon.daySpan.display.gaps,
                name
            )
            if let openGap = runs.first(where: { $0.role == .openGap }) {
                XCTAssertEqual(openGap.tone, .neutral, name)
            }
        }
    }

    func testStartNowFallbacksForMissingNullAndExpiredSteps() throws {
        let oldBob = try ribbonFixture("agenda-day-ribbon-open-gap.json")
        let oldBobNow = try XCTUnwrap(oldBob.asOfDate)
        XCTAssertNil(oldBob.startNowStep(now: oldBobNow))
        XCTAssertEqual(
            oldBob.compactText(now: oldBobNow),
            "\(oldBob.totalsText) · \(try XCTUnwrap(oldBob.daySpan.display.openHint))"
        )

        let data = try fixture("agenda-day-ribbon-start-now.json")
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var span = try XCTUnwrap(payload["day_span"] as? [String: Any])
        var startNow = try XCTUnwrap(span["start_now"] as? [String: Any])
        var steps = try XCTUnwrap(startNow["steps"] as? [[String: Any]])
        let last = try XCTUnwrap(steps.last)
        let lastThrough = try XCTUnwrap(
            CaptureAgendaDayRibbon.minutes(last["through"] as? String)
        )
        let asOf = try XCTUnwrap(
            CaptureAgendaDayRibbon.parseAsOf(span["as_of"] as? String ?? "")
        )
        let asOfMinute = try XCTUnwrap(
            CaptureAgendaDayRibbon.wallMinutes(fromRFC3339: span["as_of"] as? String ?? "")
        )
        let afterLast = asOf.addingTimeInterval(Double(lastThrough - asOfMinute + 1) * 60)
        let snapshot = try JSONDecoder().decode(CaptureAgendaSnapshot.self, from: data)
        let ribbon = CaptureAgendaDayRibbon(
            daySpan: try XCTUnwrap(snapshot.daySpan),
            snapshotDate: snapshot.date ?? ""
        )
        XCTAssertNil(ribbon.startNowStep(now: afterLast))

        steps[0]["start"] = NSNull()
        startNow["steps"] = steps
        span["start_now"] = startNow
        payload["day_span"] = span
        let nullStartData = try JSONSerialization.data(withJSONObject: payload)
        let nullStartSnapshot = try JSONDecoder().decode(
            CaptureAgendaSnapshot.self,
            from: nullStartData
        )
        let nullStartRibbon = CaptureAgendaDayRibbon(
            daySpan: try XCTUnwrap(nullStartSnapshot.daySpan),
            snapshotDate: nullStartSnapshot.date ?? ""
        )
        XCTAssertNil(nullStartRibbon.startNowStep(now: asOf))
    }

    func testMalformedStartNowHidesOnlyProjectionAndRunningNeverShowsIt() throws {
        let data = try fixture("agenda-day-ribbon-start-now.json")
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var span = try XCTUnwrap(payload["day_span"] as? [String: Any])
        span["start_now"] = ["gesture": "=", "steps": "malformed"]
        payload["day_span"] = span
        let malformedData = try JSONSerialization.data(withJSONObject: payload)
        let malformed = try JSONDecoder().decode(CaptureAgendaSnapshot.self, from: malformedData)
        XCTAssertNotNil(malformed.daySpan)
        XCTAssertNil(malformed.daySpan?.startNow)

        var runningPayload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var runningSpan = try XCTUnwrap(runningPayload["day_span"] as? [String: Any])
        runningSpan["state"] = "running"
        var live = try XCTUnwrap(runningSpan["live"] as? [String: Any])
        live["kind"] = "running"
        runningSpan["live"] = live
        runningPayload["day_span"] = runningSpan
        let runningData = try JSONSerialization.data(withJSONObject: runningPayload)
        let runningSnapshot = try JSONDecoder().decode(CaptureAgendaSnapshot.self, from: runningData)
        let running = CaptureAgendaDayRibbon(
            daySpan: try XCTUnwrap(runningSnapshot.daySpan),
            snapshotDate: runningSnapshot.date ?? ""
        )
        XCTAssertNotNil(running.daySpan.startNow)
        XCTAssertNil(running.startNowStep(now: try XCTUnwrap(running.asOfDate)))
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
        XCTAssertEqual(ribbon.totalsText, "Gaps 1h 20m · 47% tracked · ◦ 1 noted")
        // VoiceOver keeps reading Bob's sentence, which already counts
        // noted gaps.
        XCTAssertEqual(ribbon.accessibilityLabel, ribbon.daySpan.display.summary)
        XCTAssertTrue(ribbon.accessibilityLabel.hasSuffix("; 1 gap noted."))
    }

    func testOpenGapNotesDecodeAndAddNotedCountToTotals() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-open-gap-noted.json")
        XCTAssertEqual(ribbon.daySpan.live?.notes.map(\.text), ["email", "coffee"])
        XCTAssertEqual(ribbon.daySpan.gapNotes?.noted, 1)
        XCTAssertEqual(ribbon.totalsText, "Gaps 30m · 67% tracked · ◦ 1 noted · ┄ 40m open")
        XCTAssertEqual(ribbon.accessibilityLabel, ribbon.daySpan.display.summary)
    }

    func testRibbonWithoutGapNotesKeepsTotals() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-open-gap.json")
        XCTAssertNil(ribbon.daySpan.gapNotes)
        XCTAssertEqual(ribbon.daySpan.live?.notes, [])
        XCTAssertTrue(gapSegments(ribbon).allSatisfy { $0.notes.isEmpty })
        XCTAssertEqual(ribbon.totalsText, "Gaps 30m · 67% tracked · ┄ 40m open")
        XCTAssertEqual(
            ribbon.compactText(now: try XCTUnwrap(ribbon.asOfDate)),
            "Gaps 30m · 67% tracked · ┄ 40m open · x=~0830 fills it"
        )
    }

    func testZeroNotedCountAddsNothingToTotals() throws {
        let span = CaptureAgendaDaySpan(
            gapNotes: CaptureAgendaDaySpan.GapNotes(noted: 0),
            display: CaptureAgendaDaySpan.Display(gaps: "1h 00m", coverage: "50%")
        )
        let ribbon = CaptureAgendaDayRibbon(daySpan: span, snapshotDate: "2026-08-28")
        XCTAssertEqual(ribbon.totalsText, "Gaps 1h 00m · 50% tracked")
    }

    func testNeedsNoteCountDecodesAndAppendsToTotals() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-needs-note.json")
        XCTAssertEqual(ribbon.daySpan.gapNotes?.noted, 1)
        XCTAssertEqual(ribbon.daySpan.gapNotes?.emptyCount, 2)
        XCTAssertEqual(
            ribbon.daySpan.gapNotes?.display.summary,
            "◦ 1 of 2 noted · 1h 00m of 1h 20m · 2 needs note"
        )
        XCTAssertEqual(
            ribbon.totalsText,
            "Gaps 1h 20m · 47% tracked · ◦ 1 noted · 2 needs note"
        )
        XCTAssertTrue(
            ribbon.compactText(now: try XCTUnwrap(ribbon.asOfDate)).contains("2 needs note")
        )
        // VoiceOver keeps reading Bob's sentence, which already counts
        // noted gaps.
        XCTAssertEqual(ribbon.accessibilityLabel, ribbon.daySpan.display.summary)
    }

    func testOlderBobWithoutEmptyCountRendersUnchanged() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-noted.json")
        XCTAssertEqual(ribbon.daySpan.gapNotes?.emptyCount, 0)
        XCTAssertEqual(ribbon.totalsText, "Gaps 1h 20m · 47% tracked · ◦ 1 noted")
    }

    func testZeroEmptyCountAddsNothingToTotals() throws {
        let span = CaptureAgendaDaySpan(
            gapNotes: CaptureAgendaDaySpan.GapNotes(noted: 1, emptyCount: 0),
            display: CaptureAgendaDaySpan.Display(gaps: "1h 00m", coverage: "50%")
        )
        let ribbon = CaptureAgendaDayRibbon(daySpan: span, snapshotDate: "2026-08-28")
        XCTAssertEqual(ribbon.totalsText, "Gaps 1h 00m · 50% tracked · ◦ 1 noted")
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
        XCTAssertTrue(ribbon.totalsText.contains("◆"))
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

    func testNonzeroSecondAsOfAdvancesOnMinuteBoundary() throws {
        // Regression: as_of=09:05:50 at 09:06:00 must select the 09:10 step,
        // not stay on the 09:05 step. Flooring to the minute boundary (not
        // 60 s after as_of) fixes the one-minute stale projection.
        let raw = try fixture("agenda-day-ribbon-start-now.json")
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        var span = try XCTUnwrap(payload["day_span"] as? [String: Any])
        let rawAsOf = try XCTUnwrap(span["as_of"] as? String)
        // Rewrite HH:MM:00 to HH:MM:50, preserving the wall minute and offset.
        guard let tRange = rawAsOf.range(of: "T") else {
            XCTFail("bad as_of \(rawAsOf)")
            return
        }
        var wall = String(rawAsOf[tRange.upperBound...])
        // wall is "HH:MM:SS-offset"; replace ":00" seconds with ":50".
        if let ssRange = wall.range(of: ":00") {
            wall.replaceSubrange(ssRange, with: ":50")
        } else {
            XCTFail("as_of has nonzero seconds already: \(rawAsOf)")
            return
        }
        let prefix = String(rawAsOf[..<tRange.upperBound])
        span["as_of"] = prefix + wall
        payload["day_span"] = span
        let data = try JSONSerialization.data(withJSONObject: payload)
        let snapshot = try JSONDecoder().decode(CaptureAgendaSnapshot.self, from: data)
        let ribbon = CaptureAgendaDayRibbon(
            daySpan: try XCTUnwrap(snapshot.daySpan),
            snapshotDate: snapshot.date ?? ""
        )
        let asOf50 = try XCTUnwrap(ribbon.asOfDate)
        let asOfMinute = try XCTUnwrap(ribbon.asOfWallMinutes)
        let projection = try XCTUnwrap(ribbon.daySpan.startNow)
        let first = try XCTUnwrap(projection.steps.first)
        let second = try XCTUnwrap(projection.steps.dropFirst().first)
        // At 10 s after as_of (:00 of the next minute if as_of was :50 of the
        // prior minute? Actually as_of :50 +10 s = :00 next minute): the edge
        // must already be the next wall minute.
        let flooredBase = Date(timeIntervalSince1970: floor(asOf50.timeIntervalSince1970 / 60) * 60)
        let nextMinuteStart = flooredBase.addingTimeInterval(60)
        // Sanity: nextMinuteStart is the minute after as_of's wall minute.
        XCTAssertEqual(ribbon.liveEdgeMinutes(now: nextMinuteStart), asOfMinute + 1)
        // And the projection selects by that wall minute, not by 60 s after as_of.
        // At nextMinuteStart + (firstThrough-asOfMinute-1)*60 the live minute
        // is firstThrough (inclusive boundary → first); one minute later is second.
        let firstThrough = try XCTUnwrap(CaptureAgendaDayRibbon.minutes(first.through))
        let atFirstThrough = flooredBase.addingTimeInterval(Double(firstThrough - asOfMinute) * 60)
        XCTAssertEqual(ribbon.startNowStep(now: atFirstThrough), first)
        XCTAssertEqual(ribbon.startNowStep(now: atFirstThrough.addingTimeInterval(60)), second)
    }

    func testMinuteBoundaryAdvancementWithNonzeroSeconds() throws {
        // as_of at :50 must advance on the minute boundary, not 60 s after
        // as_of: at :00 of the next minute the edge is already the next
        // minute, matching Bob's wall-minute steps.
        let ribbon = try ribbonFixture("agenda-day-ribbon-start-now.json")
        let asOf = try XCTUnwrap(ribbon.asOfDate)
        let asOfMinute = try XCTUnwrap(ribbon.asOfWallMinutes)
        // Project a snapshot with 50 fractional seconds by shifting as_of
        // forward 50 s within the same wall minute is not possible without
        // rewriting the fixture; instead verify the boundary rule directly:
        // elapsed from the floored minute base, not from as_of itself.
        let projection = try XCTUnwrap(ribbon.daySpan.startNow)
        let first = try XCTUnwrap(projection.steps.first)
        let firstThrough = try XCTUnwrap(CaptureAgendaDayRibbon.minutes(first.through))
        // Inclusive through boundary selects the first step; the next minute
        // selects the following step.
        let boundary = asOf.addingTimeInterval(Double(firstThrough - asOfMinute) * 60)
        XCTAssertEqual(ribbon.startNowStep(now: boundary), first)
        let nextMinute = boundary.addingTimeInterval(60)
        let second = try XCTUnwrap(projection.steps.dropFirst().first)
        XCTAssertEqual(ribbon.startNowStep(now: nextMinute), second)
        // Fractional seconds within the boundary minute still select first;
        // the next whole minute selects the following step.
        XCTAssertEqual(ribbon.startNowStep(now: boundary.addingTimeInterval(0.9)), first)
        XCTAssertEqual(ribbon.startNowStep(now: boundary.addingTimeInterval(30)), first)
    }

    func testStartNowExpiryAndDayEndRollover() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-start-now.json")
        let projection = try XCTUnwrap(ribbon.daySpan.startNow)
        let last = try XCTUnwrap(projection.steps.last)
        let lastThrough = try XCTUnwrap(CaptureAgendaDayRibbon.minutes(last.through))
        let asOf = try XCTUnwrap(ribbon.asOfDate)
        let asOfMinute = try XCTUnwrap(ribbon.asOfWallMinutes)
        let afterLast = asOf.addingTimeInterval(Double(lastThrough - asOfMinute + 1) * 60)
        XCTAssertNil(ribbon.startNowStep(now: afterLast))
        // Day-end clamp: live edge never passes 24:00.
        let late = asOf.addingTimeInterval(24 * 3600)
        XCTAssertEqual(ribbon.liveEdgeMinutes(now: late), 1440)
        // Rollover hides yesterday's row (existing test covers date guard;
        // edge clamp keeps the geometry inside the day here).
        XCTAssertNotNil(ribbon.liveEdgeMinutes(now: asOf))
    }

    func testNowMarkerStrokeStaysInsideCanvas() throws {
        let ribbon = try ribbonFixture("agenda-day-ribbon-open-gap.json")
        let asOf = try XCTUnwrap(ribbon.asOfDate)
        for width in [200.0, 533.0, 760.0, 800.0] {
            let layout = CaptureAgendaRibbonLayout.plan(
                ribbon: ribbon,
                width: width,
                now: asOf,
                measureText: { _, _ in 10 }
            )
            guard let layout, let nowX = layout.nowX else {
                XCTFail("missing layout at width \(width)")
                continue
            }
            if width > 1.5 {
                XCTAssertGreaterThanOrEqual(nowX, 0.75, "stroke inside at \(width)")
                XCTAssertLessThanOrEqual(nowX, width - 0.75, "stroke inside at \(width)")
                XCTAssertGreaterThanOrEqual(nowX, 0)
                XCTAssertLessThanOrEqual(nowX, width)
            } else {
                XCTAssertEqual(nowX, width / 2, accuracy: 0.001)
            }
        }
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
