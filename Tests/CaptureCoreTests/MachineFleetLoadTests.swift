import XCTest

@testable import CaptureCore

/// The fleet's total in the capture panel's title bar: which machines count, and what it
/// says when some do not.
final class MachineFleetLoadTests: XCTestCase {
    /// When Bob wrote the fixtures.
    private static let now = ISO8601DateFormatter().date(from: "2026-12-28T20:40:06Z")!

    private func machine(
        _ name: String, _ used: Double?, of limit: Double?, queued: Int? = 0,
        tone: MachineCapacityFace.Tone = .room
    ) -> MachineCapacityRow {
        MachineCapacityRow(
            name: name,
            face: MachineCapacityFace(
                tone: tone, glance: "1", used: used, limit: limit, queued: queued,
                headline: "1 free"))
    }

    private func load(
        _ rows: MachineCapacityRow..., skipped: Int = 0
    ) throws -> MachineFleetLoad {
        try XCTUnwrap(MachineFleetLoad(rows: rows, skipped: skipped))
    }

    private func fixture(_ name: String) throws -> MachineCapacityReport {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/capacity/\(name).json")
        return try JSONDecoder().decode(MachineCapacityReport.self, from: Data(contentsOf: url))
    }

    private func report(_ machines: String) throws -> MachineCapacityReport {
        try JSONDecoder().decode(
            MachineCapacityReport.self,
            from: Data(#"{"ok":true,"schema_version":1,"machines":[\#(machines)]}"#.utf8))
    }

    private func load(
        _ report: MachineCapacityReport, at date: Date = now
    ) throws -> MachineFleetLoad {
        try XCTUnwrap(MachineFleetLoad(rows: report.rows(at: date), skipped: report.skipped))
    }

    private func assert(
        _ load: MachineFleetLoad, _ fraction: String, _ percentage: String?,
        _ ink: MachineCapacityInk, note: String? = nil,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(load.fraction, fraction, file: file, line: line)
        XCTAssertEqual(load.percentage, percentage, file: file, line: line)
        XCTAssertEqual(load.ink, ink, file: file, line: line)
        XCTAssertEqual(load.note, note, file: file, line: line)
    }

    // MARK: - Totals

    func testTheWholeFleetAddsUp() throws {
        let total = try load(
            machine("athena", 10, of: 32), machine("apollo", 5, of: 20),
            machine("hypnos", 1, of: 4))
        assert(total, "16/56", "29%", .step(7))
        XCTAssertEqual(total.spoken, "fleet capacity 16 of 56 in use, 29 percent")
    }

    func testAQueueIsTheNoteOfACompleteTotal() throws {
        let total = try load(
            machine("athena", 20, of: 32, queued: 1), machine("apollo", 8, of: 20),
            machine("hypnos", 1, of: 4))
        assert(total, "29/56", "52%", .step(4), note: "1 queued")
        XCTAssertEqual(total.compactNote, "1 queued")
        XCTAssertEqual(total.spoken, "fleet capacity 29 of 56 in use, 52 percent, 1 queued")
    }

    func testFractionsAddUpBeforeTheyAreRounded() throws {
        assert(
            try load(machine("a", 6.25, of: 8), machine("b", 4.25, of: 7)),
            "10.5/15", "70%", .step(2))
        // 0.004 each would round away; together they are 0.01.
        assert(
            try load(machine("a", 0.004, of: 8), machine("b", 0.004, of: 8)),
            "0.01/16", "1%", .step(9))
        assert(try load(machine("a", 136.25, of: 156)), "136.25/156", "87%", .step(1))
        assert(try load(machine("a", 100, of: 200)), "100/200", "50%", .step(4))
    }

    func testThePercentageNeverContradictsTheFraction() throws {
        assert(try load(machine("a", 0, of: 56)), "0/56", "0%", .step(9))
        assert(try load(machine("a", 0.004, of: 56)), "0/56", "0%", .step(9))
        assert(try load(machine("a", 0.1, of: 56)), "0.1/56", "1%", .step(9))
        assert(try load(machine("a", 55.9, of: 56)), "55.9/56", "99%", .step(0))
        // Stored slightly below 11.995, so it rounds to 11.99.
        assert(try load(machine("a", 11.995, of: 12)), "11.99/12", "99%", .step(0))
        assert(try load(machine("a", 31.996, of: 32)), "32/32", "100%", .exhausted)
        assert(try load(machine("a", 54, of: 56)), "54/56", "96%", .step(0))
        assert(try load(machine("a", 56, of: 56)), "56/56", "100%", .exhausted)
        assert(try load(machine("a", 58.24, of: 56)), "58.24/56", "104%", .exhausted)
    }

    func testTheGaugeFillsByTheShareInUse() throws {
        func share(_ rows: MachineCapacityRow...) throws -> Double? {
            try XCTUnwrap(MachineFleetLoad(rows: rows)).share
        }
        // The unrounded totals, not the whole percentage.
        XCTAssertEqual(try share(machine("a", 41, of: 56)), 41.0 / 56)
        XCTAssertEqual(try share(machine("a", 6.25, of: 8), machine("b", 4.25, of: 7)), 0.7)
        XCTAssertEqual(try share(machine("a", 55.9, of: 56)), 55.9 / 56)
        XCTAssertEqual(
            try share(machine("a", 30, of: 52), machine("b", nil, of: 4)), 30.0 / 52)
        // Empty and full agree with the fraction.
        XCTAssertEqual(try share(machine("a", 0, of: 56)), 0)
        XCTAssertEqual(try share(machine("a", 0.004, of: 56)), 0)
        XCTAssertEqual(try share(machine("a", 31.996, of: 32)), 1)
        XCTAssertEqual(try share(machine("a", 56, of: 56)), 1)
        XCTAssertEqual(try share(machine("a", 58.24, of: 56)), 1)
        // No total is no gauge, which is not an empty one.
        XCTAssertNil(try share(machine("a", nil, of: 56)))
    }

    func testAPartlyFreeZeroStillHasALoad() throws {
        assert(
            try load(machine("a", 4.25, of: 5, tone: .noRoom)), "4.25/5", "85%", .step(1))
    }

    // MARK: - Machines that do not count

    func testAMachineWithoutAValidCountIsInNeitherNumber() throws {
        let excluded = [
            machine("hypnos", 1, of: 4, queued: 9, tone: .blocked),
            machine("hypnos", 1, of: 4, queued: 9, tone: .unknown),
            machine("hypnos", nil, of: 4, queued: 9), machine("hypnos", 1, of: nil, queued: 9),
            machine("hypnos", -1, of: 4, queued: 9), machine("hypnos", 1, of: 0, queued: 9),
            machine("hypnos", .nan, of: 4, queued: 9),
            machine("hypnos", 1, of: .infinity, queued: 9),
        ]
        for row in excluded {
            let total = try load(machine("athena", 30, of: 52, queued: 1), row)
            assert(total, "30/52", "58%", .step(4), note: "without hypnos")
            XCTAssertEqual(
                total.spoken,
                "fleet capacity 30 of 52 in use, 58 percent, 1 queued, without hypnos")
        }
    }

    func testOnlyOneShortNameIsNamed() throws {
        let athena = machine("athena", 30, of: 52)
        func note(_ names: String..., skipped: Int = 0) -> String? {
            let missing = names.map { machine($0, nil, of: nil) }
            return MachineFleetLoad(rows: [athena] + missing, skipped: skipped)?.note
        }
        XCTAssertEqual(note("twelve-chars"), "without twelve-chars")
        XCTAssertEqual(note("thirteen-char"), "without 1 machine")
        XCTAssertEqual(note(""), "without 1 machine")
        XCTAssertEqual(note("b", "c"), "without 2 machines")
        XCTAssertEqual(note(skipped: 1), "without 1 machine")
        XCTAssertEqual(note("b", skipped: 1), "without 2 machines")
        XCTAssertEqual(
            try load(athena, machine("hypnos", nil, of: nil)).compactNote, "without 1 machine")
    }

    func testAnUnknownQueueIsNeverSpokenAsASmallerOne() throws {
        for queue in [nil, -1, Int.max] as [Int?] {
            let total = try load(
                machine("a", 10, of: 32, queued: 2), machine("b", 5, of: 20, queued: queue))
            assert(total, "15/52", "29%", .step(7))
            XCTAssertEqual(total.spoken, "fleet capacity 15 of 52 in use, 29 percent")
        }
    }

    func testNoUsableTotalIsADashAndNotZero() throws {
        let totals = [
            try load(machine("a", nil, of: nil, queued: 3)),
            try load(machine("a", 1, of: 4, queued: 3, tone: .blocked)),
            try load(skipped: 2),
            // The sums or the percentage are not finite, or the limit shows as zero.
            try load(
                machine("a", 1, of: .greatestFiniteMagnitude),
                machine("b", 1, of: .greatestFiniteMagnitude)),
            try load(machine("a", .greatestFiniteMagnitude, of: 0.5)),
            try load(machine("a", 0, of: 0.004)),
        ]
        for total in totals {
            assert(total, "–", nil, .neutral)
            XCTAssertNil(total.compactNote)
            XCTAssertEqual(total.spoken, "fleet capacity unknown")
        }
    }

    func testNoMachinesHaveNoTotal() {
        XCTAssertNil(MachineFleetLoad(rows: []))
    }

    // MARK: - Bob's answers

    func testReadingsLeaveTheTotalAsTheyExpire() throws {
        let report = try fixture("three")
        let all = try load(report)
        assert(all, "10.5/15", "70%", .step(2), note: "2 queued")

        let first = try XCTUnwrap(report.nextExpiry(after: Self.now))
        let partial = try load(report, at: first)
        assert(partial, "4.25/7", "61%", .step(3), note: "without athena")
        XCTAssertEqual(
            partial.spoken, "fleet capacity 4.25 of 7 in use, 61 percent, without athena")

        let last = try XCTUnwrap(report.machines.compactMap(\.staleAt).max())
        assert(try load(report, at: last), "–", nil, .neutral)
    }

    func testABlockedMachinesQueueIsNotCounted() throws {
        let total = try load(fixture("states"))
        assert(total, "6.5/5", "130%", .exhausted, note: "without 3 machines")
        XCTAssertEqual(
            total.spoken,
            "fleet capacity 6.5 of 5 in use, 130 percent, 3 queued, without 3 machines")
    }

    func testMalformedNumbersNeverCostAMachineItsCount() throws {
        let start = #""tone":"room","glance":"3","headline":"3 free""#
        let times = #""as_of":"2026-12-28T20:40:00Z","stale_at":"2026-12-28T20:43:00Z""#
        let report = try report(
            #"""
            {"name":"good",\#(start),\#(times),"used":5,"limit":8,"queued":1},
            {"name":"words",\#(start),\#(times),"used":2,"limit":8,"queued":"2"},
            {"name":"half",\#(start),\#(times),"used":2,"limit":8,"queued":1.5},
            {"name":"load",\#(start),\#(times),"used":"5","limit":8,"queued":1},
            {\#(start),\#(times),"used":5,"limit":8,"queued":1}
            """#)
        let rows = report.rows(at: Self.now)
        XCTAssertEqual(rows.map(\.face.glance), ["3", "3", "3", "3"])
        XCTAssertEqual(rows.map(\.face.queued), [1, nil, nil, 1])
        XCTAssertEqual(report.skipped, 1)
        let total = try load(report)
        assert(total, "9/24", "38%", .step(6), note: "without 2 machines")
        XCTAssertEqual(
            total.spoken, "fleet capacity 9 of 24 in use, 38 percent, without 2 machines")
        XCTAssertNil(MachineFleetLoad(rows: [], skipped: try self.report("").skipped))
    }
}
