import Foundation
import XCTest

@testable import CaptureCore

private final class FakePeer: @unchecked Sendable {
    private let trace = FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString)
    private let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Fixtures/fake-sase-lsp")
    private let lock = NSLock()
    private var recorded: [SaseLspEvent] = []

    deinit { try? FileManager.default.removeItem(at: trace) }

    func session(_ options: [String] = [], delays: [TimeInterval] = [0.05, 0.1]) -> SaseLspSession {
        SaseLspSession(
            configuredOverride: "/usr/bin/python3",
            arguments: ["-I", script.path, "--trace", trace.path] + options,
            restartDelays: delays
        ) { [weak self] event in
            self?.lock.withLock { self?.recorded.append(event) }
        }
    }

    func connection(_ options: [String] = []) throws -> SaseLspConnection {
        try SaseLspConnection(
            executable: "/usr/bin/python3",
            arguments: ["-I", script.path, "--trace", trace.path]
                + options)
    }

    var events: [SaseLspEvent] { lock.withLock { recorded } }

    var messages: [SaseLspObject] {
        guard let data = try? Data(contentsOf: trace) else { return [] }
        return data.split(separator: 10).compactMap {
            try? JSONSerialization.jsonObject(with: Data($0)) as? SaseLspObject
        }
    }

    var methods: [String] { messages.compactMap { $0["method"] as? String } }
}

private func eventually(_ condition: () async throws -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(4)
    while try await !condition() {
        guard ContinuousClock.now < deadline else { throw SaseLspError.timedOut("event") }
        try await Task.sleep(for: .milliseconds(10))
    }
}

/// Every RPC has its own deadline. Also bound each test, including restart and event waits.
private func bounded(
    seconds: Int = 8, _ body: @escaping @Sendable () async throws -> Void
) async throws {
    try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask(operation: body)
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw SaseLspError.timedOut("test")
        }
        defer { group.cancelAll() }
        try await group.next()
    }
}

final class SaseLspSessionTests: XCTestCase {
    func testLazySharedInitializeCapabilitiesAndTypedRequests() async throws {
        try await bounded {
            let fake = FakePeer()
            let session = fake.session()
            let initial = await session.processIdentifier
            XCTAssertNil(initial)
            XCTAssertTrue(fake.messages.isEmpty)
            async let first = session.start()
            async let second = session.start()
            let (caps, other) = try await (first, second)
            XCTAssertEqual(caps, other)
            XCTAssertEqual(caps.triggerCharacters, ["#", "%"])
            XCTAssertEqual(caps.projectTagPalette.count, 18)
            XCTAssertEqual(caps.serverVersion, "1.0")
            XCTAssertEqual(fake.methods.filter { $0 == "spawn" }.count, 1)
            let cwd = try XCTUnwrap(fake.messages.first?["cwd"] as? String)
            XCTAssertTrue(cwd.contains("BobMacCapture-lsp-"))
            let doc = try await session.sync(item: 1, text: "✨ #plan", project: "demo")
            let tokens = try await session.semanticTokens(for: doc)
            XCTAssertEqual(tokens.map(\.type), ["macro", "saseProjectTag", "macro"])
            XCTAssertEqual(tokens.map(\.range.start.line), [0, 0, 2])
            XCTAssertEqual(tokens.map(\.range.start.character), [1, 4, 0])
            XCTAssertEqual(tokens.first?.range.end.character, 3)
            XCTAssertEqual(tokens[1].modifiers, ["disabled", "accent17"])
            XCTAssertEqual(tokens[1].accentIndex, 17)
            let position = SaseLspPosition(line: 0, character: 2)
            let rows = try await session.completion(for: doc, at: position)
            let row = try XCTUnwrap(rows.first)
            XCTAssertEqual(row.label, "#plan")
            XCTAssertEqual(row.kind, 3)
            XCTAssertEqual(row.detail, "Demo")
            XCTAssertEqual(row.filterText, "plan")
            XCTAssertEqual(row.sortText, "01")
            XCTAssertEqual(row.insertTextFormat, 2)
            XCTAssertEqual(row.textEdit?.newText, "#plan($1)$0")
            XCTAssertEqual(row.textEdit?.range.end, position)
            let resolved = try await session.resolve(row)
            XCTAssertEqual(resolved.documentation, "**Demo**")
            try await session.execute(XCTUnwrap(resolved.command))
            let hover = try await session.hover(for: doc, at: position)
            XCTAssertEqual(hover?.range?.end, position)
            XCTAssertEqual(hover?.contents, "Demo\n\n✨")
            try await eventually {
                fake.events.contains { event in
                    if case .showMessage(3, "Ready ✨") = event { return true }
                    return false
                }
            }
            let replies = fake.messages.filter { $0["method"] == nil }
            XCTAssertEqual(replies.count, 3)
            XCTAssertTrue(replies.first { $0["id"] as? String == "refresh" }?["result"] is NSNull)
            XCTAssertTrue(replies.first { $0["id"] as? Int == 177 }?["result"] is NSNull)
            let error = replies.first { $0["id"] as? String == "other" }?["error"] as? SaseLspObject
            XCTAssertEqual(error?["code"] as? Int, -32_601)
            await session.shutdown()
            try await eventually { !FileManager.default.fileExists(atPath: cwd) }
            XCTAssertEqual(
                Array(fake.methods.suffix(3)), ["textDocument/didClose", "shutdown", "exit"])
        }
    }

    func testFullTextSyncUnboundCacheAndProjectBackfill() async throws {
        try await bounded {
            let fake = FakePeer()
            let session = fake.session()
            try await session.start()
            let probe = try await session.sync(item: 1, text: "#", project: "work")
            try await eventually {
                fake.events.contains { event in
                    guard case .diagnostics(let doc, let diagnostics) = event else { return false }
                    return doc.project == nil && diagnostics.first?.code == "demo"
                        && diagnostics.first?.severity == 2
                }
            }
            let fallback = try await session.sync(item: 1, text: "#", project: "work")
            XCTAssertNil(fallback.project)
            XCTAssertGreaterThan(fallback.version, probe.version)
            let changed = try await session.sync(item: 1, text: "#pl", project: "work")
            XCTAssertGreaterThan(changed.version, fallback.version)
            let second = try await session.sync(item: 2, text: "#", project: "work")
            XCTAssertNil(second.project)
            let bound = try await session.sync(item: 1, text: "#pl", project: "demo")
            XCTAssertEqual(bound.project, "demo")
            _ = try await session.semanticTokens(for: bound)
            XCTAssertEqual(
                fake.methods.filter { $0.hasPrefix("textDocument/did") },
                [
                    "textDocument/didOpen", "textDocument/didClose", "textDocument/didOpen",
                    "textDocument/didChange", "textDocument/didOpen", "textDocument/didClose",
                    "textDocument/didOpen",
                ])
            let change = fake.messages.first { $0["method"] as? String == "textDocument/didChange" }
            let params = change?["params"] as? SaseLspObject
            XCTAssertEqual(params?["contentChanges"] as? [[String: String]], [["text": "#pl"]])
            await session.close(item: 2)
            await session.shutdown()
        }
    }

    func testALateSyncNeverReplacesANewerDocument() async throws {
        try await bounded {
            let fake = FakePeer()
            let session = fake.session()
            _ = try await session.start()
            let first = try await session.sync(item: 1, text: "%", project: "demo")
            let second = try await session.sync("%m", project: "demo", replacing: first)
            XCTAssertEqual(second.text, "%m")
            XCTAssertEqual(second.uri, first.uri)
            XCTAssertGreaterThan(second.version, first.version)
            do {
                _ = try await session.sync("%x", project: "demo", replacing: first)
                XCTFail("replaced a newer document")
            } catch SaseLspError.staleDocument {}
            let cancelled = Task {
                try? await Task.sleep(for: .seconds(5))
                return try await session.sync("%x", project: "demo", replacing: second)
            }
            cancelled.cancel()
            do {
                _ = try await cancelled.value
                XCTFail("ran after its cancellation")
            } catch is CancellationError {}
            _ = try await session.completion(for: second, at: .init(line: 0, character: 2))
            await session.shutdown()
        }
    }

    func testRPCDeadlinesCancellationLateRepliesAndServerError() async throws {
        try await bounded {
            let fake = FakePeer()
            let peer = try fake.connection()
            _ = try await peer.request("demo/log", timeout: 2)
            try await eventually { peer.stderrTail.suffix(3) == Data("end".utf8) }
            XCTAssertEqual(peer.stderrTail.count, 16_384)
            let holding = Task { try await peer.request("demo/hold", timeout: 2) }
            try await eventually { fake.methods.contains("demo/hold") }
            let echo = try await peer.request("demo/echo", ["text": "✨"], timeout: 1)
            XCTAssertEqual((echo as? SaseLspObject)?["text"] as? String, "✨")
            holding.cancel()
            do {
                _ = try await holding.value
                XCTFail("Expected cancellation")
            } catch is CancellationError {}
            do {
                _ = try await peer.request("demo/hold", timeout: 0.05)
                XCTFail("Expected a timeout")
            } catch SaseLspError.timedOut("demo/hold") {}
            do {
                _ = try await peer.request("demo/error", timeout: 1)
                XCTFail("Expected the server error")
            } catch SaseLspError.server(-32_602, "invalid") {}
            let held = fake.messages.filter { $0["method"] as? String == "demo/hold" }
            let cancelled = fake.messages.filter { $0["method"] as? String == "$/cancelRequest" }
            XCTAssertEqual(held.count, 2)
            XCTAssertEqual(
                held.compactMap { $0["id"] as? Int },
                cancelled.compactMap { ($0["params"] as? SaseLspObject)?["id"] as? Int })
            await peer.shutdown()
        }
    }

    func testDropsAResponseSupersededByANewVersion() async throws {
        try await bounded {
            let fake = FakePeer()
            let session = fake.session(["--delay", "0.2"])
            try await session.start()
            let old = try await session.sync(item: 0, text: "#")
            let tokens = Task { try await session.semanticTokens(for: old) }
            try await eventually { fake.methods.contains("textDocument/semanticTokens/full") }
            try await session.sync(item: 0, text: "#p")
            do {
                _ = try await tokens.value
                XCTFail("Expected a stale response")
            } catch SaseLspError.staleDocument {}
            await session.shutdown()
        }
    }

    func testCrashReplaysDocumentsAndRetriesRejectedProjectOnNewServer() async throws {
        try await bounded {
            let fake = FakePeer()
            let session = fake.session(["--crash-tokens-once"])
            try await session.start()
            try await session.sync(item: 0, text: "#plan", project: "work")
            try await eventually { await session.document(item: 0)?.project == nil }
            let previous = await session.document(item: 0)
            do {
                _ = try await session.semanticTokens(for: XCTUnwrap(previous))
                XCTFail("Expected the first peer to crash")
            } catch SaseLspError.disconnected {}
            try await eventually {
                fake.methods.filter { $0 == "textDocument/didOpen" }.count == 4
            }
            let reopened = await session.document(item: 0)
            let current = try XCTUnwrap(reopened)
            XCTAssertEqual(current.text, "#plan")
            XCTAssertNil(current.project)
            XCTAssertNotEqual(previous?.version, current.version)
            _ = try await session.semanticTokens(for: current)
            XCTAssertEqual(fake.methods.filter { $0 == "spawn" }.count, 2)
            await session.shutdown()
        }
    }

    func testCrashBudgetAndExplicitReset() async throws {
        try await bounded {
            let fake = FakePeer()
            let session = fake.session(["--crash-initialize", "3"])
            do {
                try await session.start()
                XCTFail("Expected a startup crash")
            } catch SaseLspError.disconnected {}
            try await eventually {
                if case .unavailable = await session.state { return true }
                return false
            }
            do {
                try await session.start()
                XCTFail("Expected the restart limit")
            } catch SaseLspError.restartLimit {}
            let delays = fake.events.compactMap { event -> TimeInterval? in
                if case .state(.backingOff(_, let delay)) = event { return delay }
                return nil
            }
            XCTAssertEqual(delays, [0.05, 0.1])
            XCTAssertEqual(fake.methods.filter { $0 == "spawn" }.count, 3)
            try await session.reset()
            XCTAssertEqual(fake.methods.filter { $0 == "spawn" }.count, 4)
            await session.shutdown()
        }
    }

    func testStdoutEOFAndShutdownOfHungServerAreBounded() async throws {
        try await bounded {
            for hung in [false, true] {
                let fake = FakePeer()
                let peer = try fake.connection(hung ? ["--hang-exit"] : [])
                if hung {
                    await peer.shutdown()
                } else {
                    do {
                        _ = try await peer.request("demo/eof", timeout: 2)
                        XCTFail("Expected EOF to disconnect")
                    } catch SaseLspError.disconnected {}
                }
                let cwd = try XCTUnwrap(fake.messages.first?["cwd"] as? String)
                try await eventually { !FileManager.default.fileExists(atPath: cwd) }
            }
        }
    }

    func testCompletionSaysWhyItAsked() async throws {
        try await bounded {
            let fake = FakePeer()
            let session = fake.session(["--catalog"])
            let triggers = try await session.start().triggerCharacters
            XCTAssertEqual(triggers.count, 14)
            let doc = try await session.sync(item: 1, text: "note:")
            let caret = SaseLspPosition(line: 0, character: 5)
            let automatic = try await session.completion(
                for: doc, at: caret, reason: .automatic(":"))
            XCTAssertTrue(automatic.isEmpty)
            let explicit = try await session.completion(for: doc, at: caret, reason: .explicit)
            XCTAssertEqual(explicit.map(\.label), ["~/demo/notes.md"])
            _ = try await session.completion(for: doc, at: caret)
            let contexts = fake.messages
                .filter { $0["method"] as? String == "textDocument/completion" }
                .map { ($0["params"] as? SaseLspObject)?["context"] as? NSDictionary }
            XCTAssertEqual(
                contexts, [["triggerKind": 2, "triggerCharacter": ":"], ["triggerKind": 1], nil])
            await session.shutdown()
        }
    }

    func testNewerTypingFreesASlowCompletionAtOnce() async throws {
        try await bounded {
            let fake = FakePeer()
            let session = fake.session(["--catalog", "--slow-completions", "2"])
            try await session.start()
            func completions() -> Int {
                fake.methods.filter { $0 == "textDocument/completion" }.count
            }
            func request(_ doc: SaseLspDocument, _ column: Int) -> Task<[String], Error> {
                Task {
                    try await session.completion(
                        for: doc, at: .init(line: 0, character: column), reason: .automatic("#")
                    ).map(\.label)
                }
            }
            func expectSuperseded(_ task: Task<[String], Error>) async throws {
                do {
                    _ = try await task.value
                    XCTFail("Expected a superseded request")
                } catch SaseLspError.superseded {}
            }

            // The server holds both slow replies for three seconds.
            let start = ContinuousClock.now
            let first = try await session.sync(item: 1, text: "#pa")
            let slow = request(first, 3)
            try await eventually { completions() == 1 }
            let caretOnly = request(first, 2)
            try await expectSuperseded(slow)
            try await eventually { completions() == 2 }
            let second = try await session.sync(item: 1, text: "#pai")
            try await expectSuperseded(caretOnly)
            let labels = try await request(second, 4).value
            XCTAssertEqual(labels, ["#paint"])
            XCTAssertLessThan(start.duration(to: .now), .seconds(2.5))
            XCTAssertEqual(fake.methods.filter { $0 == "$/cancelRequest" }.count, 2)

            // A call for the old version neither runs nor disturbs the lane.
            do {
                _ = try await request(first, 3).value
                XCTFail("Expected a stale document")
            } catch SaseLspError.staleDocument {}
            XCTAssertEqual(completions(), 3)
            await session.shutdown()
        }
    }

    func testCompletionCancellationStaysWithItsCaller() async throws {
        try await bounded {
            let fake = FakePeer()
            let session = fake.session(["--catalog", "--slow-completions", "1"])
            try await session.start()
            let one = try await session.sync(item: 1, text: "#p")
            let two = try await session.sync(item: 2, text: "%m:o")
            let slow = Task {
                try await session.completion(for: one, at: .init(line: 0, character: 2))
            }
            try await eventually { fake.methods.contains("textDocument/completion") }
            // Another recipe has its own lane.
            let models = try await session.completion(for: two, at: .init(line: 0, character: 4))
            XCTAssertEqual(models.map(\.label), ["opal", "onyx"])
            XCTAssertEqual(models.first?.labelDescription, "model")
            slow.cancel()
            do {
                _ = try await slow.value
                XCTFail("Expected cancellation")
            } catch is CancellationError {}
            await session.shutdown()
        }
    }

    func testCatalogRowsRunThroughTheClientDecisions() async throws {
        try await bounded {
            let fake = FakePeer()
            let session = fake.session(["--catalog"])
            let recipe = SaseRecipeProbe(session: session)
            try await recipe.start()
            try await recipe.assertAcceptanceMatrix(fixedServer: true, knowsDemo: true)

            let project = try await recipe.type("🙂 Paint +d")
            let edit = try XCTUnwrap(project.edit(0))
            XCTAssertTrue(edit.resultingDraft.hasSuffix("%sase: +demo 🙂 Paint "))
            await session.shutdown()
        }
    }

    func testRealSaseWhenEnabled() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["CAPTURE_TEST_SASE_LSP"] == "1" else {
            throw XCTSkip("Set CAPTURE_TEST_SASE_LSP=1 to exercise a real sase lsp.")
        }
        guard let path = try? SaseExecutableResolver().resolve(configuredOverride: env["SASE_BIN"])
        else { throw XCTSkip("No executable sase found. Set SASE_BIN to its absolute path.") }
        try await bounded(seconds: 30) {
            let session = SaseLspSession(configuredOverride: path)
            let capabilities = try await session.start()
            XCTAssertTrue(capabilities.triggerCharacters.contains("#"))
            XCTAssertEqual(capabilities.projectTagPalette.count, 18)
            let doc = try await session.sync(item: 1, text: "#plan #")
            let tokens = try await session.semanticTokens(for: doc)
            XCTAssertFalse(tokens.isEmpty)
            let rows = try await session.completion(for: doc, at: .init(line: 0, character: 7))
            XCTAssertFalse(rows.isEmpty)
            let recipe = SaseRecipeProbe(session: session)
            try await recipe.start()
            // Set CAPTURE_TEST_SASE_FIXED=1 for a server that completes after a
            // directive value and stays quiet in recipe prose, and
            // CAPTURE_TEST_SASE_DEMO=1 when it registers a `demo` project.
            try await recipe.assertAcceptanceMatrix(
                fixedServer: env["CAPTURE_TEST_SASE_FIXED"] == "1",
                knowsDemo: env["CAPTURE_TEST_SASE_DEMO"] == "1")
            await session.shutdown()
        }
    }
}

/// Types synthetic recipes the way the panel will: one decision per input, then
/// the request it asks for and the rows it may show.
private actor SaseRecipeProbe {
    struct Result: Sendable {
        let decision: SaseCompletionRules.Decision
        let input: SaseMarkedInput
        let reply: SaseCompletionReply?
        /// Rows the client may present. Empty while a bare `#` waits.
        let rows: [SaseCompletionRow]

        var labels: [String] { rows.map(\.item.label) }
        func edit(_ index: Int) -> SaseCompletionEdit? { input.edit(rows[index].item) }
    }

    private let session: SaseLspSession
    private var triggers: [String] = []
    private var revision: UInt64 = 0

    init(session: SaseLspSession) { self.session = session }

    func start() async throws { triggers = try await session.start().triggerCharacters }

    func type(_ text: String, cause: SaseCompletionRules.Cause = .typed) async throws -> Result {
        let input = try SaseMarkedInput(text + "|")
        let decision = SaseCompletionRules.decide(
            before: text, cause: cause, active: false, triggers: triggers)
        guard let reason = decision.request else {
            return Result(decision: decision, input: input, reply: nil, rows: [])
        }
        let document = try await session.sync(item: 1, text: text)
        let items = try await session.completion(
            for: document, at: input.position.lsp, reason: reason)
        revision += 1
        let reply = SaseCompletionReply(
            snapshot: .init(
                input: .init(session: 1, revision: revision, item: 1, position: input.position),
                server: 1, document: document),
            payload: input.payload, items: items)
        return Result(
            decision: decision, input: input, reply: reply,
            rows: decision.shows ? input.rows(from: reply) : [])
    }

    func assertAcceptanceMatrix(fixedServer: Bool, knowsDemo: Bool = false) async throws {
        let directives = try await type("%")
        XCTAssertFalse(directives.rows.isEmpty)
        XCTAssertTrue(directives.labels.allSatisfy { $0.hasPrefix("%") })

        for argument in ["%m:", "%effort:"] {
            let values = try await type(argument)
            let first = try XCTUnwrap(values.labels.first { $0.first?.isLetter == true }, argument)
            let narrowed = try await type(argument + first.prefix(1))
            XCTAssertEqual(narrowed.rows.count, narrowed.reply?.items.count, "fresh rows stay")
            XCTAssertTrue(narrowed.labels.contains(first), argument)
            let held = narrowed.input.rows(from: try XCTUnwrap(values.reply))
            XCTAssertTrue(held.contains { $0.item.label == first }, "held rows stay")
            let row = try XCTUnwrap(narrowed.labels.firstIndex(of: first))
            let edit = try XCTUnwrap(narrowed.edit(row))
            XCTAssertTrue(edit.resultingDraft.hasSuffix(argument + first), argument)
        }

        let bare = try await type("#")
        XCTAssertEqual(bare.decision, .init(request: .automatic("#"), shows: false))
        XCTAssertTrue(bare.rows.isEmpty)
        let macro = bare.reply?.items.first { $0.label.dropFirst().first?.isLetter == true }
        guard let macro else { throw XCTSkip("This host has no macros to compare.") }
        let prefix = String(macro.label.prefix(2))
        let baseline = try await type(prefix)
        XCTAssertFalse(baseline.rows.isEmpty)
        XCTAssertFalse(baseline.input.rows(from: try XCTUnwrap(bare.reply)).isEmpty)
        XCTAssertNotNil(SaseCompletion.selectedIndex(in: baseline.rows))
        let space = try await type(prefix + " ")
        XCTAssertEqual(space.decision, .quiet, "whitespace closes the menu")

        let empty = try await type("", cause: .explicit)
        XCTAssertEqual(empty.decision, .init(request: .explicit, shows: true))

        guard fixedServer else { return }
        // An unknown leading project has no macros, so `+demo` needs a server that
        // registers it.
        for lead in ["%m:@xlarge "] + (knowsDemo ? ["+demo %m:@xlarge "] : []) {
            let after = try await type(lead + prefix)
            XCTAssertEqual(after.labels, baseline.labels, lead)
            let silent = try await type(lead + "#")
            XCTAssertTrue(silent.rows.isEmpty, lead)
        }
        for prose in ["note:", "a,", "fix (a", "50%"] {
            let quiet = try await type(prose)
            XCTAssertNotNil(quiet.decision.request, "\(prose): the server decides")
            XCTAssertTrue(quiet.rows.isEmpty, "\(prose): \(quiet.rows.count) rows")
        }
    }
}
