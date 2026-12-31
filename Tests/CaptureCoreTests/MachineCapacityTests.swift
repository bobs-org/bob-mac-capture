import XCTest

@testable import CaptureCore

final class MachineCapacityTests: XCTestCase {
    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")
    /// When Bob wrote the fixtures.
    private static let now = ISO8601DateFormatter().date(from: "2026-12-28T20:40:06Z")!
    private var now: Date { Self.now }

    private func fixture(_ name: String) throws -> MachineCapacityReport {
        let url = Self.fixtures.appendingPathComponent("capacity/\(name).json")
        return try JSONDecoder().decode(MachineCapacityReport.self, from: Data(contentsOf: url))
    }

    private func report(_ machines: String) throws -> MachineCapacityReport {
        try JSONDecoder().decode(
            MachineCapacityReport.self,
            from: Data(#"{"ok":true,"schema_version":1,"machines":[\#(machines)]}"#.utf8))
    }

    // MARK: - Decoding

    func testBobsRowsKeepTheirOrderWordsAndColors() throws {
        let rows = try fixture("three").rows(at: now)
        XCTAssertEqual(rows.map(\.name), ["athena", "apollo", "mac"])
        XCTAssertEqual(rows.map(\.hue), [.blue, .orange, .green])
        XCTAssertEqual(rows.map(\.face.tone), [.room, .noRoom, .room])
        XCTAssertEqual(rows.map(\.face.glance), ["1", "0", "2"])
        XCTAssertEqual(rows.map(\.face.ink), [.step(2), .step(1), .step(9)])
        XCTAssertEqual(rows.map(\.face.headline), ["1 free", "0 free", "2 free"])
        XCTAssertEqual(rows[0].detail(at: now), "6.25 of 8 in use · 2 queued")
        XCTAssertEqual(rows[1].note, "0.75 unit free, so a default agent would queue")
        XCTAssertNil(rows[2].note)
        XCTAssertEqual(rows[0].spoken(at: now), "athena, 1 free, 6.25 of 8 in use, 2 queued")
    }

    func testEveryOtherStateArrivesAsBobWroteIt() throws {
        let rows = try fixture("states").rows(at: now)
        XCTAssertEqual(rows.map(\.face.tone), [.blocked, .noRoom, .unknown, .unknown])
        XCTAssertEqual(rows.map(\.face.glance), ["!", "0", "–", "–"])
        XCTAssertEqual(rows.map(\.face.ink), [.exhausted, .exhausted, .neutral, .neutral])
        XCTAssertEqual(rows[0].note, "New agents are blocked")
        XCTAssertEqual(rows[1].note, "Over by 1.5")
        XCTAssertEqual(rows[2].note, "Update SASE on old")
        XCTAssertNil(rows[2].detail(at: now))
        XCTAssertEqual(rows[3].detail(at: now), "Last seen 3 of 8 in use · 10 minutes ago")
        XCTAssertEqual(
            rows[3].spoken(), "gone, no answer, Last seen 3 of 8 in use",
            "a tooltip does not tick, so it names no age")
    }

    func testMissingAndUnknownFieldsNeverFailTheOthers() throws {
        let times = #""as_of":"2026-12-28T20:40:00Z","stale_at":"2026-12-28T20:43:00.500Z""#
        let rows = try report(
            #"""
            {"name":"new","tone":"room","glance":"3","headline":"3 free",\#(times),
             "hue":"plaid","from_the_future":{"a":[1]}},
            {"headline":"nameless"},
            {"name":"bare"},
            {"name":"odd","tone":"sparkling","glance":"9","headline":"9 free",\#(times)},
            {"name":"ageless","tone":"room","glance":"9","headline":"9 free"}
            """#
        ).rows(at: now)
        XCTAssertEqual(rows.map(\.name), ["new", "bare", "odd", "ageless"])
        XCTAssertEqual(rows[0].face.glance, "3")
        XCTAssertEqual(rows[0].face.ink, .neutral, "a count without a load has no color")
        XCTAssertNil(rows[0].face.detail)
        XCTAssertNil(rows[0].hue?.slotName)
        for row in rows.dropFirst() {
            XCTAssertEqual(row.face, .noAnswer, "\(row.name) must not look like room or zero")
        }
        XCTAssertEqual(try report("").rows(at: now), [])
        XCTAssertThrowsError(
            try JSONDecoder().decode(
                MachineCapacityReport.self, from: Data(#"{"ok":false,"schema_version":1}"#.utf8)))
    }

    func testACountOutlivesEitherMissingNumber() throws {
        let start = #""tone":"room","glance":"3","headline":"3 free""#
        let times = #""as_of":"2026-12-28T20:40:00Z","stale_at":"2026-12-28T20:43:00Z""#
        let rows = try report(
            #"""
            {"name":"both",\#(start),\#(times),"used":5,"limit":8},
            {"name":"null",\#(start),\#(times),"used":null,"limit":8},
            {"name":"words",\#(start),\#(times),"used":"5","limit":8},
            {"name":"none",\#(start),\#(times),"used":5,"fill":0.38}
            """#
        ).rows(at: now)
        XCTAssertEqual(rows.map(\.face.glance), ["3", "3", "3", "3"])
        XCTAssertEqual(rows.map(\.face.ink), [.step(3), .neutral, .neutral, .neutral])
    }

    // MARK: - Age

    func testARowTurnsStaleExactlyAtItsDeadline() throws {
        let report = try fixture("three")
        let deadline = try XCTUnwrap(report.nextExpiry(after: now))
        XCTAssertEqual(report.rows(at: deadline.addingTimeInterval(-0.1)).last?.face.glance, "2")

        let last = try XCTUnwrap(report.machines.compactMap(\.staleAt).max())
        let rows = report.rows(at: last)
        XCTAssertEqual(rows.map(\.face.glance), ["–", "–", "–"])
        XCTAssertEqual(rows.map(\.face.ink), [.neutral, .neutral, .neutral])
        XCTAssertEqual(rows.map(\.note), [nil, nil, nil], "the note was about the old number")
        XCTAssertEqual(rows[0].face.headline, "no answer")
        XCTAssertEqual(
            rows[0].detail(at: last.addingTimeInterval(540)),
            "Last seen 6.25 of 8 in use · 12 minutes ago")
        XCTAssertNil(report.nextExpiry(after: last))
        XCTAssertNil(MachineCapacityAge.updatedLine(rows, at: last))
    }

    func testAClockThatMovedBackTrustsNothing() throws {
        let report = try fixture("three")
        let earlier = now.addingTimeInterval(-3600)
        XCTAssertEqual(report.rows(at: earlier).map(\.face.tone), [.unknown, .unknown, .unknown])
        XCTAssertEqual(
            report.rows(at: earlier)[0].detail(at: earlier), "Last seen 6.25 of 8 in use",
            "an age below zero is not shown")
    }

    func testAgesReadAsPlainWords() {
        let ages: [(TimeInterval, String)] = [
            (0, "just now"), (4, "just now"), (20, "20 seconds ago"), (60, "1 minute ago"),
            (179, "2 minutes ago"), (3600, "1 hour ago"), (200_000, "2 days ago"),
        ]
        for (seconds, text) in ages {
            XCTAssertEqual(
                MachineCapacityAge.text(from: now, to: now.addingTimeInterval(seconds)), text)
        }
    }

    func testTheUpdatedLineFollowsTheOldestTrustedReading() throws {
        let rows = try fixture("three").rows(at: now)
        let oldest = try XCTUnwrap(rows.compactMap(\.asOf).min())
        XCTAssertEqual(
            MachineCapacityAge.updatedLine(rows, at: oldest.addingTimeInterval(20)),
            "Updated 20 seconds ago")
    }

    // MARK: - Client

    private func client(_ environment: [String: String] = [:]) -> BobProcessClient {
        let base = ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        return BobProcessClient(
            executablePath: Self.fixtures.appendingPathComponent("fake-bob").path,
            environment: base.merging(environment) { _, new in new })
    }

    private func failure(_ environment: [String: String]) async -> BobClientError? {
        do {
            _ = try await client(environment).machineCapacity()
            return nil
        } catch {
            return error as? BobClientError
        }
    }

    private func temporaryFile(_ text: String = "") throws -> URL {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try text.write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    func testOnlyARefreshSkipsBobsCache() async throws {
        let record = try temporaryFile()
        defer { try? FileManager.default.removeItem(at: record) }
        let client = client(["FAKE_BOB_RECORD_PATH": record.path])
        let cached = try await client.machineCapacity()
        let fresh = try await client.machineCapacity(refresh: true)
        XCTAssertEqual(cached, fresh)
        let commands = try String(contentsOf: record, encoding: .utf8)
            .split(separator: "\n").filter { $0.hasPrefix("argv=") }
        XCTAssertEqual(
            commands, ["argv=agents capacity -f json", "argv=agents capacity -r -f json"])
    }

    func testFailuresStayDistinct() async throws {
        let old = await failure(["FAKE_BOB_CAPACITY_UNSUPPORTED": "1"])
        XCTAssertEqual(old, .unsupportedCommand("agents capacity"))
        XCTAssertEqual(MachineCapacityCheck(try XCTUnwrap(old)), .unsupported)

        let refused = try temporaryFile(
            #"{"ok":false,"schema_version":1,"error":{"code":"config_invalid","message":"agents.machines is not a list"}}"#
        )
        defer { try? FileManager.default.removeItem(at: refused) }
        let config = await failure(["FAKE_BOB_CAPACITY_FIXTURE": refused.path])
        XCTAssertEqual(
            config,
            .capacityFailed(code: "config_invalid", message: "agents.machines is not a list"))
        XCTAssertEqual(
            MachineCapacityCheck(try XCTUnwrap(config)).line(),
            "Machine capacity not checked: Agents.machines is not a list.")

        guard case .processFailed(_, 1, _) = await failure(["FAKE_BOB_CAPACITY_FAIL": "1"]) else {
            return XCTFail("Expected processFailed")
        }
        let newer = try temporaryFile(#"{"ok":true,"schema_version":2,"hosts":[]}"#)
        defer { try? FileManager.default.removeItem(at: newer) }
        guard
            case .schemaMismatch(_, 1, 2) = await failure([
                "FAKE_BOB_CAPACITY_FIXTURE": newer.path
            ])
        else {
            return XCTFail("Expected schemaMismatch")
        }
        let broken = try temporaryFile("not json")
        defer { try? FileManager.default.removeItem(at: broken) }
        guard case .malformedJSON = await failure(["FAKE_BOB_CAPACITY_FIXTURE": broken.path])
        else {
            return XCTFail("Expected malformedJSON")
        }
    }

    func testTheSettingsLine() throws {
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertEqual(
            MachineCapacityCheck.answered(at: now, machines: 3).line(timeZone: utc),
            "Machine capacity checked 20:40 · 3 machines")
        XCTAssertEqual(
            MachineCapacityCheck.answered(at: now, machines: 0).line(timeZone: utc),
            "Bob's config lists no machines")
        XCTAssertEqual(
            MachineCapacityCheck.unsupported.line(), "Upgrade bob to see machine capacity")
    }
}
