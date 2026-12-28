import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

@MainActor
final class SaseLspStoreTests: XCTestCase {
    private let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString)
    private var trace: URL { directory.appendingPathComponent("sase.trace") }

    private func withPanel(
        _ options: [String] = [],
        test: (CapturePanelModel, SaseLspStore) async throws -> Void
    ) async throws {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: directory) }
        let executable = directory.appendingPathComponent("sase")
        try files.copyItem(
            at: fixtures.appendingPathComponent("fake-sase-lsp"),
            to: executable.appendingPathExtension("py"))
        try """
        #!/bin/sh
        exec /usr/bin/python3 -I "$0.py" --trace "$0.trace" "$@"
        """.write(to: executable, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let store = SaseLspStore(executableOverride: executable.path, arguments: options + ["lsp"])
        let bob = BobProcessClient(
            executablePath: fixtures.appendingPathComponent("fake-bob").path,
            environment: [
                "HOME": directory.path, "PATH": "/usr/bin:/bin", "FAKE_BOB_SASE_RECIPES": "1",
                "FAKE_BOB_RECORD_PATH": directory.appendingPathComponent("bob.record").path,
            ])
        let model = CapturePanelModel(processClient: bob, saseLspStore: store)
        do {
            try await test(model, store)
        } catch {
            await store.shutdown()
            throw error
        }
        await store.shutdown()
    }

    private func count(_ method: String) -> Int {
        guard let data = try? Data(contentsOf: trace) else { return 0 }
        return data.split(separator: 10).filter { row in
            let entry = try? JSONSerialization.jsonObject(with: Data(row)) as? [String: Any]
            return entry?["method"] as? String == method
        }.count
    }

    private func waitFor(
        _ label: String, timeout: Duration = .seconds(6),
        onTimeout: () -> String = { "" }, _ check: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + timeout
        while !check() {
            guard ContinuousClock.now < deadline else {
                let details = onTimeout()
                let suffix = details.isEmpty ? "" : ": \(details)"
                throw SaseLspError.timedOut("\(label)\(suffix)")
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func type(_ draft: String, in model: CapturePanelModel) {
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
    }

    private func bobRecord() -> String {
        (try? String(
            contentsOf: directory.appendingPathComponent("bob.record"), encoding: .utf8)) ?? ""
    }

    private func fixtureParse(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: Data(contentsOf: fixtures.appendingPathComponent("sase-block/\(name)")))
    }

    private func load(
        _ parse: CaptureParseResponse, on model: CapturePanelModel, cursorUTF8: Int? = nil
    ) {
        let cursor = cursorUTF8 ?? parse.input.utf8.count
        model.plainDraft = parse.input
        if let index = attributedStringIndex(in: model.attributedDraft, utf8Offset: cursor) {
            model.editorSelection = AttributedTextSelection(insertionPoint: index)
        }
        model.saseLspStore?.caretMoved(
            to: utf16Range(in: parse.input, start: cursor, end: cursor)?.location)
        model.applyParseForTests(parse, draft: parse.input, cursorUTF8: cursor)
    }

    /// One key ends `parse`, then Bob reads the result. `load` alone types
    /// nothing. `SaseCompletionHostedTests` routes real keys.
    private func enter(
        _ parse: CaptureParseResponse, on model: CapturePanelModel, _ store: SaseLspStore
    ) {
        load(tail(String(SasePayload.all(in: parse)[0].text.dropLast())), on: model)
        store.edited(to: parse.input, caretUTF16: parse.input.utf16.count, cause: .typed)
        load(parse, on: model)
    }

    private func waitForMenu(_ model: CapturePanelModel, rows: Int? = nil) async throws {
        try await waitFor("sase menu", onTimeout: { "\(self.labels(in: model))" }) {
            guard let menu = model.completion.saseMenu else { return false }
            if let rows { return menu.rows.count == rows }
            return !menu.rows.isEmpty
        }
    }

    private func labels(in model: CapturePanelModel) -> [String] {
        model.completion.saseMenu?.rows.map(\.primaryText) ?? []
    }

    private func tail(_ text: String, grammar: Int = 52) -> CaptureParseResponse {
        let header = "@demo Draft %sase: "
        let draft = header + text
        let span = CaptureSpan(
            start: header.utf8.count, end: draft.utf8.count, kind: "sase_block_payload",
            sasePayloadSource: .init(lineStart: 0, structuralPrefix: "", lineEnding: ""))
        return CaptureParseResponse(
            ok: true, schemaVersion: 1, grammar: grammar, input: draft, body: "Draft",
            mode: "task", route: "demo", spans: [span])
    }

    private func painted(_ model: CapturePanelModel, color: Color) -> String {
        let text = model.attributedDraft
        return text.runs.compactMap { run -> String? in
            guard let ink = run.foregroundColor, NSColor(ink) == NSColor(color) else { return nil }
            return String(text[run.range].characters)
        }.joined()
    }

    private func gold(_ model: CapturePanelModel) -> String {
        let text = model.attributedDraft
        return text.runs.filter { $0.backgroundColor == TodoMarkPalette.background }
            .map { String(text[$0.range].characters) }.joined()
    }

    func testSettingsDefaultToAutomaticLookupAndRememberOptOut() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.saseRecipeAssist)
        XCTAssertEqual(settings.saseExecutableOverride, "")
        settings.saseRecipeAssist = false
        settings.saseExecutableOverride = "/demo/sase"
        let saved = AppSettings(defaults: defaults)
        XCTAssertFalse(saved.saseRecipeAssist)
        XCTAssertEqual(saved.saseExecutableOverride, "/demo/sase")
    }

    func testPlainDraftAndOldGrammarNeverStartOrSendRequests() async throws {
        try await withPanel { model, store in
            for draft in ["@work+preview", "@work+preview %sase!"] {
                self.type(draft, in: model)
                try await self.waitFor("ordinary parse") { model.latestParse?.input == draft }
            }
            store.apply(self.tail("#plan", grammar: 51), generation: 3, caretUTF16: nil)
            XCTAssertTrue(store.recipes.isEmpty)
            XCTAssertNil(store.session)
            XCTAssertEqual(self.count("spawn"), 0)
            XCTAssertEqual(self.count("initialize"), 0)
            XCTAssertEqual(self.count("textDocument/semanticTokens/full"), 0)
            XCTAssertEqual(self.count("backfill"), 0)
            XCTAssertFalse(FileManager.default.fileExists(atPath: self.trace.path))
        }
    }

    func testColdTintThenAccentsUnderlinesAndCaretHintAndDisable() async throws {
        try await withPanel(["--hold-first"]) { model, store in
            let parse = self.tail("#plan")
            model.plainDraft = parse.input
            model.applyParseForTests(parse, draft: parse.input)
            let tint = CaptureEditorPalette.color(for: .saseBlockPayload)
            XCTAssertEqual(self.painted(model, color: tint), "#plan")
            try await self.waitFor("diagnostic") { store.recipes[1]?.diagnostics.count == 1 }
            let text = model.attributedDraft
            XCTAssertEqual(CaptureEditorUnderline.recipeWarning.marked(in: text), ["#p"])
            let marker = try XCTUnwrap(text.range(of: "#plan"))
            model.editorSelection = AttributedTextSelection(insertionPoint: marker.lowerBound)
            XCTAssertEqual(model.saseDiagnosticHint, "Demo")
            XCTAssertFalse(model.statusIsRefusal)
            try Data().write(to: self.trace.appendingPathExtension("release"))
            try await self.waitFor("tokens") { store.recipes[1]?.overlay != nil }
            XCTAssertEqual(store.status, "Ready · sase 1.0")
            XCTAssertEqual(self.painted(model, color: .purple), "pl")
            let accent = try XCTUnwrap(Color(pomodoroHomeHex: "#778899"))
            XCTAssertEqual(self.painted(model, color: accent.opacity(0.5)), "n")
            XCTAssertEqual(model.plainDraft, parse.input)
            model.editorSelection = AttributedTextSelection(
                insertionPoint: model.attributedDraft.startIndex)
            XCTAssertNil(model.saseDiagnosticHint)
            store.configure(enabled: false, executableOverride: "")
            XCTAssertEqual(store.state, .stopped)
            XCTAssertEqual(self.painted(model, color: tint), "#plan")
            XCTAssertTrue(store.recipes[1]?.diagnostics.isEmpty == true)
            store.configure(enabled: true, executableOverride: "relative")
            try await self.waitFor("unavailable") {
                if case .unavailable = store.state { return true }
                return false
            }
            XCTAssertEqual(self.painted(model, color: tint), "#plan")
            XCTAssertEqual(self.count("spawn"), 1)
        }
    }

    /// Read from the live text view, where a line can be missing even though the
    /// painted model has it.
    func testRecipeErrorsAndWarningsAreDrawnAndClear() async throws {
        for (severity, color) in [("1", NSColor.systemRed), ("2", .systemOrange)] {
            try await withPanel(["--severity", severity]) { model, store in
                let live = try LiveCapturePanel(model)
                defer { live.close() }
                live.editor.insertText(
                    "Draft %sase: #plan", replacementRange: NSRange(location: 0, length: 0))
                let expected = DrawnUnderline(
                    text: "#p", pattern: [.single, .patternDashDot], color: color)
                try await self.waitFor(
                    "drawn", onTimeout: { "\(DrawnUnderline.all(in: live.editor))" }
                ) { DrawnUnderline.all(in: live.editor) == [expected] }
                store.configure(enabled: false, executableOverride: "")
                try await self.waitFor(
                    "cleared", onTimeout: { "\(DrawnUnderline.all(in: live.editor))" }
                ) { DrawnUnderline.all(in: live.editor).isEmpty }
                XCTAssertEqual(live.editor.string, "Draft %sase: #plan")
                model.closeRetainingDraft()
            }
        }
    }

    /// The server answers after Bob, and its `macro` and tag tokens cover "OD"
    /// and ":" of this recipe.
    func testLateTokensColorTheTextAfterATodoButNeverItsHeader() async throws {
        try await withPanel(["--hold-first"]) { model, store in
            let plain = self.tail("TODO: ask")
            let start = plain.input.utf8.count - "TODO: ask".utf8.count
            func marked(_ mark: CaptureTodoMark) -> CaptureParseResponse {
                CaptureParseResponse(
                    ok: true, schemaVersion: 1, grammar: plain.grammar, input: plain.input,
                    body: plain.body, mode: plain.mode, route: plain.route, spans: plain.spans,
                    todoMarks: [mark])
            }
            self.load(
                marked(
                    CaptureTodoMark(
                        header: start..<(start + 5), bodies: [(start + 6)..<(start + 9)])),
                on: model)
            XCTAssertEqual(self.gold(model), "TODO:")
            XCTAssertEqual(self.painted(model, color: TodoMarkPalette.body), "ask")
            try Data().write(to: self.trace.appendingPathExtension("release"))
            try await self.waitFor("tokens and diagnostic") {
                store.recipes[1]?.overlay != nil && store.recipes[1]?.diagnostics.count == 1
            }
            XCTAssertEqual(self.gold(model), "TODO:")
            XCTAssertEqual(self.painted(model, color: TodoMarkPalette.ink), "TODO:")
            XCTAssertEqual(self.painted(model, color: .purple), "")
            XCTAssertEqual(
                CaptureEditorUnderline.recipeWarning.marked(in: model.attributedDraft).joined(),
                "TO")

            // In the text after a header, the server's colors win.
            self.load(
                marked(CaptureTodoMark(header: 0..<5, bodies: [start..<(start + 9)])), on: model)
            XCTAssertEqual(self.painted(model, color: .purple), "OD")
            XCTAssertEqual(self.painted(model, color: TodoMarkPalette.body), "TO ask")
        }
    }

    func testLatestGenerationWinsEvenWhenTheDocumentVersionDidNotChange() async throws {
        try await withPanel(["--hold-first"]) { _, store in
            let parse = self.tail("#plan")
            let method = "textDocument/semanticTokens/full"
            store.apply(parse, generation: 1, caretUTF16: nil)
            try await self.waitFor("first request") { self.count(method) == 1 }
            let original = try XCTUnwrap(store.recipes[1]?.document)
            for generation in 2...6 {
                store.invalidateAnalysis()
                store.apply(parse, generation: UInt64(generation), caretUTF16: nil)
            }
            try Data().write(to: self.trace.appendingPathExtension("release"))
            try await self.waitFor("current result") { store.recipes[1]?.overlay != nil }
            XCTAssertEqual(store.recipes[1]?.document, original)
            XCTAssertEqual(self.count(method), 2)
            XCTAssertEqual(self.count("textDocument/didChange"), 0)
        }
    }

    func testCrashHoldsShiftedTokensUntilReplay() async throws {
        try await withPanel(["--crash-on-change"]) { model, store in
            let original = self.tail("#plan")
            model.plainDraft = original.input
            model.applyParseForTests(original, draft: original.input)
            try await self.waitFor("first tokens") { store.recipes[1]?.overlay != nil }
            let edit = self.tail("  #plan")
            model.plainDraft = edit.input
            model.applyParseForTests(edit, draft: edit.input)
            XCTAssertEqual(self.painted(model, color: .purple), "pl")
            try await self.waitFor("backoff") {
                if case .backingOff = store.state { return true }
                return false
            }
            XCTAssertEqual(self.painted(model, color: .purple), "pl")
            try await self.waitFor("repaint") {
                self.count("spawn") == 2 && self.painted(model, color: .purple) == " #"
            }
            XCTAssertEqual(self.count("textDocument/didChange"), 1)
        }
    }

    func testOneDocumentPerItemFallbackAndClose() async throws {
        try await withPanel { model, store in
            let draft = "@work Fix %sase: #plan\n\n@work Second\n" + "```sase\n+demo\n```"
            self.type(draft, in: model)
            try await self.waitFor("two unbound documents") {
                store.recipes.count == 2
                    && store.recipes.values.allSatisfy {
                        $0.document?.project == nil && $0.diagnostics.first?.code == "demo"
                            && $0.overlay != nil
                    }
            }
            XCTAssertEqual(store.recipes[1]?.document?.text, "#plan")
            XCTAssertEqual(store.recipes[2]?.document?.text, "+demo")
            XCTAssertEqual(self.count("backfill"), 0)
            XCTAssertGreaterThan(self.count("textDocument/didOpen"), 2)
            self.type("", in: model)
            try await self.waitFor("close") {
                self.count("textDocument/didClose") == self.count("textDocument/didOpen")
            }
            XCTAssertTrue(store.recipes.isEmpty)
            XCTAssertEqual(self.count("spawn"), 1)
        }
    }

    func testResolvedTargetBackfillsOnceAcrossEdits() async throws {
        try await withPanel { model, store in
            self.type("@work+preview %sase: %m:@xlarge #plan", in: model)
            try await self.waitFor("rebind") {
                store.recipes[1]?.document?.project == "demo" && store.recipes[1]?.overlay != nil
            }
            XCTAssertTrue(
                try String(contentsOf: self.trace, encoding: .utf8).contains("project=work&"))
            self.type("@work+preview %o:agent %sase: #plan", in: model)
            try await self.waitFor("edit") {
                store.recipes[1]?.document?.text == "#plan"
                    && self.count("textDocument/didChange") == 1 && model.analysisSettledForTesting
            }
            XCTAssertEqual(store.recipes[1]?.document?.project, "demo")
            XCTAssertEqual(self.count("backfill"), 1)

            let url = self.fixtures.appendingPathComponent("sase-block/preview-agent.json")
            let data = try Data(contentsOf: url)
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            object["existing_sase_block"] = ["state": "present", "revision": "changed"]
            let changed = try JSONDecoder().decode(
                CaptureCommandSuccess.self, from: JSONSerialization.data(withJSONObject: object))
            let generation = try XCTUnwrap(store.generation)
            store.settled([changed], generation: generation)
            try await self.waitFor("changed revision") {
                self.count("backfill") == 2 && store.recipes[1]?.document?.project == "demo"
            }
        }
    }

    func testProjectSnippetUsesMatchingLspSubstitution() async throws {
        try await withPanel(["--project-snippet"]) { model, store in
            let parse = self.tail("project")
            self.load(parse, on: model)
            try await self.waitFor("bound document") {
                store.recipes[1]?.document?.project == "demo"
            }

            let caret = parse.input.utf16.count
            let payload = try XCTUnwrap(SasePayload.at(caretUTF16: caret, in: parse))
            let entry = SnipstopExportEntry(
                trigger: "project",
                canonical: "project",
                match: .word,
                text: "#{project} #plan",
                stopsUTF16: [],
                exitUTF16: 16,
                directTab: true
            )
            store.requestCompletion()
            try await self.waitFor(
                "matching project substitution", timeout: .seconds(15),
                onTimeout: {
                    let trace = (try? String(contentsOf: self.trace, encoding: .utf8)) ?? ""
                    return "menu=\(self.labels(in: model)), "
                        + "document project=\(store.boundProject(for: payload) ?? "nil"), "
                        + "state=\(store.status), trace=\(trace)"
                }
            ) {
                store.boundProject(
                    for: entry,
                    payload: payload,
                    caretUTF16: caret,
                    draft: parse.input
                ) == "work"
            }
            XCTAssertEqual(self.labels(in: model), ["%m:@xlarge", "project"])
            XCTAssertEqual(
                store.boundProject(
                    for: entry,
                    payload: payload,
                    caretUTF16: caret,
                    draft: parse.input
                ),
                "work"
            )
        }
    }

    func testTypedMacroShowsRowsAndResolvesMissingDocsOnce() async throws {
        try await withPanel { model, store in
            self.enter(self.tail("#p"), on: model, store)
            try await self.waitForMenu(model)
            XCTAssertEqual(self.labels(in: model), ["#plan", "%m:@xlarge"])
            XCTAssertTrue(model.completionVisible)
            try await self.waitFor("resolved docs") {
                model.completion.saseMenu?.documentation == "**Demo**"
            }
            XCTAssertEqual(self.count("textDocument/completion"), 1)
            XCTAssertEqual(self.count("completionItem/resolve"), 1)
        }
    }

    func testABareHashFetchesItsRowsWithoutShowingThem() async throws {
        try await withPanel { model, store in
            self.enter(self.tail("#"), on: model, store)
            try await self.waitFor("prefetch") { self.count("textDocument/completion") == 1 }
            XCTAssertNil(model.completion.saseMenu)
            XCTAssertFalse(model.completionVisible)
            self.enter(self.tail("#p"), on: model, store)
            try await self.waitForMenu(model)
            XCTAssertEqual(self.labels(in: model), ["#plan", "%m:@xlarge"])
        }
    }

    func testLoadingARecipeNeverAsks() async throws {
        try await withPanel { model, store in
            for text in ["plan", "#", "#p", "%"] {
                let parse = self.tail(text)
                self.load(parse, on: model)
                try await self.waitFor("document") {
                    store.recipes[1]?.document?.text == text && store.recipes[1]?.overlay != nil
                }
                XCTAssertFalse(model.saseCompletionVisible, text)
            }
            XCTAssertEqual(self.count("textDocument/completion"), 0)
        }
    }

    func testCtrlSpaceOpensOnEmptyTailAndDropsMultilineRows() async throws {
        try await withPanel { model, store in
            let parse = try self.fixtureParse("parse-empty.json")
            self.load(parse, on: model)
            try await self.waitFor("document") { store.recipes[1]?.document != nil }
            XCTAssertTrue(model.sasePayloadCaret)
            model.openSaseCompletion()
            // The fake's `#plan` wants two typed characters and `fence` a second line.
            try await self.waitForMenu(model, rows: 1)
            XCTAssertEqual(self.labels(in: model), ["%m:@xlarge"])
        }
    }

    func testLatestCompletionWinsWhileTheFirstRequestIsHeld() async throws {
        try await withPanel(["--hold-completion"]) { model, store in
            self.enter(self.tail("#"), on: model, store)
            try await self.waitFor("first request") { self.count("textDocument/completion") == 1 }
            self.enter(self.tail("#p"), on: model, store)
            XCTAssertTrue(store.hasCompletionSession)
            try Data().write(to: self.trace.appendingPathExtension("release"))
            try await self.waitForMenu(model)
            XCTAssertEqual(self.count("textDocument/completion"), 2)
            XCTAssertEqual(self.labels(in: model).first, "#plan")
        }
    }

    func testAcceptAppliesSnippetTabstopsAndRunsTheServerCommand() async throws {
        try await withPanel { model, store in
            self.enter(self.tail("#p"), on: model, store)
            try await self.waitForMenu(model)
            XCTAssertTrue(model.acceptSelectedCompletion())
            XCTAssertTrue(model.plainDraft.hasSuffix("#plan()"))
            XCTAssertTrue(model.isSnippetSessionActive)
            XCTAssertFalse(model.saseCompletionVisible)
            try await self.waitFor("execute") { self.count("workspace/executeCommand") == 1 }
        }
    }

    func testAcceptInsertsAPlainItemAtTheRequestPosition() async throws {
        try await withPanel { model, store in
            let parse = try self.fixtureParse("parse-empty.json")
            self.load(parse, on: model)
            try await self.waitFor("document") { store.recipes[1]?.document != nil }
            model.openSaseCompletion()
            try await self.waitForMenu(model, rows: 1)
            XCTAssertTrue(model.acceptSelectedCompletion())
            XCTAssertTrue(model.plainDraft.hasSuffix("%m:@xlarge"))
            XCTAssertFalse(model.isSnippetSessionActive)
            XCTAssertEqual(self.count("workspace/executeCommand"), 0)
        }
    }

    func testFenceReindentsAMultilineInsertWithTheStructuralPrefix() async throws {
        try await withPanel { model, store in
            let parse = try self.fixtureParse("parse-crlf.json")
            let span = try XCTUnwrap(parse.spans.first { $0.kind == "sase_block_payload" })
            self.load(parse, on: model, cursorUTF8: span.start)
            try await self.waitFor("document") { store.recipes[1]?.document != nil }
            let caret = try XCTUnwrap(
                utf16Range(in: parse.input, start: span.start, end: span.start)?.location)
            store.requestCompletion()
            try await self.waitForMenu(model, rows: 3)
            XCTAssertEqual(self.labels(in: model), ["#plan", "%m:@xlarge", "fence"])
            model.selectedCompletionIndex = 2
            XCTAssertTrue(model.acceptSelectedCompletion())
            XCTAssertTrue(model.plainDraft.contains("one\n\ttwo"))
        }
    }

    func testMenuFillsWhenTheProjectLabelIsRejectedAfterTheRequest() async throws {
        try await withPanel(["--reject-on-completion"]) { model, store in
            let parse = try self.fixtureParse("parse-crlf.json")
            let span = try XCTUnwrap(parse.spans.first { $0.kind == "sase_block_payload" })
            self.load(parse, on: model, cursorUTF8: span.start)
            try await self.waitFor("document") { store.recipes[1]?.document != nil }
            let caret = try XCTUnwrap(
                utf16Range(in: parse.input, start: span.start, end: span.start)?.location)
            store.requestCompletion()
            try await self.waitForMenu(model, rows: 3)
            XCTAssertNil(store.recipes[1]?.document?.project)
            XCTAssertEqual(self.count("textDocument/completion"), 2)
        }
    }

    func testMissingBobCompletionDoesNotDismissSaseAndDoesNotCallCaptureComplete() async throws {
        try await withPanel { model, store in
            let draft = "@work+preview %sase:"
            self.type(draft, in: model)
            try await self.waitFor("parse") { model.latestParse?.input == draft }
            try await self.waitFor("document") { store.recipes[1]?.document != nil }
            model.editorSelection = AttributedTextSelection(
                insertionPoint: model.attributedDraft.endIndex)
            XCTAssertTrue(model.sasePayloadCaret)
            model.openSaseCompletion()
            try await self.waitForMenu(model)
            model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
            try await self.waitFor("settled") { model.analysisSettledForTesting }
            XCTAssertTrue(model.saseCompletionVisible)
            XCTAssertFalse(self.bobRecord().contains("capture-complete"))
        }
    }

    // MARK: - Startup

    func testTheIdleTimerAndTheFirstRecipeShareOneServer() async throws {
        try await withPanel { model, store in
            self.type("@work+preview", in: model)
            try await self.waitFor("parse") { model.latestParse?.input == "@work+preview" }
            XCTAssertNil(store.session, "a plain draft starts nothing by itself")
            store.warmUp(after: .milliseconds(1))
            self.type("@work+preview %o:agent %sase: #plan", in: model)
            store.warmUp(after: .milliseconds(1))
            try await self.waitFor("ready") { store.recipes[1]?.document != nil }
            store.warmUp(after: .milliseconds(1))
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertEqual(self.count("spawn"), 1)
        }
    }

    func testTheIdleTimerWarmsAnEmptyPanelAndReportsNothing() async throws {
        try await withPanel { model, store in
            store.warmUp(after: .milliseconds(1))
            try await self.waitFor("ready") { store.status == "Ready · sase 1.0" }
            XCTAssertEqual(self.count("spawn"), 1)
            XCTAssertEqual(self.count("textDocument/didOpen"), 0)
            XCTAssertFalse(model.saseIsStarting)
        }
    }

    func testDisableAndShutdownCancelTheIdleTimer() async throws {
        try await withPanel { _, store in
            store.warmUp(after: .milliseconds(50))
            store.configure(enabled: false, executableOverride: "")
            store.warmUp(after: .milliseconds(1))
            try await Task.sleep(for: .milliseconds(150))
            XCTAssertNil(store.session)
        }
        try await withPanel { _, store in
            store.warmUp(after: .milliseconds(50))
            await store.shutdown()
            try await Task.sleep(for: .milliseconds(150))
            XCTAssertNil(store.session)
            XCTAssertEqual(self.count("spawn"), 0)
        }
    }

    func testAMissingServerStaysQuietUntilARecipeNeedsIt() async throws {
        let store = SaseLspStore(executableOverride: "/nonexistent/sase")
        store.warmUp(after: .milliseconds(1))
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(store.state, .stopped)
        XCTAssertNil(store.session)
        store.apply(tail("#plan"), generation: 1, caretUTF16: nil)
        try await waitFor("unavailable") {
            if case .unavailable = store.state { return true }
            return false
        }
        await store.shutdown()
    }
}
