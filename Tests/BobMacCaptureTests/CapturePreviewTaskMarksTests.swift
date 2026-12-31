import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Preview task-mark behavior and visual review renders in `BobMacCapture`:
/// - Visible-panel timed `then.at` transitions for active previews and pull-in
///   choice rows with fake clock + zero Bob calls, rechecked on show, wake,
///   clock change, and preview replacement.
/// - `BlockDiffCard` renders `before`/`after` marks around `link_range` with
///   offered lock/link/forward badges ahead of `after` marks and zero height
///   inflation or duplicate TODO pills on `task_blocks`.
/// - `CapturePullInOfferRow` stays at `pullInRowHeight` (44 pt) with marks.
/// - Rendered PNG review across light, dark, narrow, and increased contrast
///   when `BOB_MAC_CAPTURE_RENDER_DIR` is set.
@MainActor
final class CapturePreviewTaskMarksTests: XCTestCase {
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

    private func decodeFixture(_ name: String) throws -> CaptureCommandSuccess {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent(name)
        let response = try JSONDecoder().decode(
            CaptureCommandResponse.self,
            from: Data(contentsOf: url)
        )
        guard case .success(let success) = response else {
            XCTFail("Expected success response in \(name)")
            throw NSError(domain: "CapturePreviewTaskMarksTests", code: 1)
        }
        return success
    }

    // MARK: - Timed transitions on visible previews and offers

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
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    func testVisiblePanelTimerAdvancesPreviewMarkThenTransitionWithoutBobCalls() async throws {
        let startNow = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-08-28T09:10:00-04:00"))
        let clock = FakeClock(startNow)
        let workspaceCenter = NotificationCenter()
        let defaultCenter = NotificationCenter()
        let scheduler = FakeMarkTimerScheduler()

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

        let closeSuccess = try decodeFixture("preview-marks-close.json")
        let transitionAt = try XCTUnwrap(closeSuccess.nextMarkTransition(after: startNow))
        XCTAssertGreaterThan(transitionAt, startNow)
        model.plainDraft = "x!3"
        model.previewResult = closeSuccess
        model.previewResults = closeSuccess.normalizedCaptures
        model.previewState = .ready(closeSuccess)

        // Hidden panel arms no timer.
        XCTAssertFalse(model.panelVisible)
        XCTAssertEqual(scheduler.activeCount, 0)

        // Showing the panel with a retained draft stamps `markClockNow` and
        // arms one timer for `then.at` without invoking Bob.
        model.prepareForPresentation()
        XCTAssertTrue(model.panelVisible)
        XCTAssertEqual(model.previewPresentation.markClockNow, startNow)
        XCTAssertEqual(scheduler.activeCount, 1)
        XCTAssertEqual(
            try XCTUnwrap(scheduler.latestActive).delay,
            transitionAt.timeIntervalSince(startNow),
            accuracy: 0.01
        )

        // Advancing the fake clock and firing the timer updates `markClockNow`
        // and clears the timer when no further transition remains.
        clock.now = transitionAt
        scheduler.fireLatest()
        XCTAssertEqual(model.previewPresentation.markClockNow, transitionAt)
        XCTAssertEqual(scheduler.activeCount, 0)

        // System clock rollback re-arms the timer immediately.
        let rolledBack = startNow.addingTimeInterval(60)
        clock.now = rolledBack
        defaultCenter.post(name: .NSSystemClockDidChange, object: nil)
        await waitUntil { model.previewPresentation.markClockNow == rolledBack }
        XCTAssertEqual(scheduler.activeCount, 1)

        // Wake rechecks and keeps one active timer.
        let afterWake = startNow.addingTimeInterval(120)
        clock.now = afterWake
        workspaceCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        await waitUntil { model.previewPresentation.markClockNow == afterWake }
        XCTAssertEqual(scheduler.activeCount, 1)

        // Clearing the preview cancels the timer and clears `markClockNow`.
        model.previewState = .idle
        XCTAssertEqual(scheduler.activeCount, 0)
        XCTAssertNil(model.previewPresentation.markClockNow)

        // A visible pull-in choice card with a timed mark arms the same single
        // timer and advances when fired, then clears cleanly on dismissal.
        let pullInAtISO = "2026-08-28T09:40:00.001-04:00"
        let pullInAt = try XCTUnwrap(CaptureRFC3339Date.date(from: pullInAtISO))
        let timedMark = CaptureTaskMark(
            kind: .agent,
            place: .after,
            order: 40,
            glyph: .robot,
            badge: .dot,
            text: "@apollo",
            hue: .orange,
            label: "bob-cli-1ax · Running on apollo · since 09:10",
            then: CaptureTaskMarkThen(
                at: pullInAtISO,
                badge: .dashed,
                label: "bob-cli-1ax · Checking apollo · last seen 09:15"
            )
        )
        let timedOffer = TaskCompleteUnblocked(
            notePath: "bob.md",
            blockID: "after-gate",
            line: 10,
            text: "Follow up after launch gate",
            previousStatusSymbol: "?",
            previousStatusName: "Blocked",
            statusSymbol: "*",
            statusName: "Next",
            offer: TaskCompleteOffer(
                key: "offer-timed",
                n: 1,
                group: "hand_off",
                destination: TaskCompleteOfferDestination(
                    entryName: "BUILD",
                    entryRole: "next_up"
                )
            ),
            marks: [timedMark]
        )
        let timedRow = CapturePullInChoiceRow(
            offerRow: timedOffer,
            blockedRow: nil,
            group: "hand_off",
            project: nil
        )
        model.pullInChoice = CapturePullInChoiceState(
            draftSnapshot: "x!3",
            processClientIdentity: "test",
            openAfterCapture: false,
            priorityRollSeed: "seed",
            generation: 1,
            requestID: nil,
            pullIn: CapturePullIn(supported: true, offerCount: 1),
            rows: [timedRow]
        )
        XCTAssertEqual(model.previewPresentation.markClockNow, afterWake)
        XCTAssertEqual(scheduler.activeCount, 1)
        XCTAssertEqual(
            try XCTUnwrap(scheduler.latestActive).delay,
            pullInAt.timeIntervalSince(afterWake),
            accuracy: 0.01
        )
        clock.now = pullInAt
        scheduler.fireLatest()
        XCTAssertEqual(model.previewPresentation.markClockNow, pullInAt)
        XCTAssertEqual(scheduler.activeCount, 0)
        model.pullInChoice = nil
        XCTAssertNil(model.previewPresentation.markClockNow)

        // Restoring the preview re-arms, and hiding the panel cancels it.
        clock.now = startNow
        model.previewState = .ready(closeSuccess)
        XCTAssertEqual(scheduler.activeCount, 1)
        model.prepareForDismissal()
        XCTAssertFalse(model.panelVisible)
        XCTAssertEqual(scheduler.activeCount, 0)
    }

    func testPullInChoiceRowHeightUnchangedWithMarksAndSpokenSummaryIncludesMarks() {
        let mark = CaptureTaskMark(
            kind: .agent,
            place: .after,
            order: 40,
            glyph: .robot,
            badge: .check,
            text: "@athena",
            hue: .blue,
            tone: .good,
            label: "bob-cli-review · Ready for review on athena"
        )
        let offer = TaskCompleteUnblocked(
            notePath: "bob.md",
            blockID: "after-gate",
            line: 10,
            text: "Follow up after launch gate",
            previousStatusSymbol: "?",
            previousStatusName: "Blocked",
            statusSymbol: "*",
            statusName: "Next",
            offer: TaskCompleteOffer(
                key: "offer-1",
                n: 1,
                group: "hand_off",
                destination: TaskCompleteOfferDestination(
                    entryName: "BUILD",
                    entryRole: "next_up"
                )
            ),
            marks: [mark]
        )
        let row = CapturePullInChoiceRow(
            offerRow: offer,
            blockedRow: nil,
            group: "hand_off",
            project: nil
        )
        XCTAssertTrue(
            row.accessibilityLabel.contains("bob-cli-review · Ready for review on athena")
        )

        let choice = CapturePullInChoiceState(
            draftSnapshot: "x!3",
            processClientIdentity: "test",
            openAfterCapture: false,
            priorityRollSeed: "seed",
            generation: 1,
            requestID: nil,
            pullIn: CapturePullIn(supported: true, offerCount: 1),
            rows: [row]
        )
        let view = CapturePullInOfferRow(choice: choice, row: row)
            .frame(width: 600)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 600, height: 100)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.fittingSize.height, CapturePanelLayout.pullInRowHeight, accuracy: 0.5)
    }

    // MARK: - Rendered-image visual review

    func testRenderPreviewTaskMarksToPNG() throws {
        let fixtureNames = [
            "preview-marks-close.json",
            "preview-marks-start.json",
            "preview-marks-complete.json",
            "preview-marks-toggle-link.json",
            "preview-marks-project-note.json",
            "preview-marks-note-pull.json",
        ]
        let clock = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-08-28T09:10:00-04:00"))
        let appearances: [NSAppearance.Name] = [.aqua, .darkAqua]

        for fixtureName in fixtureNames {
            let success = try decodeFixture(fixtureName)
            let base = fixtureName.replacingOccurrences(of: ".json", with: "")
            let widths: [CGFloat] = base == "preview-marks-close" ? [760, 620, 440] : [760, 620]
            for width in widths {
                for appearance in appearances {
                    try renderPane(
                        success: success,
                        clock: clock,
                        width: width,
                        appearance: appearance,
                        increasedContrast: false,
                        name: "\(base)-\(Int(width))"
                    )
                }
            }
            for appearance in appearances {
                try renderPane(
                    success: success,
                    clock: clock,
                    width: 620,
                    appearance: appearance,
                    increasedContrast: true,
                    name: "\(base)-620-ic"
                )
            }
        }

        // Also render pull-in offer and muted still-blocked rows from the real close fixture.
        let closeSuccess = try decodeFixture("preview-marks-close.json")
        let offerRows = closeSuccess.allUnblockedRows.map {
            CapturePullInChoiceRow(offerRow: $0, blockedRow: nil, group: "hand_off", project: nil)
        }
        let mutedRows = (closeSuccess.pomodoroClose?.stillBlocked ?? []).map {
            CapturePullInChoiceRow(offerRow: nil, blockedRow: $0, group: "hand_off", project: nil)
        }
        let choice = CapturePullInChoiceState(
            draftSnapshot: "x!3",
            processClientIdentity: "test",
            openAfterCapture: false,
            priorityRollSeed: "preview-task-marks",
            generation: 1,
            requestID: nil,
            pullIn: CapturePullIn(supported: true, offerCount: offerRows.count),
            rows: offerRows + mutedRows
        )
        let rowsView = VStack(alignment: .leading, spacing: 4) {
            ForEach(offerRows) { row in
                CapturePullInOfferRow(choice: choice, row: row, markClockNow: clock)
            }
            ForEach(mutedRows) { row in
                CapturePullInMutedRow(row: row, markClockNow: clock)
            }
        }
        .padding(12)
        for appearance in appearances {
            try RenderFixtureWriter.write(
                rowsView,
                name: "preview-marks-pull-in-rows-620",
                width: 620,
                appearance: appearance
            )
        }
    }

    private func renderPane(
        success: CaptureCommandSuccess,
        clock: Date,
        width: CGFloat,
        appearance: NSAppearance.Name,
        increasedContrast: Bool,
        name: String
    ) throws {
        let model = CapturePanelModel()
        model.previewResult = success
        model.previewResults = success.normalizedCaptures
        model.previewPresentation.markClockNow = clock
        model.previewState = .ready(success)
        let pane = PreviewPane(model: model, preview: model.previewPresentation)
            .padding(12)
            .environment(\._colorSchemeContrast, increasedContrast ? .increased : .standard)
        try RenderFixtureWriter.write(
            pane,
            name: name,
            width: width,
            appearance: appearance
        )
    }
}
