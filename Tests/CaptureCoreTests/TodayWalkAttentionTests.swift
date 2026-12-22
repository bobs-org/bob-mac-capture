import XCTest

@testable import CaptureCore

/// The idle agenda's `t` mark: Bob's Today link excess from the saved
/// agenda (`capture-pomodoros --tasks` `today_walk`), merged with the
/// independent `s`/`w`/`b` walks report.
final class TodayWalkAttentionTests: XCTestCase {
    private let day = "2026-08-28"
    private let locale = Locale(identifier: "en_US_POSIX")

    private func fixtureData(_ name: String) throws -> Data {
        try Data(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/\(name)")
        )
    }

    private func object(_ name: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: fixtureData(name)) as? [String: Any])
    }

    private func agenda(_ object: [String: Any]) throws -> CaptureAgendaSnapshot {
        try JSONDecoder().decode(
            CaptureAgendaSnapshot.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
    }

    private func walks(_ object: [String: Any]) throws -> WalkAttentionSnapshot {
        try JSONDecoder().decode(
            WalkAttentionSnapshot.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
    }

    /// The over-cap agenda fixture with its Today object and links meter
    /// replaced. A nil Today object is an older bob, or a calm day.
    private func agendaObject(
        links: Int,
        cap: Int,
        todayWalk: Any?,
        date: String? = nil
    ) throws -> [String: Any] {
        var json = try object("agenda-today-over.json")
        json["today_walk"] = todayWalk
        json["date"] = date ?? day
        json["plan_budget"] = [
            "status": links > cap ? "over" : "ok",
            "links": ["count": links, "cap": cap, "over": links > cap],
        ]
        return json
    }

    private func todayWalk(links: Int, cap: Int, excess: Int) -> [String: Any] {
        [
            "family": "t",
            "name": "today",
            "available": true,
            "attention": true,
            "tier": "over",
            "label": "Today: \(links)/\(cap) links · \(excess) over limit",
            "counts": ["links": links, "cap": cap, "excess": excess],
        ]
    }

    private func present(
        _ snapshot: CaptureAgendaSnapshot,
        today: String? = nil,
        isStale: Bool = false,
        walks: WalkAttentionSnapshot? = nil
    ) -> CaptureAgendaPresentation {
        CaptureAgendaPresentation(
            snapshot: snapshot,
            today: today ?? day,
            now: nil,
            locale: locale,
            isStale: isStale,
            walks: walks
        )
    }

    /// The mark is lit exactly when the badge beside it is red.
    private func assertMarkMatchesBadge(
        _ presentation: CaptureAgendaPresentation,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let red = presentation.planBudgetRow?.planBudget?.today.tone == .red
        XCTAssertEqual(
            presentation.walkMarks.contains { $0.family == "t" }, red, message,
            file: file, line: line)
    }

    // MARK: - Decoding

    func testSavedAgendaDecodesBobsTodayObject() throws {
        let snapshot = try agenda(object("agenda-today-over.json"))
        let today = try XCTUnwrap(snapshot.todayWalk)
        XCTAssertEqual(today.family, .today)
        XCTAssertEqual(today.family.letter, "t")
        XCTAssertEqual(today.name, "today")
        XCTAssertTrue(today.available)
        XCTAssertTrue(today.attention)
        XCTAssertEqual(today.tier, "over")
        XCTAssertEqual(today.label, "Today: 4/2 links · 2 over limit")
        XCTAssertEqual(today.count, 2)
        XCTAssertEqual(today.meter, WalkAttentionLinkMeter(links: 4, cap: 2))
        XCTAssertNil(today.reason)
    }

    func testOtherFamiliesCarryNoLinkMeter() throws {
        let snapshot = try walks([
            "walks": [
                ["family": "w", "counts": ["excess": 3, "links": 4, "cap": 2]]
            ]
        ])
        XCTAssertEqual(snapshot.walks[0].count, 3)
        XCTAssertNil(snapshot.walks[0].meter)
    }

    func testMalformedTodayObjectLeavesTheAgendaUsable() throws {
        let intact = try agenda(object("agenda-today-over.json"))
        let malformed: [(String, Any)] = [
            ("null", NSNull()),
            ("string", "over"),
            ("number", 2),
            ("array", [1, 2]),
            ("empty object", [String: Any]()),
            ("wrong field types", ["family": "t", "available": "yes", "attention": 1]),
            (
                "counts string",
                todayWalk(links: 4, cap: 2, excess: 2).merging(["counts": "2"]) { $1 }
            ),
            (
                "excess string",
                todayWalk(links: 4, cap: 2, excess: 2)
                    .merging(["counts": ["links": 4, "cap": 2, "excess": "2"]]) { $1 }
            ),
        ]
        for (name, value) in malformed {
            let snapshot = try agenda(agendaObject(links: 4, cap: 2, todayWalk: value))
            XCTAssertEqual(snapshot.pomodoros, intact.pomodoros, name)
            XCTAssertEqual(snapshot.planBudget, intact.planBudget, name)
            let presentation = present(snapshot)
            XCTAssertEqual(presentation.state, .agenda, name)
            XCTAssertNotNil(presentation.planBudgetRow, name)
            XCTAssertTrue(presentation.walkMarks.isEmpty, name)
        }
    }

    // MARK: - Merge

    func testAllFourMarksShowInSelectorOrder() throws {
        let presentation = present(
            try agenda(object("agenda-today-over.json")),
            walks: try walks(object("walks-today-over.json"))
        )
        XCTAssertEqual(presentation.walkMarks.map(\.family), ["s", "t", "w", "b"])
        XCTAssertEqual(presentation.walkMarks.map(\.count), [2, 2, 1, 1])
        XCTAssertEqual(presentation.walkMarks.map(\.tier), ["next", "over", "over", "waiting"])
        XCTAssertEqual(presentation.titleRow.walkMarks, presentation.walkMarks)
        XCTAssertTrue(
            try XCTUnwrap(presentation.titleRow.accessibilityLabel).hasSuffix(
                "Walks needing attention: Review: 2 due · 2 commitments — NEXT first; "
                    + "Today: 4/2 links · 2 over limit; Lanes over limit: NEXT 2/1; "
                    + "Bank: 1 waiting · oldest Fri Aug 28"
            )
        )
        assertMarkMatchesBadge(presentation)
    }

    func testClearingOnlyTodayLeavesItsSiblingsAlone() throws {
        let report = try walks(object("walks-today-over.json"))
        let lit = present(try agenda(object("agenda-today-over.json")), walks: report)
        let calm = present(
            try agenda(agendaObject(links: 2, cap: 2, todayWalk: nil)), walks: report)
        XCTAssertEqual(calm.walkMarks.map(\.family), ["s", "w", "b"])
        XCTAssertEqual(calm.walkMarks, lit.walkMarks.filter { $0.family != "t" })
        assertMarkMatchesBadge(calm)
    }

    func testTodayDoesNotNeedAWalksReport() throws {
        let snapshot = try agenda(object("agenda-today-over.json"))
        var yesterday = try object("walks-today-over.json")
        yesterday["date"] = "2026-08-27"
        var undated = try object("walks-today-over.json")
        undated["date"] = nil
        let reports: [(String, WalkAttentionSnapshot?)] = [
            ("loading, unsupported, or failed", nil),
            ("previous day", try walks(yesterday)),
            ("undated", try walks(undated)),
            ("no families", try walks(["date": day, "walks": [Any]()])),
        ]
        for (name, report) in reports {
            let presentation = present(snapshot, walks: report)
            XCTAssertEqual(presentation.walkMarks.map(\.family), ["t"], name)
            XCTAssertEqual(presentation.walkMarks.first?.count, 2, name)
        }
    }

    func testAgendaFromAnotherDayHasNoTodayMark() throws {
        let snapshot = try agenda(object("agenda-today-over.json"))
        let rolledOver = present(snapshot, today: "2026-08-29")
        XCTAssertEqual(rolledOver.state, .loading)
        XCTAssertTrue(rolledOver.walkMarks.isEmpty)
        XCTAssertNil(rolledOver.planBudgetRow)

        var undated = try object("agenda-today-over.json")
        undated["date"] = nil
        XCTAssertTrue(present(try agenda(undated)).walkMarks.isEmpty)

        // T7: the next day's own budget lights its own mark.
        let next = try agenda(
            agendaObject(
                links: 3, cap: 1, todayWalk: todayWalk(links: 3, cap: 1, excess: 2),
                date: "2026-08-29"))
        XCTAssertEqual(
            present(next, today: "2026-08-29").walkMarks.map(\.label),
            ["Today: 3/1 links · 2 over limit"])
    }

    func testPendingAgendaHasNoTodayMark() throws {
        let loading = CaptureAgendaPresentation.loading(
            today: day,
            walks: try walks(object("walks-today-over.json"))
        )
        XCTAssertNil(loading.planBudgetRow)
        XCTAssertEqual(loading.walkMarks.map(\.family), ["s", "w", "b"])
    }

    func testStaleSameDayAgendaKeepsTheMarkAndBadgeTogether() throws {
        let presentation = present(
            try agenda(object("agenda-today-over.json")), isStale: true)
        XCTAssertTrue(presentation.isStale)
        XCTAssertEqual(presentation.walkMarks.map(\.family), ["t"])
        XCTAssertEqual(presentation.planBudgetRow?.planBudget?.today.text, "TODAY 4/2")
        assertMarkMatchesBadge(presentation)
    }

    func testWalksReportNeverSuppliesTheTodayMark() throws {
        var future = try object("walks-today-over.json")
        var families = try XCTUnwrap(future["walks"] as? [[String: Any]])
        families.insert(todayWalk(links: 40, cap: 2, excess: 38), at: 0)
        families.append(todayWalk(links: 50, cap: 2, excess: 48))
        future["walks"] = families
        let report = try walks(future)

        // A red agenda keeps its own single mark, whatever the late report says.
        let lit = present(try agenda(object("agenda-today-over.json")), walks: report)
        XCTAssertEqual(lit.walkMarks.map(\.family), ["s", "t", "w", "b"])
        XCTAssertEqual(lit.walkMarks[1].label, "Today: 4/2 links · 2 over limit")
        XCTAssertEqual(lit.walkMarks[1].count, 2)

        // A calm agenda stays calm.
        let calm = present(
            try agenda(agendaObject(links: 2, cap: 2, todayWalk: nil)), walks: report)
        XCTAssertEqual(calm.walkMarks.map(\.family), ["s", "w", "b"])
    }

    func testOlderBobKeepsTheThreeMarkAgenda() throws {
        // Both inputs predate `today_walk`.
        var current = try object("agenda-current.json")
        XCTAssertNil(current["today_walk"])
        var report = try object("walks-all.json")
        XCTAssertNil(report["today_walk"])
        report["date"] = day
        let presentation = present(try agenda(current), walks: try walks(report))
        XCTAssertEqual(presentation.walkMarks.map(\.family), ["s", "w", "b"])
        XCTAssertEqual(presentation.walkMarks.map(\.count), [16, 1, 3])

        // An older bob's red badge alone invents nothing.
        current["plan_budget"] = [
            "status": "over", "links": ["count": 12, "cap": 10, "over": true],
        ]
        let red = present(try agenda(current), walks: try walks(report))
        XCTAssertEqual(red.planBudgetRow?.planBudget?.today.tone, .red)
        XCTAssertEqual(red.walkMarks, presentation.walkMarks)
    }

    func testIncompleteOrMismatchedTodayObjectShowsNoMark() throws {
        let good = todayWalk(links: 4, cap: 2, excess: 2)
        func changed(_ changes: [String: Any]) -> [String: Any] {
            good.merging(changes) { $1 }
        }
        XCTAssertEqual(
            present(try agenda(agendaObject(links: 4, cap: 2, todayWalk: good)))
                .walkMarks.map(\.family), ["t"])
        let rejected: [(String, [String: Any])] = [
            ("unavailable", changed(["available": false])),
            ("calm", changed(["attention": false])),
            ("no tier", changed(["tier": NSNull()])),
            ("other tier", changed(["tier": "waiting"])),
            ("no label", changed(["label": NSNull()])),
            ("empty label", changed(["label": ""])),
            ("blank label", changed(["label": "  \n"])),
            ("unknown family", changed(["family": "zzz"])),
            ("another family", changed(["family": "w"])),
            ("zero excess", changed(["counts": ["links": 4, "cap": 2, "excess": 0]])),
            ("negative excess", changed(["counts": ["links": 4, "cap": 2, "excess": -1]])),
            ("no excess", changed(["counts": ["links": 4, "cap": 2]])),
            ("no meter", changed(["counts": ["excess": 2]])),
            ("other links", changed(["counts": ["links": 5, "cap": 2, "excess": 3]])),
            ("other cap", changed(["counts": ["links": 4, "cap": 3, "excess": 1]])),
        ]
        for (name, value) in rejected {
            let snapshot = try agenda(agendaObject(links: 4, cap: 2, todayWalk: value))
            XCTAssertTrue(present(snapshot).walkMarks.isEmpty, name)
        }
        // No saved meter to agree with.
        var unbudgeted = try agendaObject(links: 4, cap: 2, todayWalk: good)
        unbudgeted["plan_budget"] = nil
        XCTAssertTrue(present(try agenda(unbudgeted)).walkMarks.isEmpty)
    }

    /// A lit object whose meter matches the saved badge but is not over its
    /// cap contradicts itself. The badge keeps its own tone and `t` is quiet.
    func testContradictoryExcessStaysQuietUnlessTheBadgeIsRed() throws {
        let report = try walks(object("walks-today-over.json"))
        let cases: [(name: String, links: Int, cap: Int, tone: WorkBadgeTone?, text: String)] = [
            ("at cap", 10, 10, .magenta, "TODAY 10/10"),
            ("below cap", 9, 10, .orange, "TODAY 9/10"),
            ("empty", 0, 10, .grey, "TODAY 0/10"),
            ("negative count", -1, 10, nil, "TODAY –"),
            ("zero cap", 0, 0, nil, "TODAY –"),
            ("links over a zero cap", 12, 0, nil, "TODAY –"),
            ("negative cap", 12, -1, nil, "TODAY –"),
        ]
        for (name, links, cap, tone, text) in cases {
            var walk = todayWalk(links: links, cap: cap, excess: 2)
            walk["label"] = "Today"
            let snapshot = try agenda(agendaObject(links: links, cap: cap, todayWalk: walk))
            XCTAssertEqual(
                snapshot.todayWalk?.meter, WalkAttentionLinkMeter(links: links, cap: cap), name)
            XCTAssertEqual(snapshot.todayWalk?.count, 2, name)

            let alone = present(snapshot)
            XCTAssertEqual(alone.state, .agenda, name)
            XCTAssertEqual(alone.planBudgetRow?.planBudget?.today.tone, tone, name)
            XCTAssertEqual(alone.planBudgetRow?.planBudget?.today.text, text, name)
            XCTAssertTrue(alone.walkMarks.isEmpty, name)
            XCTAssertFalse(
                alone.titleRow.accessibilityLabel?.contains("Walks needing attention") ?? false,
                name)
            assertMarkMatchesBadge(alone, name)

            let merged = present(snapshot, walks: report)
            XCTAssertEqual(merged.walkMarks.map(\.family), ["s", "w", "b"], name)
            XCTAssertTrue(
                try XCTUnwrap(merged.titleRow.accessibilityLabel).hasSuffix(
                    "Walks needing attention: Review: 2 due · 2 commitments — NEXT first; "
                        + "Lanes over limit: NEXT 2/1; Bank: 1 waiting · oldest Fri Aug 28"
                ),
                name)
        }
    }

    func testExcessIsBobsNumberVerbatim() throws {
        // Swift never recomputes the count from the meter.
        let snapshot = try agenda(
            agendaObject(links: 12, cap: 10, todayWalk: todayWalk(links: 12, cap: 10, excess: 7)))
        XCTAssertEqual(present(snapshot).walkMarks.first?.count, 7)
    }

    // MARK: - Transitions

    func testRedThenChangedRedThenAtCap() throws {
        let eleven = todayWalk(links: 11, cap: 10, excess: 1)
        let twelve = todayWalk(links: 12, cap: 10, excess: 2)
        let one = present(try agenda(agendaObject(links: 11, cap: 10, todayWalk: eleven)))
        let two = present(try agenda(agendaObject(links: 12, cap: 10, todayWalk: twelve)))
        let full = present(try agenda(agendaObject(links: 10, cap: 10, todayWalk: nil)))

        XCTAssertEqual(one.walkMarks.map(\.count), [1])
        XCTAssertEqual(one.walkMarks.map(\.label), ["Today: 11/10 links · 1 over limit"])
        XCTAssertEqual(two.walkMarks.map(\.count), [2])
        XCTAssertEqual(two.walkMarks.map(\.label), ["Today: 12/10 links · 2 over limit"])
        XCTAssertTrue(full.walkMarks.isEmpty)
        XCTAssertEqual(full.planBudgetRow?.planBudget?.today.tone, .magenta)
        XCTAssertEqual(
            [one, two, full].map { $0.titleRow.accessibilityLabel?.contains("Today: ") },
            [true, true, false])
        XCTAssertEqual(Set([one, two, full].map(\.titleRow.key)).count, 3)
        for state in [one, two, full] {
            assertMarkMatchesBadge(state)
        }
    }

    func testCountAloneChangesTheMeasuredRowKey() throws {
        func key(excess: Int) throws -> CaptureAgendaRowKey {
            var walk = todayWalk(links: 12, cap: 10, excess: excess)
            walk["label"] = "Today"
            return present(try agenda(agendaObject(links: 12, cap: 10, todayWalk: walk)))
                .titleRow.key
        }
        XCTAssertEqual(try key(excess: 2), try key(excess: 2))
        XCTAssertNotEqual(try key(excess: 2), try key(excess: 3))
    }

    // MARK: - Shared vectors

    /// Bob's T1–T7 vectors: `capture-pomodoros --tasks` emits `today_walk`
    /// exactly as recorded when lit and omits it otherwise.
    func testSharedTodayVectorsMatchTheBadge() throws {
        let vectors = try XCTUnwrap(
            object("today-attention.json")["vectors"] as? [[String: Any]])
        XCTAssertEqual(
            vectors.compactMap { $0["id"] as? String },
            ["T1", "T2", "T3", "T4", "T5", "T6", "T7"])
        var steps = 0
        for vector in vectors {
            let id = try XCTUnwrap(vector["id"] as? String)
            for step in try XCTUnwrap(vector["steps"] as? [[String: Any]]) {
                steps += 1
                let name = "\(id) \(step["name"] ?? "")"
                let expected = try XCTUnwrap(step["today_walk"] as? [String: Any], name)
                let lit = try XCTUnwrap(expected["attention"] as? Bool, name)
                let counts = expected["counts"] as? [String: Int]
                var json = try agendaObject(
                    links: counts?["links"] ?? 0,
                    cap: counts?["cap"] ?? 0,
                    todayWalk: lit ? expected : nil)
                if counts == nil {
                    json["plan_budget"] = nil
                }
                let presentation = present(try agenda(json))
                XCTAssertEqual(
                    presentation.walkMarks.map(\.label),
                    lit ? [try XCTUnwrap(expected["label"] as? String)] : [], name)
                XCTAssertEqual(
                    presentation.walkMarks.map(\.count), lit ? [counts?["excess"]] : [], name)
                assertMarkMatchesBadge(presentation, name)

                // An unlit object, if a future bob sends one, stays quiet too.
                json["today_walk"] = expected
                XCTAssertEqual(
                    present(try agenda(json)).walkMarks, presentation.walkMarks, name)
            }
        }
        XCTAssertGreaterThan(steps, 15)
    }
}
