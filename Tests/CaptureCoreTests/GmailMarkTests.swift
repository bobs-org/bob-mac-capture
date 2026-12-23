import XCTest

@testable import CaptureCore

/// The idle agenda's envelope pills, from the optional `gmail_tasks` object
/// of the `bob walks` report.
final class GmailMarkTests: XCTestCase {
    private let day = "2026-08-28"
    private let locale = Locale(identifier: "en_US_POSIX")

    private func object(_ name: String) throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        return try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    private func walks(_ object: [String: Any]) throws -> WalkAttentionSnapshot {
        try JSONDecoder().decode(
            WalkAttentionSnapshot.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
    }

    private func agenda(_ name: String) throws -> CaptureAgendaSnapshot {
        try JSONDecoder().decode(
            CaptureAgendaSnapshot.self,
            from: JSONSerialization.data(withJSONObject: object(name))
        )
    }

    private func pill(
        _ count: Int = 1,
        label: String = "1 new or replied email task",
        lines: [String] = ["New · Bo — job"]
    ) -> [String: Any] {
        ["count": count, "label": label, "lines": lines]
    }

    private var duePill: [String: Any] {
        pill(
            2, label: "2 email tasks due again",
            lines: ["Stale 2d · Bo — a", "Stale 1d · Cy — b"])
    }

    private func tasks(news: Any = NSNull(), due: Any = NSNull()) -> [String: Any] {
        ["available": true, "news": news, "due": due]
    }

    /// Bob's all-lit report, moved to the agenda fixtures' day, with its
    /// `gmail_tasks` replaced. A nil object is an older bob.
    private func report(_ gmailTasks: Any?, date: String? = nil) throws -> [String: Any] {
        var json = try object("walks-gmail.json")
        json["gmail_tasks"] = gmailTasks
        json["date"] = date ?? day
        return json
    }

    private func marks(_ json: [String: Any], today: String? = nil) throws
        -> [CaptureAgendaGmailMark]
    {
        CaptureAgendaGmailMark.make(walks: try walks(json), today: today ?? day)
    }

    private func keep(count: Int = 3) -> KeepStatusSnapshot {
        KeepStatusSnapshot(
            configured: true,
            indicator: KeepIndicator(
                show: true, tone: .fresh, count: count, reason: "fresh",
                label: "\(count) Google Keep notes to pull",
                lines: ["Google Keep · \(count) notes to pull"]),
            checkedAt: nil,
            localDay: day,
            readDay: day,
            reason: "fresh"
        )
    }

    // MARK: - Decoding

    func testReportDecodesBobsPillsBesideTheWalks() throws {
        let json = try object("walks-gmail.json")
        let snapshot = try walks(json)
        XCTAssertEqual(snapshot.schemaVersion, 1)
        XCTAssertEqual(snapshot.walks.map(\.family), [.review, .lanes, .bank])
        XCTAssertEqual(snapshot.agentWalk?.family, .agents)

        let expected = try XCTUnwrap(json["gmail_tasks"] as? [String: Any])
        let tasks = try XCTUnwrap(snapshot.gmailTasks)
        XCTAssertTrue(tasks.available)
        for (key, pill) in [("news", tasks.news), ("due", tasks.due)] {
            let pill = try XCTUnwrap(pill, key)
            let bob = try XCTUnwrap(expected[key] as? [String: Any], key)
            XCTAssertEqual(pill.count, bob["count"] as? Int, key)
            XCTAssertEqual(pill.label, bob["label"] as? String, key)
            XCTAssertEqual(pill.lines, bob["lines"] as? [String], key)
        }
    }

    func testOlderBobReportsHaveNoPills() throws {
        for name in ["walks-all.json", "walks-agents.json", "walks-today-over.json"] {
            let json = try object(name)
            XCTAssertNil(json["gmail_tasks"], name)
            let snapshot = try walks(json)
            XCTAssertNil(snapshot.gmailTasks, name)
            let date = try XCTUnwrap(snapshot.date, name)
            XCTAssertTrue(try marks(json, today: date).isEmpty, name)
            XCTAssertFalse(
                CaptureAgendaPresentation.makeWalkMarks(walks: snapshot, today: date).isEmpty, name)
        }
    }

    func testMalformedObjectHidesOnlyThePills() throws {
        let siblings = try walks(report(nil))
        let malformed: [(String, Any)] = [
            ("null", NSNull()),
            ("string", "news"),
            ("array", [1, 2]),
            ("empty object", [String: Any]()),
            ("count string", tasks(news: ["count": "1", "label": "x", "lines": [String]()])),
            ("no label", tasks(news: ["count": 1, "lines": [String]()])),
            ("no lines", tasks(news: ["count": 1, "label": "x"])),
        ]
        for (name, value) in malformed {
            let json = try report(value)
            XCTAssertEqual(try walks(json).walks, siblings.walks, name)
            XCTAssertEqual(try walks(json).agentWalk, siblings.agentWalk, name)
            XCTAssertTrue(try marks(json).isEmpty, name)
        }
    }

    // MARK: - Marks

    func testEachPillShowsAloneTogetherAndNotAtAll() throws {
        XCTAssertEqual(
            try marks(report(tasks(news: pill()))),
            [
                CaptureAgendaGmailMark(
                    kind: .news, count: 1, label: "1 new or replied email task",
                    help: ["1 new or replied email task", "New · Bo — job"])
            ])
        XCTAssertEqual(
            try marks(report(tasks(due: duePill))),
            [
                CaptureAgendaGmailMark(
                    kind: .due, count: 2, label: "2 email tasks due again",
                    help: ["2 email tasks due again", "Stale 2d · Bo — a", "Stale 1d · Cy — b"])
            ])
        let both = try marks(report(tasks(news: pill(), due: duePill)))
        XCTAssertEqual(both.map(\.kind), [.news, .due])
        XCTAssertEqual(both.map(\.count), [1, 2])
        XCTAssertTrue(try marks(report(tasks())).isEmpty)
    }

    func testUnavailableOrUnusablePillsAreHidden() throws {
        let unavailable: [String: Any] = [
            "available": false, "reason": "unreadable vault", "news": NSNull(), "due": NSNull(),
        ]
        XCTAssertTrue(try marks(report(unavailable)).isEmpty)
        // `available` decides, even over a pill that should not be there.
        XCTAssertTrue(
            try marks(report(tasks(news: pill()).merging(["available": false]) { $1 })).isEmpty)
        for (name, bad) in [
            ("zero", pill(0)), ("negative", pill(-1)), ("blank label", pill(label: " \n")),
        ] {
            XCTAssertEqual(
                try marks(report(tasks(news: bad, due: duePill))).map(\.kind), [.due], name)
        }
    }

    func testCountIsBobsNumberVerbatim() throws {
        // Swift never counts the lines or reads the label.
        XCTAssertEqual(try marks(report(tasks(news: pill(9)))).first?.count, 9)
    }

    func testAnotherDaysReportHasNoPills() throws {
        let lit = tasks(news: pill(), due: duePill)
        XCTAssertTrue(try marks(report(lit, date: "2026-08-27")).isEmpty)
        var undated = try report(lit)
        undated["date"] = nil
        XCTAssertTrue(try marks(undated).isEmpty)
        XCTAssertTrue(CaptureAgendaGmailMark.make(walks: nil, today: day).isEmpty)
    }

    // MARK: - Title row

    func testVoiceOverReadsTheVisualOrder() throws {
        let presentation = CaptureAgendaPresentation(
            snapshot: try agenda("agenda-today-over.json"),
            today: day,
            now: nil,
            locale: locale,
            walks: try walks(report(tasks(news: pill(), due: duePill))),
            keep: keep()
        )
        XCTAssertEqual(presentation.gmailMarks.map(\.kind), [.news, .due])
        XCTAssertEqual(presentation.titleRow.gmailMarks, presentation.gmailMarks)
        let spoken = try XCTUnwrap(presentation.titleRow.accessibilityLabel)
        XCTAssertTrue(spoken.contains("Walks needing attention: "), spoken)
        // Only the count is read, not the tasks in the hover text.
        XCTAssertTrue(
            spoken.hasSuffix(
                ", 3 Google Keep notes to pull, 1 new or replied email task, "
                    + "2 email tasks due again"), spoken)
    }

    func testPillsShowAloneAndWhileTheAgendaIsLoading() throws {
        let json: [String: Any] = [
            "schema_version": 1, "date": day, "walks": [Any](),
            "gmail_tasks": tasks(news: pill()),
        ]
        let loading = CaptureAgendaPresentation.loading(today: day, walks: try walks(json))
        XCTAssertEqual(loading.gmailMarks.map(\.kind), [.news])
        XCTAssertEqual(loading.titleRow.gmailMarks, loading.gmailMarks)
        XCTAssertTrue(loading.titleRow.walkMarks.isEmpty)
        XCTAssertTrue(loading.titleRow.key.hasAccessory)
        XCTAssertEqual(
            loading.titleRow.accessibilityLabel?.hasSuffix("1 new or replied email task"), true)

        let bare = CaptureAgendaPresentation.loading(today: day, walks: nil)
        XCTAssertTrue(bare.titleRow.gmailMarks.isEmpty)
        XCTAssertFalse(bare.titleRow.key.hasAccessory)
    }

    func testEveryChangeReachesTheMeasuredRowKey() throws {
        let agenda = try agenda("agenda-current.json")
        func key(_ gmailTasks: [String: Any]) throws -> CaptureAgendaRowKey {
            CaptureAgendaPresentation(
                snapshot: agenda, today: day, walks: try walks(report(gmailTasks))
            ).titleRow.key
        }
        let one = try key(tasks(news: pill()))
        XCTAssertEqual(one, try key(tasks(news: pill())))
        XCTAssertNotEqual(one, try key(tasks()))
        XCTAssertNotEqual(one, try key(tasks(news: pill(2))))
        XCTAssertNotEqual(one, try key(tasks(due: pill())))
        XCTAssertNotEqual(one, try key(tasks(news: pill(), due: duePill)))
    }
}
