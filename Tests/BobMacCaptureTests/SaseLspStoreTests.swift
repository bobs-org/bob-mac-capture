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
            environment: ["HOME": directory.path, "PATH": "/usr/bin:/bin"])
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

    private func waitFor(_ label: String, _ check: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !check() {
            guard ContinuousClock.now < deadline else { throw SaseLspError.timedOut(label) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func type(_ draft: String, in model: CapturePanelModel) {
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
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
            store.apply(self.tail("#plan", grammar: 51), generation: 3)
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
            let dotted = NSUnderlineStyle([.single, .patternDot])
            let marked = text.runs.filter { $0.underlineStyle == dotted }
            XCTAssertEqual(marked.map { String(text[$0.range].characters) }, ["#p"])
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

    func testLatestGenerationWinsEvenWhenTheDocumentVersionDidNotChange() async throws {
        try await withPanel(["--hold-first"]) { _, store in
            let parse = self.tail("#plan")
            let method = "textDocument/semanticTokens/full"
            store.apply(parse, generation: 1)
            try await self.waitFor("first request") { self.count(method) == 1 }
            let original = try XCTUnwrap(store.recipes[1]?.document)
            for generation in 2...6 {
                store.invalidateAnalysis()
                store.apply(parse, generation: UInt64(generation))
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
}
