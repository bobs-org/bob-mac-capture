import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Hosted proof for the idle agenda's `t` mark: it arrives with the agenda
/// request, changes with the TODAY badge, and is untouched by the separate
/// walks lane. Both stores run fake-bob with fixtures dated 2026-08-28.
@MainActor
final class TodayWalkMarkTests: XCTestCase {
    private let day = "2026-08-28"

    private func scratchDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private var testsURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func fixtureURL(_ name: String) -> URL {
        testsURL.appendingPathComponent("Fixtures/\(name)")
    }

    private func client(_ environment: [String: String]) -> BobProcessClient {
        BobProcessClient(
            executablePath: fixtureURL("fake-bob").path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
                .merging(environment) { $1 }
        )
    }

    private struct Panel {
        let model: CapturePanelModel
        let agenda: CaptureAgendaStore
        let walks: WalkAttentionStore

        @MainActor var marks: [String] {
            model.agendaPresentation?.walkMarks.map { "\($0.family)\($0.count ?? 0)" } ?? []
        }

        @MainActor var badge: String? {
            model.agendaPresentation?.planBudgetRow?.planBudget?.today.text
        }
    }

    private func makePanel(
        agenda: [String: String] = [:],
        walks: [String: String] = [:]
    ) -> Panel {
        let agendaStore = CaptureAgendaStore(
            processClient: client(
                ["FAKE_BOB_AGENDA_FIXTURE": "agenda-today-over.json"].merging(agenda) { $1 }),
            vaultRootPath: "/tmp",
            today: { "2026-08-28" },
            workspaceCenter: NotificationCenter(),
            defaultCenter: NotificationCenter()
        )
        let walksStore = WalkAttentionStore(
            processClient: client(
                ["FAKE_BOB_WALKS_FIXTURE": "walks-today-over.json"].merging(walks) { $1 }),
            vaultRootPath: "/tmp",
            today: { "2026-08-28" },
            debounceInterval: { _ in 0.01 },
            workspaceCenter: NotificationCenter(),
            defaultCenter: NotificationCenter()
        )
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.agendaStore = agendaStore
        model.walkAttentionStore = walksStore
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

    /// Writes the over-cap agenda with another saved meter. Bob omits
    /// `today_walk` once the day is back at its cap.
    private func writeAgenda(links: Int, cap: Int, to url: URL) throws {
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: Data(contentsOf: fixtureURL("agenda-today-over.json"))) as? [String: Any])
        let excess = max(0, links - cap)
        json["plan_budget"] = [
            "status": excess > 0 ? "over" : "ok",
            "links": ["count": links, "cap": cap, "over": excess > 0],
        ]
        json["today_walk"] =
            excess > 0
            ? [
                "family": "t", "name": "today", "available": true, "attention": true,
                "tier": "over", "label": "Today: \(links)/\(cap) links · \(excess) over limit",
                "counts": ["links": links, "cap": cap, "excess": excess],
            ] as [String: Any] : nil
        try JSONSerialization.data(withJSONObject: json).write(to: url)
    }

    private func invocations(_ url: URL, containing text: String) -> Int {
        ((try? String(contentsOf: url, encoding: .utf8)) ?? "")
            .split(separator: "\n")
            .filter { $0.hasPrefix("argv=") && $0.contains(text) }
            .count
    }

    func testEitherArrivalOrderEndsWithTheSameMarks() async throws {
        let agendaFirst = makePanel()
        agendaFirst.agenda.refresh(reason: .launch)
        await waitUntil { agendaFirst.marks == ["t2"] }
        XCTAssertEqual(agendaFirst.badge, "TODAY 4/2")
        agendaFirst.walks.refresh(reason: .launch)
        await waitUntil { agendaFirst.marks == ["s2", "t2", "w1", "b1"] }

        // Until an agenda supplies its date, the panel plans on the local day,
        // which would reject the fixture's walks.
        let walksFirst = makePanel()
        walksFirst.model.refreshAgendaPlan(today: day)
        walksFirst.walks.refresh(reason: .launch)
        await waitUntil { walksFirst.marks == ["s2", "w1", "b1"] }
        XCTAssertNil(walksFirst.badge)
        walksFirst.agenda.refresh(reason: .launch)
        await waitUntil { walksFirst.marks == ["s2", "t2", "w1", "b1"] }

        XCTAssertEqual(
            agendaFirst.model.agendaPresentation?.titleRow,
            walksFirst.model.agendaPresentation?.titleRow)
    }

    func testMarkAndBadgeChangeInOnePublishWithoutAWalksScan() async throws {
        let directory = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let agendaURL = directory.appendingPathComponent("agenda.json")
        let recordURL = directory.appendingPathComponent("record")
        try writeAgenda(links: 11, cap: 10, to: agendaURL)
        let panel = makePanel(
            agenda: ["FAKE_BOB_AGENDA_FIXTURE": agendaURL.path],
            walks: ["FAKE_BOB_RECORD_PATH": recordURL.path])
        panel.walks.refresh(reason: .launch)
        panel.agenda.refresh(reason: .launch)
        await waitUntil { panel.marks == ["s2", "t1", "w1", "b1"] }

        // Every published state must pair a red badge with its own count.
        var published: [String] = []
        let cancellable = panel.model.$agendaPresentation.dropFirst().sink { presentation in
            let badge = presentation?.planBudgetRow?.planBudget?.today.text ?? "none"
            let mark = presentation?.walkMarks.first { $0.family == "t" }?.count
            published.append("\(badge) t\(mark ?? 0)")
        }
        defer { cancellable.cancel() }

        try writeAgenda(links: 12, cap: 10, to: agendaURL)
        panel.agenda.refresh(reason: .show)
        await waitUntil { panel.marks == ["s2", "t2", "w1", "b1"] }
        XCTAssertEqual(
            panel.model.agendaPresentation?.walkMarks[1].label,
            "Today: 12/10 links · 2 over limit")

        try writeAgenda(links: 10, cap: 10, to: agendaURL)
        panel.agenda.refresh(reason: .show)
        await waitUntil { panel.marks == ["s2", "w1", "b1"] }
        XCTAssertEqual(panel.badge, "TODAY 10/10")

        XCTAssertEqual(
            Set(published),
            ["TODAY 12/10 t2", "TODAY 10/10 t0"])
        XCTAssertEqual(invocations(recordURL, containing: "walks"), 1)
    }

    func testLateOrFailedWalksNeverReplaceTheTodayMark() async throws {
        let directory = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let walksURL = directory.appendingPathComponent("walks.json")
        try FileManager.default.copyItem(
            at: fixtureURL("walks-today-over.json"), to: walksURL)
        let panel = makePanel(walks: ["FAKE_BOB_WALKS_FIXTURE": walksURL.path])
        panel.agenda.refresh(reason: .launch)
        panel.walks.refresh(reason: .launch)
        await waitUntil { panel.marks == ["s2", "t2", "w1", "b1"] }

        // A later report that carries its own `t` changes only its siblings.
        let late =
            #"{"schema_version":1,"date":"2026-08-28","walks":[{"family":"b","available":true,"attention":true,"tier":"waiting","label":"Bank: 7 waiting","counts":{"waiting":7}},{"family":"t","available":true,"attention":true,"tier":"over","label":"Today: 9/2 links · 7 over limit","counts":{"links":9,"cap":2,"excess":7}}]}"#
        try Data(late.utf8).write(to: walksURL)
        panel.walks.refresh(reason: .recheck)
        await waitUntil { panel.marks == ["t2", "b7"] }

        // A failed scan keeps the last good siblings and the same `t`.
        panel.walks.processClient = client(["FAKE_BOB_WALKS_FAIL": "1"])
        panel.walks.refresh(reason: .recheck)
        await waitUntil {
            if case .stale = panel.walks.status { return true }
            return false
        }
        XCTAssertEqual(panel.marks, ["t2", "b7"])

        // An agenda with no walks report at all still shows its own mark.
        let unsupported = makePanel(walks: ["FAKE_BOB_WALKS_UNSUPPORTED": "1"])
        unsupported.walks.refresh(reason: .launch)
        unsupported.agenda.refresh(reason: .launch)
        await waitUntil { unsupported.walks.status == .unsupported && unsupported.marks == ["t2"] }
    }

    func testFailedAgendaRefreshKeepsMarkAndBadgeTogether() async throws {
        let panel = makePanel()
        panel.agenda.refresh(reason: .launch)
        await waitUntil { panel.marks == ["t2"] }
        panel.agenda.processClient = client(["FAKE_BOB_AGENDA_FAIL": "1"])
        panel.agenda.refresh(reason: .show)
        await waitUntil { panel.model.agendaPresentation?.isStale == true }
        XCTAssertEqual(panel.marks, ["t2"])
        XCTAssertEqual(panel.badge, "TODAY 4/2")
    }

    func testTypingDoesNoTodayWork() async throws {
        let directory = try scratchDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recordURL = directory.appendingPathComponent("record")
        let record = ["FAKE_BOB_RECORD_PATH": recordURL.path]
        let panel = makePanel(agenda: record, walks: record)
        panel.model.processClient = client([:])
        panel.agenda.refresh(reason: .launch)
        panel.walks.refresh(reason: .launch)
        await waitUntil { panel.marks == ["s2", "t2", "w1", "b1"] }

        var publishes = 0
        let cancellable = panel.model.$agendaPresentation.dropFirst().sink { _ in publishes += 1 }
        defer { cancellable.cancel() }
        for draft in ["b", "bu", "buy", "buy ", "buy m"] {
            panel.model.plainDraft = draft
            panel.model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        }
        await waitUntil {
            if case .ready = panel.model.previewState { return true }
            return false
        }
        XCTAssertEqual(publishes, 0)
        XCTAssertEqual(invocations(recordURL, containing: "--tasks"), 1)
        XCTAssertEqual(invocations(recordURL, containing: "walks"), 1)
    }

    /// The fixed-size marks fit beside every other title accessory without
    /// widening or wrapping the row, down to the narrowest panel.
    func testFourMarksFitTheBusiestTitleRow() throws {
        for keepCount in [nil, 12] as [Int?] {
            let row = CaptureAgendaFourMarkFixture.presentation(
                today: day, keepCount: keepCount
            ).titleRow
            XCTAssertEqual(row.walkMarks.map(\.family), ["s", "t", "w", "b"])
            let plain = CaptureAgendaFourMarkFixture.presentation(
                today: day, includesMarks: false, keepCount: nil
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

/// The busiest idle title: four multi-digit marks beside the worked and
/// off-clock summaries and the stale caption, with an optional Keep mark.
/// An agent count adds the fifth mark, `a`, and a Gmail count both envelopes.
@MainActor
enum CaptureAgendaFourMarkFixture {
    static func presentation(
        today: String,
        includesMarks: Bool = true,
        isStale: Bool = true,
        keepCount: Int? = nil,
        agentCount: Int? = nil,
        gmailCount: Int? = nil
    ) -> CaptureAgendaPresentation {
        let label = "Today: 22/10 links · 12 over limit"
        let agenda = CaptureAgendaSnapshot(
            ok: true,
            date: today,
            completedSummary: CaptureAgendaCompletedSummary(
                count: 12,
                minutes: 495,
                offClock: CaptureAgendaOffClockSummary(count: 2, minutes: 105)
            ),
            planBudget: CapturePlanBudget(
                status: "over",
                links: CapturePlanBudgetMeter(count: 22, cap: 10, over: true)
            ),
            todayWalk: includesMarks
                ? WalkAttention(
                    family: .today, name: "today", available: true, attention: true,
                    tier: "over", label: label, count: 12,
                    meter: WalkAttentionLinkMeter(links: 22, cap: 10)) : nil
        )
        return CaptureAgendaPresentation(
            snapshot: agenda,
            today: today,
            now: nil,
            locale: Locale(identifier: "en_US_POSIX"),
            isStale: isStale,
            walks: includesMarks
                ? walks(today: today, agentCount: agentCount, gmailCount: gmailCount) : nil,
            keep: keepCount.map { keep(today: today, count: $0) }
        )
    }

    static func walks(
        today: String, agentCount: Int? = nil, gmailCount: Int? = nil
    ) -> WalkAttentionSnapshot {
        WalkAttentionSnapshot(
            date: today,
            walks: [
                WalkAttention(
                    family: .review, name: "review", available: true, attention: true,
                    tier: "next", label: "Review: 16 due · 16 commitments — NEXT first",
                    count: 16),
                WalkAttention(
                    family: .lanes, name: "lanes", available: true, attention: true,
                    tier: "over", label: "Lanes over limit: NEXT 31/20", count: 11),
                WalkAttention(
                    family: .bank, name: "bank", available: true, attention: true,
                    tier: "waiting", label: "Bank: 23 waiting · oldest Tue Aug 4", count: 23),
            ],
            agentWalk: agentCount.map {
                WalkAttention(
                    family: .agents, name: "agents", available: true, attention: true,
                    tier: "needs_you", label: "Agents: \($0) need you", count: $0)
            },
            gmailTasks: gmailCount.map {
                GmailTasksReport(
                    news: GmailTasksReport.Pill(
                        count: $0, label: "\($0) new or replied email tasks",
                        lines: ["↩ Ada · 9d — job"]),
                    due: GmailTasksReport.Pill(
                        count: $0, label: "\($0) email tasks due again",
                        lines: ["Stale 2d · Bo — house"]))
            }
        )
    }

    private static func keep(today: String, count: Int) -> KeepStatusSnapshot {
        KeepStatusSnapshot(
            configured: true,
            indicator: KeepIndicator(
                show: true, tone: .fresh, count: count, reason: "fresh",
                label: "\(count) Google Keep notes to pull",
                lines: ["Google Keep · \(count) notes to pull"]),
            checkedAt: nil,
            localDay: today,
            readDay: today,
            reason: "fresh"
        )
    }
}
