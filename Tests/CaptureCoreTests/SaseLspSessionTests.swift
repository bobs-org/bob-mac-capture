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
            await session.shutdown()
        }
    }
}
