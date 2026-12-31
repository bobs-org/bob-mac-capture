import Foundation
import XCTest

@testable import CaptureCore

final class CapturePreviewTaskMarksTests: XCTestCase {
    private var fixturesURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
    }

    private func decodeSuccessFixture(_ name: String) throws -> CaptureCommandSuccess {
        let data = try Data(contentsOf: fixturesURL.appendingPathComponent(name))
        let response = try JSONDecoder().decode(CaptureCommandResponse.self, from: data)
        guard case .success(let success) = response else {
            XCTFail("Expected successful Bob capture payload in \(name)")
            throw NSError(domain: "CapturePreviewTaskMarksTests", code: 1)
        }
        return success
    }

    private func sampleAgentMark(
        badge: CaptureTaskMarkBadge = .dot,
        text: String? = "@apollo",
        hue: PomodoroHomeHue? = .orange,
        label: String = "bob-cli-1ax · Running on apollo · since 08:31",
        then: CaptureTaskMarkThen? = nil
    ) -> CaptureTaskMark {
        CaptureTaskMark(
            kind: .agent,
            place: .after,
            order: 40,
            glyph: .robot,
            badge: badge,
            text: text,
            hue: hue,
            label: label,
            then: then
        )
    }

    private func sampleInProgressMark() -> CaptureTaskMark {
        CaptureTaskMark(
            kind: .inProgress,
            place: .before,
            order: 30,
            glyph: .inProgress,
            label: "In progress"
        )
    }

    private func sampleEventTimeMark() -> CaptureTaskMark {
        CaptureTaskMark(
            kind: .eventTime,
            place: .before,
            order: 10,
            text: "09:30-10:00",
            style: .pill,
            label: "Event 09:30-10:00"
        )
    }

    private func sampleOffClockMark() -> CaptureTaskMark {
        CaptureTaskMark(
            kind: .offClock,
            place: .after,
            order: 90,
            text: "off",
            style: .dashed,
            label: "Off-clock"
        )
    }

    // MARK: - Link range decoding, indentation shift, and token splitting

    func testPomodoroBlockShiftsLinkRangeForIndentTomatoStrikesAndTrailingHash() {
        let rawLine = "\t- 🍅 ~~[[bob#^fix|Fix café]]~~ #"
        let linkStart = rawLine.utf8.distance(
            from: rawLine.startIndex,
            to: rawLine.range(of: "~~[[")!.lowerBound
        )
        let linkEnd = rawLine.utf8.distance(
            from: rawLine.startIndex,
            to: rawLine.range(of: "]]~~")!.upperBound
        )
        let before = sampleEventTimeMark()
        let after = sampleOffClockMark()
        let block = CapturePomodoroBlock(
            relativeTarget: "2026-08-28.md",
            line: 8,
            name: "BUILD",
            status: .completed,
            lines: [
                CapturePomodoroBlockLine(
                    text: "- [x] (**0900-0930** [t:: 30m]) — BUILD",
                    depth: 0,
                    change: .changed
                ),
                CapturePomodoroBlockLine(
                    text: rawLine,
                    depth: 1,
                    change: .unchanged,
                    marks: [before, after],
                    linkRange: linkStart..<linkEnd
                ),
            ]
        )

        let presentation = CapturePomodoroBlockPresentation(block: block, dryRun: true)
        XCTAssertEqual(presentation.rows.count, 2)
        let row = presentation.rows[1]
        XCTAssertEqual(row.content, "- 🍅 ~~[[bob#^fix|Fix café]]~~ #")
        XCTAssertEqual(row.beforeMarks, [before])
        XCTAssertEqual(row.afterMarks, [after])

        guard let split = row.linkSplit else {
            return XCTFail("Expected valid linkSplit after shifting tab indent")
        }
        XCTAssertEqual(split.prefix.map(\.text).joined(), "- 🍅 ")
        XCTAssertEqual(split.link.map(\.text).joined(), "~~[[bob#^fix|Fix café]]~~")
        XCTAssertEqual(split.suffix.map(\.text).joined(), " #")
        XCTAssertEqual(
            (split.prefix + split.link + split.suffix).map(\.text).joined(),
            row.content
        )
        XCTAssertTrue(presentation.accessibilitySummary.contains("Event 09:30-10:00"))
        XCTAssertTrue(presentation.accessibilitySummary.contains("Off-clock"))
    }

    func testPomodoroBlockInvalidLinkRangesLeaveRowUnchanged() {
        let rawLine = "    - 🍅 [[bob#^fix]] #"
        // Byte 0..4 is stripped spaces; byte 6..10 is 4-byte 🍅.
        let invalidRanges: [Range<Int>?] = [
            nil,
            0..<12,  // starts inside stripped indentation
            2..<12,  // starts inside stripped indentation
            7..<20,  // splits 4-byte 🍅 emoji
            11..<99,  // past end of line
        ]
        for range in invalidRanges {
            let block = CapturePomodoroBlock(
                relativeTarget: "2026-08-28.md",
                line: 4,
                name: "FIX",
                status: .queued,
                lines: [
                    CapturePomodoroBlockLine(
                        text: rawLine,
                        depth: 1,
                        change: .added,
                        marks: [sampleInProgressMark(), sampleAgentMark()],
                        linkRange: range
                    )
                ]
            )
            let presentation = CapturePomodoroBlockPresentation(block: block, dryRun: true)
            let row = presentation.rows[0]
            XCTAssertNil(row.linkSplit, "Invalid range \(String(describing: range)) must not split")
            XCTAssertTrue(row.marks.isEmpty, "Invalid range must leave row unchanged")
            XCTAssertEqual(row.tokens.map(\.text).joined(), row.content)
            XCTAssertFalse(presentation.accessibilitySummary.contains("Running on apollo"))
        }
    }

    func testPomodoroBlockRejectsGraphemeClusterInteriorSplit() {
        // Decomposed `e` + combining acute accent (`\u{0301}`) is one Character.
        let content = "- [[e\u{0301}#^id]]"
        let tokens = CapturePomodoroLineTokens.tokenize(content, isHeadline: false)
        // Byte offset 5 lands right between `e` (byte 4) and `\u{0301}` (bytes 5..7).
        XCTAssertNil(CapturePomodoroLineTokens.split(tokens, of: content, at: 5..<13))
    }

    func testPomodoroBlockRemovedRowDropsMarksAndKeepsOfferedBadges() {
        let addedLine = "    - [[bob#^next]]"
        let start = addedLine.utf8.distance(
            from: addedLine.startIndex,
            to: addedLine.range(of: "[[")!.lowerBound
        )
        let end = addedLine.utf8.count
        let block = CapturePomodoroBlock(
            relativeTarget: "2026-08-28.md",
            line: 10,
            name: "BUILD",
            status: .queued,
            lines: [
                CapturePomodoroBlockLine(
                    text: addedLine,
                    depth: 1,
                    change: .added,
                    reason: "unblocked",
                    marks: [sampleInProgressMark(), sampleAgentMark()],
                    linkRange: start..<end
                ),
                CapturePomodoroBlockLine(
                    text: addedLine,
                    depth: 1,
                    change: .removed,
                    marks: [sampleAgentMark()],
                    linkRange: start..<end
                ),
            ]
        )

        let presentation = CapturePomodoroBlockPresentation(block: block, dryRun: true)
        XCTAssertTrue(presentation.rows[0].isUnblocked)
        XCTAssertNotNil(presentation.rows[0].linkSplit)
        XCTAssertEqual(presentation.rows[0].beforeMarks.count, 1)
        XCTAssertEqual(presentation.rows[0].afterMarks.count, 1)
        XCTAssertTrue(presentation.accessibilitySummary.contains("unblocked successor"))
        XCTAssertTrue(presentation.accessibilitySummary.contains("Running on apollo"))

        XCTAssertTrue(presentation.rows[1].marks.isEmpty)
        XCTAssertNil(presentation.rows[1].linkSplit)
    }

    func testPomodoroBlockKeepsKeepMovingAndRelationSuccessorBadgesWithMarks() {
        let lineText = "    - [[bob#^next]]"
        let start = lineText.utf8.distance(
            from: lineText.startIndex,
            to: lineText.range(of: "[[")!.lowerBound
        )
        let end = lineText.utf8.count
        let block = CapturePomodoroBlock(
            relativeTarget: "2026-08-28.md",
            line: 12,
            name: "BUILD",
            status: .queued,
            lines: [
                CapturePomodoroBlockLine(
                    text: lineText,
                    depth: 1,
                    change: .added,
                    reason: "relation",
                    marks: [sampleAgentMark()],
                    linkRange: start..<end
                ),
                CapturePomodoroBlockLine(
                    text: "    - [[bob#^keep]]",
                    depth: 1,
                    change: .added,
                    reason: "keep_moving",
                    marks: [sampleInProgressMark(), sampleAgentMark()],
                    linkRange: 6..<19
                ),
            ]
        )
        let keepRow = TaskCompleteUnblocked(
            notePath: "bob.md",
            blockID: "keep",
            line: 4,
            text: "Keep moving",
            previousStatusSymbol: " ",
            previousStatusName: "Ready",
            statusSymbol: "*",
            statusName: "Next",
            marks: [sampleAgentMark()]
        )
        let presentation = CapturePomodoroBlockPresentation(
            block: block,
            dryRun: true,
            keepMovingRows: [keepRow]
        )
        XCTAssertTrue(presentation.rows[0].isRelationSuccessor)
        XCTAssertNotNil(presentation.rows[0].linkSplit)
        XCTAssertEqual(presentation.rows[0].afterMarks.count, 1)
        XCTAssertTrue(presentation.rows[1].isKeepMoving)
        XCTAssertNotNil(presentation.rows[1].linkSplit)
        XCTAssertEqual(presentation.rows[1].beforeMarks.count, 1)
        XCTAssertEqual(presentation.rows[1].afterMarks.count, 1)
        XCTAssertTrue(presentation.accessibilitySummary.contains("keep-moving offer"))
        XCTAssertTrue(presentation.accessibilitySummary.contains("Running on apollo"))
    }

    func testRelationHeldAndSectionBlockSpeakMarks() {
        let held = CaptureRelationHeld(
            notePath: "bob.md",
            blockID: "held-1",
            line: 9,
            text: "Held successor",
            statusSymbol: "/",
            statusName: "In Progress",
            reason: "already_in_progress",
            marks: [sampleAgentMark()]
        )
        let notices = CaptureRelationHeldPresentation.heldNoticeRows(for: [held])
        XCTAssertEqual(notices.count, 1)
        XCTAssertEqual(notices[0].marks.count, 1)
        XCTAssertTrue(notices[0].accessibilityLabel.contains("Running on apollo"))

        let section = CaptureSectionBlock(
            relativeTarget: "bob.md",
            route: "bob",
            line: 5,
            heading: "Tasks",
            lines: [
                CaptureBlockLine(
                    text: "- [/] #task In section ^sec",
                    depth: 0,
                    change: .added,
                    marks: [sampleAgentMark()]
                )
            ]
        )
        let sectionPresentation = CaptureSectionBlockPresentation(block: section, dryRun: true)
        XCTAssertEqual(sectionPresentation.rows[0].marks.count, 1)
        XCTAssertTrue(sectionPresentation.accessibilitySummary.contains("Running on apollo"))
    }

    func testBlockLineDecodingToleratesMalformedLinkRangeAndMalformedMarkBetweenGoodMarks() throws {
        let json = """
            {
              "text": "    - [[bob#^fix]]",
              "depth": 1,
              "change": "added",
              "link_range": [10, 5],
              "marks": [
                { "kind": "in_progress", "place": "before", "order": 30, "glyph": "in_progress", "label": "In progress" },
                { "kind": "", "place": "after", "order": 35, "label": "" },
                { "kind": "future_kind", "place": "after", "order": 60, "symbol": "sparkles", "text": "new", "label": "Future mark" }
              ]
            }
            """
        let line = try JSONDecoder().decode(CapturePomodoroBlockLine.self, from: Data(json.utf8))
        XCTAssertNil(line.linkRange)
        XCTAssertEqual(line.marks.count, 2)
        XCTAssertEqual(line.marks[0].kind, .inProgress)
        XCTAssertEqual(line.marks[1].kind, .other("future_kind"))
        XCTAssertTrue(line.marks[1].isDrawable)
    }

    // MARK: - Task blocks, preview_rows, and task_line fallback

    func testTaskBlockAndPreviewRowsSpeakMarksWithoutDuplicatingTodoPill() {
        let todoMark = CaptureTaskMark(
            kind: .todo,
            place: .after,
            order: 50,
            text: "⚠ TODO 2",
            style: .todoArmed,
            label: "2 TODOs"
        )
        let agentMark = sampleAgentMark()
        let legacyTodo = CaptureTodoPill(count: 2, armed: true)

        let taskBlock = CaptureTaskBlock(
            relativeTarget: "bob.md",
            route: "bob",
            line: 5,
            text: "Ship marks",
            statusSymbol: "/",
            statusName: "In Progress",
            lines: [
                CaptureBlockLine(
                    text: "- [/] #task Ship marks ^ship",
                    depth: 0,
                    change: .unchanged,
                    todo: legacyTodo,
                    marks: [agentMark, todoMark]
                )
            ]
        )
        let taskPresentation = CaptureTaskBlockPresentation(block: taskBlock, dryRun: true)
        XCTAssertEqual(taskPresentation.rows[0].marks, [agentMark, todoMark])
        XCTAssertTrue(taskPresentation.accessibilitySummary.contains("Running on apollo"))
        XCTAssertEqual(
            taskPresentation.accessibilitySummary.components(separatedBy: "2 TODOs").count - 1,
            1,
            "TODO pill should be spoken once, never duplicated by legacy todo"
        )

        let previewRow = CapturePreviewRow(
            text: "- [ ] #task New armed task #agent",
            depth: 0,
            role: "authored",
            todo: legacyTodo,
            marks: [agentMark, todoMark]
        )
        let rowPresentation = CapturePreviewRowPresentation(row: previewRow, runStart: false)
        XCTAssertEqual(rowPresentation.marks, [agentMark, todoMark])
        XCTAssertTrue(rowPresentation.spokenText.contains("Running on apollo"))
        XCTAssertEqual(
            rowPresentation.spokenText.components(separatedBy: "2 TODOs").count - 1,
            1
        )

        // Item-level `task_line` fallback when `preview_rows` is empty.
        let fallbackCapture = CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: true,
            routeLabel: "bob.md",
            relativeTarget: "bob.md",
            target: "/tmp/bob.md",
            text: "Launch project",
            taskLine: "- [ ] #task Launch project #agent ^prj",
            kind: "project_note",
            created: "2026-08-28",
            placement: "project",
            todo: legacyTodo,
            marks: [agentMark, todoMark]
        )
        let spoken = fallbackCapture.previewSpokenLines
        XCTAssertEqual(spoken.count, 1)
        XCTAssertTrue(spoken[0].contains("Running on apollo"))
        XCTAssertEqual(spoken[0].components(separatedBy: "2 TODOs").count - 1, 1)
    }

    // MARK: - Timed transitions (`then.at`) across preview response

    func testNextMarkTransitionFindsEarliestFutureTransitionAcrossPreviewSurfaces() throws {
        let earlier = "2026-08-28T09:20:00.001-04:00"
        let later = "2026-08-28T09:30:00.001-04:00"
        let now = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-08-28T09:10:00-04:00"))
        let earlierDate = try XCTUnwrap(CaptureRFC3339Date.date(from: earlier))
        let afterEarlier = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-08-28T09:25:00-04:00"))

        let earlierMark = sampleAgentMark(
            label: "a · Running",
            then: CaptureTaskMarkThen(at: earlier, badge: .dashed, label: "a · Checking")
        )
        let laterMark = sampleAgentMark(
            label: "b · Running",
            then: CaptureTaskMarkThen(at: later, badge: .dashed, label: "b · Checking")
        )

        let success = CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: true,
            routeLabel: "bob.md",
            relativeTarget: "bob.md",
            target: "/tmp/bob.md",
            text: "Toggle",
            taskLine: "- [*] #task Toggle ^t",
            kind: "task_toggle",
            created: "2026-08-28",
            placement: "toggle",
            marks: [laterMark],
            toggleDirection: "next",
            pomodoroBlocks: [
                CapturePomodoroBlock(
                    relativeTarget: "2026-08-28.md",
                    line: 4,
                    name: "BUILD",
                    status: .queued,
                    lines: [
                        CapturePomodoroBlockLine(
                            text: "  - [[bob#^t]]",
                            depth: 1,
                            change: .added,
                            marks: [earlierMark],
                            linkRange: 4..<14
                        )
                    ]
                )
            ]
        )

        XCTAssertEqual(success.nextMarkTransition(after: now), earlierDate)

        let toggleBefore = try XCTUnwrap(CaptureTogglePresentation(capture: success, now: now))
        XCTAssertEqual(toggleBefore.marks.first?.badge, .dot)
        let blockAfter = CapturePomodoroBlockPresentation(
            block: success.pomodoroBlocks[0],
            dryRun: true,
            now: afterEarlier
        )
        XCTAssertEqual(blockAfter.rows[0].afterMarks.first?.badge, .dashed)
        XCTAssertEqual(blockAfter.rows[0].afterMarks.first?.label, "a · Checking")
    }

    // MARK: - Real Bob fixtures end-to-end

    func testRealBobCloseFixtureCarriesCardMarksLedgerMarksAndUnblockedMarks() throws {
        let success = try decodeSuccessFixture("preview-marks-close.json")
        let close = try XCTUnwrap(CapturePomodoroClosePresentation(capture: success))

        // Close card keeps pre-close marks on running, review, and needs_you rows
        // (including the task being completed by `x!3`).
        let markedCloseRows = close.taskRows.filter { !$0.marks.isEmpty }
        XCTAssertGreaterThanOrEqual(markedCloseRows.count, 3)
        XCTAssertTrue(
            close.taskRows.contains { row in
                row.marks.contains { $0.kind == .agent && $0.badge == .ask }
            },
            "Closing task should keep its pre-close needs_you robot on the close card"
        )
        XCTAssertTrue(
            close.taskRows.contains { row in
                row.marks.contains { $0.kind == .agent && $0.badge == .dot && $0.then != nil }
            }
        )
        XCTAssertTrue(close.accessibilitySummary.contains("bob-cli-1ax"))

        // Pomodoro blocks: completed + queued blocks split cleanly with before & after marks.
        XCTAssertFalse(success.pomodoroBlocks.isEmpty)
        let blockPresentations = success.pomodoroBlocks.map {
            CapturePomodoroBlockPresentation(
                block: $0,
                dryRun: success.dryRun,
                keepMovingRows: success.allKeepMovingRows
            )
        }
        let markedLedgerRows = blockPresentations.flatMap(\.rows).filter { $0.linkSplit != nil }
        XCTAssertFalse(markedLedgerRows.isEmpty)
        XCTAssertTrue(
            markedLedgerRows.contains { !$0.beforeMarks.isEmpty },
            "Expected before marks (event_time or in_progress) on ledger links"
        )
        XCTAssertTrue(
            markedLedgerRows.contains { !$0.afterMarks.isEmpty },
            "Expected after marks (agent, todo, or off_clock) on ledger links"
        )
        for row in markedLedgerRows {
            let split = try XCTUnwrap(row.linkSplit)
            XCTAssertEqual(
                (split.prefix + split.link + split.suffix).map(\.text).joined(),
                row.content
            )
        }
    }

    func testRealBobStartCompleteToggleLinkAndProjectFixturesCarryMarks() throws {
        let startSuccess = try decodeSuccessFixture("preview-marks-start.json")
        let start = try XCTUnwrap(CapturePomodoroStartPresentation(capture: startSuccess))
        XCTAssertTrue(start.taskRows.contains { !$0.isDropped && !$0.marks.isEmpty })
        XCTAssertTrue(start.taskRows.contains { $0.isDropped && !$0.marks.isEmpty })
        XCTAssertTrue(start.accessibilitySummary.contains("bob-cli-1ax"))
        XCTAssertTrue(start.accessibilitySummary.contains("bob-cli-review"))

        let completeSuccess = try decodeSuccessFixture("preview-marks-complete.json")
        let complete = try XCTUnwrap(CaptureTaskCompletePresentation(capture: completeSuccess))
        XCTAssertFalse(complete.marks.isEmpty)
        XCTAssertTrue(complete.subtaskRows.contains { !$0.marks.isEmpty })
        XCTAssertTrue(complete.leftOpenRows.contains { !$0.marks.isEmpty })
        XCTAssertTrue(complete.unblockedRows.contains { !$0.marks.isEmpty })
        XCTAssertTrue(complete.stillBlockedRows.contains { !$0.marks.isEmpty })
        XCTAssertTrue(complete.previewAccessibilitySummary.contains("bob-cli-review"))
        XCTAssertTrue(complete.previewAccessibilitySummary.contains("bob-cli-1ax"))
        XCTAssertTrue(complete.previewAccessibilitySummary.contains("bob-cli-thin"))
        XCTAssertTrue(complete.previewAccessibilitySummary.contains("bob-cli-failed"))

        let batchSuccess = try decodeSuccessFixture("preview-marks-toggle-link.json")
        let items = batchSuccess.normalizedCaptures
        let toggle = try XCTUnwrap(
            items.compactMap { CaptureTogglePresentation(capture: $0) }.first
        )
        XCTAssertFalse(toggle.marks.isEmpty)
        XCTAssertTrue(toggle.previewAccessibilitySummary.contains("bob-cli-1ax"))

        let link = try XCTUnwrap(
            items.compactMap { CapturePomodoroLinkPresentation(capture: $0) }.first
        )
        XCTAssertFalse(link.marks.isEmpty)
        XCTAssertTrue(link.previewAccessibilitySummary.contains("bob-cli-review"))

        let newTaskItem = try XCTUnwrap(items.first { !$0.previewRows.isEmpty })
        let presentedRows = CapturePreviewRowPresentation.present(rows: newTaskItem.previewRows)
        XCTAssertTrue(presentedRows.contains { !$0.marks.isEmpty })

        let taskBlockPresentations = batchSuccess.taskBlocks.map {
            CaptureTaskBlockPresentation(block: $0, dryRun: batchSuccess.dryRun)
        }
        XCTAssertTrue(taskBlockPresentations.flatMap(\.rows).contains { !$0.marks.isEmpty })

        let projectSuccess = try decodeSuccessFixture("preview-marks-project-note.json")
        let projectLinks = try XCTUnwrap(CaptureProjectNotePresentation(capture: projectSuccess))
        XCTAssertTrue(projectLinks.linkedTasks.contains { !$0.marks.isEmpty })
        let projectMoves = try XCTUnwrap(
            CaptureProjectNoteMovePresentation(capture: projectSuccess)
        )
        XCTAssertTrue(projectMoves.movedTasks.contains { !$0.marks.isEmpty })
        XCTAssertFalse(
            projectSuccess.marks.isEmpty,
            "Project note task_line fallback should carry marks when preview_rows is empty"
        )

        let notePullSuccess = try decodeSuccessFixture("preview-marks-note-pull.json")
        let notePull = try XCTUnwrap(notePullSuccess.notePull)
        let notePullPresentation = try XCTUnwrap(
            CaptureNotePullPresentation(notePull: notePull, group: nil)
        )
        XCTAssertTrue(notePullPresentation.rows.contains { !$0.marks.isEmpty })
        XCTAssertTrue(notePullPresentation.previewAccessibilitySummary.contains("bob-cli-review"))
        XCTAssertTrue(
            notePull.successors.contains { $0.blockID.isEmpty && !$0.marks.isEmpty },
            "ID-less note-pull offer row should carry marks"
        )
    }
}
