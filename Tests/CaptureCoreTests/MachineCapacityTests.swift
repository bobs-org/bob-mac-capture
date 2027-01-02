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
        XCTAssertEqual(rows.map(\.face.freePercent), [22, 15, 100])
        XCTAssertEqual(rows.map(\.auto), [nil, nil, nil], "capacity pacing is off")
        XCTAssertEqual(
            rows[0].spoken(at: now), "athena, 1 free, 22% free, 6.25 of 8 in use, 2 queued")
    }

    func testEveryOtherStateArrivesAsBobWroteIt() throws {
        let rows = try fixture("states").rows(at: now)
        XCTAssertEqual(rows.map(\.face.tone), [.blocked, .noRoom, .unknown, .unknown])
        XCTAssertEqual(rows.map(\.face.glance), ["!", "0", "–", "–"])
        XCTAssertEqual(rows.map(\.face.ink), [.exhausted, .exhausted, .neutral, .neutral])
        XCTAssertEqual(rows.map(\.face.freePercent), [nil, 0, nil, nil])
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

    // MARK: - The automatic pick

    private func at(_ clock: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-28T\(clock)Z"))
    }

    func testThePickAndTheSkippedMachinesSayWhy() throws {
        let room = try fixture("auto").rows(at: now)
        XCTAssertEqual(room.map(\.face.freePercent), [34, 35, 100])
        XCTAssertEqual(room.map(\.auto), [nil, .picked(note: nil), .skipped("not automatic")])
        XCTAssertEqual(
            room.map { $0.spoken(at: now) },
            [
                "athena, 11 free, 34% free, 21 of 32 in use",
                "apollo, 7 free, 35% free, 13 of 20 in use, auto",
                "hypnos, 4 free, 100% free, 0 of 4 in use, not automatic",
            ])

        let full = try fixture("auto-full").rows(at: now)
        XCTAssertEqual(full.map(\.face.freePercent), [0, 0, 100])
        XCTAssertEqual(full[1].auto, .picked(note: "all full, shortest line"))
        XCTAssertEqual(
            full[1].spoken(at: now),
            "apollo, 0 free, 0% free, 20 of 20 in use, 3 queued, auto, all full, shortest line")

        let offline = try fixture("auto-offline").rows(at: now)
        XCTAssertEqual(offline.map(\.face.freePercent), [nil, nil, nil])
        XCTAssertEqual(
            offline.map(\.auto),
            [.picked(note: "couldn't check capacity"), nil, .skipped("not automatic")])
    }

    func testThePickEndsExactlyAtItsDeadline() throws {
        let report = try fixture("auto")
        // athena's reading expires three seconds before the winner's.
        let athena = try at("20:43:00")
        let apollo = try at("20:43:03")
        XCTAssertEqual(report.nextExpiry(after: now), athena)
        var rows = report.rows(at: athena)
        XCTAssertEqual(rows[0].face.tone, .unknown)
        XCTAssertNil(rows[0].face.freePercent)
        XCTAssertEqual(rows[1].auto, .picked(note: nil))
        XCTAssertEqual(report.nextExpiry(after: athena), apollo)
        XCTAssertEqual(
            report.rows(at: apollo.addingTimeInterval(-0.1))[1].auto, .picked(note: nil))
        rows = report.rows(at: apollo)
        XCTAssertNil(rows[1].auto)
        XCTAssertEqual(rows[2].auto, .skipped("not automatic"))
        rows = report.rows(at: try at("21:00:00"))
        XCTAssertEqual(rows[2].face.tone, .unknown)
        XCTAssertEqual(rows[2].auto, .skipped("not automatic"), "an exclusion does not expire")

        let back = report.rows(at: now.addingTimeInterval(-1))
        XCTAssertNil(back[1].auto, "the clock moved back past the answer")
    }

    func testAFailedCheckIsNamedOnlyWhileItsNumberShows() throws {
        let report = try fixture("auto-failed")
        let rows = report.rows(at: now)
        XCTAssertEqual(rows[0].face.glance, "19")
        XCTAssertEqual(rows[0].auto, .skipped("last check failed"))
        XCTAssertEqual(rows[1].auto, .picked(note: nil))
        let later = report.rows(at: try at("20:42:06"))
        XCTAssertEqual(later[0].face.glance, "–")
        XCTAssertNil(later[0].auto)
        XCTAssertEqual(later[1].auto, .picked(note: nil))
    }

    func testAFallbackOutlivesItsMachinesNumber() throws {
        let report = try pickReport(
            auto: #"""
                {"machine":"athena","note":"couldn't check capacity",
                 "stale_at":"2026-12-28T20:43:06Z"}
                """#,
            machine: #""auto_note":"last check failed","free_percent":50"#)
        let fallback = MachineCapacityAuto.picked(note: "couldn't check capacity")
        XCTAssertEqual(report.rows(at: now)[0].auto, fallback, "the mark replaces the skip")
        let expiry = try at("20:41:00")
        XCTAssertEqual(report.nextExpiry(after: now), expiry)
        let row = report.rows(at: expiry)[0]
        XCTAssertEqual(row.face.tone, .unknown)
        XCTAssertEqual(row.auto, fallback)
        XCTAssertEqual(report.nextExpiry(after: expiry), try at("20:43:06"))
        XCTAssertNil(report.rows(at: try at("20:43:06"))[0].auto)
    }

    /// One machine whose number expires at 20:41:00.
    private func pickReport(
        auto: String, machine: String = #""free_percent":50"#,
        now: String = #""2026-12-28T20:40:06Z""#
    ) throws -> MachineCapacityReport {
        try JSONDecoder().decode(
            MachineCapacityReport.self,
            from: Data(
                #"""
                {"ok":true,"schema_version":1,"now":\#(now),"auto":\#(auto),"machines":[
                {"name":"athena","tone":"room","glance":"4","headline":"4 free",\#(machine),
                 "as_of":"2026-12-28T20:38:00Z","stale_at":"2026-12-28T20:41:00Z",
                 "stale":{"tone":"unknown","glance":"–","headline":"no answer"}}]}
                """#.utf8))
    }

    func testABrokenPickOrClockKeepsTheRowsWithoutAMark() throws {
        let good = #"{"machine":"athena","note":null,"stale_at":"2026-12-28T20:43:06Z"}"#
        XCTAssertEqual(try pickReport(auto: good).rows(at: now)[0].auto, .picked(note: nil))
        for auto in [
            // A bob from before the deadline existed.
            #"{"machine":"athena","reason":"room","summary":"auto · 50% free"}"#,
            #"{"machine":"athena","stale_at":"soon"}"#, #"{"machine":"athena","stale_at":null}"#,
            #"{"stale_at":"2026-12-28T20:43:06Z"}"#, #""athena""#, "null", "[]",
            // A machine this report does not list.
            #"{"machine":"apollo","stale_at":"2026-12-28T20:43:06Z"}"#,
        ] {
            let row = try pickReport(auto: auto).rows(at: now)[0]
            XCTAssertNil(row.auto, auto)
            XCTAssertEqual(row.face.freePercent, 50, auto)
        }
        for clock in ["null", "7", #""noon""#] {
            XCTAssertNil(try pickReport(auto: good, now: clock).rows(at: now)[0].auto, clock)
        }
    }

    func testMalformedSharesAndNotesAreLeftOut() throws {
        func face(_ fields: String) throws -> MachineCapacityFace {
            try pickReport(auto: "null", machine: fields).rows(at: now)[0].face
        }
        for share in ["-1", "101", "35.5", #""35""#, "null"] {
            let face = try face(#""free_percent":\#(share),"auto_note":"not automatic""#)
            XCTAssertNil(face.freePercent, share)
            XCTAssertEqual(face.autoNote, "not automatic", "one bad field spares the other")
            XCTAssertEqual(face.glance, "4")
        }
        for note in ["7", #""""#, "null"] {
            let face = try face(#""free_percent":35,"auto_note":\#(note)"#)
            XCTAssertNil(face.autoNote, note)
            XCTAssertEqual(face.freePercent, 35)
        }
        for tone in [MachineCapacityFace.Tone.blocked, .unknown] {
            let face = MachineCapacityFace(tone: tone, glance: "!", headline: "h", freePercent: 35)
            XCTAssertNil(face.freePercent, "\(tone) has no share to show")
        }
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
