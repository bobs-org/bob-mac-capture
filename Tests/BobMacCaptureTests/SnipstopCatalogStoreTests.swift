import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

/// A catalog store in a throwaway home, with a stand-in snipstop that serves recorded exports.
@MainActor
struct SnipstopStoreHarness {
    let home: URL
    let store: SnipstopCatalogStore

    init() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        func file(_ name: String) -> URL { home.appendingPathComponent(name) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("version: 1\n".utf8).write(to: file("snippets.yml"))
        let script = """
            #!/bin/sh
            /usr/bin/env | /usr/bin/sort > "$HOME/env-$1"
            if [ "$1" != export ] || [ -f "$HOME/fail" ]; then exit 1; fi
            case "$2" in
            --profile) /bin/cat "$HOME/capture.json" ;;
            *) /bin/cat "$HOME/sase.json" ;;
            esac
            if [ -f "$HOME/slow" ]; then : > "$HOME/started"; /bin/sleep 0.5; fi
            """
        try Data(script.utf8).write(to: file("snipstop"))
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: file("snipstop").path)
        store = SnipstopCatalogStore(
            executableOverride: file("snipstop").path,
            environment: [
                "PATH": "/usr/bin:/bin", "SNIPSTOP_CONFIG": file("snippets.yml").path,
                "SSH_AUTH_SOCK": "/agent", "GIT_DIR": "/elsewhere",
            ],
            homeDirectory: home)
        self.home = home
        try serve("before-add")
    }

    func close() {
        store.stop()
        try? FileManager.default.removeItem(at: home)
    }

    func file(_ name: String) -> URL { home.appendingPathComponent(name) }

    private func fixture(_ name: String) throws -> Data {
        try Data(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/snippet-authoring/\(name).json"))
    }

    /// Makes both exports answer with the catalog as it was at this moment.
    func serve(_ moment: String) throws {
        for kind in ["capture", "sase"] {
            try fixture("export-\(kind)-\(moment)").write(to: file("\(kind).json"))
        }
    }

    func loadFirstExport() async throws {
        store.refresh(reason: "test")
        try await waitUntil("the first export loads") { store.snapshot.source == .snipstop }
    }

    func waitUntil(_ what: String, _ isTrue: () -> Bool, line: UInt = #line) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !isTrue() {
            guard Date() < deadline else {
                return XCTFail("Timed out waiting until \(what)", line: line)
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    /// Asks whether the snippet of `save-add` is live, and runs `action` while the answer is
    /// pending. Bounded, so a refresh that never answers fails the test and cannot hang it.
    func isLive(during action: () throws -> Void = {}) async throws -> Bool? {
        let reply = try JSONDecoder().decode(SnipstopSaveReply.self, from: fixture("save-add"))
        let expectation = SnipstopLiveExpectation(
            trigger: "cpan", revision: try XCTUnwrap(reply.savedRevision),
            isInCaptureCatalog: true)
        var hasStarted = false
        var answer: Bool?
        Task { @MainActor in
            hasStarted = true
            answer = await store.refreshUntilLive(expectation)
        }
        try await waitUntil("the refresh is asked for") { hasStarted }
        try action()
        try await waitUntil("the refresh answers") { answer != nil }
        return answer
    }
}

@MainActor
final class SnipstopCatalogStoreTests: XCTestCase {
    func testASavedSnippetIsLiveOnceBothCatalogsHoldIt() async throws {
        let harness = try SnipstopStoreHarness()
        defer { harness.close() }
        let store = harness.store
        try await harness.loadFirstExport()
        XCTAssertNil(store.snapshot.wordEntriesByTrigger["cpan"])
        XCTAssertEqual(store.saseScopeSnapshot, .emptySaseScope)

        try harness.serve("after-add")
        let answer = try await harness.isLive()
        XCTAssertEqual(answer, true)
        XCTAssertEqual(store.snapshot.wordEntriesByTrigger["cpan"]?.text, "the capture panel")
        XCTAssertNotNil(store.saseScopeSnapshot.wordEntriesByTrigger["cpan"])
        XCTAssertEqual(store.cardCatalog.support, .supported)
    }

    /// The running export read the old catalog, and the panel is hidden, which normally
    /// puts a queued refresh off.
    func testARefreshAlreadyRunningCannotAnswerForTheSave() async throws {
        let harness = try SnipstopStoreHarness()
        defer { harness.close() }
        harness.store.panelVisibilityDidChange(false)
        try Data().write(to: harness.file("slow"))
        harness.store.refresh(reason: "test")
        try await harness.waitUntil("the old catalog is read") {
            FileManager.default.fileExists(atPath: harness.file("started").path)
        }
        try FileManager.default.removeItem(at: harness.file("slow"))
        try harness.serve("after-add")
        let answer = try await harness.isLive()
        XCTAssertEqual(answer, true)
    }

    func testAFailedRefreshKeepsTheLastGoodCatalog() async throws {
        let harness = try SnipstopStoreHarness()
        defer { harness.close() }
        try await harness.loadFirstExport()
        let lastGood = harness.store.snapshot
        try Data().write(to: harness.file("fail"))
        let answer = try await harness.isLive()
        XCTAssertEqual(answer, false)
        XCTAssertEqual(harness.store.snapshot, lastGood)
    }

    func testAnotherRevisionIsNotProof() async throws {
        let harness = try SnipstopStoreHarness()
        defer { harness.close() }
        let answer = try await harness.isLive()
        XCTAssertEqual(answer, false)
        XCTAssertEqual(harness.store.snapshot.source, .snipstop)
    }

    func testStoppingAnswersWhoeverIsWaiting() async throws {
        let harness = try SnipstopStoreHarness()
        defer { harness.close() }
        try Data().write(to: harness.file("slow"))
        let answer = try await harness.isLive { harness.store.stop() }
        XCTAssertEqual(answer, false)
    }

    func testSavesAndExportsRunInTheSameEnvironment() async throws {
        let harness = try SnipstopStoreHarness()
        defer { harness.close() }
        try await harness.loadFirstExport()
        let client = try harness.store.makeAuthoringClient()
        _ = try? await client.publish(SnipstopPublishRequest(isDryRun: true))
        let export = try String(contentsOf: harness.file("env-export"), encoding: .utf8)
        let publish = try String(contentsOf: harness.file("env-publish"), encoding: .utf8)
        XCTAssertEqual(export, publish)
        let lines = Set(export.split(separator: "\n").map(String.init))
        XCTAssertTrue(lines.contains("SSH_AUTH_SOCK=/agent"))
        XCTAssertTrue(lines.contains("SNIPSTOP_CONFIG=\(harness.file("snippets.yml").path)"))
        XCTAssertTrue(lines.contains("HOME=\(harness.home.path)"))
        XCTAssertTrue(export.contains("/opt/homebrew/bin"))
        XCTAssertFalse(export.contains("GIT_DIR"))
    }
}
