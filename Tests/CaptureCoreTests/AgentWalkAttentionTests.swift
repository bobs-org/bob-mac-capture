import XCTest

@testable import CaptureCore

/// The idle agenda's `a` mark: the open tasks whose agent is waiting, from
/// the optional `agent_walk` object of the independent `bob walks` report.
final class AgentWalkAttentionTests: XCTestCase {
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

    /// Bob's all-lit report, moved to the agenda fixtures' day, with its
    /// `agent_walk` replaced. A nil object is an older bob.
    private func report(agentWalk: Any?, date: String? = nil) throws -> [String: Any] {
        var json = try object("walks-agents.json")
        json["agent_walk"] = agentWalk
        json["date"] = date ?? day
        return json
    }

    private func agentWalk(
        tier: String = "needs_you",
        label: String = "Agents: 1 needs you · 1 failed · 3 to review",
        tasks: Int = 5
    ) -> [String: Any] {
        [
            "family": "a",
            "name": "agents",
            "available": true,
            "attention": true,
            "tier": tier,
            "label": label,
            "counts": ["tasks": tasks, "needs_you": 1, "failed": 1, "review": 3],
        ]
    }

    private func marks(_ json: [String: Any], today: String? = nil) throws
        -> [CaptureAgendaWalkMark]
    {
        CaptureAgendaPresentation.makeWalkMarks(walks: try walks(json), today: today ?? day)
    }

    // MARK: - Decoding

    func testReportDecodesBobsAgentObjectBesideTheWalksArray() throws {
        let snapshot = try walks(object("walks-agents.json"))
        XCTAssertEqual(snapshot.schemaVersion, 1)
        XCTAssertEqual(snapshot.walks.map(\.family), [.review, .lanes, .bank])
        let agents = try XCTUnwrap(snapshot.agentWalk)
        XCTAssertEqual(agents.family, .agents)
        XCTAssertEqual(agents.family.letter, "a")
        XCTAssertEqual(agents.name, "agents")
        XCTAssertTrue(agents.available)
        XCTAssertTrue(agents.attention)
        XCTAssertEqual(agents.tier, "needs_you")
        XCTAssertEqual(agents.label, "Agents: 1 needs you · 1 failed · 3 to review")
        XCTAssertEqual(agents.count, 5)
        XCTAssertNil(agents.meter)
        XCTAssertNil(agents.reason)
    }

    func testOlderBobReportsHaveNoAgentObject() throws {
        for name in [
            "walks-all.json", "walks-clear.json", "walks-bank-unavailable.json",
            "walks-today-over.json",
        ] {
            let json = try object(name)
            XCTAssertNil(json["agent_walk"], name)
            let snapshot = try walks(json)
            XCTAssertNil(snapshot.agentWalk, name)
            let date = try XCTUnwrap(snapshot.date, name)
            XCTAssertFalse(try marks(json, today: date).contains { $0.family == "a" }, name)
        }
    }

    func testMalformedAgentObjectLeavesTheSiblingsIntact() throws {
        let siblings = try walks(report(agentWalk: nil)).walks
        let malformed: [(String, Any)] = [
            ("null", NSNull()),
            ("string", "needs_you"),
            ("number", 5),
            ("array", [1, 2]),
            ("empty object", [String: Any]()),
            ("wrong field types", ["family": "a", "available": "yes", "attention": 1]),
            ("counts string", agentWalk().merging(["counts": "5"]) { $1 }),
            ("tasks string", agentWalk().merging(["counts": ["tasks": "5"]]) { $1 }),
        ]
        for (name, value) in malformed {
            let json = try report(agentWalk: value)
            XCTAssertEqual(try walks(json).walks, siblings, name)
            XCTAssertEqual(try marks(json).map(\.family), ["s", "w", "b"], name)
        }
    }

    // MARK: - Presentation

    func testAllFiveMarksShowInSelectorOrder() throws {
        let presentation = CaptureAgendaPresentation(
            snapshot: try agenda("agenda-today-over.json"),
            today: day,
            now: nil,
            locale: locale,
            walks: try walks(report(agentWalk: agentWalk()))
        )
        XCTAssertEqual(presentation.walkMarks.map(\.family), ["s", "t", "w", "a", "b"])
        XCTAssertEqual(presentation.walkMarks.map(\.count), [4, 2, 2, 5, 1])
        XCTAssertEqual(
            presentation.walkMarks.map(\.tier), ["new", "over", "over", "needs_you", "waiting"])
        XCTAssertEqual(presentation.titleRow.walkMarks, presentation.walkMarks)
        XCTAssertTrue(
            try XCTUnwrap(presentation.titleRow.accessibilityLabel).hasSuffix(
                "Walks needing attention: Review: 4 due · 4 commitments — NEW first; "
                    + "Today: 4/2 links · 2 over limit; Lanes over limit: NEXT 3/1; "
                    + "Agents: 1 needs you · 1 failed · 3 to review; "
                    + "Bank: 1 waiting · oldest Tue Nov 17"
            )
        )
    }

    func testAgentMarkShowsWhileTheAgendaIsLoading() throws {
        let loading = CaptureAgendaPresentation.loading(
            today: day, walks: try walks(report(agentWalk: agentWalk())))
        XCTAssertEqual(loading.titleRow.walkMarks.map(\.family), ["s", "w", "a", "b"])
    }

    func testEachTierKeepsBobsLabelAndHasItsHue() throws {
        let red = WorkBadgeTone.red
        let green = WorkBadgeTone.green
        let expected: [(tier: String, label: String, tasks: Int, light: String?, dark: String?)] = [
            ("needs_you", "Agents: 2 need you", 2, nil, nil),
            ("failed", "Agents: 1 failed", 1, red.lightHex, red.darkHex),
            ("review", "Agents: 3 to review", 3, green.lightHex, green.darkHex),
        ]
        for (tier, label, tasks, light, dark) in expected {
            let json = try report(agentWalk: agentWalk(tier: tier, label: label, tasks: tasks))
            let mark = try XCTUnwrap(marks(json).first { $0.family == "a" }, tier)
            XCTAssertEqual(
                mark, CaptureAgendaWalkMark(family: "a", tier: tier, label: label, count: tasks))
            // The view paints the system accent for a nil hue.
            XCTAssertEqual(WalkAttentionTone.lightHex(for: tier), light, tier)
            XCTAssertEqual(WalkAttentionTone.darkHex(for: tier), dark, tier)
        }
    }

    func testIncompleteAgentObjectHidesOnlyItsOwnMark() throws {
        func changed(_ changes: [String: Any]) -> [String: Any] {
            agentWalk().merging(changes) { $1 }
        }
        let rejected: [(String, [String: Any])] = [
            ("unavailable", changed(["available": false])),
            ("calm", changed(["attention": false])),
            ("no tier", changed(["tier": NSNull()])),
            ("unknown tier", changed(["tier": "declined"])),
            ("another family's tier", changed(["tier": "over"])),
            ("no label", changed(["label": NSNull()])),
            ("blank label", changed(["label": "  \n"])),
            ("unknown family", changed(["family": "zzz"])),
            ("another family", changed(["family": "s"])),
            ("no family", changed(["family": NSNull()])),
            ("no counts", changed(["counts": NSNull()])),
            ("no tasks", changed(["counts": ["needs_you": 1, "failed": 1, "review": 3]])),
            ("zero tasks", changed(["counts": ["tasks": 0]])),
            ("negative tasks", changed(["counts": ["tasks": -1]])),
        ]
        for (name, value) in rejected {
            XCTAssertEqual(
                try marks(report(agentWalk: value)).map(\.family), ["s", "w", "b"], name)
        }
    }

    func testCountIsBobsNumberVerbatim() throws {
        // Swift never adds up the states.
        XCTAssertEqual(
            try marks(report(agentWalk: agentWalk(tasks: 9))).first { $0.family == "a" }?.count, 9)
    }

    func testAnotherDaysReportHasNoAgentMark() throws {
        let json = try report(agentWalk: agentWalk(), date: "2026-08-27")
        XCTAssertTrue(try marks(json).isEmpty)
        var undated = json
        undated["date"] = nil
        XCTAssertTrue(try marks(undated).isEmpty)
        XCTAssertNil(CaptureAgendaPresentation.makeAgentWalkMark(walks: nil, today: day))
    }

    func testWalksArrayNeverSuppliesTheAgentMark() throws {
        var future = try report(agentWalk: agentWalk(tasks: 5))
        var families = try XCTUnwrap(future["walks"] as? [[String: Any]])
        families.insert(agentWalk(tasks: 40), at: 0)
        families.append(agentWalk(tasks: 50))
        future["walks"] = families
        let lit = try marks(future)
        XCTAssertEqual(lit.map(\.family), ["s", "w", "a", "b"])
        XCTAssertEqual(lit[2].count, 5)

        future["agent_walk"] = nil
        XCTAssertEqual(try marks(future).map(\.family), ["s", "w", "b"])
    }

    func testAnUnavailableSiblingLeavesTheAgentMarkAlone() throws {
        var json = try object("walks-bank-unavailable.json")
        json["date"] = day
        json["agent_walk"] = agentWalk()
        XCTAssertEqual(try marks(json).map(\.family), ["a"])
    }

    func testCountAloneChangesTheSnapshotAndTheMeasuredRowKey() throws {
        let agenda = try agenda("agenda-current.json")
        func snapshot(tasks: Int) throws -> WalkAttentionSnapshot {
            try walks(report(agentWalk: agentWalk(label: "Agents", tasks: tasks)))
        }
        func key(tasks: Int) throws -> CaptureAgendaRowKey {
            CaptureAgendaPresentation(
                snapshot: agenda, today: day, walks: try snapshot(tasks: tasks)
            ).titleRow.key
        }
        XCTAssertNotEqual(try snapshot(tasks: 4), try snapshot(tasks: 5))
        XCTAssertEqual(try key(tasks: 5), try key(tasks: 5))
        XCTAssertNotEqual(try key(tasks: 4), try key(tasks: 5))
    }

    // MARK: - Shared vectors

    /// Bob's A1–A16 vectors: the mark repeats each expected `agent_walk`
    /// object and never disturbs its siblings.
    func testSharedAgentVectorsMatchTheMark() throws {
        let vectors = try XCTUnwrap(
            object("agent-attention.json")["vectors"] as? [[String: Any]])
        XCTAssertEqual(
            vectors.compactMap { $0["id"] as? String }, (1...16).map { "A\($0)" })
        let siblings = try marks(report(agentWalk: nil))
        var steps = 0
        for vector in vectors {
            let id = try XCTUnwrap(vector["id"] as? String)
            for step in try XCTUnwrap(vector["steps"] as? [[String: Any]]) {
                steps += 1
                let name = "\(id) \(step["name"] ?? "")"
                let expected = try XCTUnwrap(step["agent_walk"] as? [String: Any], name)
                let lit = try XCTUnwrap(expected["attention"] as? Bool, name)
                let shown = try marks(report(agentWalk: expected))
                XCTAssertEqual(shown.filter { $0.family != "a" }, siblings, name)
                let agents = shown.filter { $0.family == "a" }
                guard lit else {
                    XCTAssertTrue(agents.isEmpty, name)
                    continue
                }
                let queue = try XCTUnwrap(step["queue"] as? [Any], name)
                XCTAssertEqual(
                    agents,
                    [
                        CaptureAgendaWalkMark(
                            family: "a",
                            tier: try XCTUnwrap(expected["tier"] as? String, name),
                            label: try XCTUnwrap(expected["label"] as? String, name),
                            count: queue.count)
                    ], name)
            }
        }
        XCTAssertGreaterThan(steps, 16)
    }
}
