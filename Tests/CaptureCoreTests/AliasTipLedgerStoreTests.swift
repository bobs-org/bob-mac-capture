import Foundation
import XCTest

@testable import CaptureCore

final class AliasTipLedgerStoreTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func store(now: Date = Date(timeIntervalSince1970: 1_780_000_000)) -> AliasTipLedgerStore {
        AliasTipLedgerStore(defaults: defaults, now: { now })
    }

    private func monday(ofWeek offset: Int) -> Date {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let base = calendar.date(from: DateComponents(year: 2026, month: 1, day: 5))!
        return Date(timeInterval: Double(offset * 7 * 24 * 3_600), since: base)
    }

    func testEmptyLedgerLoadsFresh() {
        XCTAssertEqual(store().load(), .empty)
    }

    func testRoundTripPersistsAsJSONString() {
        let store = store()
        store.recordHit(id: "route_after_text")
        store.recordMiss(id: "route_after_text", shown: true)
        store.recordMiss(
            id: "link_after_route",
            shown: false,
            dropReason: .lateReply
        )
        let loaded = store.load()
        XCTAssertEqual(loaded.lessons["route_after_text"]?.tipsShown, 1)
        XCTAssertEqual(loaded.dropped[AliasTipDropReason.lateReply.rawValue], 1)

        let raw = defaults.string(forKey: AliasTipLedgerStore.defaultsKey)
        XCTAssertNotNil(raw)
        XCTAssertTrue(raw!.hasPrefix("{"))
        // The blob is a JSON string, so `defaults read` stays readable.
        XCTAssertTrue(raw!.contains("route_after_text"))
    }

    func testOlderLedgerWithoutDroppedMapLoads() {
        defaults.set(
            #"{"version":1,"lessons":{},"ineligible":{},"weeks":{}}"#,
            forKey: AliasTipLedgerStore.defaultsKey
        )

        XCTAssertEqual(store().load().dropped, [:])
    }

    func testOlderLessonWithoutRecordedKeyStillLoads() {
        defaults.set(
            #"{"version":1,"lessons":{"route_item_start":{"recent":["hit","hit","hit","hit"],"tipsShown":3,"missesSinceTip":0,"gap":2,"fluent":true}},"ineligible":{},"weeks":{}}"#,
            forKey: AliasTipLedgerStore.defaultsKey
        )
        let loaded = store().load()
        XCTAssertNil(loaded.lessons["route_item_start"]?.key)
        XCTAssertTrue(loaded.isFluent(id: "route_item_start"))
    }

    func testPersistedMovedLessonsMissingKeyResetThroughStoreAndStayReset() {
        seedFluentMovedLessonLedger(routeKey: nil, hashKey: nil)
        assertMovedLessonsResetThroughStore(
            newRouteKey: ".",
            newHashKey: "\\"
        )
    }

    func testPersistedMovedLessonsRecordedOldKeyResetThroughStoreAndStayReset() {
        seedFluentMovedLessonLedger(routeKey: "\\", hashKey: ".")
        assertMovedLessonsResetThroughStore(
            newRouteKey: ".",
            newHashKey: "\\"
        )
    }

    func testResetClearsTheLedger() {
        let store = store()
        store.recordHit(id: "route_after_text")
        store.recordMiss(id: "route_after_text", shown: false, dropReason: .closed)
        XCTAssertNotNil(defaults.string(forKey: AliasTipLedgerStore.defaultsKey))
        store.reset()
        XCTAssertNil(defaults.string(forKey: AliasTipLedgerStore.defaultsKey))
        XCTAssertEqual(store.load(), .empty)
        XCTAssertEqual(store.load().dropped, [:])
    }

    func testCorruptBlobRecoversToEmpty() {
        defaults.set("not json {", forKey: AliasTipLedgerStore.defaultsKey)
        XCTAssertEqual(store().load(), .empty)
    }

    func testUnknownVersionResetsToEmpty() {
        let ledger = AliasTipLedger(version: 999)
        let data = try! JSONEncoder().encode(ledger)
        defaults.set(String(data: data, encoding: .utf8), forKey: AliasTipLedgerStore.defaultsKey)
        XCTAssertEqual(store().load(), .empty)
    }

    func testStoreQueriesReflectRecordedChances() {
        let store = store()
        XCTAssertTrue(store.isDue(id: "route_after_text"))
        store.recordMiss(id: "route_after_text", shown: true)
        store.recordMiss(id: "route_after_text", shown: true)
        store.recordMiss(id: "route_after_text", shown: true)
        XCTAssertFalse(store.isDue(id: "route_after_text"))
        XCTAssertFalse(store.isFluent(id: "route_after_text"))
    }

    func testStoreRecordsIneligibleSigils() {
        let store = store()
        store.recordIneligible(sigil: "@")
        store.recordIneligible(sigil: "@")
        XCTAssertEqual(store.load().ineligible["@"], 2)
    }

    func testStoreWithdrawsHits() {
        let store = store()
        let credit = store.recordHit(id: "route_after_text")
        store.withdrawHit(credit)
        XCTAssertEqual(store.load().lessons["route_after_text"]?.recent, [])
        XCTAssertEqual(
            store.load().weeks.values.first?["route_after_text"]?.hits ?? 0,
            0
        )
    }

    func testStoreWithdrawalIsIdempotentForOneCredit() {
        let store = store()
        let first = store.recordHit(id: "route_after_text")
        let second = store.recordHit(id: "route_after_text")

        store.withdrawHit(first)
        store.withdrawHit(first)

        XCTAssertEqual(
            store.load().weeks.values.first?["route_after_text"]?.hits,
            1
        )
        store.withdrawHit(second)
        XCTAssertEqual(
            store.load().weeks.values.first?["route_after_text"]?.hits ?? 0,
            0
        )
    }

    func testWeekRolloverKeepsTwelveNewestWeeks() {
        var ledger = AliasTipLedger.empty
        for week in 0..<14 {
            ledger.recordHit(id: "route_after_text", date: monday(ofWeek: week))
        }
        XCTAssertEqual(ledger.weeks.count, AliasTipPolicy.maxWeeks)
        let oldest = AliasTipLedger.weekKey(for: monday(ofWeek: 0))
        let newest = AliasTipLedger.weekKey(for: monday(ofWeek: 13))
        XCTAssertNil(ledger.weeks[oldest])
        XCTAssertNotNil(ledger.weeks[newest])
    }

    func testWeekBucketsTrackHitsMissesShown() {
        let day = monday(ofWeek: 3)
        var ledger = AliasTipLedger.empty
        ledger.recordHit(id: "route_after_text", date: day)
        ledger.recordMiss(id: "route_after_text", shown: true, date: day)
        ledger.recordMiss(id: "route_after_text", shown: false, date: day)
        let entry = ledger.weeks[AliasTipLedger.weekKey(for: day)]?["route_after_text"]
        XCTAssertEqual(entry?.hits, 1)
        XCTAssertEqual(entry?.misses, 2)
        XCTAssertEqual(entry?.shown, 1)
    }

    private func seedFluentMovedLessonLedger(routeKey: String?, hashKey: String?) {
        let route = fluentLessonJSON(id: CaptureAliasLesson.routeItemStart, key: routeKey)
        let hash = fluentLessonJSON(id: CaptureAliasLesson.hashItemStart, key: hashKey)
        let unrelated = fluentLessonJSON(
            id: CaptureAliasLesson.routeAfterText,
            key: "."
        )
        defaults.set(
            """
            {"version":1,"lessons":{\(route),\(hash),\(unrelated)},\
            "ineligible":{},"weeks":{"2026-W02":{\
            "\(CaptureAliasLesson.routeItemStart)":{"hits":12,"misses":3,"shown":2},\
            "\(CaptureAliasLesson.hashItemStart)":{"hits":8,"misses":1,"shown":1},\
            "\(CaptureAliasLesson.routeAfterText)":{"hits":20,"misses":2,"shown":1}\
            }}}
            """,
            forKey: AliasTipLedgerStore.defaultsKey
        )
    }

    private func fluentLessonJSON(id: String, key: String?) -> String {
        var json =
            """
            "\(id)":{"recent":["hit","hit","hit","hit"],"tipsShown":3,\
            "missesSinceTip":0,"gap":2,"fluent":true
            """
        if let key {
            json += ",\"key\":\"\(jsonEscape(key))\""
        }
        json += "}"
        return json
    }

    private func jsonEscape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private func assertMovedLessonsResetThroughStore(
        newRouteKey: String,
        newHashKey: String
    ) {
        let routeID = CaptureAliasLesson.routeItemStart
        let hashID = CaptureAliasLesson.hashItemStart
        let unrelatedID = CaptureAliasLesson.routeAfterText
        let store = store()
        let before = store.load()
        XCTAssertTrue(before.isFluent(id: routeID))
        XCTAssertTrue(before.isFluent(id: hashID))
        XCTAssertTrue(before.isFluent(id: unrelatedID))
        let weeksBefore = before.weeks
        let unrelatedBefore = before.lessons[unrelatedID]

        store.observeProvenKey(id: routeID, key: newRouteKey)
        store.observeProvenKey(id: hashID, key: newHashKey)
        store.observeProvenKey(id: unrelatedID, key: ".")

        let afterObserve = store.load()
        assertFreshMovedLesson(afterObserve, id: routeID, key: newRouteKey)
        assertFreshMovedLesson(afterObserve, id: hashID, key: newHashKey)
        XCTAssertEqual(afterObserve.weeks, weeksBefore)
        XCTAssertEqual(afterObserve.lessons[unrelatedID], unrelatedBefore)

        store.recordHit(id: routeID)
        store.recordHit(id: hashID)
        store.observeProvenKey(id: routeID, key: newRouteKey)
        store.observeProvenKey(id: hashID, key: newHashKey)

        let afterRepeat = store.load()
        XCTAssertEqual(afterRepeat.lessons[routeID]?.recent, [.hit])
        XCTAssertEqual(afterRepeat.lessons[hashID]?.recent, [.hit])
        XCTAssertEqual(afterRepeat.lessons[routeID]?.key, newRouteKey)
        XCTAssertEqual(afterRepeat.lessons[hashID]?.key, newHashKey)
        XCTAssertEqual(afterRepeat.lessons[unrelatedID], unrelatedBefore)
        XCTAssertEqual(
            afterRepeat.weeks["2026-W02"]?[routeID],
            weeksBefore["2026-W02"]?[routeID]
        )
        XCTAssertEqual(
            afterRepeat.weeks["2026-W02"]?[hashID],
            weeksBefore["2026-W02"]?[hashID]
        )
        XCTAssertEqual(
            afterRepeat.weeks["2026-W02"]?[unrelatedID],
            weeksBefore["2026-W02"]?[unrelatedID]
        )
    }

    private func assertFreshMovedLesson(
        _ ledger: AliasTipLedger,
        id: String,
        key: String
    ) {
        let lesson = ledger.lessons[id]
        XCTAssertEqual(lesson?.key, key)
        XCTAssertEqual(lesson?.recent, [])
        XCTAssertEqual(lesson?.tipsShown, 0)
        XCTAssertEqual(lesson?.missesSinceTip, 0)
        XCTAssertEqual(lesson?.gap, AliasTipPolicy.initialGap)
        XCTAssertEqual(lesson?.fluent, false)
        XCTAssertTrue(ledger.isDue(id: id))
        XCTAssertFalse(ledger.isFluent(id: id))
    }
}
