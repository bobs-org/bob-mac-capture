import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Hosted proof for agenda planning marks (`🔓` unblocked, `🔑` frees):
/// - Agenda paints immediately without waiting for `bob walks`, and either
///   arrival order produces the same presentation and layout plan.
/// - Merging `link_marks` preserves the agenda's own marks, manually expanded
///   fold units, and `WalkAttentionStore`'s last-good same-day behavior.
/// - Covers plain + embed to the same task, moved rows, wrong-day data, zero
///   added row height, and tight-width compact layout.
@MainActor
final class AgendaPlanningMarksPanelTests: XCTestCase {
    private let day = "2026-08-28"
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("planning-marks-\(UUID().uuidString)", isDirectory: true)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var agendaURL: URL { directory.appendingPathComponent("agenda.json") }
    private var walksURL: URL { directory.appendingPathComponent("walks.json") }

    private func fakeBobPath() -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-bob")
            .path
    }

    private func client(_ environment: [String: String]) -> BobProcessClient {
        BobProcessClient(
            executablePath: fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
                .merging(environment) { $1 }
        )
    }

    private func writeAgenda(
        firstLine: Int = 5,
        secondLine: Int = 6,
        secondMarker: String = "embedded",
        firstBadge: String = "dot"
    ) throws {
        let json = """
            {
              "ok": true,
              "schema_version": 1,
              "date": "\(day)",
              "completed_summary": { "count": 0, "minutes": 0 },
              "pomodoros": [
                {
                  "line": 4,
                  "name": "BUILD",
                  "is_current": true,
                  "task_link_count": 2,
                  "role": "current",
                  "starts_at": "\(day)T09:00",
                  "ends_at": "\(day)T09:30",
                  "items": [
                    {
                      "index": 1,
                      "ledger_line": \(firstLine),
                      "marker": "plain",
                      "resolution": "resolved",
                      "relative_target": "sase.md",
                      "block_id": "epic",
                      "text": "Ship planning marks",
                      "status_symbol": "/",
                      "status_name": "In Progress",
                      "status_type": "IN_PROGRESS",
                      "lines": [
                        { "depth": 1, "kind": "bullet", "text": "Child detail line" }
                      ],
                      "marks": [
                        {
                          "kind": "agent",
                          "place": "after",
                          "order": 40,
                          "glyph": "robot",
                          "badge": "\(firstBadge)",
                          "text": "@apollo",
                          "hue": "orange",
                          "label": "worker · Running on apollo · since 08:31"
                        },
                        {
                          "kind": "todo",
                          "place": "after",
                          "order": 50,
                          "text": "TODO 1",
                          "style": "todo",
                          "label": "1 TODO"
                        },
                        {
                          "kind": "off_clock",
                          "place": "after",
                          "order": 90,
                          "text": "off",
                          "style": "dashed",
                          "label": "Off-clock · tagged #off"
                        }
                      ]
                    },
                    {
                      "index": 2,
                      "ledger_line": \(secondLine),
                      "marker": "\(secondMarker)",
                      "resolution": "resolved",
                      "relative_target": "sase.md",
                      "block_id": "epic",
                      "text": "Ship planning marks",
                      "status_symbol": "/",
                      "status_name": "In Progress",
                      "status_type": "IN_PROGRESS",
                      "marks": [
                        {
                          "kind": "agent",
                          "place": "after",
                          "order": 40,
                          "glyph": "robot",
                          "badge": "\(firstBadge)",
                          "text": "@apollo",
                          "hue": "orange",
                          "label": "worker · Running on apollo · since 08:31"
                        }
                      ]
                    }
                  ]
                }
              ],
              "warnings": []
            }
            """
        try Data(json.utf8).write(to: agendaURL)
    }

    private func writeWalks(
        date: String? = nil,
        linkMarksJSON: String? = nil
    ) throws {
        let reportDate = date ?? day
        let linkMarksField = linkMarksJSON.map { ", \"link_marks\": \($0)" } ?? ""
        let json = """
            {
              "ok": true,
              "schema_version": 1,
              "date": "\(reportDate)",
              "walks": [
                {
                  "family": "s",
                  "name": "review",
                  "available": true,
                  "attention": true,
                  "tier": "next",
                  "label": "Review: 1 due — NEXT first",
                  "counts": { "walk": 1, "commitments": 1 }
                }
              ]\(linkMarksField)
            }
            """
        try Data(json.utf8).write(to: walksURL)
    }

    private func standardLinkMarksJSON(line: Int = 5, freesCount: Int = 2) -> String {
        """
        [
          {
            "ledger_line": \(line),
            "path": "sase.md",
            "block_id": "epic",
            "marks": [
              {
                "kind": "unblocked",
                "place": "after",
                "order": 60,
                "text": "🔓",
                "label": "Unblocked today by ✓ Prep"
              },
              {
                "kind": "frees",
                "place": "after",
                "order": 70,
                "text": "🔑 \(freesCount)",
                "label": "Closing this frees \(freesCount) tasks\\n• Follow up · sase"
              }
            ]
          }
        ]
        """
    }

    private struct Panel {
        let model: CapturePanelModel
        let agenda: CaptureAgendaStore
        let walks: WalkAttentionStore

        @MainActor func taskMarks(at index: Int) -> [CaptureTaskMark] {
            guard let task = model.agendaPresentation?.groups.first?.tasks[index] else {
                return []
            }
            return task.fullRows.first?.marks ?? []
        }
    }

    private func makePanel(
        walksEnvironment: [String: String] = [:],
        agendaToday: String? = nil
    ) -> Panel {
        let effectiveToday = agendaToday ?? day
        let agendaStore = CaptureAgendaStore(
            processClient: client(["FAKE_BOB_AGENDA_FIXTURE": agendaURL.path]),
            vaultRootPath: "/vault",
            today: { effectiveToday },
            workspaceCenter: NotificationCenter(),
            defaultCenter: NotificationCenter()
        )
        let walksStore = WalkAttentionStore(
            processClient: client(
                ["FAKE_BOB_WALKS_FIXTURE": walksURL.path]
                    .merging(walksEnvironment) { $1 }
            ),
            vaultRootPath: "/vault",
            today: { effectiveToday },
            debounceInterval: { _ in 0.02 },
            workspaceCenter: NotificationCenter(),
            defaultCenter: NotificationCenter()
        )
        let model = CapturePanelModel(
            debounceNanoseconds: 0,
            agendaToday: { effectiveToday },
            agendaWorkspaceCenter: NotificationCenter(),
            agendaDefaultCenter: NotificationCenter()
        )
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
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    // MARK: - Non-blocking paint & arrival order

    func testAgendaPaintsWithoutWaitingAndBothArrivalOrdersMatch() async throws {
        try writeAgenda()
        try writeWalks(linkMarksJSON: standardLinkMarksJSON(line: 5, freesCount: 2))

        // Agenda answers before walks starts; agenda paints immediately without waiting.
        let agendaFirst = makePanel()
        agendaFirst.agenda.refresh(reason: .launch)
        await waitUntil { agendaFirst.model.agendaPresentation?.state == .agenda }
        XCTAssertNil(agendaFirst.walks.snapshot)
        XCTAssertEqual(
            agendaFirst.taskMarks(at: 0).map(\.kind),
            [.agent, .todo, .offClock]
        )

        // When walks lands, planning marks merge in Bob's order without losing agenda marks.
        agendaFirst.walks.refresh(reason: .launch)
        await waitUntil {
            agendaFirst.taskMarks(at: 0).map(\.kind)
                == [.agent, .todo, .unblocked, .frees, .offClock]
        }

        // Walks-first order lands on the exact same presentation and layout plan.
        let walksFirst = makePanel()
        walksFirst.walks.refresh(reason: .launch)
        await waitUntil { walksFirst.walks.status == .ready }
        walksFirst.agenda.refresh(reason: .launch)
        await waitUntil {
            walksFirst.taskMarks(at: 0).map(\.kind)
                == [.agent, .todo, .unblocked, .frees, .offClock]
        }
        XCTAssertEqual(agendaFirst.model.agendaPresentation, walksFirst.model.agendaPresentation)
        XCTAssertEqual(agendaFirst.model.agendaPlan, walksFirst.model.agendaPlan)
    }

    // MARK: - Folds preserved across planning-mark updates

    func testWalksPlanningMarkArrivalAndUpdatePreserveAgendaExpanded() async throws {
        try writeAgenda()
        try writeWalks(linkMarksJSON: standardLinkMarksJSON(line: 5, freesCount: 2))

        let panel = makePanel()
        panel.model.agendaBudget = 90
        panel.agenda.refresh(reason: .show)
        await waitUntil { panel.model.agendaPresentation?.state == .agenda }

        let taskID = try XCTUnwrap(panel.model.agendaPresentation?.groups.first?.tasks.first?.id)
        panel.model.expandAgendaUnit(taskID)
        XCTAssertTrue(panel.model.agendaExpanded.contains(taskID))
        XCTAssertEqual(panel.model.agendaPlan?.taskStates[taskID], .full)

        // Walks arrives with planning marks -> fold expansion stays intact.
        panel.walks.refresh(reason: .launch)
        await waitUntil {
            panel.taskMarks(at: 0).map(\.kind) == [.agent, .todo, .unblocked, .frees, .offClock]
        }
        XCTAssertTrue(panel.model.agendaExpanded.contains(taskID))
        XCTAssertEqual(panel.model.agendaPlan?.taskStates[taskID], .full)

        // Walks updates the frees count -> fold expansion stays intact.
        try writeWalks(linkMarksJSON: standardLinkMarksJSON(line: 5, freesCount: 4))
        panel.walks.refresh(reason: .watcher)
        await waitUntil {
            panel.taskMarks(at: 0).first(where: { $0.kind == .frees })?.text == "🔑 4"
        }
        XCTAssertTrue(panel.model.agendaExpanded.contains(taskID))
        XCTAssertEqual(panel.model.agendaPlan?.taskStates[taskID], .full)

        // Mark-only agenda update keeps both the expanded fold and merged walks marks.
        try writeAgenda(firstBadge: "dashed")
        panel.agenda.refresh(reason: .watcher)
        await waitUntil {
            panel.taskMarks(at: 0).first(where: { $0.kind == .agent })?.badge == .dashed
        }
        XCTAssertTrue(panel.model.agendaExpanded.contains(taskID))
        XCTAssertEqual(
            panel.taskMarks(at: 0).map(\.kind),
            [.agent, .todo, .unblocked, .frees, .offClock]
        )
    }

    // MARK: - Store last-good same-day behavior & wrong-day guard

    func testFailureKeepsLastGoodSameDayPlanningMarksAndClearDropsThem() async throws {
        try writeAgenda()
        try writeWalks(linkMarksJSON: standardLinkMarksJSON(line: 5, freesCount: 2))

        let panel = makePanel()
        panel.agenda.refresh(reason: .launch)
        panel.walks.refresh(reason: .launch)
        await waitUntil {
            panel.taskMarks(at: 0).map(\.kind) == [.agent, .todo, .unblocked, .frees, .offClock]
        }

        // Subsequent walks failure enters `.stale` and keeps the last-good same-day marks.
        let workingWalksClient = panel.walks.processClient
        panel.walks.processClient = client(["FAKE_BOB_WALKS_FAIL": "1"])
        panel.walks.refresh(reason: .submit)
        await waitUntil {
            if case .stale = panel.walks.status { return true }
            return false
        }
        XCTAssertEqual(
            panel.taskMarks(at: 0).map(\.kind),
            [.agent, .todo, .unblocked, .frees, .offClock]
        )

        // A later report without `link_marks` clears only the planning marks.
        try writeWalks(linkMarksJSON: nil)
        panel.walks.processClient = workingWalksClient
        panel.walks.refresh(reason: .recheck)
        await waitUntil {
            panel.walks.status == .ready
                && panel.taskMarks(at: 0).map(\.kind) == [.agent, .todo, .offClock]
        }
    }

    func testWrongDayWalksReportNeverShowsPlanningMarks() async throws {
        try writeAgenda()
        try writeWalks(
            date: "2026-08-27",
            linkMarksJSON: standardLinkMarksJSON(line: 5, freesCount: 2)
        )

        let panel = makePanel()
        panel.agenda.refresh(reason: .launch)
        panel.walks.refresh(reason: .launch)
        await waitUntil {
            panel.model.agendaPresentation?.state == .agenda && panel.walks.lastRefreshedAt != nil
        }
        XCTAssertNil(panel.walks.snapshot)
        XCTAssertEqual(panel.taskMarks(at: 0).map(\.kind), [.agent, .todo, .offClock])
    }

    // MARK: - Moved row & plain-vs-embed on hosted panel

    func testMovedRowDropsStalePlanningMarksUntilWalksCatchesUp() async throws {
        try writeAgenda(firstLine: 5, secondLine: 6)
        try writeWalks(linkMarksJSON: standardLinkMarksJSON(line: 5, freesCount: 1))

        let panel = makePanel()
        panel.agenda.refresh(reason: .launch)
        panel.walks.refresh(reason: .launch)
        await waitUntil {
            panel.taskMarks(at: 0).map(\.kind) == [.agent, .todo, .unblocked, .frees, .offClock]
        }

        // Row moves from line 5 to line 8 in the agenda before walks refreshes.
        try writeAgenda(firstLine: 8, secondLine: 9)
        panel.agenda.refresh(reason: .watcher)
        await waitUntil {
            panel.taskMarks(at: 0).map(\.kind) == [.agent, .todo, .offClock]
        }

        // Walks catches up with line 8 -> planning marks reappear.
        try writeWalks(linkMarksJSON: standardLinkMarksJSON(line: 8, freesCount: 1))
        panel.walks.refresh(reason: .watcher)
        await waitUntil {
            panel.taskMarks(at: 0).map(\.kind) == [.agent, .todo, .unblocked, .frees, .offClock]
        }
    }

    func testPlainLinkAndEmbedToSameTaskOnHostedPanel() async throws {
        try writeAgenda(firstLine: 5, secondLine: 6, secondMarker: "embedded")
        let bothLines = """
            [
              {
                "ledger_line": 5,
                "path": "sase.md",
                "block_id": "epic",
                "marks": [
                  { "kind": "unblocked", "place": "after", "order": 60, "text": "🔓",
                    "label": "Unblocked today by ✓ Prep" }
                ]
              },
              {
                "ledger_line": 6,
                "path": "sase.md",
                "block_id": "epic",
                "marks": [
                  { "kind": "unblocked", "place": "after", "order": 60, "text": "🔓",
                    "label": "Unblocked today by ✓ Prep" }
                ]
              }
            ]
            """
        try writeWalks(linkMarksJSON: bothLines)

        let panel = makePanel()
        panel.agenda.refresh(reason: .launch)
        panel.walks.refresh(reason: .launch)
        await waitUntil {
            panel.taskMarks(at: 0).map(\.kind) == [.agent, .todo, .unblocked, .offClock]
        }
        // The embedded duplicate on line 6 keeps only its agenda agent mark.
        XCTAssertEqual(panel.taskMarks(at: 1).map(\.kind), [.agent])
    }

    // MARK: - Height & compact layout

    func testPlanningMarksAddNoHeightAndStayVisibleInCompactMode() {
        let measurer = CaptureAgendaRowMeasurer()
        let unblocked = CaptureTaskMark(
            kind: .unblocked,
            order: 60,
            text: "🔓",
            label: "Unblocked today by ✓ Prep"
        )
        let frees = CaptureTaskMark(
            kind: .frees,
            order: 70,
            text: "🔑 2",
            label: "Closing this frees 2 tasks\n• Follow up · sase"
        )
        let robot = CaptureTaskMark(
            kind: .agent,
            order: 40,
            glyph: .robot,
            badge: .dot,
            text: "@apollo",
            hue: .orange,
            label: "worker · Running on apollo"
        )
        let todo = CaptureTaskMark(
            kind: .todo,
            order: 50,
            text: "TODO 1",
            style: .todo,
            label: "1 TODO"
        )
        let offClock = CaptureTaskMark(
            kind: .offClock,
            order: 90,
            text: "off",
            style: .dashed,
            label: "Off-clock"
        )
        let combos: [[CaptureTaskMark]] = [
            [unblocked],
            [frees],
            [unblocked, frees],
            [robot, todo, unblocked, frees, offClock],
        ]
        for (kind, lineLimit) in [
            (CaptureAgendaRowKind.taskHeadline, 1),
            (.taskHeadline, 2),
            (.duplicate, 1),
        ] {
            let text = kind == .duplicate ? "Short title ↑ in BUILD" : "Short title"
            let baseline = measurer.height(
                for: CaptureAgendaRow(kind: kind, text: text, depth: 0, lineLimit: lineLimit),
                role: .current,
                at: 520
            )
            for marks in combos {
                let markedHeight = measurer.height(
                    for: CaptureAgendaRow(
                        kind: kind,
                        text: text,
                        depth: 0,
                        lineLimit: lineLimit,
                        marks: marks
                    ),
                    role: .current,
                    at: 520
                )
                XCTAssertEqual(markedHeight, baseline, accuracy: 0.5, "\(kind)")
            }
        }

        // In compact mode, planning marks stay intact (they have no separate glyph to drop text).
        func measure<V: View>(_ view: V) -> CGSize {
            let host = NSHostingView(rootView: view)
            host.layoutSubtreeIfNeeded()
            return host.fittingSize
        }
        let fullPlanningWidth = measure(TaskMarksView(marks: [unblocked, frees], compact: false))
            .width
        let compactPlanningWidth = measure(TaskMarksView(marks: [unblocked, frees], compact: true))
            .width
        XCTAssertGreaterThan(fullPlanningWidth, 0)
        XCTAssertEqual(fullPlanningWidth, compactPlanningWidth, accuracy: 0.5)
    }
}
