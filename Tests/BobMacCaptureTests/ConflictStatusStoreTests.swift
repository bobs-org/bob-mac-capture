import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// The conflict lane against fake-bob: when it asks, what it keeps lit, and what
/// the capture panel does with it.
@MainActor
final class ConflictStatusStoreTests: XCTestCase {
    /// The answer file that fake-bob prints and the record of what it was asked.
    private struct Sandbox {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
        var answer: URL { directory.appendingPathComponent("answer.json") }
        var record: URL { directory.appendingPathComponent("record") }

        func answer(with fixture: String) throws {
            let source = fixtures.appendingPathComponent("conflicts/\(fixture).json")
            try Data(contentsOf: source).write(to: answer, options: .atomic)
        }
    }

    private let sandbox = Sandbox()

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(
            at: sandbox.directory, withIntermediateDirectories: true)
        try sandbox.answer(with: "zero")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: sandbox.directory)
    }

    private func client(_ environment: [String: String] = [:]) -> BobProcessClient {
        let base = [
            "HOME": "/tmp", "PATH": "/usr/bin:/bin", "FAKE_BOB_RECORD_PATH": sandbox.record.path,
            "FAKE_BOB_CONFLICTS_FIXTURE": sandbox.answer.path,
        ]
        return BobProcessClient(
            executablePath: sandbox.fixtures.appendingPathComponent("fake-bob").path,
            environment: base.merging(environment) { _, new in new })
    }

    private func makeStore(
        _ client: BobProcessClient?, poll: TimeInterval = 600, retry: TimeInterval = 600,
        center: NotificationCenter = NotificationCenter()
    ) -> ConflictStatusStore {
        ConflictStatusStore(
            processClient: client, vaultRootPath: "/vault", pollInterval: poll,
            retryInterval: retry, workspaceCenter: center)
    }

    /// Every bob command that ran, without the `argv=` lead.
    private func commands() -> [String] {
        let text = (try? String(contentsOf: sandbox.record, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").filter { $0.hasPrefix("argv=") }
            .map { String($0.dropFirst(5)) }
    }

    private func waitUntil(
        _ what: String, timeout: TimeInterval = 5, file: StaticString = #filePath,
        line: UInt = #line, _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Timed out: \(what)", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    func testAConflictLightsAndGoesOutWithTheJournal() async throws {
        let store = makeStore(client())
        XCTAssertNil(store.alarm)
        store.refresh(reason: .launch)
        await waitUntil("first check") { store.diagnostic.hasSuffix("none open") }
        XCTAssertNil(store.alarm)

        try sandbox.answer(with: "task")
        store.vaultDidChange(
            VaultChangeBatch(paths: ["/vault/_conflicts/journal/mac.jsonl"], flags: []))
        await waitUntil("the conflict") { store.alarm != nil }
        XCTAssertEqual(store.alarm?.headline, "Lost in sync: Oil the hinges · shed")

        // Fixing the note by hand is an answer too.
        try sandbox.answer(with: "zero")
        store.vaultDidChange(VaultChangeBatch(paths: ["/vault/shed.md"], flags: []))
        await waitUntil("the answer") { store.alarm == nil }
        XCTAssertEqual(commands(), Array(repeating: "conflicts -f json", count: 3))
    }

    func testOtherVaultChangesAskNothing() async throws {
        let store = makeStore(client())
        store.refresh(reason: .launch)
        await waitUntil("first check") { store.diagnostic.hasSuffix("none open") }
        store.vaultDidChange(VaultChangeBatch(paths: ["/vault/shed.md"], flags: []))
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(commands().count, 1)
    }

    func testStartPollsAndAsksAfterAWake() async throws {
        let center = NotificationCenter()
        let polling = makeStore(client(), poll: 0.1)
        polling.start()
        await waitUntil("three polls") { commands().count >= 3 }
        polling.stop()

        let waking = makeStore(client(), center: center)
        waking.start()
        await waitUntil("first check") { waking.diagnostic.hasSuffix("none open") }
        let before = commands().count
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        await waitUntil("the wake check") { commands().count > before }
        waking.stop()
    }

    func testAFailedCheckRetriesAndNeverHidesAnOpenConflict() async throws {
        try sandbox.answer(with: "task")
        let store = makeStore(client(), retry: 0.05)
        store.refresh(reason: .launch)
        await waitUntil("the conflict") { store.alarm != nil }

        store.processClient = client(["FAKE_BOB_CONFLICTS_FAIL": "1"])
        store.refresh(reason: .poll)
        await waitUntil("the second failure") { store.alarm?.isStale == true }
        XCTAssertEqual(store.alarm?.badgeText, "1")
        XCTAssertTrue(store.diagnostic.contains("Fake conflicts failed."))
        await waitUntil("the last quick retry") { commands().count == 4 }
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(commands().count, 4, "one good check, then three failures")

        store.processClient = nil
        store.refresh(reason: .recheck)
        XCTAssertEqual(store.alarm?.isStale, true, "a missing bob answers nothing")
    }

    func testAMissingOrOlderBobStaysQuiet() async throws {
        let missing = makeStore(nil)
        missing.refresh(reason: .launch)
        XCTAssertNil(missing.alarm)

        let store = makeStore(client(["FAKE_BOB_CONFLICTS_UNSUPPORTED": "1"]))
        store.refresh(reason: .launch)
        await waitUntil("the hint") { store.diagnostic == "Upgrade bob to see sync conflicts" }
        XCTAssertNil(store.alarm)
        store.refresh(reason: .poll)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(commands().count, 1, "it is not asked again every minute")
        store.refresh(reason: .show)
        await waitUntil("another chance") { commands().count == 2 }
    }

    func testAnotherVaultStartsFromNothing() async throws {
        try sandbox.answer(with: "task")
        let store = makeStore(client())
        store.refresh(reason: .launch)
        await waitUntil("the conflict") { store.alarm != nil }
        store.vaultRootPath = "/vault"
        XCTAssertNotNil(store.alarm)
        store.vaultRootPath = "/other"
        XCTAssertNil(store.alarm)
    }

    // MARK: - Capture panel

    private func makeModel(_ store: ConflictStatusStore) -> CapturePanelModel {
        let model = CapturePanelModel(processClient: client(), debounceNanoseconds: 0)
        model.conflictStatusStore = store
        return model
    }

    func testShowingThePanelAsksOnceAndTypingNever() async throws {
        let store = makeStore(client())
        let model = makeModel(store)
        XCTAssertEqual(commands(), [], "attaching the store asks nothing")
        model.prepareForPresentation()
        await waitUntil("the check on show") { store.diagnostic.hasSuffix("none open") }
        for draft in ["W", "Wa", "Wat", "Wate", "Water"] {
            model.plainDraft = draft
            model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        }
        await waitUntil("the preview") { commands().contains { $0.contains("Water") } }
        XCTAssertEqual(commands().filter { $0.hasPrefix("conflicts") }.count, 1)
        XCTAssertFalse(commands().contains { $0.hasPrefix("walks") })
        model.prepareForDismissal()
    }

    func testReviewOpensObsidianAndKeepsTheDraft() async throws {
        try sandbox.answer(with: "task")
        let store = makeStore(client())
        let model = makeModel(store)
        model.prepareForPresentation()
        await waitUntil("the conflict") { store.alarm != nil }
        model.plainDraft = "keep this draft"
        var opened: [URL] = []
        var dismissed = 0
        var succeeds = false
        model.taskGotoOpener = { url, completion in
            opened.append(url)
            completion(succeeds)
        }
        model.panelDismisser = { dismissed += 1 }

        model.reviewConflicts()
        XCTAssertEqual(model.statusText, "Couldn't open Obsidian — run bob conflicts")
        XCTAssertEqual(dismissed, 0)

        succeeds = true
        model.reviewConflicts()
        XCTAssertEqual(
            opened.map(\.absoluteString), ["obsidian://bob-conflicts", "obsidian://bob-conflicts"])
        XCTAssertEqual(dismissed, 1)
        XCTAssertEqual(model.plainDraft, "keep this draft")
        XCTAssertFalse(model.panelVisible)
    }

    func testReviewWithNothingOpenSaysWhatWasChecked() async throws {
        let store = makeStore(client())
        let model = makeModel(store)
        model.taskGotoOpener = { _, _ in XCTFail("nothing to open") }
        model.prepareForPresentation()
        await waitUntil("the check on show") { store.diagnostic.hasSuffix("none open") }
        model.reviewConflicts()
        XCTAssertEqual(model.statusText, store.diagnostic)
        XCTAssertTrue(model.panelVisible)
        model.isSubmitting = true
        model.reviewConflicts()
        XCTAssertEqual(model.statusText, "Wait for the capture to finish")
    }

    func testTheRunbookOpensOnlyWhileSyncIsStopped() async throws {
        let store = makeStore(client())
        let model = makeModel(store)
        var opened: [URL] = []
        model.noteOpener = { url, completion in
            opened.append(url)
            completion(nil)
        }
        model.prepareForPresentation()
        await waitUntil("the check on show") { store.diagnostic.hasSuffix("none open") }
        model.openConflictRunbook()
        XCTAssertEqual(opened, [])

        try sandbox.answer(with: "halted")
        store.refresh(reason: .recheck)
        await waitUntil("the halt") { store.alarm?.kind == .stopped }
        model.openConflictRunbook()
        XCTAssertEqual(
            opened.map(\.absoluteString),
            ["https://bobs-org.github.io/vault-git-sync/#halted-sync"])
        XCTAssertFalse(model.panelVisible)
    }
}
