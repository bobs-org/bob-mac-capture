import CaptureCore
import XCTest

@testable import BobMacCapture

/// One fleet for the title suites, answered by fake-bob and read at a fixed time.
@available(macOS 26.0, *)
struct CapturePanelTitleCapacity: Sendable {
    struct Machine: Sendable {
        let name: String
        /// Nil is a machine that does not answer.
        var used: Double?
        var limit: Double = 0
        var queued = 0

        static func missing(_ name: String) -> Machine {
            Machine(name: name)
        }
    }

    let machines: [Machine]
    let fraction: String?
    let percentage: String?
    let note: String?

    static let none = CapturePanelTitleCapacity(
        machines: [], fraction: nil, percentage: nil, note: nil)

    /// A fleet that loads `used` of `limit` on one machine, plus the missing ones.
    static func fleet(
        _ used: Double, of limit: Double, queued: Int = 0, missing: [String] = [],
        shows fraction: String, _ percentage: String, note: String? = nil
    ) -> CapturePanelTitleCapacity {
        CapturePanelTitleCapacity(
            machines: [Machine(name: "athena", used: used, limit: limit, queued: queued)]
                + missing.map(Machine.missing),
            fraction: fraction, percentage: percentage, note: note)
    }

    static let unknown = CapturePanelTitleCapacity(
        machines: [.missing("athena")], fraction: "–", percentage: nil, note: nil)

    /// The widest capacity that Bryan's fleet could plausibly show.
    static let widest = fleet(
        136.25, of: 156, missing: ["apollo", "hypnos"], shows: "136.25/156", "87%",
        note: "without 2 machines")

    /// The longest version that bob can print: a full hash with uncommitted changes.
    static let longHashVersion =
        "0.10.12+1234.g" + String(repeating: "a", count: 40) + ".dirty"

    /// Twelve of the widest letters, a name too wide for the title bar.
    static let wideName = fleet(
        136.25, of: 156, missing: ["WWWWWWWWWWWW"], shows: "136.25/156", "87%",
        note: "without 1 machine")

    /// A store that has already read this fleet, so a view can be measured at once.
    @MainActor
    func makeStore(timeout: TimeInterval = 5) async throws -> MachineCapacityStore {
        let rows = machines.map { machine -> [String: Any] in
            var row: [String: Any] = [
                "name": machine.name, "tone": "unknown", "glance": "–", "headline": "no answer",
            ]
            if let used = machine.used {
                row = [
                    "name": machine.name, "tone": "room", "glance": "1", "headline": "1 free",
                    "used": used, "limit": machine.limit, "queued": machine.queued,
                    "as_of": "2026-12-28T20:40:00Z", "stale_at": "2026-12-28T20:43:00Z",
                ]
            }
            return row
        }
        let answer = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).json")
        let report: [String: Any] = ["ok": true, "schema_version": 1, "machines": rows]
        try JSONSerialization.data(withJSONObject: report).write(to: answer)
        defer { try? FileManager.default.removeItem(at: answer) }
        let fakeBob = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-bob")
        let client = BobProcessClient(
            executablePath: fakeBob.path,
            environment: [
                "HOME": "/tmp", "PATH": "/usr/bin:/bin", "FAKE_BOB_CAPACITY_FIXTURE": answer.path,
            ])
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-28T20:40:06Z"))
        let store = MachineCapacityStore(processClient: client, now: { now })
        store.refresh(reason: .launch)
        let never = MachineCapacityCheck.never.line()
        let deadline = Date().addingTimeInterval(timeout)
        while store.diagnostic == never, Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertNotEqual(store.diagnostic, never, "fake-bob did not answer")
        // The fixture is not asked again, so showing a panel cannot change the title.
        store.processClient = nil
        XCTAssertEqual(store.fleetLoad?.fraction, fraction)
        XCTAssertEqual(store.fleetLoad?.percentage, percentage)
        XCTAssertEqual(
            store.fleetLoad.flatMap { CapturePanelCapacityView.fittingNote($0) }, note)
        return store
    }
}
