import XCTest

@testable import CaptureCore

/// Bob's TODO marks and pill, from JSON to agenda rows. `agenda-todos.json`
/// comes from the real bob through `Scripts/generate-agenda-todo-fixture.sh`.
final class CaptureTodoMarkTests: XCTestCase {
    private typealias Segment = CaptureAgendaInlineSegment

    /// Each segment as its text, kind, and TODO part.
    private struct Piece: Equatable {
        let text: String
        var kind: CaptureAgendaInlineSegment.Kind = .plain
        var todo: CaptureAgendaInlineSegment.Todo?
    }

    private func pieces(_ source: String, _ marks: [CaptureTodoMark]) -> [Piece] {
        let parsed = CaptureAgendaInlineText(parsing: source, marks: marks)
        let chars = Array(parsed.text)
        XCTAssertEqual(parsed.segments.first?.range.lowerBound ?? 0, 0)
        XCTAssertEqual(parsed.segments.last?.range.upperBound ?? 0, chars.count)
        for (left, right) in zip(parsed.segments, parsed.segments.dropFirst()) {
            XCTAssertEqual(left.range.upperBound, right.range.lowerBound, source)
        }
        return parsed.segments.map {
            Piece(text: String(chars[$0.range]), kind: $0.kind, todo: $0.todo)
        }
    }

    /// The byte range of `part` in `source`.
    private func bytes(_ part: String, in source: String) throws -> Range<Int> {
        let found = try XCTUnwrap(source.range(of: part), part)
        let from = source.utf8.distance(from: source.startIndex, to: found.lowerBound)
        return from..<(from + part.utf8.count)
    }

    private func mark(
        _ header: String, _ bodies: [String] = [], in source: String, faded: Bool = false
    ) throws -> CaptureTodoMark {
        CaptureTodoMark(
            header: try bytes(header, in: source),
            bodies: try bodies.map { try bytes($0, in: source) },
            faded: faded)
    }

    private func snapshot() throws -> CaptureAgendaSnapshot {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/agenda-todos.json")
        return try JSONDecoder().decode(CaptureAgendaSnapshot.self, from: Data(contentsOf: url))
    }

    private func presentation() throws -> CaptureAgendaPresentation {
        CaptureAgendaPresentation(
            snapshot: try snapshot(), today: "2026-12-23", now: Date(timeIntervalSince1970: 0))
    }

    /// The headers and bodies a row paints, sliced out of its own text.
    private func painted(_ row: CaptureAgendaRow) -> [String] {
        let bytes = Array(row.text.utf8)
        return row.todoMarks.flatMap { mark in
            ([mark.header] + mark.bodies).map { String(decoding: bytes[$0], as: UTF8.self) }
        }
    }

    // MARK: - Decoding

    func testBobsFixtureDecodes() throws {
        let snapshot = try snapshot()
        let items = snapshot.pomodoros[0].items
        XCTAssertEqual(items[0].todo, CaptureTodoPill(count: 3))
        XCTAssertEqual(
            items[0].lines[2].todoMarks, [CaptureTodoMark(header: 23..<28, bodies: [29..<55])])
        XCTAssertTrue(items[0].lines[5].todoMarks[0].faded)
        XCTAssertEqual(items[1].todo, CaptureTodoPill(count: 2, armed: true))
        XCTAssertNil(items[2].todo, "a closed task has no pill")
        XCTAssertTrue(items[2].todoMarks[0].faded)
        let row = try XCTUnwrap(snapshot.snoozed?.rows.first)
        XCTAssertEqual(row.todo, CaptureTodoPill(count: 1))
        XCTAssertEqual(row.todoMarks, [CaptureTodoMark(header: 0..<5, bodies: [6..<26])])
        XCTAssertTrue(snapshot.pomodoros[0].notes[0].todoMarks.isEmpty)
    }

    func testAMissingOrMalformedValueKeepsTheRowWithoutMarks() throws {
        for value in [
            "null", "false", "{}", "[1]", #"[{"body_ranges":[]}]"#,
            #"[{"header_range":[0]}]"#, #"[{"header_range":[5,0]}]"#,
            #"[{"header_range":[-1,4]}]"#, #"[{"header_range":[0,5],"body_ranges":[[6]]}]"#,
            #"[{"header_range":["0","5"]}]"#,
        ] {
            let json = Data(
                #"{"text":"TODO: x","title":"TODO: x","todo_marks":\#(value),"todo":\#(value)}"#
                    .utf8)
            let decoder = JSONDecoder()
            let line = try decoder.decode(CaptureAgendaLine.self, from: json)
            XCTAssertEqual(line, CaptureAgendaLine(text: "TODO: x"), value)
            let item = try decoder.decode(CaptureAgendaItem.self, from: json)
            XCTAssertEqual(item, CaptureAgendaItem(text: "TODO: x"), value)
            let row = try decoder.decode(CaptureAgendaSnoozedRow.self, from: json)
            XCTAssertEqual(row, CaptureAgendaSnoozedRow(title: "TODO: x"), value)
        }
        for pill in [#"{"count":0}"#, #"{"count":-1}"#, #"{"armed":true}"#] {
            let json = Data(#"{"text":"x","todo":\#(pill)}"#.utf8)
            XCTAssertNil(try JSONDecoder().decode(CaptureAgendaItem.self, from: json).todo, pill)
        }
    }

    func testThePillSpellsOutItsCountAndArming() {
        XCTAssertEqual(CaptureTodoPill(count: 1).text, "TODO 1")
        XCTAssertEqual(CaptureTodoPill(count: 1).accessibilityLabel, "1 TODO")
        XCTAssertEqual(CaptureTodoPill(count: 2, armed: true).text, "⚠\u{FE0E} TODO 2")
        XCTAssertEqual(
            CaptureTodoPill(count: 2, armed: true).accessibilityLabel, "#agent task with 2 TODOs")
    }

    // MARK: - Parsing

    func testAMarkSurvivesTheDelimitersThatTheParserDrops() throws {
        let source = "*2026-12-23 17:12* — TODO: athena + apollo configured"
        XCTAssertEqual(
            pieces(source, [CaptureTodoMark(header: 23..<28, bodies: [29..<55])]),
            [
                Piece(text: "2026-12-23 17:12", kind: .emphasis),
                Piece(text: " — "),
                Piece(text: "TODO:", todo: .header(faded: false)),
                Piece(text: " "),
                Piece(text: "athena + apollo configured", todo: .body(faded: false)),
            ])
    }

    func testEverySegmentKeepsItsKindInsideATodo() throws {
        let source = "**TODO(zoë): ask** [[ada|Ada]] about `x` ☕ for #infra ^p1"
        let mark = try mark(
            "TODO(zoë):", ["ask", "about", "☕ for #infra"], in: source, faded: true)
        let body = Segment.Todo.body(faded: true)
        XCTAssertEqual(
            pieces(source, [mark]),
            [
                Piece(text: "TODO(zoë):", kind: .strong, todo: .header(faded: true)),
                Piece(text: " ", kind: .strong),
                Piece(text: "ask", kind: .strong, todo: body),
                Piece(text: " "),
                Piece(text: "Ada", kind: .link),
                Piece(text: " "),
                Piece(text: "about", todo: body),
                Piece(text: " "),
                Piece(text: "x", kind: .code),
                Piece(text: " "),
                Piece(text: "☕ for ", todo: body),
                Piece(text: "#infra", kind: .tag, todo: body),
            ])
    }

    func testTwoHeadersOnOneLineStayApart() throws {
        let source = "TODO: a, TODO(b): c"
        let marks = [
            try mark("TODO:", ["a,"], in: source), try mark("TODO(b):", ["c"], in: source),
        ]
        XCTAssertEqual(
            pieces(source, marks).filter { $0.todo == .header(faded: false) }.map(\.text),
            ["TODO:", "TODO(b):"])
    }

    func testARangeThatDoesNotFitTheTextIsDropped() {
        let source = "é TODO: más"
        let plain = [Piece(text: source)]
        // Past the end, and inside the two bytes of `é`.
        XCTAssertEqual(pieces(source, [CaptureTodoMark(header: 3..<99)]), plain)
        XCTAssertEqual(pieces(source, [CaptureTodoMark(header: 1..<8)]), plain)
        // Only the bad body goes: this one ends inside `á`.
        XCTAssertEqual(
            pieces(source, [CaptureTodoMark(header: 3..<8, bodies: [9..<11])]),
            [
                Piece(text: "é "), Piece(text: "TODO:", todo: .header(faded: false)),
                Piece(text: " más"),
            ])
    }

    func testMarksNeverChangeTheTextOrItsKinds() {
        for source in [
            "", "plain TODO: x", "**bold** *soft* `code` [[a|b]] [[c]] [k:: v] #tag ^id",
            "[💡](https://keep.test) TODO: x", "unclosed `a **b *c [[d [e #", "🇺🇸👩‍👩‍👧 é TODO: ☕",
        ] {
            let plain = CaptureAgendaInlineText(parsing: source)
            for start in 0..<max(1, source.utf8.count) {
                let marked = CaptureAgendaInlineText(
                    parsing: source,
                    marks: [CaptureTodoMark(header: start..<(start + 5), bodies: [2..<9])])
                XCTAssertEqual(marked.text, plain.text, source)
                var merged: [Segment] = []
                for segment in marked.segments {
                    if let last = merged.last, last.kind == segment.kind {
                        merged[merged.count - 1] = Segment(
                            kind: last.kind,
                            range: last.range.lowerBound..<segment.range.upperBound)
                    } else {
                        merged.append(Segment(kind: segment.kind, range: segment.range))
                    }
                }
                XCTAssertEqual(merged, plain.segments, source)
            }
        }
    }

    // MARK: - Rows

    func testRowsCarryMarksOnTheTextTheyShow() throws {
        let presentation = try presentation()
        let now = presentation.groups[0]
        XCTAssertEqual(now.sessionNoteRows.map(\.todoMarks), [[]])

        let machines = now.tasks[0].fullRows
        XCTAssertEqual(machines[0].todo, CaptureTodoPill(count: 3))
        // The requirement's `[ ] ` lead became a diamond, so its marks moved.
        XCTAssertEqual(machines[1].text, "TODO(bryan): pick a host name")
        XCTAssertEqual(
            machines.map(painted),
            [
                [], ["TODO(bryan):", "pick a host name"], [],
                ["TODO:", "athena + apollo configured"], ["TODO:", "check", "for #infra"], [],
                ["TODO:", "compare prices"],
            ])

        // Every fold of the title keeps the pill, and only titles have one.
        for task in now.tasks + presentation.groups[1].tasks {
            for row in task.fullRows.dropFirst() + task.noLogsRows.dropFirst() {
                XCTAssertNil(row.todo, row.text)
            }
            XCTAssertEqual(task.oneLineRow.todo, task.fullRows[0].todo)
            XCTAssertEqual(task.noLogsRows[0].todo, task.fullRows[0].todo)
            XCTAssertEqual(task.oneLineRow.todoMarks, task.fullRows[0].todoMarks)
        }

        let struck = now.tasks[2].oneLineRow
        XCTAssertEqual(struck.kind, .struck)
        XCTAssertNil(struck.todo)
        XCTAssertEqual(painted(struck), ["TODO:", "recycle it"])

        let duplicate = presentation.groups[1].tasks[1].oneLineRow
        XCTAssertEqual(duplicate.kind, .duplicate)
        XCTAssertEqual(duplicate.todo, CaptureTodoPill(count: 3))

        let snoozed = try XCTUnwrap(presentation.snoozed?.rows.first)
        XCTAssertEqual(snoozed.todo, CaptureTodoPill(count: 1))
        XCTAssertEqual(painted(snoozed), ["TODO:", "call the electrician"])
    }

    func testVoiceOverSaysTheCount() throws {
        let presentation = try presentation()
        let now = presentation.groups[0].tasks
        XCTAssertEqual(
            now[0].oneLineRow.accessibilityLabel,
            "Task 1, In Progress, Set up the new machines, 3 TODOs")
        XCTAssertEqual(
            now[1].fullRows[0].accessibilityLabel,
            "Task 2, Next, TODO: write the release notes #agent, #agent task with 2 TODOs")
        XCTAssertEqual(
            presentation.groups[1].tasks[1].oneLineRow.accessibilityLabel?
                .hasSuffix("already shown, 3 TODOs"), true)
        XCTAssertEqual(
            presentation.snoozed?.rows.first?.accessibilityLabel?.hasSuffix(", 1 TODO"), true)
    }

    func testAMeetingTitleShiftsItsMarksPastTheTimeSpan() throws {
        let title = "**0930-1000** TODO: prep [📅](https://example.test/cal)"
        let item = CaptureAgendaItem(
            resolution: .resolved, text: title,
            event: CaptureAgendaItemEvent(timeRange: "0930-1000", title: "Prep"),
            todoMarks: [try mark("TODO:", ["prep"], in: title)],
            todo: CaptureTodoPill(count: 1))
        for (name, expected) in [
            ("MEET", "TODO: prep [📅](https://example.test/cal)"), ("FIX", title),
        ] {
            let presentation = CaptureAgendaPresentation(
                snapshot: CaptureAgendaSnapshot(
                    ok: true, date: "2026-12-23",
                    pomodoros: [CaptureAgendaPomodoro(line: 1, name: name, items: [item])]),
                today: "2026-12-23", now: nil)
            let row = presentation.groups[0].tasks[0].oneLineRow
            XCTAssertEqual(row.text, expected)
            XCTAssertEqual(painted(row), ["TODO:", "prep"], name)
        }
        // A header inside the part that was cut goes with it.
        XCTAssertEqual(
            CaptureTodoMark.marks(
                [CaptureTodoMark(header: 0..<5), CaptureTodoMark(header: 6..<11)],
                of: "TODO: TODO: x", onTail: "TODO: x"),
            [CaptureTodoMark(header: 0..<5)])
        XCTAssertEqual(
            CaptureTodoMark.marks([CaptureTodoMark(header: 0..<5)], of: "TODO: x", onTail: "y"), [])
    }

    func testMarksAndPillInvalidateAMeasuredHeight() {
        func key(_ marks: [CaptureTodoMark], _ todo: CaptureTodoPill?) -> CaptureAgendaRowKey {
            CaptureAgendaRow(
                kind: .taskHeadline, text: "TODO: x", depth: 0, lineLimit: 2,
                todoMarks: marks, todo: todo
            ).key
        }
        let mark = CaptureTodoMark(header: 0..<5)
        let keys: Set<CaptureAgendaRowKey> = [
            key([], nil), key([mark], nil), key([], CaptureTodoPill(count: 1)),
            key([], CaptureTodoPill(count: 1, armed: true)), key([], CaptureTodoPill(count: 12)),
            key([CaptureTodoMark(header: 0..<5, faded: true)], nil),
        ]
        XCTAssertEqual(keys.count, 6)
        XCTAssertEqual(key([mark], nil), key([mark], nil))
    }
}
