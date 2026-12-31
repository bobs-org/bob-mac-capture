import Foundation
import XCTest

@testable import CaptureCore
@testable import RefsCore

/// The Daily view's portable half: decoding, expiry, the rename join,
/// ranking, captions, explanations, and every message. The fixtures come
/// from a real Bob; see `Tests/Fixtures/refs-daily-README.md`.
final class RefsDailyTests: XCTestCase {
    private static let app = "ref/blogs/app_everyone_uses.md"
    private static let standing = "ref/chat/standing_tasks_home.md"
    private static let seven = "ref/chat/seven_active_evenings.md"
    private static let swarm = "ref/chat/swarm_blocks_one_owner.md"
    private static let macro = "ref/chat/bob_task_sase_macro.md"
    private static let now = RefsNewestTests.instant("2026-12-30T17:05:00-05:00")

    private func plan() throws -> RefsPlanResponse {
        try JSONDecoder().decode(
            RefsPlanResponse.self, from: RefsModelTests.fixtureData("refs-daily-plan.json")
        )
    }

    private func items() throws -> [RefItem] {
        let list = try JSONDecoder().decode(
            RefsListResponse.self, from: RefsModelTests.fixtureData("refs-daily-list.json")
        )
        return RefsCatalog.items(from: RefsSnapshot(fetchedAt: Self.now, records: list.refs))
    }

    private func signals(_ today: RefsToday) -> RefsSignals {
        RefsSignals(
            today: today,
            opens: RefsOpenStats(events: [], now: Self.now),
            now: Self.now,
            calendar: RefsNewestTests.calendar
        )
    }

    private func listing(
        query: String = "",
        scope: RefScope = .all,
        scopeFilter: RefsScopeFilter = .all,
        order: RefsListOrder = .daily,
        today: RefsToday? = nil
    ) throws -> RefsListing {
        RefsRanker.listing(
            try items(),
            query: query,
            scope: scope,
            scopeFilter: scopeFilter,
            order: order,
            signals: signals(try today ?? RefsToday(plan: plan()))
        )
    }

    private func row(
        _ ref: String = "ref/chat/a.md",
        via: RefsDailyVia = .readingTask,
        place: RefsDailyPlace = .open,
        pomodoro: String? = "READ",
        timeRange: String? = "1500-1525",
        wakeAt: String? = nil,
        title: String = "Swarms in SASE Blocks"
    ) -> RefsDailyRef {
        RefsDailyRef(
            ref: ref, via: via, place: place, pomodoro: pomodoro, timeRange: timeRange,
            wakeAt: wakeAt, ledgerLine: 4,
            task: RefsDailyTask(path: "t.md", blockID: "x", title: title)
        )
    }

    // MARK: Decoding and cache

    func testPlanFixtureDecodesEveryField() throws {
        let daily = try XCTUnwrap(RefsToday(plan: plan()).daily)

        XCTAssertEqual(daily.day, "2026-12-30")
        XCTAssertEqual(daily.dayTimeZone, "America/New_York")
        XCTAssertEqual(
            daily.refs.map(\.ref), [Self.app, Self.standing, Self.seven, Self.swarm, Self.macro]
        )
        XCTAssertEqual(daily.refs.map(\.place), [.open, .open, .snoozed, .closed, .closed])
        XCTAssertEqual(
            daily.refs[3],
            RefsDailyRef(
                ref: Self.swarm, via: .relation, place: .closed, pomodoro: "BUILD",
                timeRange: "1535-1550", ledgerLine: 6,
                task: RefsDailyTask(
                    path: "sase_bob.md", blockID: "swarm-blocks", title: "Swarms in SASE Blocks"
                )
            )
        )
        XCTAssertEqual(daily.refs[2].wakeAt, "1900")
        XCTAssertNil(daily.refs[2].pomodoro)
    }

    func testBadRowsAreSkippedAndTodaySurvives() throws {
        let json = """
            {"schema_version":3,"date":"2026-12-30","day_timezone":7,
             "today_tasks":[{"path":"ref/chat/a.md","block_id":"ref","entry_name":"READ"}],
             "daily_refs":[
               {"ref":"ref/chat/a.md","via":"reading_task","place":"someday","task":{"path":"a.md"}},
               {"via":"relation","place":"open","task":{"path":"a.md"}},
               "nonsense",
               {"ref":"ref/chat/b.md","via":"relation","place":"open","task":{"path":"b.md"}}]}
            """
        let plan = try JSONDecoder().decode(RefsPlanResponse.self, from: Data(json.utf8))
        let today = RefsToday(plan: plan)

        XCTAssertEqual(today.taskEntries["ref/chat/a.md#ref"]?.pomodoroName, "READ")
        XCTAssertEqual(today.daily?.refs.map(\.ref), ["ref/chat/b.md"])
        XCTAssertNil(today.daily?.dayTimeZone)
        XCTAssertEqual(today.daily?.refs.first?.task.title, "")
    }

    func testMissingFieldAndEmptyListStayApart() throws {
        func decode(_ json: String) throws -> RefsPlanResponse {
            try JSONDecoder().decode(RefsPlanResponse.self, from: Data(json.utf8))
        }
        let old = try decode(#"{"schema_version":3,"date":"2026-12-30","today_tasks":[]}"#)
        let empty = try decode(#"{"schema_version":3,"date":"2026-12-30","daily_refs":[]}"#)

        XCTAssertNil(old.dailyRefs)
        XCTAssertNil(RefsToday(plan: old).daily)
        XCTAssertEqual(empty.dailyRefs, [])
        XCTAssertEqual(RefsToday(plan: empty).daily?.refs, [])
    }

    func testCacheRoundTripsDailyAndLoadsOlderAndDamagedFiles() throws {
        let today = RefsToday(plan: try plan())
        let data = try JSONEncoder().encode(today)
        XCTAssertEqual(try JSONDecoder().decode(RefsToday.self, from: data), today)

        let entry = #""entries":{"a.md":{"order":0,"pomodoroName":"READ"}}"#
        for daily in ["", #","daily":{"date":5}"#, #","daily":null"#] {
            let loaded = try JSONDecoder().decode(
                RefsToday.self, from: Data("{\(entry)\(daily)}".utf8)
            )
            XCTAssertNil(loaded.daily, daily)
            XCTAssertEqual(loaded.entries["a.md"]?.pomodoroName, "READ", daily)
        }
    }

    // MARK: Expiry and rename

    func testRowsExpireAtMidnightInBobsZone() {
        let daily = RefsDaily(day: "2026-12-30", dayTimeZone: "America/New_York", refs: [])
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let lateEvening = RefsNewestTests.instant("2026-12-30T23:59:59-05:00")
        let midnight = RefsNewestTests.instant("2026-12-31T00:00:00-05:00")

        // Travelling in Tokyo, where it is already the 31st.
        XCTAssertFalse(daily.isExpired(at: lateEvening, localTimeZone: tokyo))
        XCTAssertTrue(daily.isExpired(at: midnight, localTimeZone: tokyo))
        XCTAssertEqual(daily.expiry(localTimeZone: tokyo), midnight)

        // Without a configured zone Bob uses the local one.
        let local = RefsDaily(day: "2026-12-30", refs: [])
        XCTAssertTrue(local.isExpired(at: lateEvening, localTimeZone: tokyo))
        XCTAssertFalse(local.isExpired(at: lateEvening, localTimeZone: RefsNewestTests.newYork))
        // A slow Mac clock keeps rows Bob dated a moment ahead of it.
        let tomorrow = RefsDaily(day: "2026-12-31", refs: [])
        XCTAssertFalse(
            tomorrow.isExpired(at: lateEvening, localTimeZone: RefsNewestTests.newYork))
        XCTAssertTrue(
            RefsDaily(day: "soon", refs: []).isExpired(at: midnight, localTimeZone: tokyo))
    }

    func testRenameFollowsTheReferenceAndItsOwnTask() throws {
        var daily = try XCTUnwrap(RefsToday(plan: plan()).daily)
        daily.rename(from: Self.app, to: "ref/blogs/renamed.md")

        XCTAssertEqual(daily.refs[0].ref, "ref/blogs/renamed.md")
        XCTAssertEqual(daily.refs[0].task.path, "ref/blogs/renamed.md")
        XCTAssertEqual(daily.refs[1].ref, Self.standing)
    }

    // MARK: Listing

    func testBrowseShowsThreeGroupsInBobsOrder() throws {
        let listing = try listing()

        XCTAssertEqual(
            listing.sections,
            [
                RefsSection(kind: .daily(.open), ids: [Self.app, Self.standing]),
                RefsSection(kind: .daily(.snoozed), ids: [Self.seven]),
                RefsSection(kind: .daily(.closed), ids: [Self.swarm, Self.macro]),
            ])
        XCTAssertEqual(
            listing.sections.map { $0.kind?.title }, ["Now", "Later today", "Earlier today"])
        XCTAssertEqual(listing.order, .daily)
        XCTAssertEqual(listing.totalCount, 5)
        XCTAssertEqual(listing.openCount, 4)
        XCTAssertEqual(listing.dailyRows.count, 5)
        XCTAssertEqual(
            RefsSelectionPolicy.move(
                .nextSection, from: Self.app, in: listing, pageSize: 5), Self.seven)
        XCTAssertEqual(
            RefsSelectionPolicy.move(
                .previousSection, from: Self.app, in: listing, pageSize: 5), Self.swarm)
    }

    func testScopesNarrowBeforeCounting() throws {
        let chats = try listing(scope: .chats)
        XCTAssertEqual(chats.totalCount, 4)
        XCTAssertEqual(chats.openCount, 3)
        XCTAssertEqual(chats.orderedIDs, [Self.standing, Self.seven, Self.swarm, Self.macro])
        XCTAssertNil(chats.dailyRows[Self.app])

        // An empty group has no header.
        let articles = try listing(scope: .articles)
        XCTAssertEqual(
            articles.sections, [RefsSection(kind: .daily(.open), ids: [Self.app])])
        XCTAssertEqual(try listing(scopeFilter: .route("sase")).totalCount, 5)
        XCTAssertEqual(try listing(scopeFilter: .route("elsewhere")).totalCount, 0)
    }

    func testSearchRanksOnlyTodaysPDFsInOneList() throws {
        let daily = try listing(query: "task")
        XCTAssertEqual(daily.mode, .search("task"))
        XCTAssertEqual(daily.sections.map(\.kind), [nil])
        XCTAssertEqual(Set(daily.orderedIDs), [Self.standing, Self.macro])
        XCTAssertEqual(daily.totalCount, 5)
        XCTAssertEqual(daily.dailyRows[Self.macro]?.place, .closed)

        XCTAssertEqual(try listing(query: "nobody linked").orderedIDs, [])
        XCTAssertEqual(
            try listing(query: "nobody linked", order: .ranked).orderedIDs,
            ["ref/papers/not_today.md"])
    }

    func testDailyChangesNothingInOtherViews() throws {
        var bare = RefsToday(plan: try plan())
        bare.daily = nil
        for order in [RefsListOrder.ranked, .newest] {
            for query in ["", "task"] {
                let listing = try listing(query: query, order: order)
                XCTAssertEqual(
                    listing, try self.listing(query: query, order: order, today: bare))
                XCTAssertTrue(listing.dailyRows.isEmpty)
            }
        }
        // No rows for today means no Daily rows, never the whole library.
        XCTAssertEqual(try listing(today: bare).totalCount, 0)
    }

    func testFrozenListingKeepsDailyRows() throws {
        let listing = try listing()
        let refreshed = listing.refreshingContent(availableIDs: Set(listing.orderedIDs)).listing
        XCTAssertEqual(refreshed, listing)
        let trimmed = listing.removing(ids: [Self.app], totalCount: 4, openCount: 3)
        XCTAssertNil(trimmed.dailyRows[Self.app])
        XCTAssertEqual(trimmed.dailyRows.count, 4)
        XCTAssertNotEqual(trimmed, listing)
    }

    // MARK: Captions and explanations

    func testRelationRowNamesItsTaskInPlaceOfTheDate() throws {
        let listing = try listing(query: "swarm")
        let byID = Dictionary(uniqueKeysWithValues: try items().map { ($0.id, $0) })
        let swarm = try XCTUnwrap(byID[Self.swarm])
        let signals = signals(RefsToday(plan: try plan()))

        XCTAssertEqual(
            RefsCaption.caption(
                for: swarm, in: .daily(.closed), signals: signals,
                daily: listing.dailyRows[Self.swarm]),
            "Chat · for “Swarms in SASE Blocks”")
        XCTAssertEqual(
            RefsCaption.caption(for: swarm, in: .daily(.closed), signals: signals),
            "Chat · added yesterday")
        XCTAssertEqual(
            RefsCaption.caption(
                for: try XCTUnwrap(byID[Self.macro]), in: .daily(.closed), signals: signals,
                daily: listing.dailyRows[Self.macro]),
            RefsCaption.caption(
                for: try XCTUnwrap(byID[Self.macro]), in: .today, signals: signals))
    }

    func testSearchHighlightFollowsTheReplacedPhrase() throws {
        let swarm = try XCTUnwrap(try items().first { $0.id == Self.swarm })
        let match = RefsMatch(
            tier: .fuzzy, score: 1,
            breakdown: RefsScoreBreakdown(m: 1, p: 0, w: 0, l: 0, f: 0, r: 0),
            stemRanges: [0..<5]
        )
        let caption = RefsCaption.captionWithMatch(
            for: swarm, in: nil, signals: signals(RefsToday()), match: match,
            daily: row(via: .relation)
        )
        XCTAssertEqual(
            caption.text, "Chat · for “Swarms in SASE Blocks” · swarm_blocks_one_owner")
        let range = try XCTUnwrap(caption.matchRange)
        XCTAssertEqual(String(Array(caption.text)[range]), "swarm")
    }

    func testExplanations() throws {
        let explain = RefsDailyPresentation.explanation
        XCTAssertEqual(explain(row()), "Linked in READ, 3:00–3:25 PM")
        XCTAssertEqual(explain(row(place: .closed, timeRange: nil)), "Linked in READ")
        XCTAssertEqual(
            explain(row(pomodoro: nil)), "Linked in an unnamed Pomodoro, 3:00–3:25 PM")
        XCTAssertEqual(
            explain(
                row(via: .relation, place: .closed, pomodoro: "BUILD", timeRange: "1535-1550")),
            "For “Swarms in SASE Blocks” · BUILD, 3:35–3:50 PM")
        XCTAssertEqual(
            explain(row(place: .snoozed, pomodoro: nil, timeRange: nil, wakeAt: "1900")),
            "Snoozed until 7:00 PM")
        XCTAssertEqual(
            explain(
                row(
                    via: .relation, place: .snoozed, pomodoro: nil, timeRange: nil,
                    wakeAt: "1900")),
            "For “Swarms in SASE Blocks” · snoozed until 7:00 PM")
        XCTAssertEqual(explain(row(via: .relation, title: "")), "Linked in READ, 3:00–3:25 PM")

        // The link explains the row in search too, over the match reason.
        let listing = try listing(query: "swarm")
        let swarm = try XCTUnwrap(try items().first { $0.id == Self.swarm })
        XCTAssertEqual(
            RefsExplanation.whyHere(
                swarm, listing: listing, signals: signals(RefsToday(plan: try plan()))),
            "For “Swarms in SASE Blocks” · BUILD, 3:35–3:50 PM")
    }

    func testTimes() {
        XCTAssertEqual(
            ["0000", "0905", "1200", "2359"].map(RefsDailyPresentation.clock),
            ["12:00 AM", "9:05 AM", "12:00 PM", "11:59 PM"])
        XCTAssertEqual(RefsDailyPresentation.timeRange("1145-1210"), "11:45 AM–12:10 PM")
        XCTAssertEqual(RefsDailyPresentation.timeRange("2350-0010"), "11:50 PM–12:10 AM")
        for bad in ["", "900", "2400", "1260", "١٩٠٠"] {
            XCTAssertNil(RefsDailyPresentation.clock(bad), bad)
        }
        for bad in ["1500", "1500-", "1500-1525-1550"] {
            XCTAssertNil(RefsDailyPresentation.timeRange(bad), bad)
        }
        XCTAssertNil(RefsDailyPresentation.clock(nil))
    }

    // MARK: Pills and messages

    func testPills() {
        func pill(_ row: RefsDailyRef) -> [String] {
            let pill = RefsDailyPresentation.pill(row)
            return [pill.label, pill.accessibilityLabel]
        }
        XCTAssertEqual(pill(row()), ["READ", "Now in READ Pomodoro"])
        XCTAssertEqual(pill(row(pomodoro: nil)), ["NOW", "Now in an unnamed Pomodoro"])
        XCTAssertEqual(
            pill(row(pomodoro: "SOMETHING-LONGER")),
            ["SOMETHING-LO…", "Now in SOMETHING-LONGER Pomodoro"])
        XCTAssertEqual(
            pill(row(place: .closed, pomodoro: "BUILD")), ["BUILD", "Earlier in BUILD Pomodoro"])
        XCTAssertEqual(
            pill(row(place: .closed, pomodoro: "")),
            ["EARLIER", "Earlier in an unnamed Pomodoro"])
        XCTAssertEqual(
            pill(row(place: .snoozed, pomodoro: nil, wakeAt: "1900")),
            ["7:00 PM", "Snoozed until 7:00 PM"])
        XCTAssertEqual(
            pill(row(place: .snoozed, pomodoro: nil)),
            ["LATER", "Snoozed until later today"])
    }

    func testEmptyStates() {
        func message(
            _ query: String = "", state: RefsDailyLoadState = .ready, kind: String? = nil,
            route: String? = nil, total: Int = 0, hidden: Bool = false
        ) -> [String?] {
            let empty = RefsDailyPresentation.emptyState(
                state: state, query: query, kindLabel: kind, route: route, totalCount: total,
                hiddenByScope: hidden)
            return [empty.title, empty.hint]
        }
        let back = "⌘D goes back to your library"
        XCTAssertEqual(message(), ["No PDFs in today's daily note", back])
        XCTAssertEqual(
            message(kind: "Chats", hidden: true), ["No Chats in today's daily note", back])
        XCTAssertEqual(
            message(route: "sase", hidden: true),
            ["Nothing from sase in today's daily note", back])
        XCTAssertEqual(
            message(kind: "Chats", route: "sase", hidden: true),
            ["No Chats from sase in today's daily note", back])
        // A scope is not to blame when nothing is linked at all.
        XCTAssertEqual(message("x", kind: "Chats"), ["No PDFs in today's daily note", back])
        XCTAssertEqual(
            message(" swarm ", kind: "Chats", total: 4),
            ["No daily PDFs match “swarm”", "⌘D searches your library"])
        XCTAssertEqual(
            message("swarm", state: .failed),
            ["Couldn't read today's daily note · ⌘R to retry", nil])
        XCTAssertEqual(RefsDailyPresentation.olderBobBanner, "Daily needs a newer bob")
        XCTAssertEqual(
            RefsDailyPresentation.tokenAccessibilityLabel, "Daily filter. Activate to clear.")
    }

    func testLoadState() {
        func state(_ rows: Bool, _ refreshing: Bool, _ support: RefsDailySupport)
            -> RefsDailyLoadState
        {
            .resolve(hasRowsForToday: rows, isRefreshing: refreshing, support: support)
        }
        XCTAssertEqual(state(true, false, .failed), .ready)
        XCTAssertEqual(state(false, true, .failed), .loading)
        XCTAssertEqual(state(false, false, .unknown), .loading)
        XCTAssertEqual(state(false, false, .failed), .failed)
    }
}
