import AppKit
import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

@MainActor
final class KeepStatusStoreTests: XCTestCase {
    private final class TestClock: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Date

        init(_ value: Date) {
            self.value = value
        }

        func now() -> Date {
            lock.lock()
            defer { lock.unlock() }
            return value
        }

        func advance(_ seconds: TimeInterval) {
            lock.lock()
            value = value.addingTimeInterval(seconds)
            lock.unlock()
        }
    }

    private final class TestDay: @unchecked Sendable {
        private let lock = NSLock()
        private var value: String

        init(_ value: String) {
            self.value = value
        }

        func today() -> String {
            lock.lock()
            defer { lock.unlock() }
            return value
        }

        func set(_ value: String) {
            lock.lock()
            self.value = value
            lock.unlock()
        }
    }

    private func fakeBobPath() throws -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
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

    private func makeStore(
        environment: [String: String] = [:],
        recordURL: URL? = nil,
        fixture: String = "keep-status-fresh.json",
        day: TestDay? = nil,
        clock: TestClock? = nil
    ) throws -> KeepStatusStore {
        var full = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_GKEEP_STATUS_FIXTURE": fixture,
        ]
        for (key, value) in environment {
            full[key] = value
        }
        if let recordURL {
            full["FAKE_BOB_RECORD_PATH"] = recordURL.path
        }
        let client = BobProcessClient(executablePath: try fakeBobPath(), environment: full)
        let testDay = day ?? TestDay("2026-10-31")
        let testClock = clock ?? TestClock(Self.date("2026-10-31T14:30:00Z"))
        return KeepStatusStore(
            processClient: client,
            today: { testDay.today() },
            now: { testClock.now() },
            workspaceCenter: NotificationCenter(),
            defaultCenter: NotificationCenter()
        )
    }

    private func recordedInvocations(_ url: URL) -> [String] {
        guard let text = try? String(contentsOf: url) else {
            return []
        }
        return text.split(separator: "\n").map(String.init).filter {
            $0.hasPrefix("argv=")
        }
    }

    private static func date(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }

    func testLaunchReadsCacheOnlyAndShowReusesFreshCache() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let store = try makeStore(recordURL: recordURL)

        store.refresh(reason: .launch)
        await waitUntil { store.status == .ready }

        XCTAssertEqual(store.snapshot?.localDay, "2026-10-31")
        XCTAssertEqual(store.snapshot?.indicator?.count, 3)
        XCTAssertEqual(recordedInvocations(recordURL), ["argv=gkeep status -f json"])
        XCTAssertTrue(store.diagnosticLine().contains("Keep checked "))

        store.panelVisibilityDidChange(true)
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(recordedInvocations(recordURL).count, 1)
        XCTAssertTrue(store.hasVisibleCheck)

        store.panelVisibilityDidChange(false)
        XCTAssertFalse(store.hasVisibleCheck)
    }

    func testShowRefreshesAtTenSecondsAndAfterDirtying() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let clock = TestClock(Self.date("2026-10-31T14:30:00Z"))
        let store = try makeStore(recordURL: recordURL, clock: clock)
        store.refresh(reason: .launch)
        await waitUntil { store.status == .ready }

        clock.advance(9)
        store.panelVisibilityDidChange(true)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(recordedInvocations(recordURL).count, 1)
        store.panelVisibilityDidChange(false)

        clock.advance(1)
        store.panelVisibilityDidChange(true)
        await waitUntil {
            self.recordedInvocations(recordURL).count == 2 && store.status == .unconfigured
        }
        XCTAssertEqual(recordedInvocations(recordURL)[1], "argv=gkeep status -f json -r")
        store.panelVisibilityDidChange(false)

        store.refresh(reason: .clockChanged)
        store.panelVisibilityDidChange(true)
        await waitUntil { self.recordedInvocations(recordURL).count == 3 }
        XCTAssertEqual(recordedInvocations(recordURL)[2], "argv=gkeep status -f json -r")
    }

    func testUnconfiguredShowUsesTenMinuteFloor() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let clock = TestClock(Self.date("2026-10-31T14:30:00Z"))
        let store = try makeStore(
            recordURL: recordURL,
            fixture: "keep-status-unconfigured.json",
            clock: clock
        )
        store.refresh(reason: .launch)
        await waitUntil { store.status == .unconfigured }
        XCTAssertEqual(
            store.diagnosticLine(),
            "Google Keep isn't set up on this host — run bob gkeep login"
        )

        clock.advance(599)
        store.panelVisibilityDidChange(true)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(recordedInvocations(recordURL).count, 1)
        store.panelVisibilityDidChange(false)

        clock.advance(1)
        store.panelVisibilityDidChange(true)
        await waitUntil { self.recordedInvocations(recordURL).count == 2 }
    }

    func testRefreshFailureHoldsTheLastGoodSameDaySnapshot() async throws {
        let store = try makeStore()
        store.refresh(reason: .launch)
        await waitUntil { store.status == .ready }
        let previous = store.snapshot
        store.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_GKEEP_STATUS_FAIL": "1",
            ]
        )

        store.refresh(reason: .visibleTimer)
        await waitUntil {
            if case .stale = store.status { return true }
            return false
        }

        XCTAssertEqual(store.snapshot, previous)
        XCTAssertTrue(store.diagnosticLine().hasPrefix("Keep mark couldn't refresh:"))
    }

    func testDayChangeDropsMarkWithoutSpawningUntilNextShow() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let day = TestDay("2026-10-31")
        let clock = TestClock(Self.date("2026-10-31T14:30:00Z"))
        let store = try makeStore(recordURL: recordURL, day: day, clock: clock)
        store.refresh(reason: .launch)
        await waitUntil { store.status == .ready }

        day.set("2026-11-01")
        store.refresh(reason: .dayChanged)
        XCTAssertNil(store.snapshot)
        XCTAssertEqual(store.status, .hidden("unknown"))
        XCTAssertEqual(recordedInvocations(recordURL).count, 1)

        let previousRefresh = store.lastRefreshedAt
        clock.advance(1)
        store.panelVisibilityDidChange(true)
        await waitUntil { self.recordedInvocations(recordURL).count == 2 }
        await waitUntil { store.lastRefreshedAt != previousRefresh }
        XCTAssertEqual(store.status, .hidden("unknown"))
        XCTAssertNil(store.snapshot)
    }

    func testRecheckClearsStateAndReadsCacheOnly() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let store = try makeStore(recordURL: recordURL)
        store.refresh(reason: .launch)
        await waitUntil { store.status == .ready }

        store.reset()
        await waitUntil { store.status == .ready }

        XCTAssertEqual(recordedInvocations(recordURL), [
            "argv=gkeep status -f json",
            "argv=gkeep status -f json",
        ])
    }

    func testUnsupportedBobNeverShowsMarkOrRefreshesOnShow() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let store = try makeStore(
            environment: ["FAKE_BOB_GKEEP_STATUS_UNSUPPORTED": "1"],
            recordURL: recordURL
        )
        store.refresh(reason: .launch)
        await waitUntil { store.status == .unsupported }

        store.panelVisibilityDidChange(true)
        try? await Task.sleep(nanoseconds: 150_000_000)

        XCTAssertNil(store.snapshot)
        XCTAssertEqual(store.diagnosticLine(), "Upgrade bob for the Keep mark")
        XCTAssertEqual(recordedInvocations(recordURL).count, 1)
        XCTAssertFalse(store.hasVisibleCheck)

        let olderReport = try makeStore(fixture: "keep-status-older-bob.json")
        olderReport.refresh(reason: .launch)
        await waitUntil { olderReport.status == .unsupported }
        XCTAssertNil(olderReport.snapshot)
    }
}
