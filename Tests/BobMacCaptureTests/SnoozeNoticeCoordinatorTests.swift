@testable import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

@MainActor
final class SnoozeNoticeCoordinatorTests: XCTestCase {
    private final class FakeClock: @unchecked Sendable {
        private let baseNow: Date
        private let baseUptime: TimeInterval
        private var adjustment: TimeInterval = 0
        var today: String

        var now: Date {
            baseNow.addingTimeInterval(
                ProcessInfo.processInfo.systemUptime - baseUptime + adjustment)
        }

        func advance(by seconds: TimeInterval) {
            adjustment += seconds
        }

        init(now: Date, today: String) {
            baseNow = now
            baseUptime = ProcessInfo.processInfo.systemUptime
            self.today = today
        }
    }

    private func wokenDate() throws -> Date {
        try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-11-26T15:32:00-05:00"))
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot =
            source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return
            packageRoot
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func listJSON(
        rows: String, vaultRoot: String = "/tmp/vault", wakeNoticeVersion: Int? = 1,
        date: String = "2026-11-26"
    ) -> String {
        let version = wakeNoticeVersion.map { "\"wake_notice_version\":\($0)," } ?? ""
        return
            """
            {"schema_version":1,\(version)"vault_root":"\(vaultRoot)",\
            "date":"\(date)","now":"\(date)T15:32:10-05:00",\
            "rows":[\(rows)],"next_wake_at":null,"plan":{"count":1,"cap":10,"over":false}}
            """
    }

    private func eligibleRowJSON(
        blockID: String = "^job", title: String = "Email Dan", line: Int = 4
    ) -> String {
        """
        {"line":\(line),"route":"tasks.md","block_id":"\(blockID)","title":"\(title)",\
        "target":"1532","state":"woken","woke_at":"15:32","wake_notice_eligible":true}
        """
    }

    private func client(environment: [String: String]) throws -> BobProcessClient {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        var full = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_RECORD_PATH": recordURL.path,
        ]
        for (key, value) in environment {
            full[key] = value
        }
        return BobProcessClient(
            executablePath: try fakeBobPath(), environment: full)
    }

    private func writeListJSON(_ json: String, to url: URL) throws {
        try Data(json.utf8).write(to: url, options: .atomic)
    }

    private func listReadCount(_ url: URL) throws -> Int {
        let record = try String(contentsOf: url)
        return record.components(separatedBy: "argv=snooze -f json").count - 1
    }

    private func goodClient() throws -> BobProcessClient {
        try client(environment: [
            "FAKE_BOB_SNOOZE_LIST_JSON": listJSON(rows: eligibleRowJSON())
        ])
    }

    private func receipt(
        wakeID: String = "w1",
        channel: SnoozeWakeNotificationChannel = .macCapture,
        vaultRoot: String? = "/tmp/vault",
        tasks: [SnoozeWakeReceiptTask]? = nil
    ) -> SnoozeWakeReceipt {
        let receiptTasks =
            tasks ?? [
                SnoozeWakeReceiptTask(
                    title: "Email Dan",
                    route: "tasks.md",
                    blockID: "^job",
                    target: "1532",
                    wokeAt: "15:32",
                    destination: "WRITE",
                    line: 4)
            ]
        return SnoozeWakeReceipt(
            wakeID: wakeID,
            date: "2026-11-26",
            wokenAt: "2026-11-26T15:32:00-05:00",
            notificationChannel: channel,
            vaultRoot: vaultRoot,
            dailyFile: "2026/20261126.md",
            tasks: receiptTasks
        )
    }

    private func makeHarness(
        processClient: BobProcessClient?,
        idleSeconds: TimeInterval = 0,
        settings: SnoozeWakeNoticeSettings = SnoozeWakeNoticeSettings(),
        events: CaptureAgendaEvents? = nil,
        settleDelaySeconds: TimeInterval = 0.05,
        retryIntervalSeconds: TimeInterval = 0.2,
        observer: SnoozeWakeObserver? = nil
    ) throws -> (
        SnoozeNoticeCoordinator, FakeClock, SnoozeWakePresenceSource,
        NotificationCenter, URL, SnoozeWakeHandledStore,
        MutableBox<SnoozeWakeNoticeSettings>, MutableBox<CaptureAgendaEvents?>,
        MutableBox<Int>, MutableBox<[SnoozeWakeNoticeBatch]>, MutableBox<[String]>
    ) {
        let clock = FakeClock(now: try wokenDate().addingTimeInterval(10), today: "2026-11-26")
        let workspaceCenter = NotificationCenter()
        let defaultCenter = NotificationCenter()
        let idleBox = MutableBox(idleSeconds)
        let presence = SnoozeWakePresenceSource(
            workspaceCenter: workspaceCenter,
            defaultCenter: defaultCenter,
            idleSampler: { idleBox.value }
        )
        let claimDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: claimDir, withIntermediateDirectories: true, attributes: nil)
        let claimURL = claimDir.appendingPathComponent("notifier.json")
        let claim = SnoozeWakeNotifierClaim(
            claimURL: claimURL, pid: 4242, startedAt: "2026-11-26T15:32:10-05:00")
        let suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let handledStore = SnoozeWakeHandledStore(defaults: defaults)
        let beaconStore = SnoozeWakeBeaconStore(defaults: defaults)
        let settingsBox = MutableBox(settings)
        let eventsBox = MutableBox<CaptureAgendaEvents?>(events)
        let refreshBox = MutableBox(0)
        let presentedBox = MutableBox<[SnoozeWakeNoticeBatch]>([])
        let dismissedBox = MutableBox<[String]>([])
        let testObserver =
            observer
            ?? SnoozeWakeObserver(
                readReceipt: { nil },
            register: { _ in 42 },
            cancel: { _ in }
        )
        let coordinator = SnoozeNoticeCoordinator(
            observer: testObserver,
            presenceSource: presence,
            claim: claim,
            handledStore: handledStore,
            beaconStore: beaconStore,
            processClient: processClient,
            configuredVaultRoot: "/tmp/vault",
            today: { clock.today },
            now: { clock.now },
            settings: { settingsBox.value },
            agendaEvents: { eventsBox.value },
            requestAgendaRefresh: { refreshBox.value += 1 },
            settleDelaySeconds: settleDelaySeconds,
            retryIntervalSeconds: retryIntervalSeconds
        )
        coordinator.onPresent = { batch, _ in presentedBox.value.append(batch) }
        coordinator.onDismiss = { dismissedBox.value.append($0) }
        return (
            coordinator, clock, presence, defaultCenter, claimURL, handledStore,
            settingsBox, eventsBox, refreshBox, presentedBox, dismissedBox
        )
    }

    private func waitUntil(
        timeout: TimeInterval = 8,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    func testCannotClaimBeforePresenterAttached() async throws {
        let (coordinator, _, _, _, claimURL, _, _, _, _, _, _) = try makeHarness(
            processClient: try goodClient())
        coordinator.start()
        await waitUntil { coordinator.isCapableForTests == true }
        XCTAssertTrue(coordinator.isStartedForTests)
        XCTAssertTrue(coordinator.isObserverRegisteredForTests)
        XCTAssertFalse(coordinator.isClaimedForTests)
        XCTAssertFalse(FileManager.default.fileExists(atPath: claimURL.path))
        coordinator.stop()
    }

    func testFailedObserverRegistrationNeverClaims() async throws {
        let failedObserver = SnoozeWakeObserver(
            readReceipt: { nil },
            register: { _ in nil },
            cancel: { _ in }
        )
        let (coordinator, _, _, _, claimURL, _, _, _, _, _, _) = try makeHarness(
            processClient: try goodClient(), observer: failedObserver)
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        XCTAssertFalse(coordinator.isClaimedForTests)
        XCTAssertFalse(FileManager.default.fileExists(atPath: claimURL.path))
        coordinator.stop()
    }

    func testClaimsAfterPresenterAttachedWhenCapable() async throws {
        let (coordinator, _, _, _, claimURL, _, _, _, _, _, _) = try makeHarness(
            processClient: try goodClient())
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isClaimedForTests }
        XCTAssertTrue(FileManager.default.fileExists(atPath: claimURL.path))
        coordinator.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: claimURL.path))
    }

    func testNoClaimWhenIncapableLeavesDesktopFallback() async throws {
        let bad = try client(environment: ["FAKE_BOB_SNOOZE_UNSUPPORTED": "1"])
        let (coordinator, _, _, _, claimURL, _, _, _, _, presented, _) = try makeHarness(
            processClient: bad)
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == false }
        XCTAssertFalse(coordinator.isClaimedForTests)
        XCTAssertFalse(FileManager.default.fileExists(atPath: claimURL.path))
        coordinator.receiveForTests(receipt())
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertEqual(coordinator.pendingCountForTests, 0)
        coordinator.stop()
    }

    func testActiveDeliveryShows() async throws {
        let (coordinator, _, _, _, _, _, _, _, refreshes, presented, _) = try makeHarness(
            processClient: try goodClient())
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        guard coordinator.isCapableForTests == true else {
            coordinator.stop()
            return
        }
        coordinator.receiveForTests(receipt())
        await waitUntil { presented.value.count == 1 }
        guard let batch = presented.value.first else {
            coordinator.stop()
            return
        }
        XCTAssertEqual(batch.wakeID, "w1")
        XCTAssertEqual(batch.rows.count, 1)
        XCTAssertEqual(coordinator.deliveredCountForTests, 1)
        XCTAssertGreaterThanOrEqual(refreshes.value, 1)
        coordinator.stop()
    }

    func testAcceptedReceiptUsesFreshReadAndActiveDeliveryDoesNotSettle() async throws {
        let responseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try writeListJSON(listJSON(rows: ""), to: responseURL)
        let processClient = try client(environment: [
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_SNOOZE_LIST_JSON_FILE": responseURL.path,
        ])
        let (coordinator, _, _, _, _, _, _, _, _, presented, _) = try makeHarness(
            processClient: processClient, settleDelaySeconds: 1.5)
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        XCTAssertEqual(try listReadCount(recordURL), 1)

        try writeListJSON(listJSON(rows: eligibleRowJSON()), to: responseURL)
        coordinator.receiveForTests(receipt())
        await waitUntil(timeout: 1.0) { presented.value.count == 1 }

        XCTAssertEqual(presented.value.first?.wakeID, "w1")
        XCTAssertGreaterThanOrEqual(try listReadCount(recordURL), 2)
        coordinator.stop()
    }

    func testDistinctWakeAfterShownBatchGetsItsOwnFreshRead() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let processClient = try client(environment: [
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_SNOOZE_LIST_JSON": listJSON(rows: eligibleRowJSON()),
        ])
        let (coordinator, _, _, _, _, _, _, _, _, presented, _) = try makeHarness(
            processClient: processClient)
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt(wakeID: "w1"))
        await waitUntil { presented.value.count == 1 }

        coordinator.receiveForTests(receipt(wakeID: "w2"))
        await waitUntil { presented.value.count == 2 }
        XCTAssertEqual(presented.value.map(\.wakeID), ["w1", "w2"])
        XCTAssertGreaterThanOrEqual(try listReadCount(recordURL), 3)
        coordinator.stop()
    }

    func testFreshReadWithoutReceiptRowsDropsAndHandlesTheBatch() async throws {
        let responseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try writeListJSON(listJSON(rows: ""), to: responseURL)
        let processClient = try client(environment: [
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_SNOOZE_LIST_JSON_FILE": responseURL.path,
        ])
        let (coordinator, _, _, _, _, handledStore, _, _, _, presented, _) = try makeHarness(
            processClient: processClient)
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt())

        await waitUntil { ((try? self.listReadCount(recordURL)) ?? 0) >= 2 }
        await waitUntil { handledStore.contains("w1", day: "2026-11-26") }
        XCTAssertGreaterThanOrEqual(try listReadCount(recordURL), 2)
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertEqual(coordinator.pendingCountForTests, 0)
        coordinator.stop()
    }

    func testWrongChannelIgnored() async throws {
        let (coordinator, _, _, _, _, _, _, _, _, presented, _) = try makeHarness(
            processClient: try goodClient())
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt(wakeID: "w-desktop", channel: .desktop))
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertEqual(coordinator.pendingCountForTests, 0)
        coordinator.stop()
    }

    func testDuplicateIDsNeverReplay() async throws {
        let (coordinator, _, _, _, _, _, _, _, _, presented, _) = try makeHarness(
            processClient: try goodClient())
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt(wakeID: "w1"))
        coordinator.receiveForTests(receipt(wakeID: "w1"))
        await waitUntil { presented.value.count == 1 }
        try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(presented.value.count, 1)
        XCTAssertEqual(coordinator.deliveredCountForTests, 1)
        coordinator.stop()
    }

    func testMultipleBatchesQueueWithoutReplacing() async throws {
        let (coordinator, _, _, _, _, _, _, _, _, presented, _) = try makeHarness(
            processClient: try goodClient())
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt(wakeID: "w1"))
        coordinator.receiveForTests(receipt(wakeID: "w2"))
        await waitUntil { presented.value.count == 2 }
        XCTAssertEqual(presented.value.map(\.wakeID), ["w1", "w2"])
        coordinator.stop()
    }

    func testHoldWhileAwayThenDeliverOnReturn() async throws {
        let idle = MutableBox<TimeInterval>(1_000)
        let (coordinator, _, presence, defaultCenter, _, _, _, _, refreshes, presented, _) =
            try makeHarnessWithIdle(idle, processClient: try goodClient())
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt())
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertEqual(coordinator.pendingCountForTests, 1)
        XCTAssertTrue(presence.isIdlePolling)

        idle.value = 0
        defaultCenter.post(name: .NSSystemClockDidChange, object: nil)
        await waitUntil { presented.value.count == 1 }
        XCTAssertGreaterThanOrEqual(refreshes.value, 2)
        coordinator.stop()
        XCTAssertFalse(presence.isIdlePolling)
    }

    func testStartWithHeldReceiptWhileAwayStillClaims() async throws {
        let idle = MutableBox<TimeInterval>(1_000)
        let (coordinator, _, presence, defaultCenter, claimURL, _, _, _, _, presented, _) =
            try makeHarnessWithIdle(idle, processClient: try goodClient())
        coordinator.start()
        coordinator.attachPresenter()
        // Deliver while the capability probe is still in flight; the hold
        // must not cancel it.
        coordinator.receiveForTests(receipt(wakeID: "w-held-away"))
        await waitUntil { coordinator.isCapableForTests == true }
        XCTAssertTrue(coordinator.isClaimedForTests)
        XCTAssertTrue(FileManager.default.fileExists(atPath: claimURL.path))
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertEqual(coordinator.pendingCountForTests, 1)
        idle.value = 0
        defaultCenter.post(name: .NSSystemClockDidChange, object: nil)
        await waitUntil { presented.value.count == 1 }
        XCTAssertEqual(presented.value.first?.wakeID, "w-held-away")
        coordinator.stop()
        XCTAssertFalse(presence.isIdlePolling)
    }

    func testStartWithHeldReceiptDuringMeetingStillClaims() async throws {
        let eventsBox = MutableBox<CaptureAgendaEvents?>(
            CaptureAgendaEvents(rows: [
                CaptureAgendaEventRow(
                    line: 7,
                    kind: .task,
                    title: "Standup",
                    startsAt: "2026-11-26T15:31:00-05:00",
                    endsAt: "2026-11-26T15:33:00-05:00",
                    statusSymbol: "*",
                    statusType: "ON_HOLD"
                )
            ]))
        let (coordinator, _, _, _, claimURL, _, _, _, _, presented, _) =
            try makeHarnessWithEvents(eventsBox, processClient: try goodClient())
        coordinator.start()
        coordinator.attachPresenter()
        coordinator.receiveForTests(receipt(wakeID: "w-held-meet"))
        await waitUntil { coordinator.isCapableForTests == true }
        XCTAssertTrue(coordinator.isClaimedForTests)
        XCTAssertTrue(FileManager.default.fileExists(atPath: claimURL.path))
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertEqual(coordinator.pendingCountForTests, 1)
        eventsBox.value = CaptureAgendaEvents(rows: [])
        coordinator.notifyAgendaChanged()
        await waitUntil { presented.value.count == 1 }
        XCTAssertEqual(presented.value.first?.wakeID, "w-held-meet")
        coordinator.stop()
    }

    func testClaimDoesNotDependOnNotificationAuthorization() async throws {
        // The coordinator has no notification-authorization input: updateClaim
        // gates only on started, observer, presenter, capability, and client.
        let (coordinator, _, _, _, claimURL, _, _, _, _, _, _) = try makeHarness(
            processClient: try goodClient())
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        XCTAssertTrue(coordinator.isClaimedForTests)
        XCTAssertTrue(FileManager.default.fileExists(atPath: claimURL.path))
        coordinator.stop()
    }

    func testMeetingHoldDelaysUntilRealEnd() async throws {
        // A running meeting holds; the hold releases when the meeting's
        // real end passes, not when the agenda goes nil (nil without a
        // snapshot means unavailable and must keep holding).
        let clockBox = MutableBox("2026-11-26")
        let eventsBox = MutableBox<CaptureAgendaEvents?>(nil)
        let (coordinator, clock, _, _, _, _, _, _, _, presented, _) =
            try makeHarnessWithEvents(eventsBox, processClient: try goodClient())
        _ = clockBox
        eventsBox.value = CaptureAgendaEvents(rows: [
            CaptureAgendaEventRow(
                line: 7,
                kind: .task,
                title: "Standup",
                startsAt: "2026-11-26T15:31:00-05:00",
                endsAt: "2026-11-26T15:33:00-05:00",
                statusSymbol: "*",
                statusType: "ON_HOLD"
            )
        ])
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt())
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertEqual(coordinator.pendingCountForTests, 1)

        // Advance past the real end: the hold releases and the batch shows.
        eventsBox.value = CaptureAgendaEvents(rows: [])
        coordinator.notifyAgendaChanged()
        await waitUntil { presented.value.count == 1 }
        _ = clock
        coordinator.stop()
    }

    func testNoUsableAgendaHoldsWithRefreshBackoff() async throws {
        // No snapshot (loading/failed/other-day): hold visibly, request a
        // refresh with bounded backoff, retain until expiry.
        let snapshotBox = MutableBox<SnoozeAgendaSnapshot?>(nil)
        let (coordinator, _, _, _, _, _, _, _, refreshes, presented, _) = try makeHarnessWithSnapshot(
            snapshotBox, processClient: try goodClient())
        snapshotBox.value = nil
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt())
        await waitUntil { coordinator.pendingCountForTests == 1 }
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertEqual(coordinator.pendingCountForTests, 1)
        XCTAssertTrue(
            (coordinator.diagnosticSnapshot().heldReason ?? "").contains("agendaUnavailable"))
        let firstRefreshes = refreshes.value
        XCTAssertGreaterThanOrEqual(firstRefreshes, 1)
        // Bounded backoff: a second evaluation without time passing does
        // not spin the refresh lane.
        coordinator.notifyAgendaChanged()
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertTrue(presented.value.isEmpty)
        // Same-day ready snapshot with no meetings releases.
        snapshotBox.value = SnoozeAgendaSnapshot(
            date: "2026-11-26", status: .ready, events: CaptureAgendaEvents(rows: []))
        coordinator.notifyAgendaChanged()
        await waitUntil { presented.value.count == 1 }
        coordinator.stop()
    }

    func testRefreshFailureDuringMeetingKeepsHolding() async throws {
        // A refresh that fails during a running meeting must not release:
        // the last good same-day events still supply the hold.
        let snapshotBox = MutableBox<SnoozeAgendaSnapshot?>(nil)
        let meetingEvents = CaptureAgendaEvents(rows: [
            CaptureAgendaEventRow(
                line: 7,
                kind: .task,
                title: "Standup",
                startsAt: "2026-11-26T15:31:00-05:00",
                endsAt: "2026-11-26T15:33:00-05:00",
                statusSymbol: "*",
                statusType: "ON_HOLD"
            )
        ])
        snapshotBox.value = SnoozeAgendaSnapshot(
            date: "2026-11-26", status: .stale("refresh failed"), events: meetingEvents)
        let (coordinator, _, _, _, _, _, _, _, _, presented, _) = try makeHarnessWithSnapshot(
            snapshotBox, processClient: try goodClient())
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt())
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertEqual(coordinator.pendingCountForTests, 1)
        coordinator.stop()
    }

    func testOverlappingMeetingsHoldPastFirstEnd() async throws {
        let eventsBox = MutableBox<CaptureAgendaEvents?>(nil)
        let (coordinator, _, _, _, _, _, _, _, _, presented, _) =
            try makeHarnessWithEvents(eventsBox, processClient: try goodClient())
        eventsBox.value = CaptureAgendaEvents(rows: [
            CaptureAgendaEventRow(
                line: 7,
                kind: .task,
                title: "First",
                startsAt: "2026-11-26T15:00:00-05:00",
                endsAt: "2026-11-26T16:00:00-05:00",
                statusSymbol: "*",
                statusType: "ON_HOLD"
            ),
            CaptureAgendaEventRow(
                line: 8,
                kind: .task,
                title: "Second",
                startsAt: "2026-11-26T15:30:00-05:00",
                endsAt: "2026-11-26T15:45:00-05:00",
                statusSymbol: "*",
                statusType: "ON_HOLD"
            ),
        ])
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt())
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertTrue(presented.value.isEmpty)
        // Drop only the second meeting: the first still runs, hold persists.
        eventsBox.value = CaptureAgendaEvents(rows: [
            CaptureAgendaEventRow(
                line: 7,
                kind: .task,
                title: "First",
                startsAt: "2026-11-26T15:00:00-05:00",
                endsAt: "2026-11-26T16:00:00-05:00",
                statusSymbol: "*",
                statusType: "ON_HOLD"
            )
        ])
        coordinator.notifyAgendaChanged()
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertTrue(presented.value.isEmpty)
        // End all meetings: the batch shows.
        eventsBox.value = CaptureAgendaEvents(rows: [])
        coordinator.notifyAgendaChanged()
        await waitUntil { presented.value.count == 1 }
        coordinator.stop()
    }

    func testDisabledSettingsConsumeWithoutReplay() async throws {
        let settingsBox = MutableBox(
            SnoozeWakeNoticeSettings(
                announceWakes: false, holdWhileAway: true, holdDuringMeetings: true))
        let (coordinator, _, _, _, _, handledStore, harnessSettings, _, _, presented, dismissed) =
            try makeHarnessWithSettings(settingsBox, processClient: try goodClient())
        XCTAssertTrue(harnessSettings === settingsBox)
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt(wakeID: "w-off"))
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertEqual(coordinator.pendingCountForTests, 0)
        XCTAssertTrue(handledStore.contains("w-off", day: "2026-11-26"))

        settingsBox.value = SnoozeWakeNoticeSettings()
        coordinator.notifySettingsChanged()
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertEqual(dismissed.value.filter { $0 == "w-off" }.count, 0)
        coordinator.stop()
    }

    func testLateResultsAfterStopSuppressed() async throws {
        let slow = try client(environment: [
            "FAKE_BOB_SNOOZE_LIST_JSON": listJSON(rows: eligibleRowJSON()),
            "FAKE_BOB_SNOOZE_LIST_DELAY_SECONDS": "1",
        ])
        let (coordinator, _, _, _, _, _, _, _, _, presented, _) = try makeHarness(
            processClient: slow)
        coordinator.start()
        coordinator.attachPresenter()
        coordinator.receiveForTests(receipt())
        try? await Task.sleep(nanoseconds: 200_000_000)
        coordinator.stop()
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertTrue(presented.value.isEmpty)
    }

    func testTransientFailureRetriesOnReconfigure() async throws {
        let failing = try client(environment: [
            "FAKE_BOB_SNOOZE_LIST_JSON": listJSON(rows: eligibleRowJSON()),
            "FAKE_BOB_SNOOZE_LIST_EXIT": "1",
        ])
        let (coordinator, _, _, _, _, _, _, _, _, presented, _) = try makeHarness(
            processClient: failing)
        coordinator.start()
        coordinator.attachPresenter()
        coordinator.receiveForTests(receipt())
        await waitUntil { coordinator.pendingCountForTests == 1 }
        try? await Task.sleep(nanoseconds: 400_000_000)
        // The failed read never shows stale tasks and never marks them
        // delivered: the batch stays pending for the bounded retry.
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertEqual(coordinator.pendingCountForTests, 1)

        coordinator.reconfigure(processClient: try goodClient(), vaultRoot: "/tmp/vault")
        await waitUntil(timeout: 10) { presented.value.count == 1 }
        coordinator.stop()
    }

    func testOrdinaryListFailureRespectsRetrySpacing() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let failing = try client(environment: [
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_SNOOZE_LIST_EXIT": "1",
        ])
        let (coordinator, _, _, _, _, _, _, _, _, _, _) = try makeHarness(
            processClient: failing, retryIntervalSeconds: 0.4)
        coordinator.start()
        await waitUntil { coordinator.diagnosticSnapshot().lastFailure != nil }
        XCTAssertEqual(try listReadCount(recordURL), 1)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(try listReadCount(recordURL), 1)

        await waitUntil(timeout: 2) { ((try? self.listReadCount(recordURL)) ?? 0) >= 2 }
        XCTAssertGreaterThanOrEqual(try listReadCount(recordURL), 2)
        coordinator.stop()
    }

    func testClockLifecycleSignalClearsRetryDelayForPendingNotice() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let failing = try client(environment: [
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_SNOOZE_LIST_EXIT": "1",
        ])
        let (coordinator, _, _, defaultCenter, _, _, _, _, _, _, _) = try makeHarness(
            processClient: failing, retryIntervalSeconds: 2)
        coordinator.start()
        await waitUntil { coordinator.diagnosticSnapshot().lastFailure != nil }
        coordinator.receiveForTests(receipt())
        XCTAssertEqual(try listReadCount(recordURL), 1)

        defaultCenter.post(name: .NSSystemClockDidChange, object: nil)
        await waitUntil(timeout: 0.8) { ((try? self.listReadCount(recordURL)) ?? 0) >= 2 }
        XCTAssertGreaterThanOrEqual(try listReadCount(recordURL), 2)
        XCTAssertEqual(coordinator.pendingCountForTests, 1)
        coordinator.stop()
    }

    func testLateCompletionAfterReconfigureDoesNotCancelCurrentRead() async throws {
        let oldRecordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let oldTerminatedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let oldClient = try client(environment: [
            "FAKE_BOB_RECORD_PATH": oldRecordURL.path,
            "FAKE_BOB_TERM_PATH": oldTerminatedURL.path,
            "FAKE_BOB_SNOOZE_LIST_DELAY_SECONDS": "1",
            "FAKE_BOB_SNOOZE_LIST_JSON": listJSON(rows: ""),
        ])
        let newRecordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let newTerminatedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let newClient = try client(environment: [
            "FAKE_BOB_RECORD_PATH": newRecordURL.path,
            "FAKE_BOB_TERM_PATH": newTerminatedURL.path,
            "FAKE_BOB_SNOOZE_LIST_DELAY_SECONDS": "0.4",
            "FAKE_BOB_SNOOZE_LIST_JSON": listJSON(rows: eligibleRowJSON()),
        ])
        let (coordinator, _, _, _, _, _, _, _, _, presented, _) = try makeHarness(
            processClient: oldClient)
        coordinator.attachPresenter()
        coordinator.start()
        await waitUntil { ((try? self.listReadCount(oldRecordURL)) ?? 0) == 1 }
        coordinator.reconfigure(processClient: newClient, vaultRoot: "/tmp/vault")
        coordinator.receiveForTests(receipt())
        await waitUntil { ((try? self.listReadCount(newRecordURL)) ?? 0) >= 1 }
        await waitUntil(timeout: 5) { presented.value.count == 1 }

        XCTAssertGreaterThanOrEqual(try listReadCount(newRecordURL), 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: newTerminatedURL.path))
        XCTAssertEqual(presented.value.first?.wakeID, "w1")
        coordinator.stop()
    }

    func testReconfigureForVaultOrExecutableChangeWithdrawsOldWakeState() async throws {
        for changesExecutable in [false, true] {
            let oldClient = try goodClient()
            oldClient.identityTokenProvider = { "old-executable" }
            let newClient = try goodClient()
            newClient.identityTokenProvider = {
                changesExecutable ? "new-executable" : "old-executable"
            }
            let (coordinator, _, _, _, _, _, _, _, _, presented, dismissed) =
                try makeHarness(processClient: oldClient)
            coordinator.start()
            coordinator.attachPresenter()
            await waitUntil { coordinator.isCapableForTests == true }
            coordinator.receiveForTests(receipt(wakeID: "reconfigure-\(changesExecutable)"))
            await waitUntil { presented.value.count == 1 }

            coordinator.reconfigure(
                processClient: newClient,
                vaultRoot: changesExecutable ? "/tmp/vault" : "/tmp/new-vault"
            )

            XCTAssertEqual(coordinator.unacknowledgedTaskCount(), 0)
            XCTAssertTrue(coordinator.activeWakeIDs().isEmpty)
            XCTAssertTrue(
                dismissed.value.contains("reconfigure-\(changesExecutable)"))
            coordinator.stop()
        }
    }

    func testDayPurgeClearsPending() async throws {
        // No process client: verification can never complete, so the
        // batch stays pending until the day boundary purges it.
        let (coordinator, clock, _, _, _, handledStore, _, _, _, presented, _) =
            try makeHarness(processClient: nil)
        coordinator.start()
        coordinator.receiveForTests(receipt())
        await waitUntil { coordinator.pendingCountForTests == 1 }

        clock.today = "2026-11-27"
        coordinator.notifySettingsChanged()
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(coordinator.pendingCountForTests, 0)
        XCTAssertTrue(presented.value.isEmpty)
        XCTAssertTrue(handledStore.contains("w1", day: "2026-11-27"))
        coordinator.stop()
    }

    func testRestartDoesNotReplayAcknowledged() async throws {
        let (first, _, _, _, claimURL, handledStore, _, _, _, presented, _) = try makeHarness(
            processClient: try goodClient())
        first.start()
        first.attachPresenter()
        await waitUntil { first.isCapableForTests == true }
        first.receiveForTests(receipt(wakeID: "w1"))
        await waitUntil { presented.value.count == 1 }
        first.acknowledgeDelivered(wakeID: "w1")
        XCTAssertTrue(handledStore.contains("w1", day: "2026-11-26"))
        first.stop()

        let secondClaim = SnoozeWakeNotifierClaim(
            claimURL: claimURL, pid: 4242, startedAt: "2026-11-26T16:00:00-05:00")
        let secondObserver = SnoozeWakeObserver(
            readReceipt: { nil }, register: { _ in 43 }, cancel: { _ in })
        let secondPresented = MutableBox<[SnoozeWakeNoticeBatch]>([])
        let secondClock = FakeClock(
            now: try wokenDate().addingTimeInterval(10), today: "2026-11-26")
        let second = SnoozeNoticeCoordinator(
            observer: secondObserver,
            claim: secondClaim,
            handledStore: handledStore,
            processClient: try goodClient(),
            configuredVaultRoot: "/tmp/vault",
            today: { secondClock.today },
            now: { secondClock.now },
            settleDelaySeconds: 0.05,
            retryIntervalSeconds: 0.2
        )
        second.onPresent = { batch, _ in secondPresented.value.append(batch) }
        second.start()
        second.attachPresenter()
        await waitUntil { second.isCapableForTests == true }
        second.receiveForTests(receipt(wakeID: "w1"))
        try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertTrue(secondPresented.value.isEmpty)
        second.stop()
    }

    func testPanelOpenAcknowledgesDelivered() async throws {
        let (coordinator, _, _, _, _, handledStore, _, _, _, presented, dismissed) =
            try makeHarness(processClient: try goodClient())
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt())
        await waitUntil { presented.value.count == 1 }
        coordinator.acknowledgePanelOpen()
        XCTAssertEqual(coordinator.deliveredCountForTests, 0)
        XCTAssertTrue(handledStore.contains("w1", day: "2026-11-26"))
        XCTAssertEqual(dismissed.value, ["w1"])
        coordinator.stop()
    }

    func testUnacknowledgedTaskCountTracksBatches() async throws {
        let (coordinator, _, _, _, _, _, _, _, _, presented, _) = try makeHarness(
            processClient: try goodClient())
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        XCTAssertEqual(coordinator.unacknowledgedTaskCount(), 0)
        coordinator.receiveForTests(receipt(wakeID: "w1"))
        coordinator.receiveForTests(receipt(wakeID: "w2"))
        await waitUntil { presented.value.count == 2 }
        XCTAssertEqual(coordinator.unacknowledgedTaskCount(), 2)
        XCTAssertEqual(coordinator.activeWakeIDs(), ["w1", "w2"])
        coordinator.acknowledgeDelivered(wakeID: "w1")
        XCTAssertEqual(coordinator.unacknowledgedTaskCount(), 1)
        XCTAssertEqual(coordinator.activeWakeIDs(), ["w2"])
        coordinator.stop()
    }

    func testSixtyMinuteBeaconExpiryClears() async throws {
        // Advancing the injected clock inside the same Bob day exercises the
        // 60-minute beacon lifetime rather than the separate day purge.
        let responseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
        try writeListJSON(listJSON(rows: eligibleRowJSON()), to: responseURL)
        let processClient = try client(environment: [
            "FAKE_BOB_SNOOZE_LIST_JSON_FILE": responseURL.path
        ])
        let (coordinator, clock, _, _, _, handledStore, _, _, _, presented, dismissed) =
            try makeHarness(processClient: processClient)
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt(wakeID: "w60"))
        await waitUntil { presented.value.count == 1 }
        XCTAssertEqual(coordinator.unacknowledgedTaskCount(), 1)
        clock.advance(by: 60 * 60 + 1)
        coordinator.notifyAgendaChanged()
        await waitUntil(timeout: 10) { coordinator.unacknowledgedTaskCount() == 0 }
        XCTAssertTrue(handledStore.contains("w60", day: "2026-11-26"))
        XCTAssertTrue(dismissed.value.contains("w60"))
        coordinator.stop()
    }

    func testDayRolloverClearsDeliveredBeacon() async throws {
        let responseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
        try writeListJSON(listJSON(rows: eligibleRowJSON()), to: responseURL)
        let processClient = try client(environment: [
            "FAKE_BOB_SNOOZE_LIST_JSON_FILE": responseURL.path
        ])
        let (coordinator, clock, _, _, _, handledStore, _, _, _, presented, dismissed) =
            try makeHarness(processClient: processClient)
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt(wakeID: "w-day"))
        await waitUntil { presented.value.count == 1 }

        try writeListJSON(
            listJSON(rows: eligibleRowJSON(), date: "2026-11-27"), to: responseURL)
        clock.today = "2026-11-27"
        coordinator.notifyAgendaChanged()
        await waitUntil(timeout: 10) { coordinator.unacknowledgedTaskCount() == 0 }
        XCTAssertTrue(handledStore.contains("w-day", day: "2026-11-27"))
        XCTAssertTrue(dismissed.value.contains("w-day"))
        coordinator.stop()
    }

    func testRemoveDeliveredTasksPartialKeepsRemainder() async throws {
        let tasks = [
            SnoozeWakeReceiptTask(
                title: "Email Dan", route: "tasks.md", blockID: "^job", target: "1532",
                wokeAt: "15:32", destination: "WRITE", line: 4),
            SnoozeWakeReceiptTask(
                title: "Review notes", route: "tasks.md", blockID: "^job2", target: "1532",
                wokeAt: "15:32", destination: "WRITE", line: 5),
        ]
        let processClient = try client(environment: [
            "FAKE_BOB_SNOOZE_LIST_JSON": listJSON(
                rows: [
                    eligibleRowJSON(),
                    eligibleRowJSON(blockID: "^job2", title: "Review notes", line: 5),
                ].joined(separator: ","))
        ])
        let (coordinator, _, _, _, _, _, _, _, _, presented, dismissed) = try makeHarness(
            processClient: processClient)
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt(wakeID: "w1", tasks: tasks))
        await waitUntil { presented.value.count == 1 }
        XCTAssertEqual(coordinator.unacknowledgedTaskCount(), 2)
        coordinator.removeDeliveredTasks(wakeID: "w1", keys: ["tasks.md#^job"])
        XCTAssertEqual(coordinator.unacknowledgedTaskCount(), 1)
        XCTAssertFalse(dismissed.value.contains("w1"))
        coordinator.removeDeliveredTasks(wakeID: "w1", keys: ["tasks.md#^job2"])
        XCTAssertEqual(coordinator.unacknowledgedTaskCount(), 0)
        XCTAssertTrue(dismissed.value.contains("w1"))
        coordinator.stop()
    }

    func testRestoredBeaconClearsOnEveryLifecycleTrigger() async throws {
        enum Trigger: CaseIterable {
            case panelOpen
            case open
            case plusFifteen
            case expiry
            case dayRollover
            case disabled
            case vaultChange
        }

        for trigger in Trigger.allCases {
            let (coordinator, clock, _, _, _, _, settings, _, _, _, dismissed) =
                try makeHarness(processClient: nil)
            let entry = SnoozeWakeBeaconStore.Entry(
                wakeID: "restored-\(trigger)",
                taskKeys: ["tasks.md#^job"],
                taskCount: 1,
                deliveredAt: clock.now,
                wokenAt: try wokenDate(),
                date: "2026-11-26",
                vaultRoot: "/tmp/vault"
            )
            coordinator.saveBeaconForTests(entry)
            coordinator.start()
            XCTAssertEqual(coordinator.unacknowledgedTaskCount(), 1, "\(trigger)")

            switch trigger {
            case .panelOpen:
                coordinator.acknowledgePanelOpen()
            case .open:
                coordinator.acknowledgeDelivered(wakeID: entry.wakeID)
            case .plusFifteen:
                coordinator.removeDeliveredTasks(
                    wakeID: entry.wakeID, keys: ["tasks.md#^job"])
            case .expiry:
                clock.advance(by: 60 * 60 + 1)
                coordinator.notifyAgendaChanged()
            case .dayRollover:
                clock.today = "2026-11-27"
                coordinator.notifyAgendaChanged()
            case .disabled:
                settings.value = SnoozeWakeNoticeSettings(
                    announceWakes: false,
                    holdWhileAway: true,
                    holdDuringMeetings: true
                )
                coordinator.notifySettingsChanged()
            case .vaultChange:
                coordinator.reconfigure(processClient: nil, vaultRoot: "/tmp/other-vault")
            }

            XCTAssertEqual(coordinator.unacknowledgedTaskCount(), 0, "\(trigger)")
            XCTAssertTrue(dismissed.value.contains(entry.wakeID), "\(trigger)")
            coordinator.stop()
        }
    }

    func testTransientEndedPreventsRestoreAfterHold() async throws {
        let idle = MutableBox<TimeInterval>(0)
        let (coordinator, _, presence, defaultCenter, _, _, _, _, _, presented, _) =
            try makeHarnessWithIdle(idle, processClient: try goodClient())
        let restored = MutableBox<[String]>([])
        coordinator.onRestore = { batch, _ in restored.value.append(batch.wakeID) }
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt(wakeID: "w-end"))
        await waitUntil { presented.value.count == 1 }

        // Hold hides the HUD while it is on screen.
        idle.value = 1_000
        defaultCenter.post(name: .NSSystemClockDidChange, object: nil)
        try? await Task.sleep(nanoseconds: 300_000_000)
        // The x/timeout ends the nudge while held: it must never restore.
        coordinator.noteTransientEnded(wakeID: "w-end")
        // Hold clears: no chime, announcement, or record re-post.
        idle.value = 0
        defaultCenter.post(name: .NSSystemClockDidChange, object: nil)
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(presented.value.count, 1)
        XCTAssertTrue(restored.value.isEmpty)
        XCTAssertEqual(coordinator.deliveredCountForTests, 1)
        coordinator.stop()
        XCTAssertFalse(presence.isIdlePolling)
    }

    func testHoldRestoreUsesSilentPathWithoutReplay() async throws {
        let idle = MutableBox<TimeInterval>(0)
        let (coordinator, _, _, defaultCenter, _, _, _, _, _, presented, _) =
            try makeHarnessWithIdle(idle, processClient: try goodClient())
        let restored = MutableBox<[String]>([])
        coordinator.onRestore = { batch, _ in restored.value.append(batch.wakeID) }
        coordinator.start()
        coordinator.attachPresenter()
        await waitUntil { coordinator.isCapableForTests == true }
        coordinator.receiveForTests(receipt(wakeID: "w-restore"))
        await waitUntil { presented.value.count == 1 }

        idle.value = 1_000
        defaultCenter.post(name: .NSSystemClockDidChange, object: nil)
        try? await Task.sleep(nanoseconds: 300_000_000)
        idle.value = 0
        defaultCenter.post(name: .NSSystemClockDidChange, object: nil)
        await waitUntil { restored.value.count == 1 }
        XCTAssertEqual(presented.value.count, 1)
        XCTAssertEqual(restored.value, ["w-restore"])
        coordinator.stop()
    }

    // MARK: - Harness variants

    private func makeHarnessWithIdle(
        _ idle: MutableBox<TimeInterval>, processClient: BobProcessClient?
    ) throws -> (
        SnoozeNoticeCoordinator, FakeClock, SnoozeWakePresenceSource,
        NotificationCenter, URL, SnoozeWakeHandledStore,
        MutableBox<SnoozeWakeNoticeSettings>, MutableBox<CaptureAgendaEvents?>,
        MutableBox<Int>, MutableBox<[SnoozeWakeNoticeBatch]>, MutableBox<[String]>
    ) {
        let clock = FakeClock(now: try wokenDate().addingTimeInterval(10), today: "2026-11-26")
        let workspaceCenter = NotificationCenter()
        let defaultCenter = NotificationCenter()
        let presence = SnoozeWakePresenceSource(
            workspaceCenter: workspaceCenter,
            defaultCenter: defaultCenter,
            idleSampler: { idle.value }
        )
        return try buildHarness(
            clock: clock, presence: presence, defaultCenter: defaultCenter,
            idle: idle, processClient: processClient,
            settings: MutableBox(SnoozeWakeNoticeSettings()),
            events: MutableBox<CaptureAgendaEvents?>(nil)
        )
    }

    private func makeHarnessWithEvents(
        _ events: MutableBox<CaptureAgendaEvents?>, processClient: BobProcessClient?
    ) throws -> (
        SnoozeNoticeCoordinator, FakeClock, SnoozeWakePresenceSource,
        NotificationCenter, URL, SnoozeWakeHandledStore,
        MutableBox<SnoozeWakeNoticeSettings>, MutableBox<CaptureAgendaEvents?>,
        MutableBox<Int>, MutableBox<[SnoozeWakeNoticeBatch]>, MutableBox<[String]>
    ) {
        let clock = FakeClock(now: try wokenDate().addingTimeInterval(10), today: "2026-11-26")
        let workspaceCenter = NotificationCenter()
        let defaultCenter = NotificationCenter()
        let presence = SnoozeWakePresenceSource(
            workspaceCenter: workspaceCenter,
            defaultCenter: defaultCenter,
            idleSampler: { 0 }
        )
        return try buildHarness(
            clock: clock, presence: presence, defaultCenter: defaultCenter,
            idle: MutableBox<TimeInterval>(0), processClient: processClient,
            settings: MutableBox(SnoozeWakeNoticeSettings()), events: events
        )
    }

    private func makeHarnessWithSettings(
        _ settings: MutableBox<SnoozeWakeNoticeSettings>, processClient: BobProcessClient?
    ) throws -> (
        SnoozeNoticeCoordinator, FakeClock, SnoozeWakePresenceSource,
        NotificationCenter, URL, SnoozeWakeHandledStore,
        MutableBox<SnoozeWakeNoticeSettings>, MutableBox<CaptureAgendaEvents?>,
        MutableBox<Int>, MutableBox<[SnoozeWakeNoticeBatch]>, MutableBox<[String]>
    ) {
        let clock = FakeClock(now: try wokenDate().addingTimeInterval(10), today: "2026-11-26")
        let workspaceCenter = NotificationCenter()
        let defaultCenter = NotificationCenter()
        let presence = SnoozeWakePresenceSource(
            workspaceCenter: workspaceCenter,
            defaultCenter: defaultCenter,
            idleSampler: { 0 }
        )
        return try buildHarness(
            clock: clock, presence: presence, defaultCenter: defaultCenter,
            idle: MutableBox<TimeInterval>(0), processClient: processClient,
            settings: settings, events: MutableBox<CaptureAgendaEvents?>(nil)
        )
    }

    private func makeHarnessWithSnapshot(
        _ snapshot: MutableBox<SnoozeAgendaSnapshot?>,
        processClient: BobProcessClient?
    ) throws -> (
        SnoozeNoticeCoordinator, FakeClock, SnoozeWakePresenceSource,
        NotificationCenter, URL, SnoozeWakeHandledStore,
        MutableBox<SnoozeWakeNoticeSettings>, MutableBox<CaptureAgendaEvents?>,
        MutableBox<Int>, MutableBox<[SnoozeWakeNoticeBatch]>, MutableBox<[String]>
    ) {
        let clock = FakeClock(now: try wokenDate().addingTimeInterval(10), today: "2026-11-26")
        let workspaceCenter = NotificationCenter()
        let defaultCenter = NotificationCenter()
        let presence = SnoozeWakePresenceSource(
            workspaceCenter: workspaceCenter,
            defaultCenter: defaultCenter,
            idleSampler: { 0 }
        )
        return try buildHarness(
            clock: clock, presence: presence, defaultCenter: defaultCenter,
            idle: MutableBox<TimeInterval>(0), processClient: processClient,
            settings: MutableBox(SnoozeWakeNoticeSettings()),
            events: MutableBox<CaptureAgendaEvents?>(nil),
            snapshot: snapshot
        )
    }

    private func buildHarness(
        clock: FakeClock,
        presence: SnoozeWakePresenceSource,
        defaultCenter: NotificationCenter,
        idle: MutableBox<TimeInterval>,
        processClient: BobProcessClient?,
        settings: MutableBox<SnoozeWakeNoticeSettings>,
        events: MutableBox<CaptureAgendaEvents?>,
        snapshot: MutableBox<SnoozeAgendaSnapshot?>? = nil
    ) throws -> (
        SnoozeNoticeCoordinator, FakeClock, SnoozeWakePresenceSource,
        NotificationCenter, URL, SnoozeWakeHandledStore,
        MutableBox<SnoozeWakeNoticeSettings>, MutableBox<CaptureAgendaEvents?>,
        MutableBox<Int>, MutableBox<[SnoozeWakeNoticeBatch]>, MutableBox<[String]>
    ) {
        let claimDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: claimDir, withIntermediateDirectories: true, attributes: nil)
        let claimURL = claimDir.appendingPathComponent("notifier.json")
        let claim = SnoozeWakeNotifierClaim(
            claimURL: claimURL, pid: 4242, startedAt: "2026-11-26T15:32:10-05:00")
        let suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let handledStore = SnoozeWakeHandledStore(defaults: defaults)
        let beaconStore = SnoozeWakeBeaconStore(defaults: defaults)
        let refreshBox = MutableBox(0)
        let presentedBox = MutableBox<[SnoozeWakeNoticeBatch]>([])
        let dismissedBox = MutableBox<[String]>([])
        let observer = SnoozeWakeObserver(
            readReceipt: { nil },
            register: { _ in 42 },
            cancel: { _ in }
        )
        let coordinator = SnoozeNoticeCoordinator(
            observer: observer,
            presenceSource: presence,
            claim: claim,
            handledStore: handledStore,
            beaconStore: beaconStore,
            processClient: processClient,
            configuredVaultRoot: "/tmp/vault",
            today: { clock.today },
            now: { clock.now },
            settings: { settings.value },
            agendaEvents: { events.value },
            agendaSnapshot: snapshot.map { box in { box.value } },
            requestAgendaRefresh: { refreshBox.value += 1 },
            settleDelaySeconds: 0.05,
            retryIntervalSeconds: 0.2
        )
        coordinator.onPresent = { batch, _ in presentedBox.value.append(batch) }
        coordinator.onDismiss = { dismissedBox.value.append($0) }
        _ = idle
        return (
            coordinator, clock, presence, defaultCenter, claimURL, handledStore,
            settings, events, refreshBox, presentedBox, dismissedBox
        )
    }
}

/// A mutable box so MainActor-isolated test closures can share state
/// with injected Sendable-unchecked provider closures.
final class MutableBox<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) {
        self.value = value
    }
}
