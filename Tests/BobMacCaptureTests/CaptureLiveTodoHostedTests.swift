import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Bob's TODO marks in the draft editor and in the live preview. The
/// `live-todo-*.json` fixtures pair a real bob's parse with its dry run of the
/// same draft. CI reads the PNGs that the render tests write.
@MainActor
final class CaptureLiveTodoHostedTests: XCTestCase {
    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    private func parse(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: Data(
                contentsOf: Self.fixtures.appendingPathComponent("live-todo-\(name)-parse.json")))
    }

    private func preview(_ name: String) throws -> CaptureCommandSuccess {
        try JSONDecoder().decode(
            CaptureCommandSuccess.self,
            from: Data(
                contentsOf: Self.fixtures.appendingPathComponent("live-todo-\(name)-preview.json")))
    }

    /// A parse of `draft` that marks `header` and the text after it.
    private func reading(
        _ draft: String, header: String? = nil, body: String = ""
    ) throws -> CaptureParseResponse {
        func bytes(_ part: String) throws -> Range<Int> {
            let found = try XCTUnwrap(draft.range(of: part), part)
            let start = draft.utf8.distance(from: draft.startIndex, to: found.lowerBound)
            return start..<(start + part.utf8.count)
        }
        let marks = try header.map {
            [CaptureTodoMark(header: try bytes($0), bodies: body.isEmpty ? [] : [try bytes(body)])]
        }
        return CaptureParseResponse(
            ok: true, schemaVersion: 1, grammar: CaptureGrammarGate.minimumRevision, input: draft,
            body: draft, mode: "task", todoMarks: marks ?? [])
    }

    private func show(_ parse: CaptureParseResponse, in model: CapturePanelModel) {
        model.plainDraft = parse.input
        model.applyParseForTests(parse, draft: parse.input)
    }

    /// What the draft paints as a TODO, `!` before a header.
    private func painted(_ model: CapturePanelModel) -> [String] {
        let text = model.attributedDraft
        return text.runs.compactMap { run in
            let part = String(text[run.range].characters)
            if run.backgroundColor == TodoMarkPalette.background {
                XCTAssertEqual(run.foregroundColor, TodoMarkPalette.ink)
                XCTAssertEqual(run.font, .system(.body, design: .monospaced).bold())
                return "!" + part
            }
            if run.foregroundColor == TodoMarkPalette.body {
                XCTAssertEqual(run.font, .system(.body, design: .monospaced).italic())
                return part
            }
            return nil
        }
    }

    /// How one run looks, with its colors resolved: a dynamic color never equals
    /// another made the same way.
    private func look(_ run: AttributedString.Runs.Run) -> [String] {
        func color(_ color: Color?) -> String {
            "\(String(describing: color.flatMap { NSColor($0).usingColorSpace(.sRGB) }))"
        }
        return [
            color(run.foregroundColor), color(run.backgroundColor),
            String(describing: run.font), String(describing: run.swiftUI.underlineStyle),
            String(describing: run.inlinePresentationIntent),
        ]
    }

    private func waitUntil(
        _ what: String, timeout: TimeInterval = 10, line: UInt = #line, _ isTrue: () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !isTrue() {
            guard Date() < deadline else {
                XCTFail("timed out: \(what)", line: line)
                throw CancellationError()
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    // MARK: - Draft

    func testTheDraftShowsBobsTodosAndKeepsEverythingElse() throws {
        for (name, expected) in [
            ("task", ["!TODO:", "pick", "!TODO"]),
            ("note", ["!TODO:", "label the _new_ ports"]),
            ("recipe", ["!TODO:", "say which release #plan"]),
            ("clip", ["!TODO:", "sort it"]),
        ] {
            let parse = try parse(name)
            let model = CapturePanelModel()
            show(parse, in: model)
            XCTAssertEqual(painted(model), expected, name)
            XCTAssertTrue(model.plainDraft.utf8.elementsEqual(parse.input.utf8), name)

            // Without the marks, only those parts look different.
            let plain = CapturePanelModel()
            show(
                CaptureParseResponse(
                    ok: true, schemaVersion: 1, grammar: parse.grammar, input: parse.input,
                    body: parse.body, mode: parse.mode, spans: parse.spans), in: plain)
            let todos = validatedTodoRanges(in: parse.input, marks: parse.todoMarks)
            for index in parse.input.indices
            where !todos.contains(where: { $0.range.contains(index) }) {
                let marked = try XCTUnwrap(
                    AttributedString.Index(index, within: model.attributedDraft))
                let unmarked = try XCTUnwrap(
                    AttributedString.Index(index, within: plain.attributedDraft))
                XCTAssertEqual(
                    look(model.attributedDraft.runs[marked]),
                    look(plain.attributedDraft.runs[unmarked]), "\(name) \(parse.input[index])")
            }
        }
    }

    func testAnErasedMarkerLeavesNoLookBehind() throws {
        let model = CapturePanelModel()
        show(try reading("- TODO", header: "TODO"), in: model)
        XCTAssertEqual(painted(model), ["!TODO"])
        // What is typed next inherits the gold until Bob reads it.
        var typed = model.attributedDraft
        typed.append(
            AttributedString(" later", attributes: try XCTUnwrap(typed.runs.last).attributes))
        model.attributedDraft = typed
        model.applyParseForTests(try reading("- TODO later"), draft: "- TODO later")
        XCTAssertEqual(painted(model), [])
        for run in model.attributedDraft.runs {
            XCTAssertNil(run.backgroundColor)
            XCTAssertNil(run.font)
        }
        model.attributedDraft = AttributedString("- TODO: later")
        model.applyParseForTests(
            try reading("- TODO: later", header: "TODO:", body: "later"), draft: "- TODO: later")
        XCTAssertEqual(painted(model), ["!TODO:", "later"])
    }

    func testMarksPaintOnlyTheBytesBobRead() throws {
        let composed = try reading("caf\u{E9} TODO: ask", header: "TODO:", body: "ask")
        let model = CapturePanelModel()
        show(composed, in: model)
        XCTAssertEqual(painted(model), ["!TODO:", "ask"])

        // Equal text to Swift, but every offset after the accent is one off.
        model.plainDraft = "cafe\u{301} TODO: ask"
        model.applyParseForTests(composed, draft: model.plainDraft)
        XCTAssertEqual(painted(model), [])

        // The live editor is already a key ahead.
        model.plainDraft = composed.input
        model.readSaseEditor = {
            .init(text: composed.input + "x", selection: NSRange(), hasMarkedText: false)
        }
        model.applyParseForTests(composed, draft: composed.input)
        XCTAssertEqual(painted(model), [])
        model.readSaseEditor = nil

        // A reply for older text, and a parse from a bob that was replaced.
        model.plainDraft = "TODO: newer"
        model.applyParseForTests(composed, draft: composed.input)
        XCTAssertEqual(painted(model), [])
        show(composed, in: model)
        XCTAssertEqual(painted(model), ["!TODO:", "ask"])
        model.processClient = BobProcessClient(executablePath: "/usr/bin/false", environment: [:])
        model.applyEditorHighlightingForTests(parse: composed, draft: composed.input)
        XCTAssertEqual(painted(model), [])
    }

    func testAPickersWashGivesTheGoldBack() throws {
        let model = CapturePanelModel()
        let parse = try reading("TODO: ((", header: "TODO:")
        show(parse, in: model)
        model.installWikilinkTaskPickerForPreviews(
            candidates: [], draft: parse.input, replacement: CaptureRange(start: 6, end: 8))
        model.pickerMarkerHighlight = CaptureRange(start: 2, end: 8)
        model.applyParseForTests(parse, draft: parse.input)
        XCTAssertEqual(painted(model), ["!TO"], "the wash covers the rest")
        model.cancelPicker()
        XCTAssertEqual(painted(model), ["!TODO:"])
        XCTAssertEqual(
            model.attributedDraft.runs.filter { $0.backgroundColor != nil }.count, 1,
            "the wash is gone")
    }

    func testAPickersWashTakesNoGoldFromARetiredReading() throws {
        let composed = "caf\u{E9} TODO: (("
        let parse = try reading(composed, header: "TODO:")
        func washed() -> CapturePanelModel {
            let model = CapturePanelModel()
            show(parse, in: model)
            model.installWikilinkTaskPickerForPreviews(
                candidates: [], draft: parse.input, replacement: CaptureRange(start: 12, end: 14))
            model.pickerMarkerHighlight = CaptureRange(start: 6, end: 14)
            model.applyParseForTests(parse, draft: parse.input)
            return model
        }
        func washes(_ model: CapturePanelModel) -> Int {
            model.attributedDraft.runs.filter { $0.backgroundColor != nil }.count
        }

        // Another bob took over while the picker was open. Its own reading
        // brings the gold back.
        let replaced = washed()
        replaced.processClient = BobProcessClient(
            executablePath: "/usr/bin/false", environment: [:])
        replaced.cancelPicker()
        XCTAssertEqual(painted(replaced), [])
        XCTAssertEqual(washes(replaced), 0, "the wash is gone")
        replaced.applyParseForTests(parse, draft: parse.input)
        XCTAssertEqual(painted(replaced), ["!TODO:"])

        // The live editor is a key ahead of the picker.
        let ahead = washed()
        ahead.readSaseEditor = {
            .init(text: composed + "x", selection: NSRange(), hasMarkedText: false)
        }
        ahead.cancelPicker()
        XCTAssertEqual(painted(ahead), [])

        // Swift calls the two accents equal, but every later offset moved.
        let decomposed = washed()
        decomposed.plainDraft = "cafe\u{301} TODO: (("
        decomposed.cancelPicker()
        XCTAssertEqual(painted(decomposed), [])
    }

    func testAPickersWashStaysWhileASelectionIsLive() throws {
        let model = CapturePanelModel()
        let parse = try reading("TODO: ((", header: "TODO:")
        show(parse, in: model)
        model.installWikilinkTaskPickerForPreviews(
            candidates: [], draft: parse.input, replacement: CaptureRange(start: 6, end: 8))
        model.pickerMarkerHighlight = CaptureRange(start: 2, end: 8)
        model.applyParseForTests(parse, draft: parse.input)
        var selection = NSRange(location: 0, length: 4)
        model.readSaseEditor = {
            .init(text: parse.input, selection: selection, hasMarkedText: false)
        }
        let before = model.attributedDraft
        model.cancelPicker()
        XCTAssertEqual(model.attributedDraft, before, "nothing writes over a selection")
        XCTAssertTrue(model.hasDeferredHighlighting)
        selection.length = 0
        // The picker's exit asked Bob again, so the paint waits for that answer.
        model.applyParseForTests(parse, draft: parse.input)
        XCTAssertEqual(painted(model), ["!TODO:"])
        XCTAssertFalse(model.hasDeferredHighlighting)
    }

    func testALateReplyPaintsNoGold() throws {
        // The debounce outlasts the test, so this bob is never asked.
        let model = CapturePanelModel(
            processClient: BobProcessClient(executablePath: "/usr/bin/false", environment: [:]),
            debounceNanoseconds: 60_000_000_000)
        defer { model.closeRetainingDraft() }
        let parse = try reading("TODO: ask", header: "TODO:", body: "ask")
        show(parse, in: model)
        XCTAssertEqual(painted(model), ["!TODO:", "ask"])
        // A key and its correction bring the same bytes back under a new analysis.
        for draft in ["TODO: asks", "TODO: ask"] {
            model.attributedDraft = AttributedString(draft)
            model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        }
        model.applyParseForTests(parse, draft: parse.input, generation: 0)
        XCTAssertEqual(painted(model), [], "the reply is older than the correction")
        model.applyParseForTests(parse, draft: parse.input)
        XCTAssertEqual(painted(model), ["!TODO:", "ask"])
    }

    // MARK: - Compositions and selections

    /// An editor whose first parse and preview have landed, so that nothing but
    /// the test applies a parse.
    private func editor(
        _ marked: String, environment: [String: String] = [:]
    ) async throws -> HostedCaptureEditor {
        let editor = try HostedCaptureEditor(
            marked,
            recordURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("live-todo-\(UUID().uuidString).log"),
            environment: environment)
        try await waitUntil("the first answers") {
            guard editor.model.latestParse?.input == editor.text else { return false }
            switch editor.model.previewState {
            case .ready, .failed: return true
            default: return false
            }
        }
        return editor
    }

    /// How often Bob was asked to read or preview the draft.
    private func asks(_ editor: HostedCaptureEditor) -> Int {
        editor.record.split(separator: "\n").filter {
            $0.hasPrefix("argv=capture-parse") || $0.hasPrefix("argv=capture --dry-run")
        }.count
    }

    /// The text view holds what an input method or a drag did; the model only
    /// mirrors the text, as SwiftUI does before its own callbacks run.
    private func mirror(_ editor: HostedCaptureEditor) {
        editor.model.attributedDraft = AttributedString(editor.text)
        editor.mirrorSelection()
    }

    func testAPaintWaitsForACompositionToEnd() async throws {
        let editor = try await editor("TODO: caf|")
        defer { editor.close() }
        let asked = asks(editor)
        editor.textView.setMarkedText(
            "é", selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.textView.hasMarkedText())
        mirror(editor)
        let parse = try reading("TODO: café", header: "TODO:", body: "café")
        editor.model.applyParseForTests(parse, draft: parse.input)
        XCTAssertTrue(editor.model.hasDeferredHighlighting)
        XCTAssertEqual(painted(editor.model), [])
        editor.model.paintDeferredHighlighting()
        XCTAssertEqual(painted(editor.model), [], "still composing")

        // Accepting the accent changes no text, so SwiftUI reports nothing.
        editor.textView.insertText(
            "é", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(editor.shown, "TODO: café|")
        try await waitUntil("the held paint") { !self.painted(editor.model).isEmpty }
        XCTAssertEqual(painted(editor.model), ["!TODO:", "café"])
        XCTAssertFalse(editor.model.hasDeferredHighlighting)
        XCTAssertEqual(editor.shown, "TODO: café|")
        XCTAssertEqual(asks(editor), asked, "a paint asks Bob nothing")
    }

    func testAPaintWaitsForASelectionToCollapse() async throws {
        let editor = try await editor("TODO: ask|")
        defer { editor.close() }
        let asked = asks(editor)
        // The live view selects before SwiftUI mirrors it.
        editor.textView.setSelectedRange(NSRange(location: 6, length: 3))
        let parse = try reading("TODO: ask", header: "TODO:", body: "ask")
        editor.model.applyParseForTests(parse, draft: parse.input)
        XCTAssertEqual(painted(editor.model), [])
        editor.textView.setSelectedRange(NSRange(location: 6, length: 2))
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(painted(editor.model), [])
        XCTAssertEqual(editor.textView.selectedRange(), NSRange(location: 6, length: 2))
        editor.textView.setSelectedRange(NSRange(location: 6, length: 0))
        try await waitUntil("the held paint") { !self.painted(editor.model).isEmpty }
        XCTAssertEqual(painted(editor.model), ["!TODO:", "ask"])
        XCTAssertEqual(editor.textView.selectedRange(), NSRange(location: 6, length: 0))
        XCTAssertEqual(asks(editor), asked, "a paint asks Bob nothing")
    }

    func testAPaintStaysOwedWhenTheSameTextComesBack() async throws {
        // Bob is slow enough that only the test's own parses land.
        let editor = try await editor("TODO: ask|", environment: ["FAKE_BOB_DELAY_SECONDS": "0.6"])
        defer { editor.close() }
        let model = editor.model
        let parse = try reading("TODO: ask", header: "TODO:", body: "ask")
        editor.textView.setSelectedRange(NSRange(location: 6, length: 3))
        model.applyParseForTests(parse, draft: parse.input)
        XCTAssertTrue(model.hasDeferredHighlighting)

        // Typing over the selection retires that parse, even with the same bytes.
        for word in ["as", "ask"] {
            let old = NSRange(location: 6, length: (editor.text as NSString).length - 6)
            editor.textView.insertText(word, replacementRange: old)
            editor.sync()
        }
        XCTAssertEqual(editor.shown, "TODO: ask|")
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(painted(model), [], "the parse on hand was retired")
        XCTAssertTrue(model.hasDeferredHighlighting, "the paint is still owed")

        model.applyParseForTests(parse, draft: parse.input)
        XCTAssertEqual(painted(model), ["!TODO:", "ask"])
        XCTAssertFalse(model.hasDeferredHighlighting)
        XCTAssertEqual(editor.shown, "TODO: ask|")
    }

    // MARK: - The live panel

    /// The panel with its real editor, answered with one recorded draft.
    private func livePanel(
        _ name: String, previewFile: URL? = nil
    ) throws -> (model: CapturePanelModel, controller: CapturePanelController) {
        let model = CapturePanelModel(
            processClient: Self.fakeBob(name, previewFile: previewFile), debounceNanoseconds: 0)
        model.noteOpener = { _, completion in completion(nil) }
        return (model, CapturePanelController(model: model))
    }

    private static func fakeBob(_ name: String, previewFile: URL? = nil) -> BobProcessClient {
        BobProcessClient(
            executablePath: fixtures.appendingPathComponent("fake-bob").path,
            environment: [
                "HOME": "/tmp", "PATH": "/usr/bin:/bin",
                "FAKE_BOB_PARSE_FIXTURE": "live-todo-\(name)-parse.json",
                "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT_FILE":
                    (previewFile
                    ?? fixtures.appendingPathComponent("live-todo-\(name)-preview.json")).path,
            ])
    }

    private func textView(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let text = view as? NSTextView, text.isEditable { return text }
        return view.subviews.lazy.compactMap { self.textView(in: $0) }.first
    }

    func testTheLiveEditorShowsBoldGoldAndItalicWithoutMovingAnything() async throws {
        let (model, controller) = try livePanel("task")
        let panel = controller.makePanelIfNeeded()
        defer { panel.orderOut(nil) }
        controller.show()
        try await waitUntil("the editor") {
            panel.contentView?.layoutSubtreeIfNeeded()
            return self.textView(in: panel.contentView) != nil
        }
        let editor = try XCTUnwrap(textView(in: panel.contentView))
        let draft = try parse("task").input
        editor.insertText(draft, replacementRange: NSRange(location: 0, length: 0))
        try await waitUntil("the paint") { !self.painted(model).isEmpty }
        XCTAssertEqual(painted(model), ["!TODO:", "pick", "!TODO"])
        XCTAssertEqual(editor.string, draft)
        XCTAssertEqual(
            editor.selectedRange(), NSRange(location: (draft as NSString).length, length: 0))

        let storage = try XCTUnwrap(editor.textStorage)
        func font(_ part: String) throws -> NSFont {
            let at = (draft as NSString).range(of: part).location
            return try XCTUnwrap(storage.attribute(.font, at: at, effectiveRange: nil) as? NSFont)
        }
        try await waitUntil("the native fonts") {
            (try? font("TODO:"))?.fontDescriptor.symbolicTraits.contains(.bold) == true
        }
        let (plain, header, body) = (try font("Ship"), try font("TODO:"), try font("pick"))
        XCTAssertFalse(plain.fontDescriptor.symbolicTraits.contains(.bold))
        XCTAssertTrue(body.fontDescriptor.symbolicTraits.contains(.italic))
        for font in [header, body] {
            XCTAssertEqual(font.pointSize, plain.pointSize)
            XCTAssertEqual(font.ascender, plain.ascender, accuracy: 0.01)
            XCTAssertEqual(font.descender, plain.descender, accuracy: 0.01)
            XCTAssertEqual(
                ("TODO" as NSString).size(withAttributes: [.font: font]).width,
                ("TODO" as NSString).size(withAttributes: [.font: plain]).width, accuracy: 0.01)
        }

        // Copy gives the typed text, and one undo takes the whole paste back.
        let pasteboard = NSPasteboard(name: .init("live-todo-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        editor.setSelectedRange(NSRange(location: 0, length: (draft as NSString).length))
        XCTAssertTrue(
            editor.writeSelection(to: pasteboard, types: editor.writablePasteboardTypes))
        XCTAssertEqual(pasteboard.string(forType: .string), draft)
        editor.setSelectedRange(NSRange(location: (draft as NSString).length, length: 0))
        if editor.undoManager?.canUndo == true {
            editor.undoManager?.undo()
            XCTAssertEqual(editor.string, "")
            editor.undoManager?.redo()
            XCTAssertEqual(editor.string, draft)
        }
    }

    /// A caret move asks Bob again. The gold stays up meanwhile, and the
    /// answer paints it whole.
    func testACaretMoveKeepsAndRestoresTheGold() async throws {
        let model = try livePanel("task").model
        model.plainDraft = try parse("task").input
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        let whole = ["!TODO:", "pick", "!TODO"]
        try await waitUntil("the paint") { self.painted(model) == whole }
        let first = try XCTUnwrap(model.appliedParseGenerationForTests)
        model.editorSelectionDidChange(cursorUTF8Offset: 0)
        XCTAssertEqual(painted(model), whole)
        model.attributedDraft = AttributedString(model.plainDraft)
        try await waitUntil("the next reading") {
            model.appliedParseGenerationForTests.map { $0 > first } == true
        }
        XCTAssertEqual(painted(model), whole)
    }

    // MARK: - Preview

    func testAHeldPreviewKeepsItsOwnTodosUntilTheCountChanges() async throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("live-todo-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let source = try String(
            contentsOf: Self.fixtures.appendingPathComponent("live-todo-task-preview.json"),
            encoding: .utf8)
        try source.write(to: file, atomically: true, encoding: .utf8)
        let model = try livePanel("task", previewFile: file).model
        model.plainDraft = try parse("task").input
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        try await waitUntil("the preview") {
            if case .ready = model.previewState { return true }
            return false
        }
        XCTAssertEqual(
            model.previewResults.first?.previewRows.first?.todo,
            CaptureTodoPill(count: 2, armed: true))

        // Nothing but the count is different in the next reply.
        let next = source.replacingOccurrences(
            of: #""count": 2"#, with: #""count": 3"#)
        XCTAssertNotEqual(next, source)
        try next.write(to: file, atomically: true, encoding: .utf8)
        model.plainDraft += " "
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        XCTAssertEqual(
            model.previewResults.first?.previewRows.first?.todo,
            CaptureTodoPill(count: 2, armed: true), "held until Bob answers")
        XCTAssertFalse(model.previewAuthorizesActions)
        try await waitUntil("the new count") {
            model.previewResults.first?.previewRows.first?.todo?.count == 3
        }
    }

    private func height(_ view: some View, width: CGFloat) -> CGFloat {
        let host = NSHostingView(rootView: view.frame(width: width))
        host.layoutSubtreeIfNeeded()
        return host.fittingSize.height
    }

    func testACountAddsNoHeightBesideAShortTitle() {
        func stack(_ pill: CaptureTodoPill?) -> CGFloat {
            height(
                BlockDiffCard(
                    railTint: .blue,
                    rows: [
                        CaptureBlockDiffRow(
                            content: "- [ ] Ship TODO: it", depth: 0, change: .added,
                            isHeadline: true,
                            tokens: CapturePomodoroLineTokens.tokenizeTaskRow(
                                "- [ ] Ship TODO: it", isHeadline: true),
                            todoMarks: [CaptureTodoMark(header: 11..<16, bodies: [17..<19])],
                            todo: pill)
                    ], headlineEmphasis: true), width: 560)
        }
        XCTAssertEqual(stack(CaptureTodoPill(count: 1)), stack(nil), accuracy: 0.5)
        XCTAssertEqual(stack(CaptureTodoPill(count: 1, armed: true)), stack(nil), accuracy: 0.5)
    }

    func testMarksAloneNeverChangeTheHeightOfAPreview() throws {
        // The same reply as an older Bob would send it.
        func plain(_ name: String) throws -> CaptureCommandSuccess {
            var json = try XCTUnwrap(
                JSONSerialization.jsonObject(
                    with: Data(
                        contentsOf: Self.fixtures.appendingPathComponent(
                            "live-todo-\(name)-preview.json"))) as? [String: Any])
            json["preview_rows"] = (json["preview_rows"] as? [[String: Any]])?.map {
                $0.filter { $0.key != "todo_marks" }
            }
            return try JSONDecoder().decode(
                CaptureCommandSuccess.self, from: JSONSerialization.data(withJSONObject: json))
        }
        for name in ["task", "clip", "recipe"] {
            for width in [720, 580] as [CGFloat] {
                XCTAssertEqual(
                    height(PreviewBlockStackView(success: try preview(name)), width: width),
                    height(PreviewBlockStackView(success: try plain(name)), width: width),
                    accuracy: 0.5, "\(name) \(width)")
            }
        }
    }

    // MARK: - Renders

    func testRenderDraftsWithTheirPreviews() async throws {
        for (name, height) in [
            ("task", 330), ("note", 520), ("long", 470), ("closed", 330), ("project", 420),
            ("recipe", 330), ("clip", 360),
        ] as [(String, CGFloat)] {
            for (size, width) in [("wide", 760), ("minimum", 620)] as [(String, CGFloat)] {
                for contrast in [ColorSchemeContrast.standard, .increased] {
                    // High contrast needs one width.
                    if contrast == .increased, size == "wide" { continue }
                    let model = CapturePanelModel(
                        processClient: Self.fakeBob(name), debounceNanoseconds: 0)
                    model.plainDraft = try parse(name).input
                    // At the end of `%c` the caret would open a menu over the preview.
                    model.editorTextDidChange(
                        cursorUTF8Offset: name == "clip" ? 0 : model.plainDraft.utf8.count)
                    try await waitUntil("the \(name) preview") {
                        guard case .ready = model.previewState else { return false }
                        return !self.painted(model).isEmpty
                    }
                    for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                        try RenderFixtureWriter.writeHosted(
                            CapturePanelView(model: model)
                                .environment(\._colorSchemeContrast, contrast),
                            name: "live-todo-\(name)-\(size)"
                                + (contrast == .increased ? "-contrast" : ""),
                            size: CGSize(width: width, height: height), appearance: appearance)
                    }
                }
            }
        }
    }
}
