import CaptureCore
import Foundation
import UserNotifications
import XCTest

@testable import BobMacCapture
@testable import RefsCore

// These tests exercise only the pure, static surfaces of NotificationService.
// UNUserNotificationCenter/UNNotification/UNNotificationResponse have no public
// initializers and instantiating the live center requires a proper app bundle
// identity, so content building, categories, and action routing are deliberately
// factored out as static functions that take/return plain values instead.
final class NotificationServiceTests: XCTestCase {
    func testSingleTaskSuccessContentIncludesSemanticTextScheduleAndTargetMetadata() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "task",
                routeLabel: "cash.md",
                target: "/Users/bryan/bob/cash.md",
                text: "Call bank",
                scheduled: "2026-08-18"
            )
        ])

        XCTAssertEqual(content.title, "Task captured")
        XCTAssertEqual(content.subtitle, "cash.md")
        XCTAssertEqual(content.body, "Call bank\nScheduled: 2026-08-18")
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 1))
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathKey] as? String,
            "/Users/bryan/bob/cash.md"
        )
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/Users/bryan/bob/cash.md"]
        )
    }

    func testNotePullNotificationNamesPickedNoteTasksAndDestinations() throws {
        let success = try closeSuccessFixture("note-pull-inbox-routed.json")
        let content = NotificationService.successContent(captures: [success])

        XCTAssertEqual(content.title, "📥 Pulled in 1 from ‹mac_inbox›")
        XCTAssertTrue(content.body.contains("Route me → WORK"), content.body)
        XCTAssertFalse(content.body.contains("Already Next"), content.body)
    }

    func testRequirementReceiptsAppendOnceAndDoNotCountAsRecoveredTasks() throws {
        let write = try closeSuccessFixture("capture-req-close-write.json")
        let content = NotificationService.successContent(captures: [write])
        XCTAssertTrue(
            content.body.contains("✓ 1 requirements met with “Ship parser”"),
            content.body)
        XCTAssertTrue(
            content.body.contains("⊘ Dropped “Handles empty input” · “No longer required”"),
            content.body)
        XCTAssertFalse(content.body.contains("Pulled in"), content.body)
        XCTAssertEqual(
            content.body.components(separatedBy: "requirements met").count - 1, 1)

        let mirrored = NotificationService.successContent(captures: [write, write])
        XCTAssertEqual(
            mirrored.body.components(separatedBy: "requirements met").count - 1, 1,
            mirrored.body)
        XCTAssertEqual(
            mirrored.body.components(separatedBy: "Dropped “Handles empty input”").count - 1,
            1,
            mirrored.body)
    }

    func testUnreadableGapNoteHintAppendsToSuccessNotification() throws {
        let success = try closeSuccessFixture("note-pull-inbox-routed.json")
        let hint = "◦ Bob offered a Gap Note this Bob Mac Capture build can't read"
        let content = NotificationService.successContent(
            captures: [success],
            gapNoteFallbackLine: hint
        )

        XCTAssertTrue(content.body.hasSuffix("\n\(hint)"), content.body)
    }

    func testRecordNotificationUsesCommittedSummary() throws {
        let success = try recordFixture("record-capture-restaurant-commit.json")
        let summary = try XCTUnwrap(success.recordNote)
        let content = NotificationService.successContent(captures: [success])

        XCTAssertEqual(
            content.title,
            CaptureRecordPreviewPresentation.headline(for: summary))
        XCTAssertEqual(
            content.body,
            CaptureRecordPreviewPresentation.detail(for: summary))
        XCTAssertTrue(content.body.contains("2 notes"), content.body)
    }

    func testNotebookNotificationUsesNotebookHeadlineAndBatchDetails() throws {
        let success = try closeSuccessFixture("notebook-capture-create-then-use.json")
        let create = try XCTUnwrap(success.normalizedCaptures.first)
        let single = NotificationService.successContent(captures: [create])

        XCTAssertEqual(single.title, "📓 New notebook dev_keys.md · in dev")
        XCTAssertEqual(single.subtitle, "dev_keys.md")
        XCTAssertEqual(single.body, "Keymaps")

        let batch = NotificationService.successContent(captures: success.normalizedCaptures)
        XCTAssertEqual(batch.title, "2 items captured")
        XCTAssertTrue(batch.body.contains("New notebook dev_keys.md"), batch.body)
        XCTAssertTrue(batch.body.contains("Primary leader key"), batch.body)
    }

    func testMixedRecordAndTaskNotificationListsEachRecordOnce() throws {
        let success = try recordFixture("record-capture-mixed.json")
        let items = success.normalizedCaptures
        XCTAssertEqual(items.count, 2)
        let content = NotificationService.successContent(captures: items)

        XCTAssertEqual(content.title, "2 items captured")
        let recordLines = content.body.components(separatedBy: "\n").filter {
            $0.contains("eat/ramen_nagi.md")
        }
        XCTAssertEqual(recordLines.count, 1, content.body)
        XCTAssertTrue(content.body.contains("Fix parser"), content.body)
    }

    func testRecordNotificationWithoutEmojiFallsBackToPlainHeadline() {
        let summary = CaptureRecordNoteSummary(
            action: "create",
            label: "Restaurant",
            path: "eat/ramen_nagi.md",
            notes: 1,
            properties: []
        )
        let capture = self.capture(
            kind: "record_note",
            routeLabel: "eat",
            target: "/vault/eat/ramen_nagi.md",
            text: "Ramen Nagi",
            relativeTarget: "eat/ramen_nagi.md",
            recordNote: summary
        )
        let content = NotificationService.successContent(captures: [capture])

        XCTAssertEqual(content.title, "new restaurant  eat/ramen_nagi.md")
        XCTAssertEqual(content.body, "1 note")
    }

    func testLegacyRecordWithoutSummaryKeepsGenericCopy() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "record_note",
                routeLabel: "eat",
                target: "/vault/eat/ramen_nagi.md",
                text: "Ramen Nagi",
                relativeTarget: "eat/ramen_nagi.md"
            )
        ])

        XCTAssertEqual(content.title, "Record captured")
    }

    func testTransferNotificationsUseMoveAndMergeCopy() throws {
        let move = try committedTransferFixture("capture-transfer-move.json")
        let moved = NotificationService.successContent(captures: [move])
        XCTAssertEqual(moved.title, "Moved 2 tasks into db.md")
        XCTAssertTrue(moved.body.contains("Benchmark logical replication"), moved.body)
        XCTAssertTrue(moved.body.contains("1 link repaired in 1 note"), moved.body)

        let merge = try committedTransferFixture("capture-transfer-merge.json")
        let merged = NotificationService.successContent(captures: [merge])
        XCTAssertEqual(
            merged.title,
            "Merged 2 tasks into “Always add capture time to ref marker note!”"
        )
        XCTAssertTrue(merged.body.contains("Next → Cancelled · title only"), merged.body)
        XCTAssertFalse(merged.body.contains("Unknown"), merged.body)

        let copied = try committedTransferFixture("capture-transfer-drawer-merge.json")
        let copiedContent = NotificationService.successContent(captures: [copied])
        XCTAssertTrue(
            copiedContent.body.contains("Ready → Cancelled · 1 note copied"),
            copiedContent.body
        )
    }

    func testMergeInNotificationUsesSettledSourceDetails() throws {
        let success = try closeSuccessFixture("capture-merge-in-complete-two.json")
        let content = NotificationService.successContent(captures: [success])

        XCTAssertEqual(content.title, "Created “New outcome” · merged 2 tasks")
        XCTAssertEqual(
            content.body,
            "Alpha task · Ready → Cancelled · 1 note\n"
                + "Beta task · Ready → Cancelled · 2 notes"
        )
    }

    func testTransferNotificationIncludesBobAuthoredConsequences() throws {
        let merge = try committedTransferFixture("capture-transfer-consequences-offers.json")
        let content = NotificationService.successContent(captures: [merge])

        XCTAssertTrue(content.body.contains("Cut over prod"), content.body)
        XCTAssertTrue(content.body.contains("Prepare test environment"), content.body)
        XCTAssertTrue(content.body.contains("leaves BUILD"), content.body)
    }

    func testSinglePomodoroStartSuccessContentAppendsSessionDetail() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "pomodoro_task",
                routeLabel: "sase.md",
                target: "/Users/bryan/bob/sase.md",
                text: "Write outline",
                pomodoroStart: PomodoroStartSummary(
                    start: "0930",
                    end: "0945",
                    durationMinutes: 15,
                    offsetUnits: 0,
                    pomodoroName: nil,
                    pomodoroLine: 12,
                    createdPomodoro: false,
                    timeRange: "(**0930-0945** [t:: 15m])"
                )
            )
        ])

        XCTAssertEqual(content.title, "Task captured")
        XCTAssertEqual(content.subtitle, "sase.md")
        XCTAssertTrue(content.body.contains("Write outline"))
        XCTAssertTrue(content.body.contains("Started next session 0930-0945 (15m) at line 12"))
    }

    func testSingleSessionStartSuccessUsesStartTitleAndQueuedBody() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "pomodoro_start",
                routeLabel: "",
                target: "/tmp/bob/2026/20260928.md",
                text: "=",
                pomodoroStart: PomodoroStartSummary(
                    start: "0945",
                    end: "1010",
                    durationMinutes: 25,
                    offsetUnits: 0,
                    pomodoroName: "CAPTURE",
                    pomodoroLine: 4,
                    createdPomodoro: false,
                    timeRange: "(**0945-1010** [t:: 25m])",
                    tasks: [
                        PomodoroStartTask(
                            blockLink: "[[bob#^capture-stop]]",
                            ledgerLine: 5,
                            resolved: true,
                            relativeTarget: "bob.md",
                            blockID: "capture-stop",
                            text: "Stop capture from the panel",
                            statusSymbol: "/",
                            statusName: "In Progress"
                        ),
                        PomodoroStartTask(
                            blockLink: "[[bob#^gone]]",
                            ledgerLine: 6,
                            relativeTarget: "bob.md",
                            blockID: "gone",
                            warning: "bob.md has no task with block ID ^gone"
                        ),
                    ]
                ),
                relativeTarget: "2026/20260928.md",
                dayFile: "/tmp/bob/2026/20260928.md"
            )
        ])

        XCTAssertEqual(content.title, "Started CAPTURE")
        XCTAssertEqual(content.subtitle, "2026/20260928.md")
        XCTAssertEqual(content.body, "0945-1010 (25m) · 2 queued tasks")
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/tmp/bob/2026/20260928.md"]
        )
    }

    func testSingleEmptySessionStartReportsNothingQueued() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "pomodoro_start",
                routeLabel: "",
                target: "/tmp/bob/2026/20260928.md",
                text: "=",
                pomodoroStart: PomodoroStartSummary(
                    start: "0945",
                    end: "1010",
                    durationMinutes: 25,
                    offsetUnits: 0,
                    pomodoroLine: 3,
                    createdPomodoro: false,
                    timeRange: "(**0945-1010** [t:: 25m])",
                    tasks: []
                ),
                relativeTarget: "2026/20260928.md"
            )
        ])

        XCTAssertEqual(content.title, "Started next session")
        XCTAssertEqual(content.body, "0945-1010 (25m) · Nothing queued")
    }

    func testSessionStartBatchLinesUseStartedSuffix() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "task", routeLabel: "cash.md", target: "/tmp/bob/cash.md", text: "Call bank"),
            capture(
                kind: "pomodoro_start",
                routeLabel: "",
                target: "/tmp/bob/2026/20260928.md",
                text: "=",
                pomodoroStart: PomodoroStartSummary(
                    start: "0945",
                    end: "1010",
                    durationMinutes: 25,
                    offsetUnits: 0,
                    pomodoroName: "CAPTURE",
                    pomodoroLine: 4,
                    createdPomodoro: false,
                    timeRange: "(**0945-1010** [t:: 25m])",
                    tasks: []
                ),
                relativeTarget: "2026/20260928.md"
            ),
        ])

        XCTAssertEqual(content.title, "2 items captured")
        XCTAssertTrue(content.body.contains(" (started CAPTURE 0945-1010)"))
        XCTAssertTrue(content.body.contains("1 start"))
    }

    func testOverrideRestartSuccessUsesRestartTitleAndQueuedBody() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "pomodoro_start",
                routeLabel: "",
                target: "/tmp/bob/2026/20261009.md",
                text: "=",
                pomodoroStart: PomodoroStartSummary(
                    start: "0935",
                    end: "1000",
                    durationMinutes: 25,
                    offsetUnits: 0,
                    pomodoroName: "CAPTURE",
                    pomodoroLine: 5,
                    createdPomodoro: false,
                    timeRange: "(**0935-1000** [t:: 25m])",
                    tasks: [
                        PomodoroStartTask(
                            blockLink: "[[bob#^capture-stop]]",
                            ledgerLine: 6,
                            resolved: true,
                            relativeTarget: "bob.md",
                            blockID: "capture-stop",
                            text: "Stop capture from the panel",
                            statusSymbol: "/",
                            statusName: "In Progress",
                            index: 1
                        )
                    ],
                    overrideOutcome: PomodoroStartOverride(
                        action: "restart",
                        ledger: "fresh",
                        previous: PomodoroStartPrevious(
                            pomodoroName: "CAPTURE",
                            pomodoroLine: 5,
                            start: "0920",
                            end: "0945",
                            durationMinutes: 25,
                            timeRange: "0920-0945"
                        )
                    )
                ),
                relativeTarget: "2026/20261009.md",
                dayFile: "/tmp/bob/2026/20261009.md"
            )
        ])

        XCTAssertEqual(content.title, "Restarted CAPTURE")
        XCTAssertEqual(content.subtitle, "2026/20261009.md")
        XCTAssertEqual(content.body, "0935–1000 (25m) · 1 queued · was 0920–0945")
    }

    func testOverrideSwapSuccessUsesSwappedTitleAndDemotedBody() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "pomodoro_start",
                routeLabel: "",
                target: "/tmp/bob/2026/20261009.md",
                text: "=#bugs",
                pomodoroStart: PomodoroStartSummary(
                    start: "0920",
                    end: "0945",
                    durationMinutes: 25,
                    offsetUnits: 0,
                    pomodoroName: "BUGS",
                    pomodoroLine: 5,
                    createdPomodoro: false,
                    timeRange: "(**0920-0945** [t:: 25m])",
                    tasks: [],
                    overrideOutcome: PomodoroStartOverride(
                        action: "swap",
                        ledger: "kept",
                        previous: PomodoroStartPrevious(
                            pomodoroName: "CAPTURE",
                            pomodoroLine: 5,
                            start: "0920",
                            end: "0945",
                            durationMinutes: 25,
                            timeRange: "0920-0945"
                        ),
                        demoted: PomodoroStartDemoted(
                            pomodoroName: "CAPTURE",
                            pomodoroLine: 7,
                            entryLine: "- [ ] () — CAPTURE",
                            taskLinks: 2,
                            hasNotes: false
                        )
                    )
                ),
                relativeTarget: "2026/20261009.md",
                dayFile: "/tmp/bob/2026/20261009.md"
            )
        ])

        XCTAssertEqual(content.title, "Swapped in BUGS")
        XCTAssertEqual(content.subtitle, "2026/20261009.md")
        XCTAssertEqual(content.body, "0920–0945 · CAPTURE back to first future")
    }

    func testOverrideBatchLinesUseRestartAndSwapSuffixes() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "task", routeLabel: "cash.md", target: "/tmp/bob/cash.md", text: "Call bank"),
            capture(
                kind: "pomodoro_start",
                routeLabel: "",
                target: "/tmp/bob/2026/20261009.md",
                text: "=",
                pomodoroStart: PomodoroStartSummary(
                    start: "0935",
                    end: "1000",
                    durationMinutes: 25,
                    offsetUnits: 0,
                    pomodoroName: "CAPTURE",
                    pomodoroLine: 5,
                    createdPomodoro: false,
                    timeRange: "(**0935-1000** [t:: 25m])",
                    tasks: [],
                    overrideOutcome: PomodoroStartOverride(
                        action: "restart",
                        ledger: "fresh",
                        previous: PomodoroStartPrevious(
                            pomodoroName: "CAPTURE",
                            pomodoroLine: 5,
                            start: "0920",
                            end: "0945",
                            durationMinutes: 25,
                            timeRange: "0920-0945"
                        )
                    )
                ),
                relativeTarget: "2026/20261009.md"
            ),
        ])

        XCTAssertEqual(content.title, "2 items captured")
        XCTAssertTrue(content.body.contains(" (restarted CAPTURE 0935-1000)"))
    }

    func testSinglePomodoroAdjustSuccessContentAppendsBeforeAfterDetail() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "pomodoro_adjust",
                routeLabel: "",
                target: "/Users/bryan/bob/2026/20260814.md",
                text: "+5",
                pomodoroAdjust: PomodoroAdjustSummary(
                    direction: "plus",
                    requestedUnits: 5,
                    requestedMinutes: 25,
                    deltaMinutes: 25,
                    beforeStart: "0900",
                    beforeEnd: "0930",
                    beforeDurationMinutes: 30,
                    afterStart: "0900",
                    afterEnd: "0955",
                    afterDurationMinutes: 55,
                    pomodoroLine: 3,
                    pomodoroName: "FOCUS",
                    timeRange: "(**0900-0955** [t:: 55m])",
                    clamped: false
                ),
                relativeTarget: "day.md"
            )
        ])

        XCTAssertEqual(content.title, "Adjustment captured")
        XCTAssertEqual(content.subtitle, "day.md")
        XCTAssertTrue(content.body.contains("+5"))
        XCTAssertTrue(
            content.body.contains(
                "Adjusted FOCUS 0900-0930 (30m) to 0900-0955 (55m), +25m at line 3"))
    }

    func testPomodoroCloseNotificationIncludesResolvedSessionWorkLogAndNextSession() throws {
        let closed = try closeSuccessFixture("pomodoro-close-worked.json")
        let content = NotificationService.successContent(captures: [closed])

        XCTAssertEqual(content.title, "Closed CAPTURE")
        XCTAssertEqual(content.subtitle, "2026/20260928.md")
        XCTAssertEqual(
            content.body,
            """
            CAPTURE 0920-0950 → 0920-0940 · 20m · 13m early
            3 tasks · 3 Work Log entries
            Next: CAPTURE · new · carries 2 links
            """
        )
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 1))
    }

    func testPomodoroLinkCloseNotificationUsesCloseTitleAndBody() throws {
        let closed = try closeSuccessFixture("pomodoro-close-link.json")
        let content = NotificationService.successContent(captures: [closed])

        XCTAssertEqual(content.title, "Closed CAPTURE")
        XCTAssertEqual(content.subtitle, "bob.md")
        XCTAssertTrue(content.body.contains("CAPTURE 0920-0950 → 0920-0940 · 20m · 13m early"))
        XCTAssertTrue(content.body.contains("Next: CAPTURE · new · carries 3 links"))
    }

    func testPomodoroTaskCloseNotificationUsesCloseTitleAndBody() throws {
        let closed = try closeSuccessFixture("pomodoro-close-new-task.json")
        let content = NotificationService.successContent(captures: [closed])

        XCTAssertEqual(content.title, "Closed CAPTURE")
        XCTAssertEqual(content.subtitle, "bob.md")
        XCTAssertTrue(content.body.contains("4 tasks · 3 Work Log entries"))
    }

    func testPomodoroCloseBatchLinesUseClosedSuffix() throws {
        let closed = try closeSuccessFixture("pomodoro-close-worked.json")
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "task", routeLabel: "cash.md", target: "/tmp/bob/cash.md", text: "Call bank"),
            closed,
        ])

        XCTAssertEqual(content.title, "2 items captured")
        XCTAssertTrue(content.body.contains("(closed CAPTURE)"))
        XCTAssertTrue(content.body.contains("1 close"))
    }

    func testSinglePomodoroShiftSuccessContentUsesShiftTitleAndDayFileSubtitle() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "pomodoro_shift",
                routeLabel: "",
                target: "/Users/bryan/bob/2026/20260928.md",
                text: "++3",
                pomodoroShift: PomodoroShiftSummary(
                    direction: "later",
                    requestedUnits: 3,
                    deltaMinutes: 15,
                    beforeStart: "0900",
                    beforeEnd: "0925",
                    afterStart: "0915",
                    afterEnd: "0940",
                    durationMinutes: 25,
                    pomodoroLine: 3,
                    pomodoroName: "FOCUS",
                    timeRange: "(**0915-0940** [t:: 25m])"
                ),
                relativeTarget: "2026/20260928.md"
            )
        ])

        XCTAssertEqual(content.title, "Shift captured")
        XCTAssertEqual(content.subtitle, "2026/20260928.md")
        XCTAssertTrue(content.body.contains("++3"))
        XCTAssertTrue(
            content.body.contains("Shifted FOCUS 0900-0925 to 0915-0940 (25m), 15m later at line 3")
        )
    }

    func testPomodoroShiftBatchLinesUseShiftedSuffix() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "task", routeLabel: "cash.md", target: "/tmp/bob/cash.md", text: "Call bank"),
            capture(
                kind: "pomodoro_shift",
                routeLabel: "",
                target: "/tmp/bob/2026/20260928.md",
                text: "++3",
                pomodoroShift: PomodoroShiftSummary(
                    direction: "later",
                    requestedUnits: 3,
                    deltaMinutes: 15,
                    beforeStart: "0900",
                    beforeEnd: "0925",
                    afterStart: "0915",
                    afterEnd: "0940",
                    durationMinutes: 25,
                    pomodoroLine: 3,
                    pomodoroName: "FOCUS",
                    timeRange: "(**0915-0940** [t:: 25m])"
                ),
                relativeTarget: "2026/20260928.md"
            ),
        ])

        XCTAssertEqual(content.title, "2 items captured")
        XCTAssertTrue(content.body.contains("(0900-0925 → 0915-0940 (25m), 15m later)"))
        XCTAssertTrue(content.body.contains("1 shift"))
    }

    func testSingleClampedAdjustSuccessContentKeepsRequestedNote() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "pomodoro_adjust",
                routeLabel: "",
                target: "/Users/bryan/bob/2026/20260814.md",
                text: "-9",
                pomodoroAdjust: PomodoroAdjustSummary(
                    direction: "minus",
                    requestedUnits: 9,
                    requestedMinutes: -45,
                    deltaMinutes: -10,
                    beforeStart: "0900",
                    beforeEnd: "0910",
                    beforeDurationMinutes: 10,
                    afterStart: "0900",
                    afterEnd: "0900",
                    afterDurationMinutes: 0,
                    pomodoroLine: 3,
                    pomodoroName: "FOCUS",
                    timeRange: "(**0900-0900** [t:: 0m])",
                    clamped: true
                ),
                relativeTarget: "day.md"
            )
        ])

        XCTAssertEqual(content.title, "Adjustment captured")
        XCTAssertTrue(content.body.contains("(requested -45m in 9 units clamped)"))
    }

    func testSingleNoteSuccessContentUsesNoteTitleAndSafeBodyFallback() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "bullet",
                routeLabel: "ideas.md",
                target: "/Users/bryan/bob/ideas.md",
                text: "",
                parentText: "Sketch notification polish"
            )
        ])

        XCTAssertEqual(content.title, "Note captured")
        XCTAssertEqual(content.subtitle, "ideas.md")
        XCTAssertEqual(content.body, "Sketch notification polish")
    }

    func testSingleProjectNoteSuccessContentUsesProjectTitle() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "project_note",
                routeLabel: "cash_goog_exit.md",
                target: "/Users/bryan/bob/cash_goog_exit.md",
                text: "Finish the Google exit packet!"
            )
        ])

        XCTAssertEqual(content.title, "Project captured")
        XCTAssertEqual(content.subtitle, "cash_goog_exit.md")
        XCTAssertEqual(content.body, "Finish the Google exit packet!")
    }

    func testSingleProjectNoteWithLinksAddsLinkedLineAndDayFile() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "project_note",
                routeLabel: "cash_goog_exit.md",
                target: "/Users/bryan/bob/cash_goog_exit.md",
                text: "Finish the Google exit packet!",
                dayFile: "/Users/bryan/bob/2026/20260920.md",
                projectNote: CaptureProjectNoteSummary(
                    basename: "cash_goog_exit.md",
                    parentRoute: "cash",
                    parentLink: "[[cash]]",
                    tasks: 3,
                    taskLinks: [
                        CaptureProjectTaskLink(
                            blockID: "draft-memo",
                            blockLink: "[[cash_goog_exit#^draft-memo]]",
                            text: "Draft the resignation memo",
                            taskLine: "- [*] #task Draft the resignation memo ^draft-memo"
                        ),
                        CaptureProjectTaskLink(
                            blockID: "call-ms",
                            blockLink: "[[cash_goog_exit#^call-ms]]",
                            text: "Call Morgan Stanley about the 401k",
                            taskLine: "- [*] #task Call Morgan Stanley about the 401k ^call-ms"
                        ),
                    ]
                )
            )
        ])

        XCTAssertEqual(content.title, "Project captured")
        XCTAssertEqual(
            content.body,
            "Finish the Google exit packet!\nLinked 2 tasks into today's Pomodoro"
        )
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/Users/bryan/bob/cash_goog_exit.md", "/Users/bryan/bob/2026/20260920.md"]
        )
    }

    func testSingleProjectNoteWithoutLinksOmitsDayFile() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "project_note",
                routeLabel: "cash_goog_exit.md",
                target: "/Users/bryan/bob/cash_goog_exit.md",
                text: "Finish the Google exit packet!",
                dayFile: "/Users/bryan/bob/2026/20260920.md",
                projectNote: CaptureProjectNoteSummary(
                    basename: "cash_goog_exit.md",
                    taskLinks: []
                )
            )
        ])

        XCTAssertEqual(content.body, "Finish the Google exit packet!")
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/Users/bryan/bob/cash_goog_exit.md"]
        )
    }

    func testSingleProjectNoteWithMovesNamesCreatedNoteAndMoveCount() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "project_note",
                routeLabel: "cash_goog_exit.md",
                target: "/Users/bryan/bob/cash_goog_exit.md",
                text: "Finish the Google exit packet!",
                dayFile: "/Users/bryan/bob/2026/20260920.md",
                projectNote: CaptureProjectNoteSummary(
                    basename: "cash_goog_exit.md",
                    parentRoute: "cash",
                    parentLink: "[[cash]]",
                    tasks: 1,
                    movedTasks: [
                        CaptureProjectNoteMovedTask(
                            sigil: "^",
                            draftRange: [42, 54],
                            itemLine: 2,
                            source: "cash.md",
                            sourceLine: 6,
                            line: 13,
                            blockID: "equity-docs",
                            text: "Collect the equity paperwork",
                            previousStatusSymbol: " ",
                            previousStatusName: "Ready",
                            statusSymbol: " ",
                            statusName: "Ready",
                            fresh: "2026-09-20",
                            detail: "Task Link follows"
                        )
                    ],
                    moveSummary: CaptureProjectNoteMoveSummary(
                        parent: "cash.md",
                        moved: 1,
                        repairedLinks: 1,
                        repairedNotes: 1
                    )
                )
            )
        ])

        XCTAssertEqual(content.title, "Created cash_goog_exit")
        XCTAssertEqual(content.subtitle, "cash_goog_exit.md")
        XCTAssertEqual(
            content.body,
            "moved 1 task from cash\nFinish the Google exit packet!"
        )
    }

    func testSameTargetBatchUsesOrderedBodyLinesAndSingleOpenAction() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "task",
                routeLabel: "today.md",
                target: "/Users/bryan/bob/today.md",
                text: "Pay rent"
            ),
            capture(
                kind: "sub-bullet",
                routeLabel: "today.md",
                target: "/Users/bryan/bob/today.md",
                text: "Add lease note"
            ),
        ])

        XCTAssertEqual(content.title, "2 items captured")
        XCTAssertEqual(content.subtitle, "1 note, 1 task across 1 destination")
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 1))
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/Users/bryan/bob/today.md"]
        )
        XCTAssertTrue(content.body.contains("1. Task -> today.md: Pay rent"))
        XCTAssertTrue(content.body.contains("2. Note -> today.md: Add lease note"))
        XCTAssertFalse(content.body.contains("..."))
        XCTAssertFalse(content.body.contains("\u{2026}"))
    }

    func testGlobalSameTargetBatchUsesCompactSharedScopeBody() {
        let content = NotificationService.successContent(
            captures: [
                capture(
                    kind: "task",
                    routeLabel: "foo.md",
                    target: "/Users/bryan/bob/foo.md",
                    text: "First task"
                ),
                capture(
                    kind: "task",
                    routeLabel: "foo.md",
                    target: "/Users/bryan/bob/foo.md",
                    text: "Second task"
                ),
            ],
            globalDestination: CaptureGlobalDestination(route: "foo")
        )

        XCTAssertEqual(content.title, "2 items captured")
        XCTAssertEqual(content.subtitle, "2 tasks \u{00b7} foo.md")
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 1))
        XCTAssertTrue(content.body.contains("1. First task"))
        XCTAssertTrue(content.body.contains("2. Second task"))
        XCTAssertFalse(content.body.contains("-> foo.md"))
        XCTAssertFalse(content.body.contains("@@"))
    }

    func testGlobalMixedOverrideBatchNamesOnlyOverrideDestination() {
        let content = NotificationService.successContent(
            captures: [
                capture(
                    kind: "task",
                    routeLabel: "foo.md",
                    target: "/Users/bryan/bob/foo.md",
                    text: "First task"
                ),
                capture(
                    kind: "task",
                    routeLabel: "bar.md",
                    target: "/Users/bryan/bob/bar.md",
                    text: "Second task"
                ),
            ],
            globalDestination: CaptureGlobalDestination(route: "foo")
        )

        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 2))
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            [
                "/Users/bryan/bob/foo.md",
                "/Users/bryan/bob/bar.md",
            ]
        )
        XCTAssertTrue(content.subtitle.contains("1 local override"))
        XCTAssertTrue(content.body.contains("1. First task"))
        XCTAssertTrue(content.body.contains("2. Second task \u{2192} bar.md"))
        XCTAssertFalse(content.body.contains("1. First task \u{2192} foo.md"))
    }

    func testCrossTargetBatchUsesPluralCategoryAndPreservesTargetOrder() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "pomodoro-task",
                routeLabel: "work.md",
                target: "/Users/bryan/bob/work.md",
                text: "Ship release",
                scheduled: "2026-08-19"
            ),
            capture(
                kind: "bullet",
                routeLabel: "ideas.md",
                target: "/Users/bryan/bob/ideas.md",
                text: "Capture follow-up"
            ),
        ])

        XCTAssertEqual(content.title, "2 items captured")
        XCTAssertEqual(content.subtitle, "1 note, 1 task across 2 destinations")
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 2))
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            [
                "/Users/bryan/bob/work.md",
                "/Users/bryan/bob/ideas.md",
            ]
        )
        XCTAssertTrue(
            content.body.contains("1. Task -> work.md: Ship release scheduled 2026-08-19"))
        XCTAssertTrue(content.body.contains("2. Note -> ideas.md: Capture follow-up"))
    }

    func testSuccessWithNoUsableTargetOmitsOpenCategoryAndTargetMetadata() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "future-kind", routeLabel: "external", target: "", text: "Captured elsewhere")
        ])

        XCTAssertEqual(content.title, "Future Kind captured")
        XCTAssertEqual(content.body, "Captured elsewhere")
        XCTAssertTrue(content.categoryIdentifier.isEmpty)
        XCTAssertNil(content.userInfo[NotificationService.targetPathKey])
        XCTAssertNil(content.userInfo[NotificationService.targetPathsKey])
    }

    func testTaskToggleSuccessContentUsesToggleCopyAndOpensBothChangedNotes() {
        let content = NotificationService.successContent(captures: [
            toggleCapture(direction: "next", dayFileChanged: true)
        ])

        XCTAssertEqual(content.title, "Set Next")
        XCTAssertEqual(content.subtitle, "cash.md \u{00b7} ^goog-exit")
        XCTAssertTrue(content.body.contains("Ready \u{2192} Next"))
        XCTAssertTrue(content.body.contains("+ [[cash#^goog-exit]]"))
        // Two files changed (the route note and the daily note), so this uses the
        // plural "Open Notes" category the same way an ordinary multi-target batch does.
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 2))
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/tmp/bob/cash.md", "/tmp/bob/2026/20260910.md"]
        )
    }

    func testEnsureNextSuccessContentUsesCombinedTitleAndOpensBothNotes() {
        let content = NotificationService.successContent(captures: [
            ensureNextCapture(statusChanged: true, linkAction: "moved")
        ])

        XCTAssertEqual(content.title, "Ensured Next and moved")
        XCTAssertEqual(content.subtitle, "cash.md \u{00b7} ^goog-exit")
        XCTAssertTrue(content.body.contains("Ready \u{2192} Next"))
        XCTAssertTrue(content.body.contains("Moved LATER \u{2192} CURRENT"))
        XCTAssertFalse(content.body.contains("+ [["))
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 2))
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/tmp/bob/cash.md", "/tmp/bob/2026/20260910.md"]
        )
    }

    func testEnsureNextNoOpOpensOnlyTheRouteNote() {
        let content = NotificationService.successContent(captures: [
            ensureNextCapture(statusChanged: false, linkAction: "already_current")
        ])

        XCTAssertEqual(content.title, "Already Next")
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 1))
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathKey] as? String,
            "/tmp/bob/cash.md"
        )
        // The unchanged day file is excluded; the single route note still yields ordered paths.
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/tmp/bob/cash.md"]
        )
    }

    func testEnsureNextNamedCreationOpensBothNotes() {
        let content = NotificationService.successContent(captures: [
            ensureNextCapture(
                statusChanged: true,
                linkAction: "moved",
                createsPomodoro: true,
                destinationName: "FRESH"
            )
        ])

        XCTAssertEqual(content.title, "Ensured Next and created")
        XCTAssertTrue(content.body.contains("created FRESH"))
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 2))
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/tmp/bob/cash.md", "/tmp/bob/2026/20260910.md"]
        )
    }

    func testPomodoroLinkSuccessContentUsesLinkCopyAndOpensBothNotes() {
        let content = NotificationService.successContent(captures: [
            linkCapture(action: "linked", statusChanged: true)
        ])

        XCTAssertEqual(content.title, "Linked to BUGS")
        XCTAssertEqual(content.subtitle, "sase.md \u{00b7} ^ready")
        XCTAssertTrue(content.body.contains("Todo \u{2192} Next"))
        XCTAssertTrue(content.body.contains("Linked under BUGS"))
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 2))
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/tmp/bob/sase.md", "/tmp/bob/2026/20260710.md"]
        )
    }

    func testPomodoroLinkAlreadyCurrentOpensOnlyTheRouteNote() {
        let content = NotificationService.successContent(captures: [
            linkCapture(action: "already_current", statusChanged: false)
        ])

        XCTAssertEqual(content.title, "Already in BUGS")
        XCTAssertTrue(content.body.contains("Task Link already in BUGS; no ledger change."))
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 1))
        // The unchanged day file is excluded; the single route note still yields ordered paths.
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/tmp/bob/sase.md"]
        )
    }

    func testPomodoroLinkStartUsesStartedTitleAndSessionDetail() {
        let content = NotificationService.successContent(captures: [
            linkCapture(
                action: "moved",
                statusChanged: false,
                destinationName: "FOCUS",
                createsPomodoro: true,
                pomodoroStart: PomodoroStartSummary(
                    start: "0905",
                    end: "0920",
                    durationMinutes: 15,
                    offsetUnits: 0,
                    pomodoroName: "FOCUS",
                    pomodoroLine: 5,
                    createdPomodoro: true,
                    timeRange: "(**0905-0920** [t:: 15m])"
                )
            )
        ])

        XCTAssertEqual(content.title, "Started FOCUS")
        XCTAssertTrue(content.body.contains("Moved Task Link BUGS \u{2192} FOCUS (created FOCUS)"))
        XCTAssertTrue(
            content.body.contains("Started FOCUS 0905-0920 (15m) (created) at line 5")
        )
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/tmp/bob/sase.md", "/tmp/bob/2026/20260710.md"]
        )
    }

    func testPomodoroLinkBatchLineUsesTransitionTextAndLinkKind() {
        let content = NotificationService.successContent(captures: [
            linkCapture(action: "linked", statusChanged: true),
            capture(
                kind: "task",
                routeLabel: "sase.md",
                target: "/tmp/bob/sase.md",
                text: "Follow up"
            ),
        ])

        XCTAssertEqual(content.title, "2 items captured")
        XCTAssertEqual(content.subtitle, "1 link, 1 task across 2 destinations")
        XCTAssertTrue(
            content.body.contains("1. Link -> sase.md: [ ] \u{2192} [*]  #task Ready thing"))
        XCTAssertTrue(content.body.contains("2. Task -> sase.md: Follow up"))
    }

    func testTaskToggleSuccessContentOmitsDayFileFromTargetsWhenNothingChangedThere() {
        let content = NotificationService.successContent(captures: [
            toggleCapture(direction: "next", dayFileChanged: false)
        ])

        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 1))
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/tmp/bob/cash.md"]
        )
    }

    func testFailureContentCarriesOnlyTheProvidedMessage() {
        let content = NotificationService.failureContent(message: "route not found")

        XCTAssertEqual(content.title, "Capture failed")
        XCTAssertEqual(content.body, "route not found")
        XCTAssertNil(content.userInfo[NotificationService.targetPathKey])
    }

    func testRestartFailureContentIsLabelledDistinctlyFromCaptureFailure() {
        let content = NotificationService.restartFailureContent(
            message: "not running from an app bundle")

        XCTAssertEqual(content.title, "Restart failed")
        XCTAssertEqual(content.body, "not running from an app bundle")
        XCTAssertNotEqual(content.title, NotificationService.failureContent(message: "x").title)
    }

    func testTestContentDoesNotReferenceCaptureState() {
        let content = NotificationService.testContent()

        XCTAssertFalse(content.title.isEmpty)
        XCTAssertFalse(content.body.isEmpty)
    }

    func testForegroundPresentationOptionsIncludeBannerSoundAndList() {
        XCTAssertEqual(
            NotificationService.foregroundPresentationOptions,
            [.banner, .sound, .list]
        )
    }

    func testCaptureCategoriesRegisterSingularAndPluralOpenActions() {
        let singular = NotificationService.captureCategory()
        let plural = NotificationService.captureBatchCategory()
        let counted = NotificationService.captureOpenPlanCategory(count: 3)

        XCTAssertEqual(singular.identifier, NotificationService.captureCategoryIdentifier)
        XCTAssertEqual(
            singular.actions.map(\.identifier), [NotificationService.openNoteActionIdentifier])
        XCTAssertEqual(singular.actions[0].title, "Open Note")
        XCTAssertTrue(singular.actions[0].options.contains(.foreground))

        XCTAssertEqual(plural.identifier, NotificationService.captureBatchCategoryIdentifier)
        XCTAssertEqual(
            plural.actions.map(\.identifier), [NotificationService.openNotesActionIdentifier])
        XCTAssertEqual(plural.actions[0].title, "Open Notes")
        XCTAssertEqual(
            counted.identifier, NotificationService.captureOpenPlanCategoryIdentifier(count: 3))
        XCTAssertEqual(
            counted.actions.map(\.identifier), [NotificationService.openNotesActionIdentifier])
        XCTAssertEqual(counted.actions[0].title, "Open 3 Notes")
        XCTAssertEqual(
            Set(NotificationService.captureCategories().map(\.identifier)),
            Set(
                [
                    NotificationService.captureCategoryIdentifier,
                    NotificationService.captureBatchCategoryIdentifier,
                    NotificationService.installRestartCategoryIdentifier,
                    NotificationService.refsScanCategoryIdentifier,
                    NotificationService.snoozeWakeCategoryIdentifier,
                ] + (1...8).map { NotificationService.captureOpenPlanCategoryIdentifier(count: $0) }
            )
        )
    }

    func testSnoozeWakeCategoryRegistersForegroundOpen() {
        let category = NotificationService.snoozeWakeCategory()
        XCTAssertEqual(category.identifier, NotificationService.snoozeWakeCategoryIdentifier)
        XCTAssertEqual(
            category.actions.map(\.identifier),
            [NotificationService.snoozeWakeOpenActionIdentifier])
        XCTAssertEqual(category.actions.first?.title, "Open")
        XCTAssertTrue(category.actions.first?.options.contains(.foreground) ?? false)
    }

    func testSnoozeForegroundOptionsAreListOnly() {
        XCTAssertEqual(
            NotificationService.snoozeForegroundPresentationOptions, [.list])
        XCTAssertEqual(
            NotificationService.foregroundPresentationOptions, [.banner, .sound, .list])
    }

    func testSnoozeWakeRecordsRequireExistingAuthorizationWithoutPrompting() {
        XCTAssertFalse(
            NotificationService.canPostSnoozeWakeRecord(
                authorizationStatus: .notDetermined))
        XCTAssertFalse(
            NotificationService.canPostSnoozeWakeRecord(
                authorizationStatus: .denied))
        XCTAssertTrue(
            NotificationService.canPostSnoozeWakeRecord(
                authorizationStatus: .authorized))
        XCTAssertTrue(
            NotificationService.canPostSnoozeWakeRecord(
                authorizationStatus: .provisional))
    }

    func testWakeRecordWithdrawalWinsWhenAnAddFinishesLate() {
        let ledger = SnoozeWakeRecordWithdrawalLedger()
        let wakeID = "wake-race"
        let addWasAuthorized = !ledger.contains(wakeID)
        XCTAssertTrue(addWasAuthorized)
        ledger.withdraw(wakeID)

        var removed: [String] = []
        ledger.removeLateAddIfWithdrawn(wakeID) { removed.append(wakeID) }

        XCTAssertEqual(removed, [wakeID])
    }

    func testLaunchReconciliationLeavesUnrelatedNotificationsAlone() {
        let staleIDs = NotificationService.snoozeWakeRecordIdentifiersToWithdraw(
            deliveredIdentifiers: [
                "snooze-woken-active",
                "snooze-woken-stale",
                "capture-success-1",
            ],
            pendingIdentifiers: [
                "snooze-woken-pending-stale",
                "install-restart",
                "snooze-woken-active",
            ],
            activeWakeIDs: ["active"]
        )

        XCTAssertEqual(staleIDs, ["snooze-woken-stale", "snooze-woken-pending-stale"])
    }

    private func snoozeBatch(
        wakeID: String = "abc",
        count: Int = 1,
        vaultRoot: String = "/vault/example",
        plan: SnoozeWakeLinkPlan = SnoozeWakeLinkPlan(count: 11, cap: 13, over: false)
    ) -> (SnoozeWakeNoticeBatch, SnoozeWakeNoticePresentation) {
        let rows = (0..<count).map { index in
            SnoozeWakeListRow(
                line: 4 + index,
                route: "tasks.md",
                blockID: "^task-\(index)",
                title: "Task \(index + 1)",
                target: "1532",
                state: "woken",
                wokeAt: "15:32",
                wakeNoticeEligible: true)
        }
        let woken = CaptureRFC3339Date.date(from: "2026-11-26T15:32:00-05:00")!
        let batch = SnoozeWakeNoticeBatch(
            wakeID: wakeID,
            wokenAt: woken,
            date: "2026-11-26",
            rows: rows,
            vaultRoot: vaultRoot,
            receiptTasks: rows.map { row in
                SnoozeWakeReceiptTask(
                    title: row.title,
                    route: row.route,
                    blockID: row.blockID,
                    target: row.target,
                    wokeAt: row.wokeAt,
                    destination: "WRITE",
                    line: row.line)
            })
        let presentation = SnoozeWakeNoticePresentation(batch: batch, listBudget: plan)
        return (batch, presentation)
    }

    func testSnoozeWakeContentIsSilentWithStableID() {
        let (batch, presentation) = snoozeBatch(wakeID: "abc", count: 1)
        let content = NotificationService.snoozeWakeContent(
            batch: batch, presentation: presentation)
        XCTAssertEqual(content.title, "Ready now · Task 1")
        XCTAssertTrue(content.body.contains("woke 15:32"))
        XCTAssertTrue(content.body.contains("in WRITE"))
        XCTAssertTrue(content.body.contains("TODAY 11/13"))
        XCTAssertFalse(content.body.contains("TODAY 11/26"))
        XCTAssertNil(content.sound)
        XCTAssertNil(content.badge)
        XCTAssertEqual(content.interruptionLevel, .passive)
        XCTAssertEqual(content.threadIdentifier, "snooze")
        XCTAssertEqual(
            content.threadIdentifier, SnoozeWakeNoticePresentation.recordThread)
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.snoozeWakeCategoryIdentifier)
        XCTAssertEqual(presentation.recordID, "snooze-woken-abc")
        XCTAssertEqual(
            SnoozeWakeNoticePresentation.recordID(wakeID: "abc"), "snooze-woken-abc")
        XCTAssertEqual(content.userInfo[NotificationService.snoozeWakeIDKey] as? String, "abc")
    }

    func testSnoozeWakeContentBatchNamesTitlesAndCount() {
        let (batch, presentation) = snoozeBatch(
            wakeID: "w2", count: 5,
            plan: SnoozeWakeLinkPlan(count: 14, cap: 13, over: true))
        let content = NotificationService.snoozeWakeContent(
            batch: batch, presentation: presentation)
        XCTAssertEqual(content.title, "5 snoozed tasks are ready")
        XCTAssertTrue(content.body.contains("Task 1"))
        XCTAssertTrue(content.body.contains("+ 2 more"))
        XCTAssertTrue(content.body.contains("woke 15:32"))
        XCTAssertTrue(content.body.contains("TODAY 14/13"))
        XCTAssertFalse(content.body.contains("TODAY 11/26"))
        XCTAssertEqual(content.userInfo[NotificationService.snoozeWakeIDKey] as? String, "w2")
    }

    func testSnoozeWakeContentUsesBobBudgetAndWokeTime() {
        let (batch, presentation) = snoozeBatch(
            wakeID: "budget", count: 2,
            plan: SnoozeWakeLinkPlan(count: 4, cap: 10, over: false))
        let content = NotificationService.snoozeWakeContent(
            batch: batch, presentation: presentation)
        XCTAssertTrue(content.body.contains("woke 15:32 · TODAY 4/10"))
        XCTAssertFalse(content.body.contains("TODAY 11/26"))
        XCTAssertEqual(presentation.budgetText, "TODAY 4/10")
        XCTAssertEqual(presentation.wokeTimeText, "15:32")
        XCTAssertEqual(presentation.subtitleText, "woke 15:32 · TODAY 4/10")
    }

    func testSnoozeWakeRoutesDefaultAndOpenToTask() {
        let (batch, presentation) = snoozeBatch(wakeID: "w1", count: 1)
        let content = NotificationService.snoozeWakeContent(
            batch: batch, presentation: presentation)
        for action in [
            UNNotificationDefaultActionIdentifier,
            NotificationService.snoozeWakeOpenActionIdentifier,
        ] {
            let route = NotificationService.route(
                forActionIdentifier: action,
                categoryIdentifier: NotificationService.snoozeWakeCategoryIdentifier,
                userInfo: content.userInfo)
            switch route {
            case .openSnoozeWake(let wakeID, let urls):
                XCTAssertEqual(wakeID, "w1")
                XCTAssertEqual(urls.count, 1)
                XCTAssertEqual(urls.first?.scheme, "obsidian")
                XCTAssertEqual(urls.first?.host, "bob-goto-task")
                XCTAssertTrue(urls.first?.absoluteString.contains("block=task-0") ?? false)
            default:
                XCTFail("expected openSnoozeWake for \(action), got \(route)")
            }
        }
    }

    func testSnoozeWakeRoutesWithoutTargetStillAcknowledges() {
        let userInfo: [AnyHashable: Any] = [
            NotificationService.snoozeWakeIDKey: "w9",
            NotificationService.snoozeVaultRootKey: "/vault/example",
            NotificationService.snoozeDateKey: "2026-11-26",
        ]
        let route = NotificationService.route(
            forActionIdentifier: UNNotificationDefaultActionIdentifier,
            categoryIdentifier: NotificationService.snoozeWakeCategoryIdentifier,
            userInfo: userInfo)
        switch route {
        case .openSnoozeWake(let wakeID, let urls):
            XCTAssertEqual(wakeID, "w9")
            XCTAssertTrue(urls.isEmpty)
        default:
            XCTFail("expected acknowledgement route, got \(route)")
        }
    }

    func testSnoozeWakeDismissalAndMismatchedActionsAreNoOps() {
        let (batch, presentation) = snoozeBatch()
        let content = NotificationService.snoozeWakeContent(
            batch: batch, presentation: presentation)
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: UNNotificationDismissActionIdentifier,
                categoryIdentifier: NotificationService.snoozeWakeCategoryIdentifier,
                userInfo: content.userInfo),
            .none)
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: "unknown",
                categoryIdentifier: NotificationService.snoozeWakeCategoryIdentifier,
                userInfo: content.userInfo),
            .none)
    }

    func testSnoozeWakeTaskURLRejectsTraversal() {
        let evil: [AnyHashable: Any] = [
            NotificationService.snoozeWakeIDKey: "w1",
            NotificationService.snoozeVaultRootKey: "/vault/example",
            NotificationService.snoozeDateKey: "2026-11-26",
            NotificationService.snoozeTaskRouteKey: "../outside.md",
            NotificationService.snoozeTaskLineKey: 4,
        ]
        XCTAssertNil(NotificationService.snoozeWakeTaskURL(userInfo: evil))
    }

    func testSnoozeWakeExecuteOpensAndAcknowledges() {
        var opened: [URL] = []
        var acknowledged: [String] = []
        let url = URL(string: "obsidian://bob-goto-task?path=/vault/a.md&line=4")!
        NotificationService.execute(
            .openSnoozeWake(wakeID: "w1", urls: [url]),
            opener: { opened.append($0) },
            showCapture: {},
            showRefs: { _ in },
            onSnoozeWakeOpened: { acknowledged.append($0) })
        XCTAssertEqual(opened, [url])
        XCTAssertEqual(acknowledged, ["w1"])
    }

    func testOpenPlanNotificationActionUsesOneBobOpenNotesURL() {
        let notes = [
            CaptureOpenNote(
                path: "/Users/bryan/bob/work notes.md",
                relativePath: "work notes.md",
                role: .note,
                label: "work notes",
                line: 42,
                ref: "42:35a733bd"
            ),
            CaptureOpenNote(
                path: "/Users/bryan/bob/2026/20261017.md",
                relativePath: "2026/20261017.md",
                role: .day,
                label: "Today",
                line: 18
            ),
        ]
        let plan = CaptureOpenPlan(openNotes: notes, captures: [])
        let content = NotificationService.successContent(captures: [], openPlan: plan)

        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.captureOpenPlanCategoryIdentifier(count: 2)
        )
        XCTAssertEqual(
            (content.userInfo[NotificationService.openPlanKey] as? [[String: Any]])?.count, 2)
        let urls = NotificationService.targetURLs(
            forActionIdentifier: UNNotificationDefaultActionIdentifier,
            userInfo: content.userInfo
        )
        XCTAssertEqual(urls.count, 1)
        XCTAssertEqual(urls[0].scheme, "obsidian")
        XCTAssertEqual(urls[0].host, "bob-open-notes")
        let query = URLComponents(url: urls[0], resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(query.first(where: { $0.name == "count" })?.value, "2")
        XCTAssertEqual(query.first(where: { $0.name == "path1" })?.value, notes[0].path)
        XCTAssertEqual(query.first(where: { $0.name == "line1" })?.value, "42")
        XCTAssertEqual(query.first(where: { $0.name == "ref1" })?.value, notes[0].ref)
        XCTAssertEqual(query.first(where: { $0.name == "path2" })?.value, notes[1].path)
    }

    func testJumpPinRetargetsDefaultClickAndAddsReceiptLine() {
        let landing = CaptureOpenNote(
            path: "/Users/bryan/bob/dev.md",
            relativePath: "dev.md",
            role: .note,
            label: "dev",
            line: 42,
            ref: "42:35a733bd",
            blockID: "fixmig"
        )
        let jump = CaptureJump(
            key: "dev.md#^fixmig",
            n: 2,
            label: "Fix the migration",
            outcome: "left",
            landing: landing
        )
        let plan = CaptureOpenPlan(
            openNotes: [
                CaptureOpenNote(
                    path: "/Users/bryan/bob/cash.md",
                    relativePath: "cash.md",
                    role: .note,
                    label: "cash"
                )
            ],
            captures: []
        )
        let content = NotificationService.successContent(
            captures: [], openPlan: plan, jump: jump)

        XCTAssertTrue(content.body.contains("↗ Fix the migration"), content.body)
        XCTAssertNotNil(content.userInfo[NotificationService.jumpPlanKey])

        let defaultClick = NotificationService.targetURLs(
            forActionIdentifier: UNNotificationDefaultActionIdentifier,
            userInfo: content.userInfo
        )
        XCTAssertEqual(defaultClick.count, 1)
        let query =
            URLComponents(url: defaultClick[0], resolvingAgainstBaseURL: false)?.queryItems
            ?? []
        XCTAssertEqual(query.first(where: { $0.name == "count" })?.value, "1")
        XCTAssertEqual(query.first(where: { $0.name == "path1" })?.value, "/Users/bryan/bob/dev.md")
        XCTAssertEqual(query.first(where: { $0.name == "line1" })?.value, "42")

        // The Open Notes action still opens the captured notes.
        let action = NotificationService.targetURLs(
            forActionIdentifier: NotificationService.openNotesActionIdentifier,
            userInfo: content.userInfo
        )
        XCTAssertEqual(action.count, 1)
        let actionQuery =
            URLComponents(url: action[0], resolvingAgainstBaseURL: false)?.queryItems
            ?? []
        XCTAssertEqual(
            actionQuery.first(where: { $0.name == "path1" })?.value, "/Users/bryan/bob/cash.md")
    }

    func testLostJumpKeepsOpenNotesTargetAndAddsLostLine() {
        let jump = CaptureJump(
            key: "dev.md#^fixmig",
            n: 2,
            label: "Fix the migration",
            outcome: "left",
            landing: nil
        )
        let plan = CaptureOpenPlan(
            openNotes: [
                CaptureOpenNote(
                    path: "/Users/bryan/bob/cash.md",
                    relativePath: "cash.md",
                    role: .note,
                    label: "cash"
                )
            ],
            captures: []
        )
        let content = NotificationService.successContent(
            captures: [], openPlan: plan, jump: jump, jumpLost: true)

        XCTAssertTrue(
            content.body.contains("↗ Couldn't find “Fix the migration” to jump to"), content.body)
        XCTAssertNil(content.userInfo[NotificationService.jumpPlanKey])
        let defaultClick = NotificationService.targetURLs(
            forActionIdentifier: UNNotificationDefaultActionIdentifier,
            userInfo: content.userInfo
        )
        XCTAssertEqual(defaultClick.count, 1)
        let query =
            URLComponents(url: defaultClick[0], resolvingAgainstBaseURL: false)?.queryItems
            ?? []
        XCTAssertEqual(
            query.first(where: { $0.name == "path1" })?.value, "/Users/bryan/bob/cash.md")
    }

    func testOpenFailureNotificationCarriesTheReportedError() {
        let content = NotificationService.openFailureContent(
            message: "Obsidian returned an open error")

        XCTAssertEqual(content.title, "Captured, but Obsidian didn't open")
        XCTAssertEqual(content.body, "Obsidian returned an open error")
        XCTAssertEqual(
            content.userInfo[NotificationService.openErrorKey] as? String,
            "Obsidian returned an open error"
        )
    }

    // MARK: - The machine Bob picked

    private let apolloPick = CaptureMachinePick(
        source: "auto", reason: "room", hue: .orange, summary: "auto · 40% free")
    private let athenaPick = CaptureMachinePick(
        source: "auto", reason: "room", hue: .blue, summary: "auto · 20% free")

    private func agentTask(
        _ text: String, kind: String = "task", route: String = "dev.md",
        on machine: String? = nil, pick: CaptureMachinePick? = nil
    ) -> CaptureCommandSuccess {
        capture(
            kind: kind, routeLabel: route, target: "/vault/\(route)", text: text,
            machine: machine, machinePick: pick)
    }

    func testThePickedMachineLeadsTheTitleAndItsReasonLeadsTheBody() {
        let content = NotificationService.successContent(
            captures: [
                agentTask(
                    "Show the machine Bob picked", route: "sase_bob.md", on: "apollo",
                    pick: apolloPick)
            ],
            agentLines: ["🍅 linked under FIX"])

        XCTAssertEqual(content.title, "🟠 apollo · Task captured")
        XCTAssertEqual(content.subtitle, "sase_bob.md")
        XCTAssertEqual(
            content.body,
            "auto · 40% free\nShow the machine Bob picked\n🍅 linked under FIX")
    }

    func testCopiedTextKeepsThePickedMachines() {
        let first = agentTask("Fix the parser", on: "apollo", pick: apolloPick)
        let second = agentTask("Write the docs", on: "athena", pick: athenaPick)

        let one = NotificationService.successContent(
            captures: [first], copyNotice: CaptureCopyTextNotice(texts: ["the ^a task"]))
        XCTAssertEqual(one.title, "🟠 apollo · Copied task text")
        XCTAssertEqual(one.subtitle, "dev.md")
        XCTAssertEqual(one.body, "auto · 40% free\nthe ^a task")

        let several = NotificationService.successContent(
            captures: [first, second],
            copyNotice: CaptureCopyTextNotice(texts: ["the ^a task", "the ^b task"]))
        XCTAssertEqual(several.title, "🟠 apollo 🔵 athena · Copied 2 task texts")
        XCTAssertEqual(
            several.body,
            "🟠 apollo · auto · 40% free\n🔵 athena · auto · 20% free\nthe ^a task\nthe ^b task")

        // Nothing was copied, so the numbered lines stay and already say why.
        let none = NotificationService.successContent(
            captures: [first, second], copyNotice: CaptureCopyTextNotice(texts: []))
        XCTAssertEqual(
            none.title, "🟠 apollo 🔵 athena · Captured, but nothing was copied")
        XCTAssertEqual(
            none.body,
            """
            2 tasks across 1 destination
            1. 🟠 apollo · Task -> dev.md: Fix the parser (auto · 40% free)
            2. 🔵 athena · Task -> dev.md: Write the docs (auto · 20% free)
            """)
    }

    func testABatchNamesEachPickedMachineOnItsOwnLine() {
        let content = NotificationService.successContent(captures: [
            agentTask("Fix the parser", on: "apollo", pick: apolloPick),
            agentTask("Write the docs", on: "athena", pick: athenaPick),
        ])
        XCTAssertEqual(content.title, "🟠 apollo 🔵 athena · 2 items captured")
        XCTAssertEqual(content.subtitle, "2 tasks across 1 destination")
        XCTAssertEqual(
            content.body,
            """
            2 tasks across 1 destination
            1. 🟠 apollo · Task -> dev.md: Fix the parser (auto · 40% free)
            2. 🔵 athena · Task -> dev.md: Write the docs (auto · 20% free)
            """)
    }

    func testAMixedBatchLabelsOnlyThePickedItem() {
        let content = NotificationService.successContent(captures: [
            agentTask("Chosen by hand", on: "hypnos"),
            agentTask("Just a note", kind: "note"),
            agentTask("Fix the parser", on: "apollo", pick: apolloPick),
        ])
        XCTAssertEqual(content.title, "🟠 apollo · 3 items captured")
        XCTAssertEqual(content.subtitle, "1 note, 2 tasks across 1 destination")
        XCTAssertEqual(
            content.body,
            """
            1 note, 2 tasks across 1 destination
            1. Task -> dev.md: Chosen by hand
            2. Note -> dev.md: Just a note
            3. 🟠 apollo · Task -> dev.md: Fix the parser (auto · 40% free)
            """)
    }

    func testAGlobalBatchPutsTheReasonAfterTheLocalOverride() {
        let content = NotificationService.successContent(
            captures: [
                agentTask("First task", route: "foo.md"),
                agentTask("Second task", route: "bar.md", on: "apollo", pick: apolloPick),
            ],
            globalDestination: CaptureGlobalDestination(route: "foo"))
        XCTAssertEqual(content.title, "🟠 apollo · 2 items captured")
        XCTAssertEqual(content.subtitle, "2 tasks · foo.md · 1 local override")
        XCTAssertEqual(
            content.body,
            """
            2 tasks · foo.md · 1 local override
            1. First task
            2. 🟠 apollo · Second task → bar.md (auto · 40% free)
            """)
    }

    func testOtherReasonsAreShownInBobsWords() {
        for (reason, summary) in [
            ("unchecked", "auto · couldn't check capacity"),
            ("queue", "auto · all full, shortest line"),
        ] {
            let pick = CaptureMachinePick(
                source: "auto", reason: reason, hue: .orange, summary: summary)
            let content = NotificationService.successContent(captures: [
                agentTask("Fix the parser", on: "apollo", pick: pick)
            ])
            XCTAssertEqual(content.title, "🟠 apollo · Task captured", reason)
            XCTAssertEqual(content.body, "\(summary)\nFix the parser", reason)
        }
    }

    func testRecipesOnExistingTasksNameThePickedMachine() {
        let recipe = NotificationService.successContent(captures: [
            agentTask(
                "updated SASE block on `@dev+plain`", kind: "task_sase_block", on: "apollo",
                pick: apolloPick)
        ])
        XCTAssertEqual(recipe.title, "🟠 apollo · Recipe captured")
        XCTAssertEqual(recipe.subtitle, "dev.md")
        XCTAssertEqual(recipe.body, "auto · 40% free\nupdated SASE block on `@dev+plain`")

        let note = NotificationService.successContent(captures: [
            agentTask("See the log", kind: "sub_bullet", on: "apollo", pick: apolloPick)
        ])
        XCTAssertEqual(note.title, "🟠 apollo · Note captured")
        XCTAssertEqual(note.body, "auto · 40% free\nSee the log")
    }

    func testAMachineChosenByHandChangesNothing() {
        for kind in ["task", "task_sase_block"] {
            let named = NotificationService.successContent(captures: [
                agentTask("Fix the parser", kind: kind, on: "apollo")
            ])
            let plain = NotificationService.successContent(captures: [
                agentTask("Fix the parser", kind: kind)
            ])
            XCTAssertEqual(named.title, plain.title)
            XCTAssertEqual(named.subtitle, plain.subtitle)
            XCTAssertEqual(named.body, plain.body)
            XCTAssertFalse(named.title.contains("apollo"), named.title)
        }
    }

    func testOpenFailureNamesThePickedMachineAndKeepsTheRawError() {
        let content = NotificationService.openFailureContent(
            message: "sandbox denied",
            machinePick: CaptureMachinePickNotice(captures: [
                agentTask("Fix the parser", on: "apollo", pick: apolloPick)
            ]))
        XCTAssertEqual(content.title, "🟠 apollo · Captured, but Obsidian didn't open")
        XCTAssertEqual(content.body, "auto · 40% free\nsandbox denied")
        XCTAssertEqual(
            content.userInfo[NotificationService.openErrorKey] as? String, "sandbox denied")
    }

    func testInstallCompleteContentUsesStaticCopyDefaultSoundAndDedicatedCategory() {
        let content = NotificationService.installCompleteContent()

        XCTAssertEqual(content.title, "Install complete")
        XCTAssertEqual(content.body, "Bob Mac Capture restarted successfully.")
        XCTAssertTrue(content.sound?.isEqual(UNNotificationSound.default) == true)
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.installRestartCategoryIdentifier
        )
        XCTAssertTrue(content.userInfo.isEmpty)
        XCTAssertTrue(content.subtitle.isEmpty)
        XCTAssertTrue(content.attachments.isEmpty)
        XCTAssertNil(content.userInfo[NotificationService.targetPathKey])
        XCTAssertNil(content.userInfo[NotificationService.targetPathsKey])
    }

    func testInstallRestartCategoryRegistersForegroundCaptureAction() {
        let category = NotificationService.installRestartCategory()

        XCTAssertEqual(
            category.identifier,
            NotificationService.installRestartCategoryIdentifier
        )
        XCTAssertEqual(
            category.actions.map(\.identifier),
            [NotificationService.captureActionIdentifier]
        )
        XCTAssertEqual(category.actions[0].title, "Capture")
        XCTAssertTrue(category.actions[0].options.contains(.foreground))
    }

    func testInstallRestartRoutesBodyClickAndCaptureToShowCapture() {
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: UNNotificationDefaultActionIdentifier,
                categoryIdentifier: NotificationService.installRestartCategoryIdentifier,
                userInfo: [:]
            ),
            .showCapture
        )
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: NotificationService.captureActionIdentifier,
                categoryIdentifier: NotificationService.installRestartCategoryIdentifier,
                userInfo: [:]
            ),
            .showCapture
        )
    }

    func testInstallRestartDismissalAndMismatchedActionsAreNoOps() {
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: UNNotificationDismissActionIdentifier,
                categoryIdentifier: NotificationService.installRestartCategoryIdentifier,
                userInfo: [:]
            ),
            .none
        )
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: NotificationService.openNoteActionIdentifier,
                categoryIdentifier: NotificationService.installRestartCategoryIdentifier,
                userInfo: [:]
            ),
            .none
        )
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: NotificationService.captureActionIdentifier,
                categoryIdentifier: NotificationService.captureCategoryIdentifier,
                userInfo: [
                    NotificationService.targetPathKey: "/Users/bryan/bob/cash.md"
                ]
            ),
            .none
        )
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: UNNotificationDefaultActionIdentifier,
                categoryIdentifier: NotificationService.installRestartCategoryIdentifier,
                userInfo: [
                    NotificationService.targetPathKey: "/Users/bryan/bob/cash.md"
                ]
            ),
            .showCapture
        )
    }

    func testCaptureRoutesRemainObsidianURLsForDefaultClickAndOpenActions() {
        let userInfo: [AnyHashable: Any] = [
            NotificationService.targetPathKey: "/Users/bryan/bob/work.md",
            NotificationService.targetPathsKey: [
                "/Users/bryan/bob/work.md",
                "/Users/bryan/bob/ideas.md",
            ],
        ]

        let defaultClick = NotificationService.route(
            forActionIdentifier: UNNotificationDefaultActionIdentifier,
            categoryIdentifier: NotificationService.captureBatchCategoryIdentifier,
            userInfo: userInfo
        )
        let openNotes = NotificationService.route(
            forActionIdentifier: NotificationService.openNotesActionIdentifier,
            categoryIdentifier: NotificationService.captureBatchCategoryIdentifier,
            userInfo: userInfo
        )
        let openNote = NotificationService.route(
            forActionIdentifier: NotificationService.openNoteActionIdentifier,
            categoryIdentifier: NotificationService.captureCategoryIdentifier,
            userInfo: [
                NotificationService.targetPathKey: "/Users/bryan/bob/cash.md"
            ]
        )
        let dismiss = NotificationService.route(
            forActionIdentifier: UNNotificationDismissActionIdentifier,
            categoryIdentifier: NotificationService.captureCategoryIdentifier,
            userInfo: userInfo
        )

        guard case .openURLs(let defaultURLs) = defaultClick else {
            return XCTFail("default click on a capture notification should open Obsidian URLs")
        }
        guard case .openURLs(let notesURLs) = openNotes else {
            return XCTFail("Open Notes should open Obsidian URLs")
        }
        guard case .openURLs(let noteURLs) = openNote else {
            return XCTFail("Open Note should open an Obsidian URL")
        }
        XCTAssertEqual(defaultURLs.count, 2)
        XCTAssertEqual(notesURLs.count, 2)
        XCTAssertEqual(defaultURLs.map(\.scheme), ["obsidian", "obsidian"])
        XCTAssertEqual(noteURLs.map(\.scheme), ["obsidian"])
        XCTAssertEqual(dismiss, .none)
    }

    func testExecuteShowCaptureInvokesPanelCallbackOnly() {
        var opened: [URL] = []
        var showCaptureCount = 0

        NotificationService.execute(
            .showCapture,
            opener: { opened.append($0) },
            showCapture: { showCaptureCount += 1 }
        )

        XCTAssertEqual(showCaptureCount, 1)
        XCTAssertTrue(opened.isEmpty)
    }

    func testExecuteOpenURLsInvokesOpenerOnly() {
        let urls = [
            URL(string: "obsidian://open?path=work")!,
            URL(string: "obsidian://open?path=ideas")!,
        ]
        var opened: [URL] = []
        var showCaptureCount = 0

        NotificationService.execute(
            .openURLs(urls),
            opener: { opened.append($0) },
            showCapture: { showCaptureCount += 1 }
        )

        XCTAssertEqual(opened, urls)
        XCTAssertEqual(showCaptureCount, 0)
    }

    func testExecuteNoneInvokesNeitherCallback() {
        var opened: [URL] = []
        var showCaptureCount = 0

        NotificationService.execute(
            .none,
            opener: { opened.append($0) },
            showCapture: { showCaptureCount += 1 }
        )

        XCTAssertTrue(opened.isEmpty)
        XCTAssertEqual(showCaptureCount, 0)
    }

    // MARK: - Refs scan notifications (hidden panel only)

    private func makeScanNote(title: String?, path: String) -> RefsScanNote {
        RefsScanNote(action: "create", path: path, title: title)
    }

    private func makeScanOutcome(
        ok: Bool = true,
        created: [RefsScanNote] = [],
        failures: [RefsScanFailure] = [],
        error: RefsScanProblem? = nil
    ) -> RefsScanOutcome {
        RefsScanOutcome(
            response: RefsScanResponse(
                ok: ok,
                notes: created,
                failures: failures,
                error: error
            ),
            finishedAt: Date()
        )
    }

    func testRefsScanAddedContentSingularPluralAndOverflow() {
        let single = makeScanOutcome(created: [
            makeScanNote(title: "Omni Report", path: "ref/chat/omni_report.md")
        ])
        let singleContent = NotificationService.refsScanContent(single)
        XCTAssertEqual(singleContent?.title, "Added 1 reference")
        XCTAssertEqual(singleContent?.body, "Omni Report")
        XCTAssertEqual(
            singleContent?.categoryIdentifier,
            NotificationService.refsScanCategoryIdentifier
        )

        let three = makeScanOutcome(created: [
            makeScanNote(title: "Alpha", path: "ref/chat/alpha.md"),
            makeScanNote(title: "Beta", path: "ref/chat/beta.md"),
            makeScanNote(title: "Gamma", path: "ref/chat/gamma.md"),
        ])
        let threeContent = NotificationService.refsScanContent(three)
        XCTAssertEqual(threeContent?.title, "Added 3 references")
        XCTAssertEqual(threeContent?.body, "Alpha · Beta · Gamma")

        let five = makeScanOutcome(created: [
            makeScanNote(title: "One", path: "ref/chat/one.md"),
            makeScanNote(title: "Two", path: "ref/chat/two.md"),
            makeScanNote(title: "Three", path: "ref/chat/three.md"),
            makeScanNote(title: "Four", path: "ref/chat/four.md"),
            makeScanNote(title: "Five", path: "ref/chat/five.md"),
        ])
        let fiveContent = NotificationService.refsScanContent(five)
        XCTAssertEqual(fiveContent?.title, "Added 5 references")
        XCTAssertEqual(fiveContent?.body, "One · Two · Three · +2 more")
    }

    func testRefsScanPartialFailedAndQuietContent() {
        let partial = makeScanOutcome(
            ok: false,
            created: [
                makeScanNote(title: "Alpha", path: "ref/chat/alpha.md"),
                makeScanNote(title: "Beta", path: "ref/chat/beta.md"),
            ],
            failures: [
                RefsScanFailure(
                    pdf: "lib/papers/blank.pdf",
                    stage: "plan",
                    message: "no extractable text"
                )
            ]
        )
        let partialContent = NotificationService.refsScanContent(partial)
        XCTAssertEqual(
            partialContent?.title,
            "Added 2 references · 1 PDF failed"
        )
        XCTAssertEqual(
            partialContent?.body,
            "lib/papers/blank.pdf — no extractable text"
        )

        let failed = makeScanOutcome(
            ok: false,
            error: RefsScanProblem(
                code: "dirty_targets",
                message: "refusing to modify dirty vault files",
                hint: "commit, stash, or clean those paths, then scan again",
                paths: ["ref/chat/memo.md"]
            )
        )
        let failedContent = NotificationService.refsScanContent(failed)
        XCTAssertEqual(failedContent?.title, "Bob Refs scan failed")
        XCTAssertEqual(
            failedContent?.body,
            "refusing to modify dirty vault files"
        )

        let quiet = makeScanOutcome(created: [])
        XCTAssertNil(NotificationService.refsScanContent(quiet))
    }

    func testRefsTodayLinkSuccessAndFailureContent() throws {
        let response = try todayLinkFixture("refs-today-linked.json")
        let success = NotificationService.refsTodayLinkContent(
            response: response,
            title: "Attention Is All You Need"
        )
        XCTAssertEqual(success?.title, "Linked under CURRENT")
        XCTAssertTrue(success?.body.contains("Attention Is All You Need") == true)
        XCTAssertTrue(success?.body.contains("Ready → Next") == true)

        let failure = NotificationService.refsTodayLinkFailureContent(
            message: "Today's Pomodoros could not be loaded.",
            hint: "Try again."
        )
        XCTAssertEqual(failure.title, "Reference link failed")
        XCTAssertEqual(
            failure.body,
            "Today's Pomodoros could not be loaded.\nTry again."
        )
    }

    func testRefsScanCategoryRegistersForegroundShowAction() {
        let category = NotificationService.refsScanCategory()
        XCTAssertEqual(
            category.identifier,
            NotificationService.refsScanCategoryIdentifier
        )
        XCTAssertEqual(
            category.actions.map(\.identifier),
            [NotificationService.refsScanShowActionIdentifier]
        )
        XCTAssertEqual(category.actions[0].title, "Show in Bob Refs")
        XCTAssertTrue(category.actions[0].options.contains(.foreground))
    }

    func testRefsScanRoutesBodyClickAndShowToShowRefs() {
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: UNNotificationDefaultActionIdentifier,
                categoryIdentifier: NotificationService.refsScanCategoryIdentifier,
                userInfo: [:]
            ),
            .showRefs
        )
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: NotificationService.refsScanShowActionIdentifier,
                categoryIdentifier: NotificationService.refsScanCategoryIdentifier,
                userInfo: [:]
            ),
            .showRefs
        )
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: UNNotificationDismissActionIdentifier,
                categoryIdentifier: NotificationService.refsScanCategoryIdentifier,
                userInfo: [:]
            ),
            .none
        )
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: NotificationService.captureActionIdentifier,
                categoryIdentifier: NotificationService.refsScanCategoryIdentifier,
                userInfo: [:]
            ),
            .none
        )
    }

    func testRefsPDFUpdateContentIsPassiveSilentThreadedAndSelectsTheNote() {
        let notice = RefsPDFUpdateNotification(
            title: "Updated in Highlights",
            subtitle: "Attention Is All You Need",
            body: "Ready → Next · your unsaved highlights were saved first",
            notePath: "ref/papers/attention_is_all_you_need.md"
        )
        let content = NotificationService.refsPDFUpdateContent(notice)

        XCTAssertEqual(content.title, notice.title)
        XCTAssertEqual(content.subtitle, notice.subtitle)
        XCTAssertEqual(content.body, notice.body)
        XCTAssertNil(content.sound)
        XCTAssertEqual(content.interruptionLevel, .passive)
        XCTAssertEqual(
            content.threadIdentifier,
            NotificationService.refsPDFUpdatesThreadIdentifier
        )
        XCTAssertEqual(
            content.categoryIdentifier,
            NotificationService.refsScanCategoryIdentifier
        )
        XCTAssertEqual(
            content.userInfo[NotificationService.notePathKey] as? String,
            notice.notePath
        )
        XCTAssertEqual(
            NotificationService.route(
                forActionIdentifier: UNNotificationDefaultActionIdentifier,
                categoryIdentifier: NotificationService.refsScanCategoryIdentifier,
                userInfo: [NotificationService.notePathKey: notice.notePath]
            ),
            .showRefsSelecting(notePath: notice.notePath)
        )
    }

    func testExecuteShowRefsSelectingPassesTheNotePath() {
        var selected: String?
        NotificationService.execute(
            .showRefsSelecting(notePath: "ref/papers/paper.md"),
            opener: { _ in },
            showCapture: {},
            showRefs: { selected = $0 }
        )
        XCTAssertEqual(selected, "ref/papers/paper.md")
    }

    func testExecuteShowRefsInvokesRefsCallbackOnly() {
        var opened: [URL] = []
        var showCaptureCount = 0
        var showRefsCount = 0

        NotificationService.execute(
            .showRefs,
            opener: { opened.append($0) },
            showCapture: { showCaptureCount += 1 },
            showRefs: { _ in showRefsCount += 1 }
        )

        XCTAssertEqual(showRefsCount, 1)
        XCTAssertEqual(showCaptureCount, 0)
        XCTAssertTrue(opened.isEmpty)
    }

    @MainActor
    func testRefsScanNotificationOpensTheScanResultsView() {
        var receivedSource: RefsPresentationSource?
        let coordinator = BobPanelCoordinator(
            isCaptureVisible: { false },
            isRefsVisible: { false },
            closeCaptureRetainingDraft: {},
            presentCapture: {},
            presentRefs: {},
            presentRefsWithSource: { receivedSource = $0 },
            hideRefs: {}
        )
        let route = NotificationService.route(
            forActionIdentifier: UNNotificationDefaultActionIdentifier,
            categoryIdentifier: NotificationService.refsScanCategoryIdentifier,
            userInfo: [:]
        )

        NotificationService.execute(
            route,
            opener: { _ in },
            showCapture: {},
            showRefs: { _ in coordinator.showRefs(source: .scanResults) }
        )

        XCTAssertEqual(receivedSource, .scanResults)
    }

    func testTargetURLsOpenOnDefaultClickSingularPluralAndLegacyMetadata() {
        let batchUserInfo: [AnyHashable: Any] = [
            NotificationService.targetPathKey: "/Users/bryan/bob/work.md",
            NotificationService.targetPathsKey: [
                "/Users/bryan/bob/work.md",
                "/Users/bryan/bob/ideas.md",
                "/Users/bryan/bob/work.md",
            ],
        ]
        let legacyUserInfo: [AnyHashable: Any] = [
            NotificationService.targetPathKey: "/Users/bryan/bob/cash.md"
        ]

        let defaultClickURLs = NotificationService.targetURLs(
            forActionIdentifier: UNNotificationDefaultActionIdentifier,
            userInfo: batchUserInfo
        )
        let pluralActionURLs = NotificationService.targetURLs(
            forActionIdentifier: NotificationService.openNotesActionIdentifier,
            userInfo: batchUserInfo
        )
        let legacyURL = NotificationService.targetURL(
            forActionIdentifier: NotificationService.openNoteActionIdentifier,
            userInfo: legacyUserInfo
        )

        XCTAssertEqual(defaultClickURLs.count, 2)
        XCTAssertEqual(pluralActionURLs.count, 2)
        XCTAssertEqual(defaultClickURLs.map(\.scheme), ["obsidian", "obsidian"])
        XCTAssertEqual(legacyURL?.scheme, "obsidian")
        XCTAssertEqual(legacyURL?.host, "open")
    }

    func testTargetURLsAreEmptyForDismissActionOrMissingTarget() {
        let userInfo: [AnyHashable: Any] = [
            NotificationService.targetPathKey: "/Users/bryan/bob/cash.md"
        ]

        XCTAssertEqual(
            NotificationService.targetURLs(
                forActionIdentifier: UNNotificationDismissActionIdentifier,
                userInfo: userInfo
            ),
            []
        )
        XCTAssertEqual(
            NotificationService.targetURLs(
                forActionIdentifier: UNNotificationDefaultActionIdentifier,
                userInfo: [:]
            ),
            []
        )
    }

    func testAuthorizationDisplayMapsEveryStatus() {
        XCTAssertTrue(
            NotificationAuthorizationDisplay(status: .notDetermined).canRequestAuthorization)
        XCTAssertFalse(NotificationAuthorizationDisplay(status: .denied).canRequestAuthorization)
        XCTAssertFalse(
            NotificationAuthorizationDisplay(status: .authorized).canRequestAuthorization)
        XCTAssertFalse(
            NotificationAuthorizationDisplay(status: .provisional).canRequestAuthorization)

        XCTAssertFalse(NotificationAuthorizationDisplay(status: .authorized).displayName.isEmpty)
        XCTAssertFalse(NotificationAuthorizationDisplay(status: .denied).displayName.isEmpty)
    }

    func testRecordsDiagnosticReportsDeniedAndNotDetermined() {
        XCTAssertEqual(
            NotificationService.recordsDiagnostic(status: .notDetermined),
            "Records: Not requested"
        )
        XCTAssertEqual(
            NotificationService.recordsDiagnostic(status: .denied),
            "Records: Denied — enable in System Settings"
        )
        XCTAssertEqual(
            NotificationService.recordsDiagnostic(status: .authorized),
            "Records: Authorized"
        )
    }

    func testTaskCompleteSingleUsesCompletedTitleAndNoteBody() throws {
        let success = try closeSuccessFixture("task-complete-strike.json")
        let content = NotificationService.successContent(captures: [success])

        XCTAssertEqual(content.title, "Completed: Fix flaky gkeep test")
        XCTAssertEqual(content.subtitle, "sase.md · ^fix-flaky")
        XCTAssertTrue(content.body.contains("sase.md"))
    }

    func testTaskCompleteBatchUsesCompletedNTasksTitle() throws {
        let batch = try closeSuccessFixture("task-complete-batch.json")
        let captures = batch.captures
        XCTAssertEqual(captures.count, 2)
        let content = NotificationService.successContent(captures: captures)

        XCTAssertEqual(content.title, "Completed 2 tasks")
        XCTAssertTrue(content.body.contains("2 completed tasks"))
    }

    func testBatchSuccessNotificationReportsPulledInOfferCountOnce() {
        let selectedOffer = TaskCompleteUnblocked(
            notePath: "travel.md",
            blockID: "flight",
            text: "Book flights",
            offer: TaskCompleteOffer(key: "opaque:key", n: 1, group: "hand_off", selected: true)
        )
        let capture = CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            routeLabel: "travel.md",
            relativeTarget: "travel.md",
            target: "/tmp/travel.md",
            text: "Complete trip prep",
            taskLine: "- [ ] Complete trip prep",
            kind: "task_complete",
            created: "2026-10-13",
            placement: "updated",
            taskComplete: CaptureTaskComplete(unblocked: [selectedOffer])
        )

        let content = NotificationService.successContent(captures: [capture, capture])

        XCTAssertEqual(content.title, "Completed 2 tasks")
        XCTAssertTrue(content.subtitle.contains("Pulled in 2 successor offers"))
        XCTAssertEqual(
            content.body.components(separatedBy: "Pulled in 2 successor offers").count - 1, 1)
    }

    func testTaskCompleteKeepMovingNotificationNamesProject() {
        let selectedOffer = TaskCompleteUnblocked(
            notePath: "projects/sase_badges.md",
            blockID: "ship",
            text: "Ship the badge renderer",
            statusSymbol: "*",
            statusName: "Next",
            offer: TaskCompleteOffer(
                key: "opaque:keep-moving#^ship",
                n: 1,
                group: "keep_moving",
                project: "projects/sase_badges.md",
                selected: true
            ),
            trigger: "last_planned"
        )
        let success = CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            routeLabel: "sase_badges.md",
            relativeTarget: "projects/sase_badges.md",
            target: "/tmp/sase_badges.md",
            text: "Wire badges into the README",
            taskLine: "- [ ] Wire badges into the README",
            kind: "task_complete",
            created: "2026-10-05",
            placement: "updated",
            taskComplete: CaptureTaskComplete(keepMoving: [selectedOffer])
        )

        let content = NotificationService.successContent(captures: [success])

        XCTAssertTrue(
            content.body.contains("⏭ Pulled in 1 · keeps sase_badges moving"), content.body)
    }

    func testMixedNotificationSeparatesKeepMovingOfferCount() {
        let successor = TaskCompleteUnblocked(
            notePath: "travel.md",
            blockID: "flight",
            text: "Book flights",
            offer: TaskCompleteOffer(key: "opaque:handoff", n: 1, group: "hand_off", selected: true)
        )
        let keepMoving = TaskCompleteUnblocked(
            notePath: "projects/sase_badges.md",
            blockID: "ship",
            text: "Ship the badge renderer",
            offer: TaskCompleteOffer(
                key: "opaque:keep-moving#^ship",
                n: 1,
                group: "keep_moving",
                project: "projects/sase_badges.md",
                selected: true
            ),
            trigger: "last_planned"
        )
        let success = CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            routeLabel: "sase_badges.md",
            relativeTarget: "projects/sase_badges.md",
            target: "/tmp/sase_badges.md",
            text: "Complete trip prep",
            taskLine: "- [ ] Complete trip prep",
            kind: "task_complete",
            created: "2026-10-05",
            placement: "updated",
            taskComplete: CaptureTaskComplete(unblocked: [successor], keepMoving: [keepMoving])
        )

        let content = NotificationService.successContent(captures: [success])

        XCTAssertTrue(
            content.body.contains(
                "⏭ Pulled in 1 successor offer · 1 keep-moving offer for sase_badges"),
            content.body
        )
    }

    private func projectOfferRow(_ id: String, selected: Bool) -> TaskCompleteUnblocked {
        TaskCompleteUnblocked(
            notePath: "cash_goog_exit.md",
            blockID: selected ? id : "",
            text: "Task \(id)",
            offer: TaskCompleteOffer(
                key: "opaque:project-offer-\(id)",
                n: 1,
                group: "project",
                project: "cash_goog_exit.md",
                selected: selected
            ),
            trigger: "project_created"
        )
    }

    private func projectLink(_ id: String) -> CaptureProjectTaskLink {
        CaptureProjectTaskLink(
            blockID: id,
            blockLink: "[[cash_goog_exit#^\(id)]]",
            text: "Task \(id)",
            taskLine: "- [*] Task \(id) ^\(id)"
        )
    }

    private func projectOfferCapture(
        links: [String],
        successors: [TaskCompleteUnblocked]
    ) -> CaptureCommandSuccess {
        capture(
            kind: "project_note",
            routeLabel: "cash_goog_exit.md",
            target: "/tmp/bob/cash_goog_exit.md",
            text: "Finish the exit packet",
            projectNote: CaptureProjectNoteSummary(
                basename: "cash_goog_exit.md",
                taskLinks: links.map(projectLink),
                form: "offer",
                successors: successors
            )
        )
    }

    func testProjectOfferNotificationCountsPickedTaskLinksOnce() {
        let content = NotificationService.successContent(captures: [
            projectOfferCapture(
                links: ["call-bank", "draft-memo"],
                successors: [projectOfferRow("draft-memo", selected: true)]
            )
        ])

        XCTAssertEqual(content.body.components(separatedBy: "Linked 2 tasks").count - 1, 1)
        XCTAssertTrue(content.body.contains("Linked 2 tasks into today's Pomodoro"))
        XCTAssertFalse(content.body.contains("Pulled in"))
    }

    func testPickedOnlyProjectOfferNotificationReportsItsLink() {
        let content = NotificationService.successContent(captures: [
            projectOfferCapture(
                links: ["draft-memo"],
                successors: [projectOfferRow("draft-memo", selected: true)]
            )
        ])

        XCTAssertTrue(content.body.contains("Linked 1 task into today's Pomodoro"))
        XCTAssertFalse(content.body.contains("Pulled in"))
    }

    func testUnselectedProjectOffersAddNoLinkedLine() {
        let offered = [
            projectOfferRow("draft-memo", selected: false),
            projectOfferRow("book-trip", selected: false),
        ]
        let offerOnly = NotificationService.successContent(captures: [
            projectOfferCapture(links: [], successors: offered)
        ])
        XCTAssertFalse(offerOnly.body.contains("Linked"))
        XCTAssertFalse(offerOnly.body.contains("Pulled in"))

        let authored = NotificationService.successContent(captures: [
            projectOfferCapture(links: ["call-bank"], successors: offered)
        ])
        XCTAssertTrue(authored.body.contains("Linked 1 task into today's Pomodoro"))
        XCTAssertFalse(authored.body.contains("Pulled in"))
    }

    func testBatchedProjectOfferPickIsNotAlsoPulledIn() {
        let content = NotificationService.successContent(captures: [
            projectOfferCapture(
                links: ["draft-memo"],
                successors: [projectOfferRow("draft-memo", selected: true)]
            ),
            capture(
                kind: "task",
                routeLabel: "cash.md",
                target: "/tmp/bob/cash.md",
                text: "Plain task"
            ),
        ])

        XCTAssertFalse(content.subtitle.contains("Pulled in"))
        XCTAssertFalse(content.body.contains("Pulled in"))
    }

    func testBatchSuccessNotificationReportsRelationOnlyPullIn() {
        let relation = TaskCompleteUnblocked(
            notePath: "agents.md",
            blockID: "evaluate",
            text: "Prepare evaluation prompt",
            statusSymbol: " ",
            statusName: "Ready",
            offer: TaskCompleteOffer(
                key: "agents.md#^evaluate",
                n: 1,
                group: "relation",
                after: "agents.md#^implement",
                selected: true
            ),
            trigger: "relation",
            relation: CaptureRelationMetadata(
                label: "starts after",
                key: "starts after",
                event: "parked",
                after: [
                    CaptureRelationTarget(
                        notePath: "agents.md",
                        blockID: "implement",
                        text: "Send implementation prompt"
                    )
                ]
            )
        )
        let capture = CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            routeLabel: "agents.md",
            relativeTarget: "agents.md",
            target: "/tmp/agents.md",
            text: "Send implementation prompt",
            taskLine: "- [x] Send implementation prompt",
            kind: "task_complete",
            created: "2026-11-02",
            placement: "updated",
            taskComplete: CaptureTaskComplete(relationSuccessors: [relation])
        )

        let content = NotificationService.successContent(captures: [capture])

        XCTAssertTrue(
            content.body.contains("🪢 Pulled in 1 · starts after “Send implementation prompt”"),
            content.body
        )
        XCTAssertFalse(content.body.contains("🔓 Pulled in"), content.body)
    }

    func testBatchSuccessNotificationCountsRelationWithDependencyPicks() {
        let successor = TaskCompleteUnblocked(
            notePath: "travel.md",
            blockID: "flight",
            text: "Book flights",
            offer: TaskCompleteOffer(key: "opaque:key", n: 1, group: "hand_off", selected: true)
        )
        let relation = TaskCompleteUnblocked(
            notePath: "agents.md",
            blockID: "evaluate",
            text: "Prepare evaluation prompt",
            offer: TaskCompleteOffer(
                key: "agents.md#^evaluate",
                n: 2,
                group: "relation",
                after: "agents.md#^implement",
                selected: true
            ),
            trigger: "relation",
            relation: CaptureRelationMetadata(
                label: "starts after",
                key: "starts after",
                event: "parked",
                after: [CaptureRelationTarget(text: "Send implementation prompt")]
            )
        )
        let capture = CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            routeLabel: "travel.md",
            relativeTarget: "travel.md",
            target: "/tmp/travel.md",
            text: "Complete trip prep",
            taskLine: "- [ ] Complete trip prep",
            kind: "task_complete",
            created: "2026-10-13",
            placement: "updated",
            taskComplete: CaptureTaskComplete(
                unblocked: [successor],
                relationSuccessors: [relation]
            )
        )

        let content = NotificationService.successContent(captures: [capture])

        XCTAssertTrue(content.body.contains("Pulled in 2 successor offers"), content.body)
    }

    func testSingleToggleReportsSelectedRelationPickOnce() {
        let relation = TaskCompleteUnblocked(
            notePath: "agents.md",
            blockID: "evaluate",
            text: "Prepare evaluation prompt",
            statusSymbol: " ",
            statusName: "Ready",
            offer: TaskCompleteOffer(
                key: "agents.md#^evaluate",
                n: 1,
                group: "relation",
                after: "agents.md#^implement",
                selected: true
            ),
            trigger: "relation",
            relation: CaptureRelationMetadata(
                label: "starts after",
                key: "starts after",
                event: "parked",
                after: [
                    CaptureRelationTarget(
                        notePath: "agents.md",
                        blockID: "implement",
                        text: "Send implementation prompt"
                    )
                ]
            )
        )
        let toggle = CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            routeLabel: "agents.md",
            relativeTarget: "agents.md",
            target: "/tmp/agents.md",
            text: "Send implementation prompt",
            taskLine: "- [*] Send implementation prompt",
            kind: "task_toggle",
            created: "2026-11-02",
            placement: "updated",
            toggleDirection: "next",
            relationSuccessors: [relation]
        )
        let content = NotificationService.successContent(captures: [toggle])
        XCTAssertTrue(
            content.body.contains("🪢 Pulled in 1 · starts after “Send implementation prompt”"),
            content.body
        )
        XCTAssertEqual(content.body.components(separatedBy: "🪢 Pulled in 1").count - 1, 1)
    }

    func testSingleToggleWithNoneReportsNoPick() {
        let relation = TaskCompleteUnblocked(
            notePath: "agents.md",
            blockID: "evaluate",
            text: "Prepare evaluation prompt",
            offer: TaskCompleteOffer(
                key: "agents.md#^evaluate",
                n: 1,
                group: "relation",
                after: "agents.md#^implement",
                selected: false
            ),
            trigger: "relation",
            relation: CaptureRelationMetadata(
                label: "starts after",
                key: "starts after",
                event: "parked",
                after: [CaptureRelationTarget(text: "Send implementation prompt")]
            )
        )
        let toggle = CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            routeLabel: "agents.md",
            relativeTarget: "agents.md",
            target: "/tmp/agents.md",
            text: "Send implementation prompt",
            taskLine: "- [*] Send implementation prompt",
            kind: "task_toggle",
            created: "2026-11-02",
            placement: "updated",
            toggleDirection: "next",
            relationSuccessors: [relation],
            pullIn: CapturePullIn(supported: true, offerCount: 1, choice: "none")
        )
        let content = NotificationService.successContent(captures: [toggle])
        XCTAssertFalse(content.body.contains("Pulled in"), content.body)
    }

    func testSingleNestedCompleteReportsTopLevelAndNestedPicksOnce() {
        let top = TaskCompleteUnblocked(
            notePath: "agents.md",
            blockID: "evaluate",
            text: "Prepare evaluation prompt",
            offer: TaskCompleteOffer(
                key: "agents.md#^evaluate",
                n: 1,
                group: "relation",
                after: "agents.md#^implement",
                selected: true
            ),
            trigger: "relation",
            relation: CaptureRelationMetadata(
                label: "starts after",
                key: "starts after",
                event: "parked",
                after: [CaptureRelationTarget(text: "Send implementation prompt")]
            )
        )
        let nested = TaskCompleteUnblocked(
            notePath: "agents.md",
            blockID: "nested",
            text: "Nested follow-up",
            offer: TaskCompleteOffer(
                key: "agents.md#^nested",
                n: 2,
                group: "relation",
                after: "agents.md#^implement",
                selected: true
            ),
            trigger: "relation",
            relation: CaptureRelationMetadata(
                label: "starts after",
                key: "starts after",
                event: "parked",
                after: [CaptureRelationTarget(text: "Send implementation prompt")]
            )
        )
        // Duplicate opaque key across top-level and nested must dedupe.
        let dupe = TaskCompleteUnblocked(
            notePath: "agents.md",
            blockID: "evaluate",
            text: "Prepare evaluation prompt",
            offer: TaskCompleteOffer(
                key: "agents.md#^evaluate",
                n: 1,
                group: "relation",
                after: "agents.md#^implement",
                selected: true
            ),
            trigger: "relation",
            relation: CaptureRelationMetadata(
                label: "starts after",
                key: "starts after",
                event: "parked",
                after: [CaptureRelationTarget(text: "Send implementation prompt")]
            )
        )
        let capture = CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            routeLabel: "agents.md",
            relativeTarget: "agents.md",
            target: "/tmp/agents.md",
            text: "Send implementation prompt",
            taskLine: "- [x] Send implementation prompt",
            kind: "task_complete",
            created: "2026-11-02",
            placement: "updated",
            relationCompletes: [
                CaptureRelationComplete(
                    source: CaptureRelationCancelEndpoint(path: "agents.md"),
                    taskComplete: CaptureTaskComplete(relationSuccessors: [nested, dupe])
                )
            ],
            taskComplete: CaptureTaskComplete(relationSuccessors: [top])
        )
        let content = NotificationService.successContent(captures: [capture])
        XCTAssertTrue(
            content.body.contains("🪢 Pulled in 2 · starts after “Send implementation prompt”"),
            content.body
        )
        XCTAssertEqual(content.body.components(separatedBy: "Pulled in").count - 1, 1)
    }

    func testMultiItemBatchReportsPicksAndHeldWithoutDoubling() {
        let picked = TaskCompleteUnblocked(
            notePath: "travel.md",
            blockID: "flight",
            text: "Book flights",
            offer: TaskCompleteOffer(key: "opaque:key", n: 1, group: "hand_off", selected: true)
        )
        let keepMoving = TaskCompleteUnblocked(
            notePath: "projects/sase_badges.md",
            blockID: "ship",
            text: "Ship the badge renderer",
            offer: TaskCompleteOffer(
                key: "opaque:keep#^ship",
                n: 2,
                group: "keep_moving",
                project: "projects/sase_badges.md",
                selected: true
            ),
            trigger: "last_planned"
        )
        let first = CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            routeLabel: "travel.md",
            relativeTarget: "travel.md",
            target: "/tmp/travel.md",
            text: "Complete trip prep",
            taskLine: "- [ ] Complete trip prep",
            kind: "task_complete",
            created: "2026-10-13",
            placement: "updated",
            taskComplete: CaptureTaskComplete(
                unblocked: [picked],
                keepMoving: [keepMoving]
            ),
            pullIn: CapturePullIn(supported: true, offerCount: 2, choice: "selected")
        )
        let held = CaptureRelationHeld(
            notePath: "agents.md",
            blockID: "write",
            text: "Write rollout notes",
            statusSymbol: " ",
            statusName: "Ready",
            reason: "hidden",
            relation: CaptureRelationMetadata(
                label: "starts after",
                key: "starts after",
                event: "parked",
                after: [CaptureRelationTarget(text: "Send implementation prompt")]
            )
        )
        let second = CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            routeLabel: "agents.md",
            relativeTarget: "agents.md",
            target: "/tmp/agents.md",
            text: "Park task",
            taskLine: "- [/] Park task",
            kind: "task_toggle",
            created: "2026-11-02",
            placement: "updated",
            toggleDirection: "next",
            relationHeld: [held]
        )
        let content = NotificationService.successContent(captures: [first, second])
        XCTAssertTrue(content.body.contains("⏭ Pulled in"), content.body)
        XCTAssertTrue(content.body.contains("keep-moving offer"), content.body)
        XCTAssertTrue(content.body.contains("not offered: hidden"), content.body)
        XCTAssertEqual(content.body.components(separatedBy: "Pulled in").count - 1, 1)
    }

    func testTaskCompleteSuccessorsAddsNoticeLineAndOpensDailyNote() throws {
        let success = try closeSuccessFixture("task-complete-successors.json")
        let content = NotificationService.successContent(captures: [success])

        XCTAssertTrue(
            content.body.contains(
                "🔓 3 linked → FIX (next up): Re-launch all failed agents, Review memory beads, +1"
            )
        )
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            [
                "/tmp/bob-mac-capture-successors/vault/sase.md",
                "/tmp/bob-mac-capture-successors/vault/20261005.md",
            ]
        )
    }

    func testTaskCompleteRecoveredOnlyOmitsDailyNote() throws {
        let success = try closeSuccessFixture("task-complete-not-planned.json")
        let content = NotificationService.successContent(captures: [success])

        XCTAssertTrue(content.body.contains("unblocked Loner task"))
        XCTAssertFalse(content.body.contains("🔓"))
        XCTAssertEqual(
            content.userInfo[NotificationService.targetPathsKey] as? [String],
            ["/tmp/bob-mac-capture-successors/vault/sase.md"]
        )
    }

    func testTaskTypeSetNotificationAppendsTypeSuffix() throws {
        let success = try closeSuccessFixture("task-type-capture-set.json")
        let content = NotificationService.successContent(captures: [success])
        XCTAssertTrue(content.body.contains("type FIX"), content.body)
        XCTAssertFalse(content.body.contains("would set type"), content.body)
    }

    func testTaskTypeKeptNotificationAppendsTypeSuffix() {
        let content = NotificationService.successContent(captures: [
            capture(
                kind: "task",
                routeLabel: "sase.md",
                target: "/tmp/bob/sase.md",
                text: "Write docs",
                taskTheme: CaptureTaskThemeChange(
                    action: "kept",
                    theme: CapturePomodoroThemeRef(key: "write", name: "WRITE")
                )
            )
        ])
        XCTAssertTrue(content.body.contains("type WRITE"), content.body)
    }

    func testTaskTypeLinkNotificationOmitsDuplicateTypeSuffix() throws {
        let success = try closeSuccessFixture("task-type-capture-kept-inherited.json")
        let content = NotificationService.successContent(captures: [success])
        XCTAssertFalse(content.body.hasSuffix("\ntype WRITE"), content.body)
    }

    func testTaskTypeClearedNotificationOmitsTypeSuffix() throws {
        let success = try closeSuccessFixture("task-type-capture-cleared.json")
        let content = NotificationService.successContent(captures: [success])
        XCTAssertFalse(content.body.contains("\ntype "), content.body)
    }

    func testTaskDependencyNotificationNamesOwnerAndRelationship() throws {
        let success = try closeSuccessFixture(
            "task-dependency-preview-existing-owner-consumed.json")
        let content = NotificationService.successContent(captures: [success])

        XCTAssertEqual(content.title, "⛓ Exercise now depends on Buy shoes")
        XCTAssertEqual(content.subtitle, "body.md")
        XCTAssertTrue(content.body.contains("would remove its Task Link from FOCUS"))
    }

    private func capture(
        kind: String,
        routeLabel: String,
        target: String,
        text: String,
        scheduled: String? = nil,
        parentText: String? = nil,
        blockID: String? = nil,
        pomodoroStart: PomodoroStartSummary? = nil,
        pomodoroAdjust: PomodoroAdjustSummary? = nil,
        pomodoroShift: PomodoroShiftSummary? = nil,
        relativeTarget: String? = nil,
        dayFile: String? = nil,
        projectNote: CaptureProjectNoteSummary? = nil,
        recordNote: CaptureRecordNoteSummary? = nil,
        taskTheme: CaptureTaskThemeChange? = nil,
        machine: String? = nil,
        machinePick: CaptureMachinePick? = nil
    ) -> CaptureCommandSuccess {
        CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: !target.isEmpty,
            machine: machine,
            machinePick: machinePick,
            routeLabel: routeLabel,
            relativeTarget: relativeTarget ?? routeLabel,
            target: target,
            text: text,
            taskLine: "- [ ] #task \(text)",
            kind: kind,
            created: "2026-08-14",
            scheduled: scheduled,
            placement: "inserted",
            blockID: blockID,
            dayFile: dayFile,
            parentText: parentText,
            pomodoroStart: pomodoroStart,
            pomodoroAdjust: pomodoroAdjust,
            pomodoroShift: pomodoroShift,
            projectNote: projectNote,
            recordNote: recordNote,
            taskTheme: taskTheme
        )
    }

    private func recordFixture(_ name: String) throws -> CaptureCommandSuccess {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let data = try Data(contentsOf: fixtures.appendingPathComponent(name))
        let response = try JSONDecoder().decode(CaptureCommandResponse.self, from: data)
        guard case .success(let success) = response else {
            XCTFail("expected a successful record fixture")
            throw NSError(domain: "NotificationServiceTests", code: 1)
        }
        return success
    }

    private func closeSuccessFixture(_ name: String) throws -> CaptureCommandSuccess {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let data = try Data(contentsOf: fixtures.appendingPathComponent(name))
        let response = try JSONDecoder().decode(CaptureCommandResponse.self, from: data)
        guard case .success(let success) = response else {
            XCTFail("expected a successful Bob close response")
            throw NSError(domain: "NotificationServiceTests", code: 1)
        }
        return success
    }

    private func committedTransferFixture(_ name: String) throws -> CaptureCommandSuccess {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let data = try Data(contentsOf: fixtures.appendingPathComponent(name))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["dry_run"] = false
        return try JSONDecoder().decode(
            CaptureCommandSuccess.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
    }

    private func todayLinkFixture(_ name: String) throws -> RefsTodayLinkResponse {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        return try JSONDecoder().decode(
            RefsTodayLinkResponse.self,
            from: Data(contentsOf: fixtures.appendingPathComponent(name))
        )
    }

    // `dayFileChanged: false` models an idempotent re-toggle onto an already-linked
    // entry, the one path where `CaptureTogglePresentation.dayFileChanged` is false for
    // direction `next` with no later-duplicate cleanup.
    private func toggleCapture(direction: String, dayFileChanged: Bool) -> CaptureCommandSuccess {
        CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            route: "cash",
            routeLabel: "cash.md",
            relativeTarget: "cash.md",
            target: "/tmp/bob/cash.md",
            text: "",
            taskLine: "- [*] #task Finish Google Exit Packet! ^goog-exit",
            kind: "task_toggle",
            created: "2026-09-10",
            placement: "toggled",
            blockID: "goog-exit",
            dayFile: "/tmp/bob/2026/20260910.md",
            blockLink: "[[cash#^goog-exit]]",
            toggleDirection: direction,
            previousTaskLine: "- [ ] #task Finish Google Exit Packet! ^goog-exit",
            statusSymbol: "*",
            statusName: "Next",
            previousStatusSymbol: " ",
            previousStatusName: "Ready",
            createsPomodoro: false,
            pomodoroAlreadyLinked: !dayFileChanged,
            removedPomodoroLinks: 0,
            pomodoroSelectorUnused: false
        )
    }

    // A committed `pomodoro_link` capture. `linked` models a fresh insert with a
    // Ready-to-Next promotion; the other actions model an already-queued task.
    private func linkCapture(
        action: String,
        statusChanged: Bool,
        destinationName: String = "BUGS",
        createsPomodoro: Bool = false,
        pomodoroStart: PomodoroStartSummary? = nil
    ) -> CaptureCommandSuccess {
        let changed = statusChanged
        return CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            route: "sase",
            routeLabel: "sase.md",
            relativeTarget: "sase.md",
            target: "/tmp/bob/sase.md",
            text: "",
            taskLine: changed
                ? "- [*] #task Ready thing ^ready"
                : "- [*] #task Fix deep bug ^deep-fix",
            kind: "pomodoro_link",
            created: "2026-07-10",
            placement: "linked",
            blockID: changed ? "ready" : "deep-fix",
            dayFile: "/tmp/bob/2026/20260710.md",
            blockLink: changed ? "[[sase#^ready]]" : "[[sase#^deep-fix]]",
            previousTaskLine: changed
                ? "- [ ] #task Ready thing ^ready"
                : "- [*] #task Fix deep bug ^deep-fix",
            statusSymbol: "*",
            statusName: "Next",
            previousStatusSymbol: changed ? " " : "*",
            previousStatusName: changed ? "Todo" : "Next",
            pomodoroName: destinationName,
            createsPomodoro: createsPomodoro,
            statusChanged: changed,
            pomodoroLinkAction: action,
            pomodoroLinkSource: action == "linked"
                ? nil
                : PomodoroLinkEndpoint(line: 5, name: "BUGS"),
            pomodoroLinkDestination: PomodoroLinkEndpoint(line: 5, name: destinationName),
            pomodoroStart: pomodoroStart
        )
    }

    private func ensureNextCapture(
        statusChanged: Bool,
        linkAction: String,
        createsPomodoro: Bool = false,
        destinationName: String = "CURRENT"
    ) -> CaptureCommandSuccess {
        CaptureCommandSuccess(
            ok: true,
            dryRun: false,
            routed: true,
            route: "cash",
            routeLabel: "cash.md",
            relativeTarget: "cash.md",
            target: "/tmp/bob/cash.md",
            text: "",
            taskLine: "- [*] #task Finish Google Exit Packet! ^goog-exit",
            kind: "task_toggle",
            created: "2026-09-10",
            placement: "toggled",
            blockID: "goog-exit",
            dayFile: "/tmp/bob/2026/20260910.md",
            blockLink: "[[cash#^goog-exit]]",
            toggleDirection: "next",
            previousTaskLine: statusChanged
                ? "- [ ] #task Finish Google Exit Packet! ^goog-exit"
                : "- [*] #task Finish Google Exit Packet! ^goog-exit",
            statusSymbol: "*",
            statusName: "Next",
            previousStatusSymbol: statusChanged ? " " : "*",
            previousStatusName: statusChanged ? "Ready" : "Next",
            pomodoroName: destinationName,
            createsPomodoro: createsPomodoro,
            pomodoroAlreadyLinked: linkAction == "already_current",
            removedPomodoroLinks: 0,
            pomodoroSelectorUnused: false,
            toggleBehavior: "ensure_next",
            statusChanged: statusChanged,
            pomodoroLinkAction: linkAction,
            pomodoroLinkSource: PomodoroLinkEndpoint(line: 4, name: "LATER"),
            pomodoroLinkDestination: PomodoroLinkEndpoint(
                line: createsPomodoro ? 5 : 2,
                name: destinationName,
                timeRange: createsPomodoro ? nil : "0900-0930"
            )
        )
    }

    func testAuthorizationFailureMessageOutsideTempDirHasNoHint() {
        let error = NSError(
            domain: "com.apple.UserNotifications", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Not allowed"])
        let message = NotificationService.authorizationFailureMessage(
            error: error, bundlePath: "/Applications/Bob Mac Capture.app")
        XCTAssertEqual(message, "Enable failed: Not allowed")
    }

    func testAuthorizationFailureMessageInsideTempDirAddsHint() {
        let error = NSError(
            domain: "com.apple.UserNotifications", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Not allowed"])
        let message = NotificationService.authorizationFailureMessage(
            error: error,
            bundlePath: "/private/tmp/bob-wake-accept/Bob Mac Capture Accept.app")
        XCTAssertTrue(message.hasPrefix("Enable failed: Not allowed"))
        XCTAssertTrue(message.contains("temporary folders"))
    }

    func testTemporaryBundlePathDetection() {
        let acceptApp =
            NSHomeDirectory()
            + "/Library/Application Support/bob-wake-accept/Bob Mac Capture Accept.app"
        XCTAssertTrue(
            NotificationService.isTemporaryBundlePath("/tmp/Bob Mac Capture Accept.app"))
        XCTAssertTrue(
            NotificationService.isTemporaryBundlePath(
                "/private/var/folders/xy/T/Bob Mac Capture Accept.app"))
        XCTAssertFalse(
            NotificationService.isTemporaryBundlePath("/Applications/Bob Mac Capture.app"))
        XCTAssertFalse(NotificationService.isTemporaryBundlePath(acceptApp))
    }
}
