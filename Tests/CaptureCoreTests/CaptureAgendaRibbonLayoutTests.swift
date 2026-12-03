import XCTest

@testable import CaptureCore

final class CaptureAgendaRibbonLayoutTests: XCTestCase {
    private func session(_ start: String, _ end: String, offClock: Bool = false)
        -> CaptureAgendaDaySpan.Segment
    {
        .session(
            CaptureAgendaDaySpan.SessionSegment(
                start: start,
                end: end,
                clock: offClock ? "off_clock" : "worked",
                line: 1
            )
        )
    }

    private func gap(
        _ start: String,
        _ end: String,
        minutes: Int,
        labelled: Bool = true,
        notes: [CaptureAgendaDaySpan.GapNote] = []
    ) -> CaptureAgendaDaySpan.Segment {
        .gap(
            CaptureAgendaDaySpan.GapSegment(
                start: start,
                end: end,
                minutes: minutes,
                labelled: labelled,
                notes: notes
            )
        )
    }

    private func ribbon(
        start: String = "07:00",
        end: String = "09:00",
        segments: [CaptureAgendaDaySpan.Segment],
        live: CaptureAgendaDaySpan.Live? = nil,
        asOf: String? = nil
    ) -> CaptureAgendaDayRibbon {
        CaptureAgendaDayRibbon(
            daySpan: CaptureAgendaDaySpan(
                version: 1,
                date: "2026-08-28",
                asOf: asOf,
                state: live == nil ? .closed : .openGap,
                quality: .ok,
                span: .init(start: start, end: end),
                segments: segments,
                live: live
            ),
            snapshotDate: "2026-08-28"
        )
    }

    private func layout(
        _ ribbon: CaptureAgendaDayRibbon,
        width: Double,
        now: Date = Date(),
        measure: @escaping (String, CaptureAgendaRibbonLayout.TextSize) -> Double = { text, _ in
            Double(text.count * 7)
        }
    ) throws -> CaptureAgendaRibbonLayout {
        try XCTUnwrap(
            CaptureAgendaRibbonLayout.plan(
                ribbon: ribbon,
                width: width,
                now: now,
                measureText: measure
            )
        )
    }

    func testTouchingAndOverlappingSessionsCreateSeamsWithoutGapRectangles() throws {
        let ribbon = ribbon(
            segments: [
                session("07:00", "08:00"),
                session("08:00", "08:30"),
                session("08:20", "08:45"),
            ]
        )
        let result = try layout(ribbon, width: 400)

        XCTAssertEqual(result.sessions.count, 3)
        XCTAssertEqual(result.seams.count, 2)
        XCTAssertTrue(result.gaps.isEmpty)
    }

    func testGapLabelFitsInsideGapAndNoteRingYieldsToLabel() throws {
        let note = CaptureAgendaDaySpan.GapNote(
            at: "08:00",
            text: "lunch",
            start: "08:00",
            end: "09:00"
        )
        let ribbon = ribbon(
            segments: [
                session("07:00", "08:00"),
                gap("08:00", "09:00", minutes: 60, notes: [note]),
            ]
        )
        let result = try layout(
            ribbon,
            width: 400,
            measure: { _, _ in 20 }
        )
        let plannedGap = try XCTUnwrap(result.gaps.first)
        let label = try XCTUnwrap(plannedGap.label)
        let ring = try XCTUnwrap(plannedGap.ringCenters.first)

        XCTAssertGreaterThanOrEqual(label.x, plannedGap.rect.x)
        XCTAssertLessThanOrEqual(label.x + label.width, plannedGap.rect.x + plannedGap.rect.width)
        XCTAssertLessThan(ring + 2.5, label.x)
    }

    func testGapLabelIsHiddenWhenItDoesNotFit() throws {
        let ribbon = ribbon(
            segments: [
                session("07:00", "08:00"),
                gap("08:00", "08:15", minutes: 15),
            ]
        )
        let result = try layout(ribbon, width: 100, measure: { _, _ in 20 })
        XCTAssertNil(result.gaps.first?.label)
    }

    func testOpenTailEndsAtLiveEdgeAndNowMarkerStaysInsideCanvas() throws {
        let asOf = "2026-08-28T08:10:00+00:00"
        let ribbon = ribbon(
            start: "07:00",
            end: "08:00",
            segments: [session("07:00", "08:00")],
            live: .init(kind: .openGap, since: "08:00", minutes: 10),
            asOf: asOf
        )
        let snapshot = try XCTUnwrap(CaptureAgendaDayRibbon.parseAsOf(asOf))
        let result = try layout(ribbon, width: 200, now: snapshot.addingTimeInterval(30 * 60))
        let tail = try XCTUnwrap(result.openTail)
        let nowX = try XCTUnwrap(result.nowX)

        XCTAssertEqual(tail.x + tail.width, 200, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(nowX, 0)
        XCTAssertLessThanOrEqual(nowX, 200)
    }

    func testNowMarkerClampsWhenLiveClockPrecedesTheSpan() throws {
        let asOf = "2026-08-28T06:00:00+00:00"
        let ribbon = ribbon(
            start: "07:00",
            end: "08:00",
            segments: [session("07:00", "08:00")],
            live: .init(kind: .openGap, since: "08:00", minutes: 0),
            asOf: asOf
        )
        let snapshot = try XCTUnwrap(CaptureAgendaDayRibbon.parseAsOf(asOf))
        let result = try layout(ribbon, width: 200, now: snapshot)

        // Full 1.5 pt stroke stays inside: center clamped to 0.75, not 0.
        XCTAssertEqual(result.nowX, 0.75)
    }

    func testAxisLabelsStayInsideBoundsAndDoNotOverlapAcrossWidthsAndSpans() throws {
        let startMinute = 5 * 60
        let spans = [5, 15, 60, 180, 360, 720, 1_080]
        for width in stride(from: 200.0, through: 800.0, by: 25.0) {
            for spanMinutes in spans {
                let endMinute = startMinute + spanMinutes
                let ribbon = ribbon(
                    start: clock(startMinute),
                    end: clock(endMinute),
                    segments: [session(clock(startMinute), clock(endMinute))]
                )
                let result = try layout(
                    ribbon,
                    width: width,
                    measure: { text, style in
                        switch style {
                        case .gap:
                            return Double(text.count * 4)
                        case .axisEdge:
                            return Double(text.count * 5)
                        case .axisHour:
                            return 12
                        }
                    }
                )
                let labels = result.axisLabels
                for label in labels {
                    XCTAssertGreaterThanOrEqual(label.x, 0)
                    XCTAssertLessThanOrEqual(label.x + label.width, width)
                }
                for (left, right) in zip(labels, labels.dropFirst()) {
                    XCTAssertGreaterThanOrEqual(right.x - (left.x + left.width), 5.99)
                }
            }
        }
    }

    func testTimelineLabelsClampEdgesAndHonorPriority() throws {
        let placements = TimelineLabelLayout.layout(
            [
                .init(
                    id: "start", text: "06:25", centerX: 0, width: 30, priority: 10,
                    edgeAlignment: .leading),
                .init(id: "hour", text: "07", centerX: 18, width: 12, priority: 1),
                .init(id: "gap", text: "560m", centerX: 18, width: 24, priority: 100),
                .init(
                    id: "end", text: "now", centerX: 100, width: 18, priority: 10,
                    edgeAlignment: .trailing),
            ],
            width: 100,
            spacing: 6
        )

        XCTAssertEqual(placements.map(\.id), ["gap", "end"])
        XCTAssertEqual(placements[0].x, 6)
        XCTAssertEqual(placements[1].x + placements[1].width, 100)
        let edge = TimelineLabelLayout.layout(
            [
                .init(
                    id: "edge", text: "06:25", centerX: 0, width: 30, priority: 1,
                    edgeAlignment: .leading)
            ],
            width: 100
        )
        XCTAssertEqual(edge.first?.x, 0)
    }

    private func clock(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }
}
