import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Agenda task-mark behavior in `BobMacCapture`:
/// - One visible-panel timer for the earliest future `then.at`, rechecked on
///   show, wake, clock change, and snapshot replacement, with a fake clock and
///   zero extra Bob calls.
/// - `agendaExpanded` preservation across mark-only updates vs ordinary resets
///   on structural updates and hide.
/// - Zero added row height, height-consistency across folds, and narrow-width
///   `@machine` dropping (robot keeps robot, armed keeps `@machine`).
@MainActor
final class CaptureAgendaTaskMarksTests: XCTestCase {
    @MainActor
    private final class FakeMarkTimerScheduler {
        struct Scheduled {
            let delay: TimeInterval
            let fire: @MainActor () -> Void
        }

        private final class CancelledStore: @unchecked Sendable {
            private let lock = NSLock()
            private var indices: Set<Int> = []

            func markCancelled(_ index: Int) {
                lock.lock()
                defer { lock.unlock() }
                indices.insert(index)
            }

            func isCancelled(_ index: Int) -> Bool {
                lock.lock()
                defer { lock.unlock() }
                return indices.contains(index)
            }
        }

        private let cancelledStore = CancelledStore()
        private(set) var scheduled: [Scheduled] = []

        var activeCount: Int {
            scheduled.indices.filter { !cancelledStore.isCancelled($0) }.count
        }

        var latestActive: Scheduled? {
            guard let index = scheduled.indices.last(where: { !cancelledStore.isCancelled($0) })
            else {
                return nil
            }
            return scheduled[index]
        }

        func schedule(
            delay: TimeInterval,
            fire: @escaping @MainActor () -> Void
        ) -> CapturePanelModel.AgendaMarkTimerCancel {
            let index = scheduled.count
            scheduled.append(Scheduled(delay: delay, fire: fire))
            let store = cancelledStore
            return {
                store.markCancelled(index)
            }
        }

        func fireLatest() {
            guard let index = scheduled.indices.last(where: { !cancelledStore.isCancelled($0) })
            else {
                XCTFail("Expected an active mark timer to fire")
                return
            }
            let callback = scheduled[index].fire
            cancelledStore.markCancelled(index)
            callback()
        }
    }

    private final class FakeClock: @unchecked Sendable {
        var now: Date

        init(_ now: Date) {
            self.now = now
        }
    }

    private func fakeBobPath() throws -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func fixture(_ name: String) throws -> CaptureAgendaSnapshot {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent(name)
        return try JSONDecoder().decode(CaptureAgendaSnapshot.self, from: Data(contentsOf: url))
    }

    private func writeTempJSON(_ json: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("agenda-marks-\(UUID().uuidString).json")
        try Data(json.utf8).write(to: url)
        return url
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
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

    private func makeFixtureJSON(
        title: String = "Watch worker",
        firstBadge: String = "dot",
        firstAt: String? = "2026-08-28T09:30:00.001-04:00",
        secondAt: String? = "2026-08-28T09:45:00.001-04:00"
    ) -> String {
        let firstThen: String
        if let firstAt {
            firstThen =
                ",\"then\":{\"at\":\"\(firstAt)\",\"badge\":\"dashed\","
                + "\"label\":\"worker · Checking apollo · last seen 09:05\"}"
        } else {
            firstThen = ""
        }
        let secondThen: String
        if let secondAt {
            secondThen =
                ",\"then\":{\"at\":\"\(secondAt)\",\"badge\":\"dashed\","
                + "\"label\":\"second · Checking athena · last seen 09:20\"}"
        } else {
            secondThen = ""
        }
        return """
            {
              "ok": true,
              "schema_version": 1,
              "date": "2026-08-28",
              "completed_summary": { "count": 0, "minutes": 0 },
              "pomodoros": [
                {
                  "line": 4,
                  "name": "FIX",
                  "is_current": true,
                  "task_link_count": 2,
                  "role": "current",
                  "starts_at": "2026-08-28T09:00",
                  "ends_at": "2026-08-28T09:30",
                  "items": [
                    {
                      "index": 1,
                      "ledger_line": 5,
                      "resolution": "resolved",
                      "relative_target": "tasks.md",
                      "block_id": "first",
                      "text": "\(title)",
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
                          "label": "worker · Running on apollo · since 08:31"\(firstThen)
                        }
                      ]
                    },
                    {
                      "index": 2,
                      "ledger_line": 6,
                      "resolution": "resolved",
                      "relative_target": "tasks.md",
                      "block_id": "second",
                      "text": "Second worker",
                      "status_symbol": "/",
                      "status_name": "In Progress",
                      "status_type": "IN_PROGRESS",
                      "marks": [
                        {
                          "kind": "agent",
                          "place": "after",
                          "order": 40,
                          "glyph": "robot",
                          "badge": "dot",
                          "text": "@athena",
                          "hue": "blue",
                          "label": "second · Running on athena · since 08:45"\(secondThen)
                        }
                      ]
                    }
                  ]
                }
              ],
              "warnings": []
            }
            """
    }

    // MARK: - Visible-panel timer with fake clock

    func testVisiblePanelMarkTimerFiresRechecksOnShowWakeClockAndReplacementWithoutBobCalls()
        async throws
    {
        let fixtureURL = try writeTempJSON(makeFixtureJSON())
        defer { try? FileManager.default.removeItem(at: fixtureURL) }
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("bob-record-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: recordURL) }

        let clock = FakeClock(
            try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-08-28T09:10:00-04:00"))
        )
        let firstAt = try XCTUnwrap(
            CaptureRFC3339Date.date(from: "2026-08-28T09:30:00.001-04:00")
        )
        let secondAt = try XCTUnwrap(
            CaptureRFC3339Date.date(from: "2026-08-28T09:45:00.001-04:00")
        )
        let workspaceCenter = NotificationCenter()
        let defaultCenter = NotificationCenter()
        let scheduler = FakeMarkTimerScheduler()

        let store = CaptureAgendaStore(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_AGENDA_FIXTURE": fixtureURL.path,
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            vaultRootPath: "/tmp",
            today: { "2026-08-28" },
            now: { clock.now },
            workspaceCenter: NotificationCenter(),
            defaultCenter: NotificationCenter()
        )
        let model = CapturePanelModel(
            debounceNanoseconds: 0,
            agendaNow: { clock.now },
            agendaToday: { "2026-08-28" },
            agendaWorkspaceCenter: workspaceCenter,
            agendaDefaultCenter: defaultCenter,
            agendaMarkTimerScheduler: { delay, fire in
                scheduler.schedule(delay: delay, fire: fire)
            }
        )
        model.agendaStore = store
        store.refresh(reason: .launch)
        await waitUntil { model.agendaStore?.snapshot != nil }

        func bobCallCount() -> Int {
            guard let text = try? String(contentsOf: recordURL, encoding: .utf8) else {
                return 0
            }
            return text.split(whereSeparator: \.isNewline).filter {
                $0.hasPrefix("argv=")
            }.count
        }
        let initialBobCalls = bobCallCount()
        XCTAssertEqual(initialBobCalls, 1)

        // Hidden panel arms no timer.
        XCTAssertFalse(model.panelVisible)
        XCTAssertEqual(scheduler.scheduled.count, 0)

        // Show arms exactly one timer for the earliest future `then.at`.
        model.prepareForPresentation()
        XCTAssertTrue(model.panelVisible)
        XCTAssertEqual(scheduler.scheduled.count, 1)
        XCTAssertEqual(
            try XCTUnwrap(scheduler.latestActive).delay,
            firstAt.timeIntervalSince(clock.now),
            accuracy: 0.01
        )
        XCTAssertEqual(
            model.agendaPresentation?.groups[0].tasks[0].fullRows[0].marks.first?.badge,
            .dot
        )

        // Fire timer 1 at `firstAt`: first mark flips to `.dashed`, timer re-arms for `secondAt`,
        // and Bob is never called.
        clock.now = firstAt
        scheduler.fireLatest()
        XCTAssertEqual(
            model.agendaPresentation?.groups[0].tasks[0].fullRows[0].marks.first?.badge,
            .dashed
        )
        XCTAssertEqual(
            model.agendaPresentation?.groups[0].tasks[1].fullRows[0].marks.first?.badge,
            .dot
        )
        XCTAssertEqual(scheduler.scheduled.count, 2)
        XCTAssertEqual(
            try XCTUnwrap(scheduler.latestActive).delay,
            secondAt.timeIntervalSince(clock.now),
            accuracy: 0.01
        )
        XCTAssertEqual(bobCallCount(), initialBobCalls)

        // Hide cancels the timer.
        model.prepareForDismissal()
        await waitUntil { scheduler.activeCount == 0 }
        XCTAssertEqual(scheduler.activeCount, 0)

        // Clock moves past `secondAt` while hidden -> show immediately resolves without Bob calls.
        clock.now = secondAt.addingTimeInterval(5)
        model.prepareForPresentation()
        XCTAssertEqual(
            model.agendaPresentation?.groups[0].tasks[1].fullRows[0].marks.first?.badge,
            .dashed
        )
        XCTAssertEqual(scheduler.activeCount, 0)
        XCTAssertEqual(bobCallCount(), initialBobCalls)

        // Clock change backward restores `.dot` and re-arms the single timer.
        clock.now = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-08-28T09:15:00-04:00"))
        defaultCenter.post(name: .NSSystemClockDidChange, object: nil)
        await waitUntil {
            model.agendaPresentation?.groups[0].tasks[0].fullRows[0].marks.first?.badge == .dot
        }
        XCTAssertEqual(scheduler.activeCount, 1)
        XCTAssertEqual(
            try XCTUnwrap(scheduler.latestActive).delay,
            firstAt.timeIntervalSince(clock.now),
            accuracy: 0.01
        )
        XCTAssertEqual(bobCallCount(), initialBobCalls)

        // Wake after clock moved past `firstAt` updates immediately and re-arms for `secondAt`.
        clock.now = firstAt.addingTimeInterval(10)
        workspaceCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        await waitUntil {
            model.agendaPresentation?.groups[0].tasks[0].fullRows[0].marks.first?.badge == .dashed
        }
        await waitUntil { scheduler.activeCount == 1 }
        XCTAssertEqual(
            try XCTUnwrap(scheduler.latestActive).delay,
            secondAt.timeIntervalSince(clock.now),
            accuracy: 0.01
        )
        XCTAssertEqual(bobCallCount(), initialBobCalls)

        // Snapshot replacement cancels old timer and schedules for the new snapshot's `then.at`.
        let replacementAt = "2026-08-28T10:00:00.001-04:00"
        let replacementDate = try XCTUnwrap(CaptureRFC3339Date.date(from: replacementAt))
        let replacementURL = try writeTempJSON(
            makeFixtureJSON(firstAt: replacementAt, secondAt: nil)
        )
        defer { try? FileManager.default.removeItem(at: replacementURL) }
        store.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_AGENDA_FIXTURE": replacementURL.path,
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        store.refresh(reason: .watcher)
        await waitUntil {
            model.agendaPresentation?.nextMarkTransition == replacementDate
        }
        await waitUntil { scheduler.activeCount == 1 }
        XCTAssertEqual(
            try XCTUnwrap(scheduler.latestActive).delay,
            replacementDate.timeIntervalSince(clock.now),
            accuracy: 0.01
        )
        XCTAssertEqual(bobCallCount(), initialBobCalls + 1)
    }

    // MARK: - Preserving `agendaExpanded` across mark-only updates

    func testMarkOnlySnapshotUpdatePreservesAgendaExpandedWhileStructuralResetsIt() async throws {
        let initialURL = try writeTempJSON(
            makeFixtureJSON(title: "Watch worker", firstBadge: "dot")
        )
        let markOnlyURL = try writeTempJSON(
            makeFixtureJSON(title: "Watch worker", firstBadge: "dashed")
        )
        let structuralURL = try writeTempJSON(
            makeFixtureJSON(title: "Renamed worker", firstBadge: "dashed")
        )
        defer {
            try? FileManager.default.removeItem(at: initialURL)
            try? FileManager.default.removeItem(at: markOnlyURL)
            try? FileManager.default.removeItem(at: structuralURL)
        }

        let clock = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-08-28T09:10:00-04:00"))
        func client(for url: URL) throws -> BobProcessClient {
            BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_AGENDA_FIXTURE": url.path,
                ]
            )
        }

        let store = CaptureAgendaStore(
            processClient: try client(for: initialURL),
            vaultRootPath: "/tmp",
            today: { "2026-08-28" },
            now: { clock },
            workspaceCenter: NotificationCenter(),
            defaultCenter: NotificationCenter()
        )
        let model = CapturePanelModel(
            debounceNanoseconds: 0,
            agendaNow: { clock },
            agendaToday: { "2026-08-28" },
            agendaWorkspaceCenter: NotificationCenter(),
            agendaDefaultCenter: NotificationCenter()
        )
        model.agendaStore = store
        model.agendaBudget = 90
        store.refresh(reason: .show)
        await waitUntil { model.agendaStore?.snapshot != nil }

        let taskID = try XCTUnwrap(model.agendaPresentation?.groups.first?.tasks.first?.id)
        model.expandAgendaUnit(taskID)
        XCTAssertTrue(model.agendaExpanded.contains(taskID))
        XCTAssertEqual(model.agendaPlan?.taskStates[taskID], .full)

        // Mark-only snapshot update preserves `agendaExpanded` and keeps the task unfolded.
        store.processClient = try client(for: markOnlyURL)
        store.refresh(reason: .watcher)
        await waitUntil {
            model.agendaPresentation?.groups.first?.tasks.first?.fullRows.first?.marks.first?.badge
                == .dashed
        }
        XCTAssertTrue(model.agendaExpanded.contains(taskID))
        XCTAssertEqual(model.agendaPlan?.taskStates[taskID], .full)

        // Structural/title snapshot update performs the ordinary reset.
        store.processClient = try client(for: structuralURL)
        store.refresh(reason: .watcher)
        await waitUntil {
            model.agendaPresentation?.groups.first?.tasks.first?.title == "Renamed worker"
        }
        XCTAssertTrue(model.agendaExpanded.isEmpty)

        // Hide still performs the ordinary reset.
        model.expandAgendaUnit(taskID)
        XCTAssertTrue(model.agendaExpanded.contains(taskID))
        model.prepareForDismissal()
        XCTAssertTrue(model.agendaExpanded.isEmpty)
    }

    // MARK: - Height consistency & narrow-row layout

    func testTaskMarksAddNoHeightOnAgendaRows() {
        let measurer = CaptureAgendaRowMeasurer()
        let long = String(repeating: "a long title that wraps or truncates ", count: 8)
        let samples: [[CaptureTaskMark]] = [
            [
                CaptureTaskMark(
                    kind: .agent,
                    order: 40,
                    glyph: .robot,
                    badge: .ask,
                    text: "@apollo",
                    hue: .orange,
                    tone: .accent,
                    style: .pill,
                    label: "a · Needs you · apollo"
                )
            ],
            [
                CaptureTaskMark(
                    kind: .agent,
                    order: 40,
                    glyph: .robot,
                    badge: .check,
                    text: "@athena",
                    hue: .blue,
                    tone: .good,
                    badgeTone: .warn,
                    label: "a · Ready for review · athena"
                ),
                CaptureTaskMark(
                    kind: .todo,
                    order: 50,
                    text: "⚠ TODO 2",
                    style: .todoArmed,
                    label: "2 TODOs"
                ),
                CaptureTaskMark(
                    kind: .offClock,
                    order: 90,
                    text: "off",
                    style: .dashed,
                    label: "Off-clock · tagged #off"
                ),
            ],
            [
                CaptureTaskMark(
                    kind: .agent,
                    order: 40,
                    text: "@zeus",
                    textWarning: true,
                    label: "Armed · unknown machine"
                )
            ],
        ]
        for (kind, lineLimit) in [
            (CaptureAgendaRowKind.taskHeadline, 1),
            (.duplicate, 1),
            (.snoozedRow, 1),
            (.childLine, 1),
            (.taskHeadline, 2),
        ] {
            for text in ["Short", kind == .duplicate ? long + " ↑ in FIX" : long] {
                func height(_ marks: [CaptureTaskMark]) -> CGFloat {
                    let row = CaptureAgendaRow(
                        kind: kind,
                        text: text,
                        depth: kind == .childLine ? 1 : 0,
                        lineLimit: lineLimit,
                        marks: marks
                    )
                    return measurer.height(for: row, role: .current, at: 520)
                }
                let baseline = height([])
                for marks in samples {
                    XCTAssertEqual(
                        height(marks),
                        baseline,
                        accuracy: 0.5,
                        "\(kind) \(text.prefix(8))"
                    )
                }
            }
        }
    }

    func testTaskMarksFixtureMatchesPlannedHeightAcrossWidthsAndFolds() throws {
        let snapshot = try fixture("agenda-task-marks.json")
        let clock = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-08-28T09:10:00-04:00"))
        let presentation = CaptureAgendaPresentation(
            snapshot: snapshot,
            today: "2026-08-28",
            now: clock,
            locale: Locale(identifier: "en_US_POSIX")
        )
        for contentWidth in [724, 584] as [CGFloat] {
            for budget in [2_000, 520, 320, 180] as [Double] {
                let rowsWidth =
                    contentWidth - 2 * CGFloat(CaptureAgendaLayoutMetrics.panePadding)
                let plan = CaptureAgendaHeightResolver.resolve(
                    presentation: presentation,
                    budget: budget,
                    expanded: [],
                    width: rowsWidth,
                    measurer: CaptureAgendaRowMeasurer()
                )
                if budget == 520 {
                    XCTAssertFalse(
                        plan.overflows,
                        "folded budget 520 must not scroll at width=\(Int(contentWidth))"
                    )
                    XCTAssertEqual(
                        plan.groupStates[try XCTUnwrap(presentation.groups.first?.id)],
                        .oneLineTasks,
                        "folded budget 520 should fold current group tasks to one line"
                    )
                }
                let host = NSHostingView(
                    rootView: CaptureAgendaRowsView(plan: plan, presentation: presentation)
                        .frame(width: rowsWidth, alignment: .topLeading)
                )
                host.frame = NSRect(x: 0, y: 0, width: rowsWidth, height: 10)
                host.layoutSubtreeIfNeeded()
                XCTAssertEqual(
                    Double(host.fittingSize.height),
                    plan.totalHeight,
                    accuracy: 2,
                    "width=\(Int(contentWidth)) budget=\(Int(budget))"
                )
            }
        }
    }

    func testRobotMarkIsCompactInTightWidthWhileArmedMarkKeepsMachineName() {
        let running = CaptureTaskMark(
            kind: .agent,
            order: 40,
            glyph: .robot,
            badge: .dot,
            text: "@apollo",
            hue: .orange,
            label: "a · Running on apollo"
        )
        let armed = CaptureTaskMark(
            kind: .agent,
            order: 40,
            text: "@apollo",
            hue: .orange,
            label: "Armed · will run on apollo"
        )

        func measure<V: View>(_ view: V) -> CGSize {
            let host = NSHostingView(rootView: view)
            host.layoutSubtreeIfNeeded()
            return host.fittingSize
        }

        let fullRunningWidth = measure(TaskMarksView(marks: [running], compact: false)).width
        let compactRunningWidth = measure(TaskMarksView(marks: [running], compact: true)).width
        XCTAssertGreaterThan(fullRunningWidth, compactRunningWidth + 15)

        let fullArmedWidth = measure(TaskMarksView(marks: [armed], compact: false)).width
        let compactArmedWidth = measure(TaskMarksView(marks: [armed], compact: true)).width
        XCTAssertEqual(fullArmedWidth, compactArmedWidth, accuracy: 0.5)
    }
}
