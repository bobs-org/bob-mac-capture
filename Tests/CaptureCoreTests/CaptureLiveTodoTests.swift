import XCTest

@testable import CaptureCore

/// Bob's TODO marks in a draft and in its preview. `live-todo-*.json` pairs the
/// parse and the dry run of the same draft, recorded from the real bob by
/// `Scripts/generate-live-todo-fixtures.sh`.
final class CaptureLiveTodoTests: XCTestCase {
    private typealias Tokens = CapturePomodoroLineTokens

    private func data(_ name: String) throws -> Data {
        try Data(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/live-todo-\(name).json"))
    }

    private func parse(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(CaptureParseResponse.self, from: data("\(name)-parse"))
    }

    private func preview(_ name: String) throws -> CaptureCommandSuccess {
        try JSONDecoder().decode(CaptureCommandSuccess.self, from: data("\(name)-preview"))
    }

    private func card(_ name: String) throws -> CaptureTaskBlockPresentation {
        CaptureTaskBlockPresentation(
            block: try XCTUnwrap(preview(name).taskBlocks.first), dryRun: true)
    }

    /// The painted parts of a line, `!` before a header and `~` before a faded one.
    private func painted(_ tokens: [CapturePomodoroLineToken]) -> [String] {
        tokens.compactMap { token in
            switch token.paintedTodo {
            case .header(let faded): (faded ? "~!" : "!") + token.text
            case .body(let faded): (faded ? "~" : "") + token.text
            case nil: nil
            }
        }
    }

    private func painted(_ ranges: [CaptureTodoRange], in text: String) -> [String] {
        ranges.map { todo in
            switch todo.part {
            case .header(let faded): (faded ? "~!" : "!") + text[todo.range]
            case .body(let faded): (faded ? "~" : "") + text[todo.range]
            }
        }
    }

    private func mark(
        _ header: String, _ bodies: [String] = [], in text: String, faded: Bool = false
    ) throws -> CaptureTodoMark {
        func bytes(_ part: String) throws -> Range<Int> {
            let found = try XCTUnwrap(text.range(of: part), part)
            let start = text.utf8.distance(from: text.startIndex, to: found.lowerBound)
            return start..<(start + part.utf8.count)
        }
        return CaptureTodoMark(
            header: try bytes(header), bodies: try bodies.map(bytes), faded: faded)
    }

    // MARK: - Decoding

    func testTheDraftsMarksDecodeAgainstItsOwnBytes() throws {
        let expected = [
            "task": ["!TODO:", "pick", "!TODO"],
            "note": ["!TODO:", "label the _new_ ports"],
            "long": ["!TODO:", "ask **zoë** first"],
            "closed": ["!TODO:", "find the adapter"],
            "project": ["!TODO:", "book a van"],
            "recipe": ["!TODO:", "say which release #plan"],
            "clip": ["!TODO:", "sort it"],
        ]
        for (name, parts) in expected {
            let parse = try parse(name)
            let ranges = validatedTodoRanges(in: parse.input, marks: parse.todoMarks)
            XCTAssertEqual(painted(ranges, in: parse.input), parts, name)
            // Marks never cost a draft its syntax.
            XCTAssertNotNil(validatedSpanRanges(in: parse.input, spans: parse.spans), name)
        }
    }

    func testEveryPreviewShapeCarriesItsMarksAndCount() throws {
        let task = try preview("task")
        XCTAssertEqual(task.previewRows.map(\.todo), [CaptureTodoPill(count: 2, armed: true), nil])
        XCTAssertEqual(task.previewRows.map(\.todoMarks.count), [1, 1])
        XCTAssertNil(task.todo, "the row has the count, so the item has none")

        let project = try preview("project")
        XCTAssertTrue(project.previewRows.isEmpty)
        XCTAssertEqual(project.todo, CaptureTodoPill(count: 1))
        XCTAssertEqual(project.taskLineTodoMarks.count, 1)

        let recipe = try preview("recipe")
        XCTAssertEqual(recipe.previewRows[0].todo, CaptureTodoPill(count: 1))
        XCTAssertTrue(recipe.previewRows[0].todoMarks.isEmpty, "a count needs no mark beside it")

        let lines = try XCTUnwrap(preview("closed").taskBlocks.first).lines
        XCTAssertEqual(lines.map(\.todo), [nil, nil])
        XCTAssertTrue(
            lines.allSatisfy { $0.todoMarks.allSatisfy(\.faded) && !$0.todoMarks.isEmpty })
    }

    func testMarksAndPillsEncodeAsBobSendsThem() throws {
        let marks = [
            CaptureTodoMark(header: 0..<5, bodies: [6..<9, 12..<14]),
            CaptureTodoMark(header: 20..<24, faded: true),
        ]
        let json = try JSONEncoder().encode(marks)
        XCTAssertEqual(
            try JSONSerialization.jsonObject(with: json) as? NSArray,
            [
                ["header_range": [0, 5], "body_ranges": [[6, 9], [12, 14]]] as NSDictionary,
                ["header_range": [20, 24], "body_ranges": [], "faded": true] as NSDictionary,
            ])
        XCTAssertEqual(try JSONDecoder().decode([CaptureTodoMark].self, from: json), marks)
        for pill in [CaptureTodoPill(count: 3), CaptureTodoPill(count: 2, armed: true)] {
            let json = try JSONEncoder().encode(pill)
            XCTAssertEqual(try JSONDecoder().decode(CaptureTodoPill.self, from: json), pill)
        }
    }

    func testAMissingOrMalformedMarkCostsPaintAndNothingElse() throws {
        for bad in ["null", "7", #""x""#, "[7]", #"[{"header_range":[3,1]}]"#] {
            let decoder = JSONDecoder()
            let fields = #""todo_marks":\#(bad),"task_line_todo_marks":\#(bad),"todo":\#(bad)"#
            let row = #"{"text":"TODO: x","depth":0,"role":"parent",\#(fields)}"#
            XCTAssertEqual(
                try decoder.decode(CapturePreviewRow.self, from: Data(row.utf8)),
                CapturePreviewRow(text: "TODO: x", role: "parent"), bad)
            let line = #"{"text":"TODO: x","depth":0,"change":"added",\#(fields)}"#
            let decoded = try decoder.decode(CaptureBlockLine.self, from: Data(line.utf8))
            XCTAssertEqual(decoded.text, "TODO: x", bad)
            XCTAssertTrue(decoded.todoMarks.isEmpty && decoded.todo == nil, bad)

            // The recorded replies with every decoration broken.
            var parse = try XCTUnwrap(
                JSONSerialization.jsonObject(with: data("task-parse")) as? [String: Any])
            let value = try JSONSerialization.jsonObject(
                with: Data(bad.utf8), options: .fragmentsAllowed)
            parse["todo_marks"] = value
            let broken = try decoder.decode(
                CaptureParseResponse.self, from: JSONSerialization.data(withJSONObject: parse))
            XCTAssertTrue(broken.todoMarks.isEmpty, bad)
            XCTAssertEqual(broken.spans, try self.parse("task").spans, bad)
            var preview = try XCTUnwrap(
                JSONSerialization.jsonObject(with: data("project-preview")) as? [String: Any])
            preview["task_line_todo_marks"] = value
            preview["todo"] = value
            let plain = try decoder.decode(
                CaptureCommandSuccess.self, from: JSONSerialization.data(withJSONObject: preview))
            XCTAssertTrue(plain.taskLineTodoMarks.isEmpty && plain.todo == nil, bad)
            XCTAssertEqual(plain.taskLine, try self.preview("project").taskLine, bad)
        }
    }

    // MARK: - Ranges

    func testRangesThatDoNotFitTheTextAreDropped() {
        let text = "é🚀 TODO: ask"
        func parts(_ marks: [CaptureTodoMark]) -> [String] {
            painted(validatedTodoRanges(in: text, marks: marks), in: text)
        }
        XCTAssertEqual(
            parts([CaptureTodoMark(header: 7..<12, bodies: [13..<16])]), ["!TODO:", "ask"])
        // A body that is out of bounds, or goes back, costs only itself.
        XCTAssertEqual(parts([CaptureTodoMark(header: 7..<12, bodies: [13..<99])]), ["!TODO:"])
        XCTAssertEqual(
            parts([CaptureTodoMark(header: 7..<12, bodies: [9..<13, 13..<16])]),
            ["!TODO:", "ask"])
        // A header that splits a character or leaves the text takes its mark along.
        for header in [1..<7, 3..<12, 7..<99] {
            XCTAssertEqual(
                parts([CaptureTodoMark(header: header, bodies: [13..<16])]), [], "\(header)")
        }
        // Marks out of order never paint one place twice.
        XCTAssertEqual(
            parts([CaptureTodoMark(header: 7..<12), CaptureTodoMark(header: 7..<11)]), ["!TODO:"])
        XCTAssertEqual(parts([]), [])
    }

    func testOffsetsCountTheBytesOfADecomposedAccent() throws {
        let composed = "caf\u{E9} TODO: x"
        let decomposed = "cafe\u{301} TODO: x"
        XCTAssertEqual(composed, decomposed, "Swift calls these equal, though the offsets differ")
        let marks = [CaptureTodoMark(header: 7..<12, bodies: [13..<14])]
        XCTAssertEqual(
            painted(validatedTodoRanges(in: decomposed, marks: marks), in: decomposed),
            ["!TODO:", "x"])
        XCTAssertNotEqual(
            painted(validatedTodoRanges(in: composed, marks: marks), in: composed),
            ["!TODO:", "x"])
    }

    func testTheDraftKeepsItsSyntaxInsideATodo() throws {
        let text = "TODO: ask [[ada]] now %o:agent"
        let marks = [CaptureTodoMark(header: 0..<5, bodies: [6..<30])]
        let ranges = validatedTodoRanges(in: text, marks: marks)
        func spans(_ list: [(Int, Int, String)]) throws -> [ValidatedCaptureSpan] {
            try XCTUnwrap(
                validatedSpanRanges(
                    in: text, spans: list.map { CaptureSpan(start: $0.0, end: $0.1, kind: $0.2) }))
        }
        XCTAssertEqual(
            painted(
                ranges.outsideSyntax(
                    try spans([
                        (10, 12, "wikilink_delimiter"), (12, 15, "wikilink_target"),
                        (15, 17, "wikilink_delimiter"), (22, 30, "task_tag"),
                    ])), in: text),
            ["!TODO:", "ask ", " now "])
        // A placeholder is empty, and a recipe's payload is prose as well.
        XCTAssertEqual(
            painted(
                ranges.outsideSyntax(try spans([(8, 8, "interactive_placeholder")])), in: text),
            ["!TODO:", "ask [[ada]] now %o:agent"])
        XCTAssertEqual(
            painted(ranges.outsideSyntax(try spans([(0, 30, "sase_block_payload")])), in: text),
            ["!TODO:", "ask [[ada]] now %o:agent"])
        XCTAssertEqual(ranges.headers.count, 1)
    }

    // MARK: - Lines

    func testCuttingALineNeverChangesItsBytes() throws {
        for (text, header, bodies) in [
            ("- [ ] #task Ship 🚀 TODO: pick [[host]] #agent [t:: 5]", "TODO:", ["pick", "#agent"]),
            ("\t- [ ] TODO", "TODO", []),
            (
                "  \t1. TODO(zoë): cafe\u{301} `x` **now** ~~old~~ ^id", "TODO(zoë):",
                ["cafe\u{301}", "**now** ~~old~~"]
            ),
            (
                "plain TODO: \u{1F468}\u{200D}\u{1F469} two", "TODO:",
                ["\u{1F468}\u{200D}\u{1F469} two"]
            ),
        ] {
            let mark = try mark(header, bodies, in: text)
            let tokens = Tokens.todoLine(text, marks: [mark])
            XCTAssertTrue(
                tokens.map(\.text).joined().utf8.elementsEqual(text.utf8), "\(text) \(tokens)")
            XCTAssertFalse(tokens.contains { $0.text.isEmpty }, text)
            XCTAssertEqual(painted(tokens).first, "!" + header, text)
        }
    }

    func testTextInsideATodoKeepsItsOwnLook() throws {
        let text = "- TODO: ask [[ada]] about `x` and #infra ~~today~~ [due:: 1] **now** ^p1"
        let whole = String(text.dropFirst("- TODO: ".count))
        let tokens = Tokens.todoLine(text, marks: [try mark("TODO:", [whole], in: text)])
        XCTAssertEqual(
            painted(tokens), ["!TODO:", "ask ", " about ", " and ", " ", " ", " ", "now", " "])
        XCTAssertEqual(
            tokens.filter { $0.paintedTodo == nil }.map(\.role),
            [
                .syntax, .text, .text,
                .wikilinkDelimiter, .wikilinkTarget, .wikilinkDelimiter,
                .syntax, .code, .syntax, .tag,
                .syntax, .text, .syntax,
                .field, .syntax, .syntax, .blockID,
            ])
    }

    func testAnUnmarkedLineIsNeverCut() throws {
        let text = "\t- [ ] plain [[note]]"
        XCTAssertEqual(Tokens.todoLine(text, marks: []), [])
        XCTAssertEqual(Tokens.todoLine(text, marks: [CaptureTodoMark(header: 90..<95)]), [])
        let tokens = Tokens.tokenizeTaskRow(text, isHeadline: true)
        XCTAssertEqual(Tokens.marking(tokens, of: text, with: []), tokens)
        XCTAssertEqual(
            Tokens.marking(tokens, of: text, with: [CaptureTodoMark(header: 90..<95)]), tokens)
    }

    // MARK: - Preview rows

    func testStagedRowsCarryTheirTodosAndSpeakTheCount() throws {
        let task = try preview("task")
        let rows = CapturePreviewRowPresentation.present(rows: task.previewRows)
        XCTAssertEqual(
            painted(rows[0].todoTokens), ["!TODO:", "pick"], "#agent keeps its tag look")
        XCTAssertEqual(painted(rows[1].todoTokens), ["!TODO"])
        XCTAssertEqual(rows[0].todoTokens.map(\.text).joined(), rows[0].text)
        XCTAssertEqual(rows.map(\.todo), [CaptureTodoPill(count: 2, armed: true), nil])
        XCTAssertEqual(
            task.previewSpokenLines,
            [task.previewRows[0].text + ", #agent task with 2 TODOs", "\t- [ ] TODO"])

        let clip = CapturePreviewRowPresentation.present(rows: try preview("clip").previewRows)
        XCTAssertEqual(
            clip.map(\.spokenText).suffix(2),
            [
                "clipboard: \t\t- TODO: read this first", "clipboard: \t\t- then this",
            ])
        XCTAssertEqual(painted(clip[2].todoTokens), ["!TODO:", "read this first"])
        XCTAssertEqual(clip[3].todoTokens, [], "an unmarked row keeps its plain text")
        XCTAssertEqual(clip[2].style, .clip(runStart: true))
    }

    func testOnlyTheFirstFallbackLineSpeaksTheCount() throws {
        let project = try preview("project")
        XCTAssertEqual(project.previewSpokenLines.first, project.taskLine + ", 1 TODO")
        XCTAssertEqual(
            Array(project.previewSpokenLines.dropFirst()),
            Array(project.previewBlockLines.dropFirst()))
        XCTAssertEqual(
            painted(Tokens.todoLine(project.taskLine, marks: project.taskLineTodoMarks)),
            ["!TODO:", "book a van "], "the project's own #hide keeps its tag look")
    }

    func testACountAloneMakesAPreviewDifferent() {
        func row(_ count: Int?) -> CapturePreviewRow {
            CapturePreviewRow(
                text: "- [ ] x", role: "parent", todo: count.map { CaptureTodoPill(count: $0) })
        }
        let rows = [row(nil), row(1), row(2)].map {
            CapturePreviewRowPresentation(row: $0, runStart: false)
        }
        XCTAssertNotEqual(rows[0], rows[1])
        XCTAssertNotEqual(rows[1], rows[2])
        XCTAssertEqual(rows[1], CapturePreviewRowPresentation(row: row(1), runStart: false))
    }

    // MARK: - Task cards

    func testACardMarksEveryLineItShows() throws {
        let card = try card("note")
        let parts = card.rows.map { painted($0.tokens) }
        XCTAssertEqual(
            parts,
            [
                [], ["!TODO(bryan):", "pick a host name"], [],
                ["!TODO:", "check", "for "], [], ["~!TODO:", "~compare prices"], [],
                ["!TODO:", "label the _new_ ports"],
            ])
        XCTAssertEqual(
            card.rows.map(\.todo), [CaptureTodoPill(count: 3)] + Array(repeating: nil, count: 7))
        for row in card.rows {
            XCTAssertTrue(row.tokens.map(\.text).joined().utf8.elementsEqual(row.content.utf8))
        }
        let summary = card.accessibilitySummary
        XCTAssertEqual(summary.components(separatedBy: ", 3 TODOs").count, 2, summary)
        XCTAssertTrue(summary.contains("- [/] #task Set up the new machines ^machines, 3 TODOs;"))
    }

    func testTheCountStaysOnTheHeadlineWhenItsNotesFold() throws {
        let card = try card("long")
        let items = card.items(expandedFolds: [])
        XCTAssertTrue(items.contains { if case .fold = $0 { true } else { false } })
        guard case .row(let headline) = try XCTUnwrap(items.first) else {
            return XCTFail("the headline never folds")
        }
        XCTAssertEqual(headline.todo, CaptureTodoPill(count: 3, armed: true))
        XCTAssertTrue(card.accessibilitySummary.contains(", #agent task with 3 TODOs"))
    }

    func testAClosedTaskFadesItsTodosAndHasNoCount() throws {
        let card = try card("closed")
        XCTAssertEqual(
            card.rows.map { painted($0.tokens) },
            [["~!TODO:", "~recycle it"], ["~!TODO:", "~find the adapter"]])
        XCTAssertFalse(card.accessibilitySummary.contains("1 TODO"))
    }

    func testARequirementRowSplitsAtItsCheckboxAfterItsTodosAreCut() throws {
        let content = "- [ ] TODO: pick"
        let row = CaptureBlockDiffRow(
            content: content, depth: 1, change: .added, isHeadline: false,
            tokens: Tokens.tokenizeTaskRow(content, isHeadline: false),
            req: try JSONDecoder().decode(
                CaptureRequirementAnnotation.self,
                from: Data(#"{"depth":1,"state":"open"}"#.utf8)),
            todoMarks: [try mark("TODO:", ["pick"], in: content)])
        let checkbox = try XCTUnwrap(row.requirementCheckboxIndex)
        XCTAssertEqual(row.tokens[checkbox].text, "[ ]")
        XCTAssertEqual(painted(Array(row.tokens[(checkbox + 1)...])), ["!TODO:", "pick"])
    }
}
