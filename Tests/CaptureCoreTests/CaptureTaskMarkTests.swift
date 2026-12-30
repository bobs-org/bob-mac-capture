import XCTest

@testable import CaptureCore

/// Decoding, fallback, deduplication, timing, measurement-key, and diff rules
/// for Bob's task `marks` (`docs/task-link-marks.md#capture-panel`).
final class CaptureTaskMarkTests: XCTestCase {
    private func fixture(_ name: String) throws -> CaptureAgendaSnapshot {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent(name)
        return try JSONDecoder().decode(CaptureAgendaSnapshot.self, from: Data(contentsOf: url))
    }

    // MARK: - Decoding & resilience

    func testOldBobWithoutMarksKeepsRowAndLegacyTodoPill() throws {
        let json = Data(
            """
            {
              "index": 1,
              "ledger_line": 5,
              "resolution": "resolved",
              "relative_target": "tasks.md",
              "block_id": "fix",
              "text": "Fix the parser",
              "status_symbol": "/",
              "status_name": "In Progress",
              "status_type": "IN_PROGRESS",
              "todo": { "count": 2, "armed": true }
            }
            """.utf8
        )
        let item = try JSONDecoder().decode(CaptureAgendaItem.self, from: json)
        XCTAssertTrue(item.marks.isEmpty)
        XCTAssertEqual(item.todo, CaptureTodoPill(count: 2, armed: true))

        let snapshot = CaptureAgendaSnapshot(
            ok: true,
            date: "2026-08-28",
            pomodoros: [
                CaptureAgendaPomodoro(line: 4, name: "FIX", role: .current, items: [item])
            ]
        )
        let presentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-28",
            now: nil
        )
        let headline = presentation.groups[0].tasks[0].fullRows[0]
        XCTAssertTrue(headline.marks.isEmpty)
        XCTAssertEqual(headline.todo, CaptureTodoPill(count: 2, armed: true))
        XCTAssertEqual(
            headline.accessibilityLabel,
            "Task 1, In Progress, Fix the parser, #agent task with 2 TODOs"
        )
    }

    func testUnknownKindAndMalformedMarkBetweenTwoGoodMarks() throws {
        let json = Data(
            """
            {
              "index": 1,
              "ledger_line": 5,
              "resolution": "resolved",
              "relative_target": "tasks.md",
              "block_id": "fix",
              "text": "Fix the parser",
              "status_symbol": "/",
              "status_name": "In Progress",
              "status_type": "IN_PROGRESS",
              "todo": { "count": 2, "armed": false },
              "marks": [
                {
                  "kind": "agent",
                  "place": "after",
                  "order": 40,
                  "glyph": "robot",
                  "badge": "check",
                  "tone": "good",
                  "text": "@apollo",
                  "hue": "orange",
                  "label": "review · Ready for review · apollo"
                },
                {
                  "kind": "future_drawable",
                  "place": "after",
                  "order": 45,
                  "glyph": "sparkle",
                  "symbol": "lock.open",
                  "text": "new",
                  "label": "Unblocked today"
                },
                {
                  "kind": "future_undrawable",
                  "place": "after",
                  "order": 46,
                  "glyph": "mystery",
                  "label": "Cannot be drawn"
                },
                {
                  "kind": "broken",
                  "place": "sideways",
                  "order": "fifty"
                },
                null,
                123,
                {
                  "kind": "todo",
                  "place": "after",
                  "order": 50,
                  "text": "TODO 2",
                  "style": "todo",
                  "label": "2 TODOs"
                }
              ]
            }
            """.utf8
        )
        let item = try JSONDecoder().decode(CaptureAgendaItem.self, from: json)
        XCTAssertEqual(item.text, "Fix the parser")
        XCTAssertEqual(item.marks.count, 4)
        XCTAssertEqual(item.marks[0].kind, .agent)
        XCTAssertEqual(item.marks[1].kind, .other("future_drawable"))
        XCTAssertTrue(item.marks[1].isDrawable)
        XCTAssertFalse(item.marks[1].hasKnownGlyph)
        XCTAssertEqual(item.marks[1].symbol, "lock.open")
        XCTAssertEqual(item.marks[2].kind, .other("future_undrawable"))
        XCTAssertFalse(item.marks[2].isDrawable)
        XCTAssertEqual(item.marks[3].kind, .todo)

        let snapshot = CaptureAgendaSnapshot(
            ok: true,
            date: "2026-08-28",
            pomodoros: [
                CaptureAgendaPomodoro(line: 4, name: "FIX", role: .current, items: [item])
            ]
        )
        let presentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-28",
            now: nil
        )
        let headline = presentation.groups[0].tasks[0].fullRows[0]
        XCTAssertEqual(headline.marks.map(\.kind), [.agent, .other("future_drawable"), .todo])
        // Legacy `todo` is suppressed because a usable `todo` mark replaces it.
        XCTAssertNil(headline.todo)
        XCTAssertEqual(
            headline.accessibilityLabel,
            "Task 1, In Progress, Fix the parser, review · Ready for review · apollo, "
                + "Unblocked today, 2 TODOs"
        )
    }

    func testUndrawableTodoMarkFallsBackToLegacyTodoPill() throws {
        let json = Data(
            """
            {
              "index": 1,
              "ledger_line": 5,
              "resolution": "resolved",
              "relative_target": "tasks.md",
              "block_id": "fix",
              "text": "Fix the parser",
              "status_symbol": "/",
              "status_name": "In Progress",
              "status_type": "IN_PROGRESS",
              "todo": { "count": 3, "armed": false },
              "marks": [
                {
                  "kind": "agent",
                  "place": "after",
                  "order": 40,
                  "glyph": "robot",
                  "badge": "dot",
                  "label": "a · Running"
                },
                {
                  "kind": "todo",
                  "place": "after",
                  "order": 50,
                  "glyph": "unknown_todo_glyph",
                  "label": "3 TODOs"
                },
                {
                  "kind": "off_clock",
                  "place": "after",
                  "order": 90,
                  "text": "off",
                  "style": "dashed",
                  "label": "Off-clock · tagged #off"
                }
              ]
            }
            """.utf8
        )
        let item = try JSONDecoder().decode(CaptureAgendaItem.self, from: json)
        let snapshot = CaptureAgendaSnapshot(
            ok: true,
            date: "2026-08-28",
            pomodoros: [
                CaptureAgendaPomodoro(line: 4, name: "FIX", role: .current, items: [item])
            ]
        )
        let presentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-28",
            now: nil
        )
        let headline = presentation.groups[0].tasks[0].fullRows[0]
        XCTAssertEqual(headline.marks.map(\.kind), [.agent, .offClock])
        XCTAssertEqual(headline.todo, CaptureTodoPill(count: 3))
        XCTAssertEqual(
            headline.accessibilityLabel,
            "Task 1, In Progress, Fix the parser, a · Running, 3 TODOs, Off-clock · tagged #off"
        )
    }

    func testMalformedMarksFieldKeepsRowOnItemLineAndSnoozed() throws {
        for value in ["null", "false", "{}", "\"bad\"", "[null, 1, {\"kind\":\"\"}]"] {
            let json = Data(
                #"{"text":"Ship it","title":"Ship it","marks":\#(value)}"#.utf8
            )
            let decoder = JSONDecoder()
            let item = try decoder.decode(CaptureAgendaItem.self, from: json)
            XCTAssertEqual(item.text, "Ship it", value)
            XCTAssertTrue(item.marks.isEmpty, value)
            let line = try decoder.decode(CaptureAgendaLine.self, from: json)
            XCTAssertEqual(line.text, "Ship it", value)
            XCTAssertTrue(line.marks.isEmpty, value)
            let row = try decoder.decode(CaptureAgendaSnoozedRow.self, from: json)
            XCTAssertEqual(row.title, "Ship it", value)
            XCTAssertTrue(row.marks.isEmpty, value)
        }
    }

    func testDisplayTextAddsTextPresentationSelectorToWarningSign() {
        let armed = CaptureTaskMark(
            kind: .todo,
            order: 50,
            text: "⚠ TODO 2",
            style: .todoArmed,
            label: "2 TODOs"
        )
        XCTAssertEqual(armed.displayText, "⚠\u{FE0E} TODO 2")
        let alreadyMarked = CaptureTaskMark(
            kind: .todo,
            order: 50,
            text: "⚠\u{FE0E} TODO 2",
            style: .todoArmed,
            label: "2 TODOs"
        )
        XCTAssertEqual(alreadyMarked.displayText, "⚠\u{FE0E} TODO 2")
    }

    func testCollapsibleTextRuleForRobotVersusArmed() {
        let running = CaptureTaskMark(
            kind: .agent,
            order: 40,
            glyph: .robot,
            badge: .dot,
            text: "@apollo",
            hue: .orange,
            label: "a · Running on apollo"
        )
        XCTAssertTrue(running.hasCollapsibleText)

        let armed = CaptureTaskMark(
            kind: .agent,
            order: 40,
            text: "@apollo",
            hue: .orange,
            label: "Armed for SASE dispatch · will run on apollo"
        )
        XCTAssertFalse(armed.hasCollapsibleText)
        XCTAssertTrue(armed.isDrawable)
    }

    // MARK: - Timed `then` transitions

    func testThenTransitionRespectsExactMillisecondBoundaryAndClockReversal() throws {
        let atString = "2026-08-28T09:30:00.001-04:00"
        let atDate = try XCTUnwrap(CaptureRFC3339Date.date(from: atString))
        let before = atDate.addingTimeInterval(-0.001)
        let after = atDate.addingTimeInterval(60)
        let mark = CaptureTaskMark(
            kind: .agent,
            order: 40,
            glyph: .robot,
            badge: .dot,
            text: "@apollo",
            hue: .orange,
            label: "fresh · Running on apollo · since 08:31",
            then: CaptureTaskMarkThen(
                at: atString,
                badge: .dashed,
                tone: .warn,
                label: "fresh · Checking apollo · last seen 09:05"
            )
        )

        XCTAssertEqual(mark.resolved(at: nil), mark)
        XCTAssertEqual(mark.resolved(at: before).badge, .dot)
        XCTAssertEqual(mark.resolved(at: before).tone, nil)
        XCTAssertEqual(mark.nextTransition(after: before), atDate)

        let atResolved = mark.resolved(at: atDate)
        XCTAssertEqual(atResolved.badge, .dashed)
        XCTAssertEqual(atResolved.tone, .warn)
        XCTAssertEqual(atResolved.label, "fresh · Checking apollo · last seen 09:05")
        XCTAssertEqual(atResolved.text, "@apollo")
        XCTAssertEqual(atResolved.hue, .orange)
        XCTAssertNil(atResolved.then)
        XCTAssertNil(mark.nextTransition(after: atDate))
        XCTAssertNil(mark.nextTransition(after: after))

        // Re-evaluating the source mark at an earlier clock restores `.dot`.
        XCTAssertEqual(mark.resolved(at: before).badge, .dot)
    }

    // MARK: - Bob fixture & agenda rows

    func testRecordedBobFixturePopulatesAllAgendaRowTypes() throws {
        let snapshot = try fixture("agenda-task-marks.json")
        let beforeCheck = try XCTUnwrap(
            CaptureRFC3339Date.date(from: "2026-08-28T09:10:00-04:00")
        )
        let afterCheck = try XCTUnwrap(
            CaptureRFC3339Date.date(from: "2026-08-28T09:30:01-04:00")
        )
        let presentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-28",
            now: beforeCheck
        )

        let fixTasks = presentation.groups[0].tasks
        let byBlockID = Dictionary(
            uniqueKeysWithValues: snapshot.pomodoros[0].items.enumerated().map {
                ($0.element.blockID, fixTasks[$0.offset])
            }
        )

        let needsYou = try XCTUnwrap(byBlockID["needs-you"]?.fullRows[0])
        XCTAssertEqual(needsYou.marks.first?.badge, .ask)
        XCTAssertEqual(needsYou.marks.first?.tone, .accent)
        XCTAssertEqual(needsYou.marks.first?.style, .pill)
        XCTAssertTrue(needsYou.accessibilityLabel?.contains("Needs you") == true)

        let reviewThin = try XCTUnwrap(byBlockID["review-thin"]?.fullRows[0])
        XCTAssertEqual(reviewThin.marks.first?.badge, .check)
        XCTAssertEqual(reviewThin.marks.first?.tone, .good)
        XCTAssertEqual(reviewThin.marks.first?.badgeTone, .warn)

        let fresh = try XCTUnwrap(byBlockID["fresh"])
        XCTAssertEqual(fresh.fullRows[0].marks.map(\.kind), [.agent, .todo, .offClock])
        XCTAssertEqual(fresh.fullRows[0].marks[0].badge, .dot)
        XCTAssertNil(fresh.fullRows[0].todo, "usable todo mark suppresses legacy pill")
        XCTAssertEqual(fresh.noLogsRows[0].marks, fresh.fullRows[0].marks)
        XCTAssertEqual(fresh.oneLineRow.marks, fresh.fullRows[0].marks)

        let armed = try XCTUnwrap(byBlockID["armed"]?.fullRows[0])
        XCTAssertEqual(armed.marks.map(\.kind), [.agent, .todo])
        XCTAssertNil(armed.marks[0].glyph)
        XCTAssertEqual(armed.marks[0].text, "@apollo")
        XCTAssertEqual(armed.marks[1].style, .todoArmed)
        XCTAssertNil(armed.todo)

        let armedUnknown = try XCTUnwrap(byBlockID["armed-unknown"]?.fullRows[0])
        XCTAssertEqual(armedUnknown.marks.first?.text, "@zeus")
        XCTAssertEqual(armedUnknown.marks.first?.textWarning, true)

        let outer = try XCTUnwrap(byBlockID["outer"])
        XCTAssertEqual(outer.fullRows[0].marks.map(\.kind), [.offClock])
        let subtask = try XCTUnwrap(outer.fullRows.first { $0.kind == .childLine })
        XCTAssertEqual(subtask.marks.map(\.kind), [.agent, .todo])
        XCTAssertTrue(subtask.accessibilityLabel?.contains("Ready for review") == true)

        let settled = try XCTUnwrap(byBlockID["settled"]?.fullRows[0])
        XCTAssertTrue(settled.marks.isEmpty)

        // Duplicate row in OPS keeps the marks after its title.
        let duplicate = presentation.groups[1].tasks[0].oneLineRow
        XCTAssertEqual(duplicate.kind, .duplicate)
        XCTAssertEqual(duplicate.marks.map(\.kind), [.agent, .todo, .offClock])
        XCTAssertNil(duplicate.todo)

        // Later today row keeps its marks and suppresses legacy todo.
        let snoozed = try XCTUnwrap(presentation.snoozed?.rows.first)
        XCTAssertEqual(snoozed.marks.map(\.kind), [.agent, .todo])
        XCTAssertNil(snoozed.todo)
        XCTAssertTrue(snoozed.accessibilityLabel?.contains("Running on apollo") == true)

        // Next transition schedules for 09:30:00.001, and flips fresh + snoozed after it.
        let expectedAt = try XCTUnwrap(
            CaptureRFC3339Date.date(from: "2026-08-28T09:30:00.001-04:00")
        )
        XCTAssertEqual(presentation.nextMarkTransition, expectedAt)

        let laterPresentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-28",
            now: afterCheck
        )
        XCTAssertNil(laterPresentation.nextMarkTransition)
        let freshAfter = laterPresentation.groups[0].tasks[7].fullRows[0]
        XCTAssertEqual(freshAfter.marks.first?.badge, .dashed)
        XCTAssertTrue(freshAfter.accessibilityLabel?.contains("Checking apollo") == true)
        let snoozedAfter = try XCTUnwrap(laterPresentation.snoozed?.rows.first)
        XCTAssertEqual(snoozedAfter.marks.first?.badge, .dashed)
    }

    // MARK: - Measurement keys & mark-only snapshot diff

    func testMarksInvalidateRowMeasurementKey() {
        let dot = CaptureTaskMark(
            kind: .agent,
            order: 40,
            glyph: .robot,
            badge: .dot,
            text: "@apollo",
            hue: .orange,
            label: "a · Running on apollo"
        )
        let dashed = CaptureTaskMark(
            kind: .agent,
            order: 40,
            glyph: .robot,
            badge: .dashed,
            text: "@apollo",
            hue: .orange,
            label: "a · Checking apollo"
        )
        let plain = CaptureAgendaRow(kind: .taskHeadline, text: "Ship", depth: 0, lineLimit: 2)
        let withDot = CaptureAgendaRow(
            kind: .taskHeadline, text: "Ship", depth: 0, lineLimit: 2, marks: [dot]
        )
        let withDashed = CaptureAgendaRow(
            kind: .taskHeadline, text: "Ship", depth: 0, lineLimit: 2, marks: [dashed]
        )
        XCTAssertEqual(Set([plain.key, withDot.key, withDashed.key]).count, 3)
    }

    func testDiffersOnlyInMarksDistinguishesMarkUpdatesFromStructuralChanges() {
        let dot = CaptureTaskMark(
            kind: .agent,
            order: 40,
            glyph: .robot,
            badge: .dot,
            text: "@apollo",
            hue: .orange,
            label: "a · Running"
        )
        let check = CaptureTaskMark(
            kind: .agent,
            order: 40,
            glyph: .robot,
            badge: .check,
            text: "@apollo",
            hue: .orange,
            tone: .good,
            label: "a · Ready for review"
        )

        func snapshot(
            title: String = "Ship",
            itemMarks: [CaptureTaskMark] = [dot],
            lineMarks: [CaptureTaskMark] = [],
            snoozedMarks: [CaptureTaskMark] = []
        ) -> CaptureAgendaSnapshot {
            CaptureAgendaSnapshot(
                ok: true,
                date: "2026-08-28",
                pomodoros: [
                    CaptureAgendaPomodoro(
                        line: 4,
                        name: "FIX",
                        role: .current,
                        items: [
                            CaptureAgendaItem(
                                index: 1,
                                ledgerLine: 5,
                                resolution: .resolved,
                                blockID: "ship",
                                text: title,
                                lines: [
                                    CaptureAgendaLine(text: "Sub", kind: .task, marks: lineMarks)
                                ],
                                marks: itemMarks
                            )
                        ]
                    )
                ],
                snoozed: CaptureAgendaSnoozed(
                    rows: [
                        CaptureAgendaSnoozedRow(
                            title: "Later",
                            blockID: "later",
                            target: "1530",
                            marks: snoozedMarks
                        )
                    ]
                )
            )
        }

        let base = snapshot()
        XCTAssertFalse(base.differsOnlyInMarks(from: base))
        XCTAssertTrue(base.differsOnlyInMarks(from: snapshot(itemMarks: [check])))
        XCTAssertTrue(base.differsOnlyInMarks(from: snapshot(lineMarks: [check])))
        XCTAssertTrue(base.differsOnlyInMarks(from: snapshot(snoozedMarks: [check])))
        XCTAssertFalse(
            base.differsOnlyInMarks(from: snapshot(title: "Renamed", itemMarks: [check]))
        )
    }
}
