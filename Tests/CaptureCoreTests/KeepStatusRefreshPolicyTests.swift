import XCTest

@testable import CaptureCore

final class KeepStatusRefreshPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    func testShowRefreshesWhenDirtyNeverReadOrStale() {
        XCTAssertTrue(
            KeepStatusRefreshPolicy.shouldRefreshOnShow(
                dirty: true, lastRead: now, now: now, configured: true))
        XCTAssertTrue(
            KeepStatusRefreshPolicy.shouldRefreshOnShow(
                dirty: false, lastRead: nil, now: now, configured: true))
        XCTAssertTrue(
            KeepStatusRefreshPolicy.shouldRefreshOnShow(
                dirty: false,
                lastRead: now.addingTimeInterval(-10),
                now: now,
                configured: true))
    }

    func testShowPaintsCacheWhenFresh() {
        XCTAssertFalse(
            KeepStatusRefreshPolicy.shouldRefreshOnShow(
                dirty: false,
                lastRead: now.addingTimeInterval(-9),
                now: now,
                configured: true))
        XCTAssertFalse(
            KeepStatusRefreshPolicy.shouldRefreshOnShow(
                dirty: false, lastRead: now, now: now, configured: true))
    }

    func testUnconfiguredUsesTenMinuteFloor() {
        XCTAssertTrue(
            KeepStatusRefreshPolicy.shouldRefreshOnShow(
                dirty: false,
                lastRead: now.addingTimeInterval(-600),
                now: now,
                configured: false))
        XCTAssertFalse(
            KeepStatusRefreshPolicy.shouldRefreshOnShow(
                dirty: false,
                lastRead: now.addingTimeInterval(-599),
                now: now,
                configured: false))
        XCTAssertTrue(
            KeepStatusRefreshPolicy.shouldRefreshOnShow(
                dirty: false, lastRead: nil, now: now, configured: false))
        XCTAssertTrue(
            KeepStatusRefreshPolicy.shouldRefreshOnShow(
                dirty: true, lastRead: now, now: now, configured: false))
    }

    func testShowStaleAfterMatchesNamedThresholds() {
        XCTAssertEqual(KeepStatusRefreshPolicy.showStaleAfter(configured: true), 10)
        XCTAssertEqual(
            KeepStatusRefreshPolicy.showStaleAfter(configured: false), 600)
    }

    func testVisibleDelayIsNilWithoutNextCheckAt() {
        XCTAssertNil(
            KeepStatusRefreshPolicy.visibleCheckDelay(nextCheckAt: nil, now: now))
    }

    func testVisibleDelayClampsToAtLeastTenSeconds() {
        XCTAssertEqual(
            KeepStatusRefreshPolicy.visibleCheckDelay(
                nextCheckAt: now.addingTimeInterval(5), now: now),
            10)
        XCTAssertEqual(
            KeepStatusRefreshPolicy.visibleCheckDelay(
                nextCheckAt: now, now: now),
            10)
        XCTAssertEqual(
            KeepStatusRefreshPolicy.visibleCheckDelay(
                nextCheckAt: now.addingTimeInterval(-30), now: now),
            10)
        XCTAssertEqual(
            KeepStatusRefreshPolicy.visibleCheckDelay(
                nextCheckAt: now.addingTimeInterval(60), now: now),
            60)
    }
}
