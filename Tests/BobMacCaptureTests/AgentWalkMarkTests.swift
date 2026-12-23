import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Hosted proof for the idle agenda's `a` mark: it arrives with the
/// independent walks report, never with the agenda, and agent-note changes
/// use that lane's visible debounce and dirty-on-show refresh.
@MainActor
final class AgentWalkMarkTests: XCTestCase {
    private let day = "2026-08-28"
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private var walksURL: URL { directory.appendingPathComponent("walks.json") }
    private var recordURL: URL { directory.appendingPathComponent("record") }

    private func fixtureURL(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
    }

    private func client(_ environment: [String: String]) -> BobProcessClient {
        BobProcessClient(
            executablePath: fixtureURL("fake-bob").path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
                .merging(environment) { $1 }
        )
    }

    /// Writes Bob's all-lit report for the agenda fixture's day with another
    /// waiting-task count. A nil count is an older bob without `agent_walk`.
    private func writeWalks(tasks: Int?) throws {
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: Data(contentsOf: fixtureURL("walks-agents.json"))) as? [String: Any])
        json["date"] = day
        var agents = try XCTUnwrap(json["agent_walk"] as? [String: Any])
        agents["counts"] = ["tasks": tasks ?? 0]
        if tasks == 0 {
            agents["attention"] = false
            agents["tier"] = NSNull()
            agents["label"] = NSNull()
        }
        json["agent_walk"] = tasks == nil ? nil : agents
        try JSONSerialization.data(withJSONObject: json).write(to: walksURL)
    }

    private struct Panel {
        let model: CapturePanelModel
        let agenda: CaptureAgendaStore
        let walks: WalkAttentionStore

        @MainActor var marks: [String] {
            model.agendaPresentation?.walkMarks.map { "\($0.family)\($0.count ?? 0)" } ?? []
        }
    }

    private func makePanel(debounce: TimeInterval = 0.05) -> Panel {
        let agendaStore = CaptureAgendaStore(
            processClient: client(["FAKE_BOB_AGENDA_FIXTURE": "agenda-today-over.json"]),
            vaultRootPath: "/tmp",
            today: { "2026-08-28" },
            workspaceCenter: NotificationCenter(),
            defaultCenter: NotificationCenter()
        )
        let walksStore = WalkAttentionStore(
            processClient: client([
                "FAKE_BOB_WALKS_FIXTURE": walksURL.path,
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]),
            vaultRootPath: "/vault",
            today: { "2026-08-28" },
            debounceInterval: { _ in debounce },
            workspaceCenter: NotificationCenter(),
            defaultCenter: NotificationCenter()
        )
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.agendaStore = agendaStore
        model.walkAttentionStore = walksStore
        // Until an agenda supplies its date, the panel plans on the local day.
        model.refreshAgendaPlan(today: day)
        return Panel(model: model, agenda: agendaStore, walks: walksStore)
    }

    private func waitUntil(
        timeout: TimeInterval = 10,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private var scans: Int {
        ((try? String(contentsOf: recordURL, encoding: .utf8)) ?? "")
            .split(separator: "\n")
            .filter { $0.hasPrefix("argv=") && $0.contains("walks") }
            .count
    }

    private func agentNoteChange(_ stem: String) -> VaultChangeBatch {
        VaultChangeBatch(paths: ["/vault/agents/2026/\(stem).md"])
    }

    func testEitherArrivalOrderEndsWithTheSameFiveMarks() async throws {
        try writeWalks(tasks: 5)
        let agendaFirst = makePanel()
        agendaFirst.agenda.refresh(reason: .launch)
        await waitUntil { agendaFirst.marks == ["t2"] }
        agendaFirst.walks.refresh(reason: .launch)
        await waitUntil { agendaFirst.marks == ["s4", "t2", "w2", "a5", "b1"] }

        let walksFirst = makePanel()
        walksFirst.walks.refresh(reason: .launch)
        await waitUntil { walksFirst.marks == ["s4", "w2", "a5", "b1"] }
        walksFirst.agenda.refresh(reason: .launch)
        await waitUntil { walksFirst.marks == ["s4", "t2", "w2", "a5", "b1"] }

        XCTAssertEqual(
            agendaFirst.model.agendaPresentation?.titleRow,
            walksFirst.model.agendaPresentation?.titleRow)
    }

    func testVisibleAgentNoteChangesTrailIntoOneScanAndUpdateTheCount() async throws {
        try writeWalks(tasks: 5)
        let panel = makePanel(debounce: 0.3)
        panel.agenda.refresh(reason: .launch)
        panel.walks.refresh(reason: .launch)
        await waitUntil { panel.marks == ["s4", "t2", "w2", "a5", "b1"] }
        panel.walks.panelVisibilityDidChange(true)
        XCTAssertEqual(scans, 1)

        // The label stays the same, so only the count can carry the change.
        try writeWalks(tasks: 4)
        panel.walks.vaultDidChange(agentNoteChange("one"))
        panel.walks.vaultDidChange(agentNoteChange("two"))
        await waitUntil { panel.marks == ["s4", "t2", "w2", "a4", "b1"] }
        XCTAssertEqual(scans, 2)

        // The last waiting link clears, and the mark leaves no placeholder.
        try writeWalks(tasks: 0)
        panel.walks.vaultDidChange(agentNoteChange("one"))
        await waitUntil { panel.marks == ["s4", "t2", "w2", "b1"] }
        XCTAssertEqual(scans, 3)
    }

    func testHiddenAgentNoteChangesWaitForTheNextShow() async throws {
        try writeWalks(tasks: 5)
        let panel = makePanel()
        panel.walks.refresh(reason: .launch)
        await waitUntil { panel.marks == ["s4", "w2", "a5", "b1"] }

        try writeWalks(tasks: 6)
        panel.walks.vaultDidChange(agentNoteChange("one"))
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(scans, 1)
        XCTAssertEqual(panel.marks, ["s4", "w2", "a5", "b1"])

        panel.walks.panelVisibilityDidChange(true)
        await waitUntil { panel.marks == ["s4", "w2", "a6", "b1"] }
        XCTAssertEqual(scans, 2)
    }

    func testFailedRefreshKeepsTheMarkAndAnOlderBobClearsIt() async throws {
        try writeWalks(tasks: 5)
        let panel = makePanel()
        panel.agenda.refresh(reason: .launch)
        panel.walks.refresh(reason: .launch)
        await waitUntil { panel.marks == ["s4", "t2", "w2", "a5", "b1"] }

        let working = panel.walks.processClient
        panel.walks.processClient = client(["FAKE_BOB_WALKS_FAIL": "1"])
        panel.walks.refresh(reason: .recheck)
        await waitUntil {
            if case .stale = panel.walks.status { return true }
            return false
        }
        XCTAssertEqual(panel.marks, ["s4", "t2", "w2", "a5", "b1"])

        try writeWalks(tasks: nil)
        panel.walks.processClient = working
        panel.walks.refresh(reason: .recheck)
        await waitUntil { panel.marks == ["s4", "t2", "w2", "b1"] }
        XCTAssertEqual(panel.walks.status, .ready)
    }

    /// Five two-digit marks fit beside every other title accessory without
    /// widening or wrapping the row, down to the narrowest panel. So do the
    /// Keep mark and both envelopes after them. "Today" and the marks have
    /// fixed sizes, so a row that fits shows them whole.
    func testFiveMarksFitTheBusiestTitleRow() throws {
        for (keepCount, gmailCount) in [(nil, nil), (12, nil), (12, 12)] as [(Int?, Int?)] {
            let row = CaptureAgendaFourMarkFixture.presentation(
                today: day, keepCount: keepCount, agentCount: 15, gmailCount: gmailCount
            ).titleRow
            XCTAssertEqual(row.walkMarks.map(\.family), ["s", "t", "w", "a", "b"])
            XCTAssertTrue(row.walkMarks.allSatisfy { ($0.count ?? 0) > 9 })
            XCTAssertEqual(row.gmailMarks.map(\.kind), gmailCount == nil ? [] : [.news, .due])
            let plain = CaptureAgendaFourMarkFixture.presentation(
                today: day, includesMarks: false
            ).titleRow
            for panelWidth in [760, 620] as [CGFloat] {
                let width =
                    panelWidth - 36 - 2 * CGFloat(CaptureAgendaLayoutMetrics.panePadding)
                let host = NSHostingController(
                    rootView: CaptureAgendaRowView(
                        row: row, role: .later, expands: false, chipUnit: nil, onExpand: { _ in })
                )
                let fitted = host.sizeThatFits(in: CGSize(width: width, height: 1_000))
                XCTAssertLessThanOrEqual(fitted.width, width + 0.5, "\(panelWidth)")
                let measurer = CaptureAgendaRowMeasurer()
                XCTAssertEqual(
                    measurer.height(for: row, role: .later, at: width),
                    measurer.height(for: plain, role: .later, at: width),
                    accuracy: 2,
                    "\(panelWidth)"
                )
            }
        }
    }
}
