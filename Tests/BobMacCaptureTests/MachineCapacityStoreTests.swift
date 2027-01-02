import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// The capacity lane against fake-bob: when it asks, when it stays quiet, and when
/// a number stops counting.
@MainActor
final class MachineCapacityStoreTests: XCTestCase {
    private static let cached = "agents capacity -f json"
    private static let fresh = "agents capacity -r -f json"

    nonisolated private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
    nonisolated private var record: URL { directory.appendingPathComponent("record") }
    nonisolated private var answer: URL { directory.appendingPathComponent("answer.json") }
    private let workspace = NotificationCenter()

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try write(staleIn: 180)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// One machine with room, read just now, and maybe one that has no name.
    nonisolated private func write(
        staleIn seconds: TimeInterval, room: Int = 1, addsNameless: Bool = false
    ) throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let asOf = formatter.string(from: Date().addingTimeInterval(-1))
        let staleAt = formatter.string(from: Date().addingTimeInterval(seconds))
        let nameless = addsNameless ? #",{"tone":"room","used":1,"limit":2}"# : ""
        try #"""
        {"ok":true,"schema_version":1,"machines":[{"name":"athena","hue":"blue","tone":"room",
        "glance":"\#(room)","fill":0.5,"headline":"\#(room) free","detail":"4 of 8 in use",
        "used":4,"limit":8,"queued":1,"as_of":"\#(asOf)","stale_at":"\#(staleAt)",
        "stale":{"tone":"unknown","glance":"–","fill":null,"headline":"no answer",
        "detail":"Last seen 4 of 8 in use"}}\#(nameless)]}
        """#.write(to: answer, atomically: true, encoding: .utf8)
    }

    private func client(_ environment: [String: String] = [:]) -> BobProcessClient {
        let fakeBob = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-bob")
        let base = [
            "HOME": "/tmp", "PATH": "/usr/bin:/bin", "FAKE_BOB_RECORD_PATH": record.path,
            "FAKE_BOB_CAPACITY_FIXTURE": answer.path,
        ]
        return BobProcessClient(
            executablePath: fakeBob.path, environment: base.merging(environment) { _, new in new })
    }

    private func makeStore(
        _ client: BobProcessClient?, shows: Bool = true, poll: TimeInterval = 600,
        asleep: Bool = false
    ) -> MachineCapacityStore {
        MachineCapacityStore(
            processClient: client, showsInMenuBar: shows, pollInterval: poll,
            presence: SnoozeWakePresenceSource(
                workspaceCenter: workspace, defaultCenter: NotificationCenter(),
                idleSampler: { 0 },
                initialStateSampler: {
                    (screenLocked: false, sessionInactive: false, displaysAsleep: asleep)
                }))
    }

    private func commands() -> [String] {
        let text = (try? String(contentsOf: record, encoding: .utf8)) ?? ""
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

    /// Long enough for a wrong request to reach the record.
    private func settle() async {
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    // MARK: - When it asks

    func testOnlyOpeningTheMenuSkipsBobsCache() async throws {
        let store = makeStore(client())
        store.start()
        defer { store.stop() }
        await waitUntil("the first answer") { store.rows.first?.face.glance == "1" }
        XCTAssertTrue(store.diagnostic.hasSuffix("· 1 machine"))
        var expected = [Self.cached]
        for reason in [
            .show, .wake, .unlock, .recheck, .menuOpen,
        ] as [MachineCapacityStore.RefreshReason] {
            store.refresh(reason: reason)
            expected.append(reason == .menuOpen ? Self.fresh : Self.cached)
            await waitUntil("\(reason)") { commands().count == expected.count }
            // The record is written before the answer has been read.
            await settle()
        }
        XCTAssertEqual(commands(), expected)
    }

    func testTheMenuGetsAFreshAnswerEvenWhileAnotherIsOnItsWay() async throws {
        let store = makeStore(client(["FAKE_BOB_CAPACITY_DELAY": "0.4"]))
        store.refresh(reason: .launch)
        store.refresh(reason: .show)
        store.refresh(reason: .menuOpen)
        store.refresh(reason: .menuOpen)
        await waitUntil("the fresh request") { commands().contains(Self.fresh) }
        store.refresh(reason: .menuOpen)
        await waitUntil("the answer") { !store.rows.isEmpty }
        try await Task.sleep(nanoseconds: 900_000_000)
        XCTAssertEqual(commands(), [Self.cached, Self.fresh])
    }

    func testNothingPollsWhileTheDisplaySleeps() async throws {
        let store = makeStore(client(), poll: 0.1)
        store.start()
        defer { store.stop() }
        await waitUntil("polling") { commands().count >= 3 }

        workspace.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        await waitUntil("the pause") { !store.isPolling }
        await settle()
        let asleep = commands().count
        await settle()
        XCTAssertEqual(commands().count, asleep)

        workspace.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        await waitUntil("the check on wake") { commands().count > asleep }
        XCTAssertFalse(store.isPolling, "another user has the screen")
        workspace.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        await waitUntil("polling again") { store.isPolling }
    }

    func testAStartWithTheDisplayAsleepAsksOnce() async throws {
        let store = makeStore(client(), poll: 0.1, asleep: true)
        store.start()
        defer { store.stop() }
        XCTAssertFalse(store.isPolling)
        await waitUntil("the launch check") { !store.rows.isEmpty }
        await settle()
        XCTAssertEqual(commands(), [Self.cached])
    }

    func testTurningTheSettingOffStopsTheTimerAndKeepsTheMenu() async throws {
        let store = makeStore(client(), shows: false, poll: 0.1)
        store.start()
        defer { store.stop() }
        XCTAssertFalse(store.isPolling)
        await waitUntil("the launch check") { !store.rows.isEmpty }
        store.refresh(reason: .wake)
        store.refresh(reason: .unlock)
        await settle()
        XCTAssertEqual(commands(), [Self.cached])

        store.refresh(reason: .menuOpen)
        await waitUntil("the menu") { commands() == [Self.cached, Self.fresh] }
        XCTAssertEqual(store.rows.count, 1, "the rows stay")

        store.showsInMenuBar = true
        XCTAssertTrue(store.isPolling)
        await waitUntil("polling") { commands().count >= 4 }
        store.showsInMenuBar = false
        XCTAssertFalse(store.isPolling)
    }

    // MARK: - What it holds

    func testARowTurnsStaleByItselfWhenBobIsGone() async throws {
        try write(staleIn: 1.5)
        let store = makeStore(client())
        store.refresh(reason: .launch)
        await waitUntil("the answer") { store.rows.first?.face.glance == "1" }
        store.processClient = nil
        store.refresh(reason: .poll)
        XCTAssertEqual(store.rows.first?.face.glance, "1", "a missing bob changes nothing yet")
        XCTAssertEqual(store.fleetLoad?.fraction, "4/8")
        await waitUntil("the deadline") { store.rows.first?.face.tone == .unknown }
        XCTAssertEqual(store.rows.first?.face.glance, "–")
        XCTAssertEqual(store.rows.first?.face.ink, .neutral)
        XCTAssertEqual(store.fleetLoad?.fraction, "–")
        XCTAssertEqual(commands().count, 1)
    }

    func testThePicksMarkExpiresByItselfWithoutAnyReading() async throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let now = formatter.string(from: Date().addingTimeInterval(-1))
        let staleAt = formatter.string(from: Date().addingTimeInterval(1.5))
        try #"""
        {"ok":true,"schema_version":1,"now":"\#(now)","machines":[{"name":"athena","hue":"blue",
        "tone":"unknown","glance":"–","headline":"no answer","as_of":null,"stale_at":null}],
        "auto":{"machine":"athena","reason":"unchecked","note":"couldn't check capacity",
        "stale_at":"\#(staleAt)"}}
        """#.write(to: answer, atomically: true, encoding: .utf8)
        let store = makeStore(client())
        store.refresh(reason: .launch)
        await waitUntil("the mark") {
            store.rows.first?.auto == .picked(note: "couldn't check capacity")
        }
        store.processClient = nil
        await waitUntil("the deadline") { store.rows.first?.auto == nil }
        XCTAssertEqual(store.rows.count, 1, "the row stays")
        XCTAssertEqual(commands().count, 1)
    }

    func testTheTotalExpiresAfterAFailedCheck() async throws {
        try write(staleIn: 2.5)
        let store = makeStore(client())
        XCTAssertNil(store.fleetLoad)
        store.refresh(reason: .launch)
        await waitUntil("the answer") { store.fleetLoad?.fraction == "4/8" }
        XCTAssertEqual(store.fleetLoad?.percentage, "50%")
        XCTAssertEqual(store.fleetLoad?.note, "1 queued")
        store.processClient = client(["FAKE_BOB_CAPACITY_FAIL": "1"])
        store.refresh(reason: .show)
        await waitUntil("the failure") { store.diagnostic.contains("Fake capacity failed.") }
        await waitUntil("the deadline") { store.fleetLoad?.fraction == "–" }
        XCTAssertEqual(commands().count, 2)
    }

    func testAMachineWithoutANameMakesTheTotalPartial() async throws {
        let store = makeStore(client())
        store.refresh(reason: .launch)
        await waitUntil("the answer") { store.fleetLoad?.note == "1 queued" }
        let glances = store.rows.map(\.face.glance)
        try write(staleIn: 180, addsNameless: true)
        store.refresh(reason: .show)
        await waitUntil("the partial total") { store.fleetLoad?.note == "without 1 machine" }
        XCTAssertEqual(store.fleetLoad?.fraction, "4/8")
        XCTAssertEqual(store.rows.map(\.face.glance), glances, "the menu shows no new row")
    }

    func testAFailedCheckKeepsTheLastAnswer() async throws {
        let store = makeStore(client())
        store.refresh(reason: .launch)
        await waitUntil("the answer") { !store.rows.isEmpty }
        store.processClient = client(["FAKE_BOB_CAPACITY_FAIL": "1"])
        store.refresh(reason: .poll)
        await waitUntil("the failure") { store.diagnostic.contains("Fake capacity failed.") }
        XCTAssertEqual(store.rows.first?.face.glance, "1")
    }

    func testAnOlderBobShowsNothingAndIsNotPolled() async throws {
        let store = makeStore(client())
        store.refresh(reason: .launch)
        await waitUntil("the answer") { !store.rows.isEmpty }
        store.processClient = client(["FAKE_BOB_CAPACITY_UNSUPPORTED": "1"])
        store.refresh(reason: .recheck)
        await waitUntil("the hint") { store.diagnostic == "Upgrade bob to see machine capacity" }
        XCTAssertEqual(store.rows, [])
        XCTAssertNil(store.fleetLoad)
        store.refresh(reason: .poll)
        await settle()
        XCTAssertEqual(commands().count, 2)
        store.refresh(reason: .show)
        await waitUntil("another chance") { commands().count == 3 }
    }

    func testOpeningTheCapturePanelAsks() async throws {
        let store = makeStore(client())
        let model = CapturePanelModel(processClient: client(), debounceNanoseconds: 0)
        model.machineCapacityStore = store
        XCTAssertEqual(commands(), [])
        model.prepareForPresentation()
        await waitUntil("the answer") { !store.rows.isEmpty }
        XCTAssertEqual(commands().filter { $0.hasPrefix("agents") }, [Self.cached])
        model.prepareForDismissal()
    }

    func testTheSettingDefaultsOnAndPersists() throws {
        let suite = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.machineCapacityInMenuBar)
        settings.machineCapacityInMenuBar = false
        XCTAssertFalse(AppSettings(defaults: defaults).machineCapacityInMenuBar)
    }
}
