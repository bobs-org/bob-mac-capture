import XCTest

@testable import CaptureCore

/// Independent decoding of `bob walks` `link_marks` and merging into same-day
/// agenda rows by `(day, ledger_line, path, block_id)`, sorted by Bob's
/// `order` (`docs/walks.md#link-marks`).
final class WalkPlanningMarksTests: XCTestCase {
    private let today = "2026-11-17"

    private func unblockedMark(
        order: Int = 60,
        label: String = "Unblocked today by ✓ Fix apollo machine!",
        then: CaptureTaskMarkThen? = nil
    ) -> CaptureTaskMark {
        CaptureTaskMark(
            kind: .unblocked,
            place: .after,
            order: order,
            text: "🔓",
            label: label,
            then: then
        )
    }

    private func freesMark(
        count: Int = 1,
        order: Int = 70,
        label: String = "Closing this frees 1 task\n• Review the runs · sase"
    ) -> CaptureTaskMark {
        CaptureTaskMark(
            kind: .frees,
            place: .after,
            order: order,
            text: "🔑 \(count)",
            label: label
        )
    }

    private func agentMark() -> CaptureTaskMark {
        CaptureTaskMark(
            kind: .agent,
            place: .after,
            order: 40,
            glyph: .robot,
            badge: .dot,
            text: "@apollo",
            hue: .orange,
            label: "worker · Running on apollo · since 08:31"
        )
    }

    private func todoMark() -> CaptureTaskMark {
        CaptureTaskMark(
            kind: .todo,
            place: .after,
            order: 50,
            text: "TODO 2",
            style: .todo,
            label: "2 TODOs"
        )
    }

    private func offClockMark() -> CaptureTaskMark {
        CaptureTaskMark(
            kind: .offClock,
            place: .after,
            order: 90,
            text: "off",
            style: .dashed,
            label: "Off-clock · tagged #off"
        )
    }

    private func makeAgenda(
        date: String = "2026-11-17",
        pomodoros: [CaptureAgendaPomodoro],
        snoozed: CaptureAgendaSnoozed? = nil
    ) -> CaptureAgendaSnapshot {
        CaptureAgendaSnapshot(
            ok: true,
            date: date,
            pomodoros: pomodoros,
            snoozed: snoozed
        )
    }

    private func makeItem(
        index: Int? = 1,
        ledgerLine: Int,
        marker: CaptureAgendaMarker = .plain,
        resolution: CaptureAgendaResolution = .resolved,
        path: String? = "sase.md",
        blockID: String = "epic",
        text: String = "Ship planning marks",
        statusSymbol: String? = "/",
        statusName: String? = "In Progress",
        statusType: String? = "IN_PROGRESS",
        lines: [CaptureAgendaLine] = [],
        todo: CaptureTodoPill? = nil,
        marks: [CaptureTaskMark] = []
    ) -> CaptureAgendaItem {
        CaptureAgendaItem(
            index: index,
            ledgerLine: ledgerLine,
            marker: marker,
            blockLink: "[[sase#^\(blockID)]]",
            resolution: resolution,
            relativeTarget: path,
            blockID: blockID,
            text: text,
            statusSymbol: statusSymbol,
            statusName: statusName,
            statusType: statusType,
            lines: lines,
            todo: todo,
            marks: marks
        )
    }

    // MARK: - Decoding

    func testKindRoundTripForUnblockedAndFrees() throws {
        let kinds: [CaptureTaskMarkKind] = [.unblocked, .frees]
        let encoded = try JSONEncoder().encode(kinds)
        XCTAssertEqual(String(data: encoded, encoding: .utf8), #"["unblocked","frees"]"#)
        let decoded = try JSONDecoder().decode([CaptureTaskMarkKind].self, from: encoded)
        XCTAssertEqual(decoded, kinds)
    }

    func testDecodesLinkMarksIndependentlyAlongsideWalksAgentAndGmail() throws {
        let json = Data(
            """
            {
              "ok": true,
              "schema_version": 1,
              "date": "2026-11-17",
              "walks": [
                {
                  "family": "s",
                  "name": "review",
                  "available": true,
                  "attention": true,
                  "tier": "next",
                  "label": "Review: 2 due — NEXT first",
                  "counts": { "walk": 2, "commitments": 2 }
                }
              ],
              "agent_walk": {
                "family": "a",
                "name": "agents",
                "available": true,
                "attention": true,
                "tier": "review",
                "label": "Agents: 1 to review",
                "counts": { "tasks": 1, "needs_you": 0, "failed": 0, "review": 1 }
              },
              "gmail_tasks": {
                "available": true,
                "news": { "count": 1, "label": "1 new email task", "lines": ["New · Bo"] },
                "due": null
              },
              "link_marks": [
                {
                  "ledger_line": 12,
                  "path": "sase.md",
                  "block_id": "epic-chain",
                  "marks": [
                    {
                      "kind": "unblocked",
                      "place": "after",
                      "order": 60,
                      "text": "🔓",
                      "label": "Unblocked today by ✓ Fix apollo machine!"
                    },
                    {
                      "kind": "frees",
                      "place": "after",
                      "order": 70,
                      "text": "🔑 1",
                      "label": "Closing this frees 1 task\\n• Review the runs · sase"
                    }
                  ]
                }
              ]
            }
            """.utf8
        )
        let snapshot = try JSONDecoder().decode(WalkAttentionSnapshot.self, from: json)
        XCTAssertEqual(snapshot.date, today)
        XCTAssertEqual(snapshot.walks.count, 1)
        XCTAssertEqual(snapshot.agentWalk?.count, 1)
        XCTAssertEqual(snapshot.gmailTasks?.news?.count, 1)
        XCTAssertEqual(snapshot.linkMarks.count, 1)
        let entry = try XCTUnwrap(snapshot.linkMarks.first)
        XCTAssertEqual(entry.ledgerLine, 12)
        XCTAssertEqual(entry.path, "sase.md")
        XCTAssertEqual(entry.blockID, "epic-chain")
        XCTAssertEqual(entry.marks.map(\.kind), [.unblocked, .frees])
        XCTAssertEqual(entry.marks.map(\.order), [60, 70])
        XCTAssertEqual(entry.marks.map(\.text), ["🔓", "🔑 1"])
        XCTAssertEqual(
            entry.marks[1].label,
            "Closing this frees 1 task\n• Review the runs · sase"
        )
    }

    func testMissingOrMalformedLinkMarksLeavesRestOfWalksSnapshotIntact() throws {
        // Older Bob omitting `link_marks`.
        let omitted = try JSONDecoder().decode(
            WalkAttentionSnapshot.self,
            from: Data(
                """
                {
                  "schema_version": 1,
                  "date": "2026-11-17",
                  "walks": [
                    {
                      "family": "b",
                      "available": true,
                      "attention": true,
                      "tier": "waiting",
                      "label": "Bank: 1 waiting",
                      "counts": { "waiting": 1 }
                    }
                  ]
                }
                """.utf8
            )
        )
        XCTAssertTrue(omitted.linkMarks.isEmpty)
        XCTAssertEqual(omitted.walks.first?.count, 1)

        // Malformed top-level `link_marks` never breaks sibling fields.
        for badValue in ["null", "false", "123", "{}", "\"nope\""] {
            let json = Data(
                """
                {
                  "schema_version": 1,
                  "date": "2026-11-17",
                  "walks": [
                    {
                      "family": "b",
                      "available": true,
                      "attention": true,
                      "tier": "waiting",
                      "label": "Bank: 2 waiting",
                      "counts": { "waiting": 2 }
                    }
                  ],
                  "agent_walk": {
                    "family": "a",
                    "available": true,
                    "attention": true,
                    "tier": "failed",
                    "label": "Agents: 1 failed",
                    "counts": { "tasks": 1 }
                  },
                  "gmail_tasks": {
                    "available": true,
                    "news": { "count": 1, "label": "1 new", "lines": [] },
                    "due": null
                  },
                  "link_marks": \(badValue)
                }
                """.utf8
            )
            let snapshot = try JSONDecoder().decode(WalkAttentionSnapshot.self, from: json)
            XCTAssertTrue(snapshot.linkMarks.isEmpty, badValue)
            XCTAssertEqual(snapshot.walks.first?.count, 2, badValue)
            XCTAssertEqual(snapshot.agentWalk?.count, 1, badValue)
            XCTAssertEqual(snapshot.gmailTasks?.news?.count, 1, badValue)
        }
    }

    func testMalformedEntryAndMalformedMarkBetweenGoodOnesAreSkipped() throws {
        let json = Data(
            """
            {
              "schema_version": 1,
              "date": "2026-11-17",
              "walks": [],
              "link_marks": [
                {
                  "ledger_line": 5,
                  "path": "a.md",
                  "block_id": "one",
                  "marks": [
                    {
                      "kind": "unblocked",
                      "place": "after",
                      "order": 60,
                      "text": "🔓",
                      "label": "Unblocked today by ✓ Prep"
                    },
                    { "kind": "broken", "place": "sideways", "order": "bad" },
                    null,
                    {
                      "kind": "frees",
                      "place": "after",
                      "order": 70,
                      "text": "🔑 2",
                      "label": "Closing this frees 2 tasks"
                    }
                  ]
                },
                null,
                42,
                {
                  "ledger_line": 0, "path": "a.md", "block_id": "zero",
                  "marks": [
                    { "kind": "unblocked", "place": "after", "order": 60, "text": "🔓",
                      "label": "Bad line" }
                  ]
                },
                {
                  "ledger_line": 6, "path": "   ", "block_id": "blank",
                  "marks": [
                    { "kind": "unblocked", "place": "after", "order": 60, "text": "🔓",
                      "label": "Blank path" }
                  ]
                },
                {
                  "ledger_line": 7, "path": "a.md", "block_id": "",
                  "marks": [
                    { "kind": "unblocked", "place": "after", "order": 60, "text": "🔓",
                      "label": "Blank id" }
                  ]
                },
                { "ledger_line": 8, "path": "a.md", "block_id": "empty", "marks": [] },
                { "ledger_line": 9, "path": "a.md", "block_id": "badmarks", "marks": "bad" },
                {
                  "ledger_line": 10,
                  "path": "work/b.md",
                  "block_id": "two",
                  "marks": [
                    {
                      "kind": "frees",
                      "place": "after",
                      "order": 70,
                      "text": "🔑 1",
                      "label": "Closing this frees 1 task"
                    }
                  ]
                }
              ]
            }
            """.utf8
        )
        let snapshot = try JSONDecoder().decode(WalkAttentionSnapshot.self, from: json)
        XCTAssertEqual(snapshot.linkMarks.count, 2)
        XCTAssertEqual(snapshot.linkMarks[0].ledgerLine, 5)
        XCTAssertEqual(snapshot.linkMarks[0].marks.map(\.kind), [.unblocked, .frees])
        XCTAssertEqual(snapshot.linkMarks[1].ledgerLine, 10)
        XCTAssertEqual(snapshot.linkMarks[1].path, "work/b.md")
        XCTAssertEqual(snapshot.linkMarks[1].blockID, "two")
        XCTAssertEqual(snapshot.linkMarks[1].marks.map(\.kind), [.frees])
    }

    // MARK: - Merging & sorting

    func testMergesSameDayLinkMarksSortedByBobOrderPreservingAgendaMarks() {
        let item = makeItem(
            ledgerLine: 5,
            path: "sase.md",
            blockID: "epic",
            lines: [CaptureAgendaLine(text: "Details", depth: 1, kind: .bullet)],
            marks: [agentMark(), todoMark(), offClockMark()]
        )
        let agenda = makeAgenda(
            pomodoros: [
                CaptureAgendaPomodoro(line: 4, name: "BUILD", role: .current, items: [item])
            ]
        )
        // Supply frees (70) before unblocked (60) to verify sorting by Bob's `order`.
        let walks = WalkAttentionSnapshot(
            date: today,
            linkMarks: [
                WalkAttentionLinkMarks(
                    ledgerLine: 5,
                    path: "sase.md",
                    blockID: "epic",
                    marks: [freesMark(count: 3), unblockedMark()]
                )
            ]
        )
        let presentation = CaptureAgendaPresentation(
            snapshot: agenda,
            today: today,
            now: nil,
            walks: walks
        )
        let task = presentation.groups[0].tasks[0]
        let expectedKinds: [CaptureTaskMarkKind] = [.agent, .todo, .unblocked, .frees, .offClock]
        XCTAssertEqual(task.fullRows[0].marks.map(\.kind), expectedKinds)
        XCTAssertEqual(task.noLogsRows[0].marks.map(\.kind), expectedKinds)
        XCTAssertEqual(task.oneLineRow.marks.map(\.kind), expectedKinds)
        XCTAssertEqual(task.fullRows[0].marks.map(\.order), [40, 50, 60, 70, 90])
        XCTAssertEqual(
            task.fullRows[0].accessibilityLabel,
            "Task 1, In Progress, Ship planning marks, "
                + "worker · Running on apollo · since 08:31, "
                + "2 TODOs, "
                + "Unblocked today by ✓ Fix apollo machine!, "
                + "Closing this frees 1 task\n• Review the runs · sase, "
                + "Off-clock · tagged #off"
        )
    }

    func testMergesWithLegacyTodoFallbackAtOrderFifty() {
        let item = makeItem(
            ledgerLine: 5,
            path: "sase.md",
            blockID: "epic",
            todo: CaptureTodoPill(count: 2),
            marks: [agentMark(), offClockMark()]
        )
        let agenda = makeAgenda(
            pomodoros: [
                CaptureAgendaPomodoro(line: 4, name: "BUILD", role: .current, items: [item])
            ]
        )
        let walks = WalkAttentionSnapshot(
            date: today,
            linkMarks: [
                WalkAttentionLinkMarks(
                    ledgerLine: 5,
                    path: "sase.md",
                    blockID: "epic",
                    marks: [unblockedMark()]
                )
            ]
        )
        let presentation = CaptureAgendaPresentation(
            snapshot: agenda,
            today: today,
            now: nil,
            walks: walks
        )
        let row = presentation.groups[0].tasks[0].fullRows[0]
        XCTAssertEqual(row.marks.map(\.kind), [.agent, .unblocked, .offClock])
        XCTAssertEqual(row.todo, CaptureTodoPill(count: 2))
        // Legacy TODO pill stays spoken at order 50 between agent (40) and unblocked (60).
        XCTAssertEqual(
            row.accessibilityLabel,
            "Task 1, In Progress, Ship planning marks, "
                + "worker · Running on apollo · since 08:31, "
                + "2 TODOs, "
                + "Unblocked today by ✓ Fix apollo machine!, "
                + "Off-clock · tagged #off"
        )
    }

    func testPlainLinkAndEmbedToSameTaskInBothOrders() {
        // Order A: plain link first (line 5), embed second (line 6, duplicate).
        let plainFirst = makeAgenda(
            pomodoros: [
                CaptureAgendaPomodoro(
                    line: 4,
                    name: "BUILD",
                    role: .current,
                    items: [
                        makeItem(
                            index: 1,
                            ledgerLine: 5,
                            marker: .plain,
                            path: "sase.md",
                            blockID: "same",
                            marks: [agentMark()]
                        ),
                        makeItem(
                            index: 2,
                            ledgerLine: 6,
                            marker: .embedded,
                            path: "sase.md",
                            blockID: "same",
                            marks: [agentMark()]
                        ),
                    ]
                )
            ]
        )
        // Even if a stale walks snapshot also named line 6, embeds never receive planning marks.
        let walksBothLines = WalkAttentionSnapshot(
            date: today,
            linkMarks: [
                WalkAttentionLinkMarks(
                    ledgerLine: 5,
                    path: "sase.md",
                    blockID: "same",
                    marks: [unblockedMark(), freesMark()]
                ),
                WalkAttentionLinkMarks(
                    ledgerLine: 6,
                    path: "sase.md",
                    blockID: "same",
                    marks: [unblockedMark(), freesMark()]
                ),
            ]
        )
        let presentationA = CaptureAgendaPresentation(
            snapshot: plainFirst,
            today: today,
            now: nil,
            walks: walksBothLines
        )
        XCTAssertEqual(
            presentationA.groups[0].tasks[0].fullRows[0].marks.map(\.kind),
            [.agent, .unblocked, .frees]
        )
        XCTAssertEqual(presentationA.groups[0].tasks[1].oneLineRow.kind, .duplicate)
        XCTAssertEqual(
            presentationA.groups[0].tasks[1].oneLineRow.marks.map(\.kind),
            [.agent]
        )

        // Order B: embed first (line 5, full task), plain link second (line 6, duplicate).
        let embedFirst = makeAgenda(
            pomodoros: [
                CaptureAgendaPomodoro(
                    line: 4,
                    name: "BUILD",
                    role: .current,
                    items: [
                        makeItem(
                            index: 1,
                            ledgerLine: 5,
                            marker: .embedded,
                            path: "sase.md",
                            blockID: "same",
                            marks: [agentMark(), offClockMark()]
                        ),
                        makeItem(
                            index: 2,
                            ledgerLine: 6,
                            marker: .plain,
                            path: "sase.md",
                            blockID: "same",
                            marks: [agentMark(), offClockMark()]
                        ),
                    ]
                )
            ]
        )
        let walksPlainOnly = WalkAttentionSnapshot(
            date: today,
            linkMarks: [
                WalkAttentionLinkMarks(
                    ledgerLine: 6,
                    path: "sase.md",
                    blockID: "same",
                    marks: [freesMark(count: 2)]
                )
            ]
        )
        let presentationB = CaptureAgendaPresentation(
            snapshot: embedFirst,
            today: today,
            now: nil,
            walks: walksPlainOnly
        )
        XCTAssertEqual(
            presentationB.groups[0].tasks[0].fullRows[0].marks.map(\.kind),
            [.agent, .offClock]
        )
        XCTAssertEqual(presentationB.groups[0].tasks[1].oneLineRow.kind, .duplicate)
        XCTAssertEqual(
            presentationB.groups[0].tasks[1].oneLineRow.marks.map(\.kind),
            [.agent, .frees, .offClock]
        )
    }

    func testRepeatedPlainLinksMatchEachLineIndependently() {
        let agenda = makeAgenda(
            pomodoros: [
                CaptureAgendaPomodoro(
                    line: 4,
                    name: "READ",
                    role: .current,
                    items: [
                        makeItem(
                            index: 1,
                            ledgerLine: 5,
                            path: "a.md",
                            blockID: "one",
                            marks: [agentMark()]
                        )
                    ]
                ),
                CaptureAgendaPomodoro(
                    line: 8,
                    name: "BUILD",
                    role: .next,
                    items: [
                        makeItem(
                            index: nil,
                            ledgerLine: 9,
                            path: "a.md",
                            blockID: "one",
                            marks: [agentMark()]
                        )
                    ]
                ),
            ]
        )
        let bothWalks = WalkAttentionSnapshot(
            date: today,
            linkMarks: [
                WalkAttentionLinkMarks(
                    ledgerLine: 5,
                    path: "a.md",
                    blockID: "one",
                    marks: [freesMark(count: 1)]
                ),
                WalkAttentionLinkMarks(
                    ledgerLine: 9,
                    path: "a.md",
                    blockID: "one",
                    marks: [freesMark(count: 1)]
                ),
            ]
        )
        let both = CaptureAgendaPresentation(
            snapshot: agenda,
            today: today,
            now: nil,
            walks: bothWalks
        )
        XCTAssertEqual(both.groups[0].tasks[0].fullRows[0].marks.map(\.kind), [.agent, .frees])
        XCTAssertEqual(both.groups[1].tasks[0].oneLineRow.kind, .duplicate)
        XCTAssertEqual(both.groups[1].tasks[0].oneLineRow.marks.map(\.kind), [.agent, .frees])

        // If walks only knows line 5 (line 9 was just added), line 9 does not borrow line 5.
        let firstOnlyWalks = WalkAttentionSnapshot(
            date: today,
            linkMarks: [
                WalkAttentionLinkMarks(
                    ledgerLine: 5,
                    path: "a.md",
                    blockID: "one",
                    marks: [freesMark(count: 1)]
                )
            ]
        )
        let firstOnly = CaptureAgendaPresentation(
            snapshot: agenda,
            today: today,
            now: nil,
            walks: firstOnlyWalks
        )
        XCTAssertEqual(
            firstOnly.groups[0].tasks[0].fullRows[0].marks.map(\.kind),
            [.agent, .frees]
        )
        XCTAssertEqual(firstOnly.groups[1].tasks[0].oneLineRow.marks.map(\.kind), [.agent])
    }

    func testDeferredLinkReceivesPlanningMarks() {
        let agenda = makeAgenda(
            pomodoros: [
                CaptureAgendaPomodoro(
                    line: 4,
                    name: "BUILD",
                    role: .current,
                    items: [
                        makeItem(
                            ledgerLine: 7,
                            marker: .deferred,
                            path: "work/b.md",
                            blockID: "two",
                            marks: [offClockMark()]
                        )
                    ]
                )
            ]
        )
        let walks = WalkAttentionSnapshot(
            date: today,
            linkMarks: [
                WalkAttentionLinkMarks(
                    ledgerLine: 7,
                    path: "work/b.md",
                    blockID: "two",
                    marks: [unblockedMark()]
                )
            ]
        )
        let presentation = CaptureAgendaPresentation(
            snapshot: agenda,
            today: today,
            now: nil,
            walks: walks
        )
        XCTAssertEqual(
            presentation.groups[0].tasks[0].fullRows[0].marks.map(\.kind),
            [.unblocked, .offClock]
        )
    }

    func testMovedRowAndMismatchedPathOrBlockIDNeverBorrowMarks() {
        let agenda = makeAgenda(
            pomodoros: [
                CaptureAgendaPomodoro(
                    line: 4,
                    name: "BUILD",
                    role: .current,
                    items: [
                        // Another task now sits at line 5 (different path).
                        makeItem(
                            index: 1,
                            ledgerLine: 5,
                            path: "other.md",
                            blockID: "epic",
                            marks: [agentMark()]
                        ),
                        // Original task moved down to line 6.
                        makeItem(
                            index: 2,
                            ledgerLine: 6,
                            path: "sase.md",
                            blockID: "epic",
                            marks: [todoMark()]
                        ),
                        // Same path as stale entry at line 7, different block ID.
                        makeItem(
                            index: 3,
                            ledgerLine: 7,
                            path: "sase.md",
                            blockID: "different",
                            marks: [offClockMark()]
                        ),
                    ]
                )
            ]
        )
        let staleWalks = WalkAttentionSnapshot(
            date: today,
            linkMarks: [
                WalkAttentionLinkMarks(
                    ledgerLine: 5,
                    path: "sase.md",
                    blockID: "epic",
                    marks: [unblockedMark(), freesMark()]
                ),
                WalkAttentionLinkMarks(
                    ledgerLine: 7,
                    path: "sase.md",
                    blockID: "epic",
                    marks: [freesMark()]
                ),
            ]
        )
        let presentation = CaptureAgendaPresentation(
            snapshot: agenda,
            today: today,
            now: nil,
            walks: staleWalks
        )
        // None of the three rows match; each preserves only its own agenda marks.
        XCTAssertEqual(presentation.groups[0].tasks[0].fullRows[0].marks.map(\.kind), [.agent])
        XCTAssertEqual(presentation.groups[0].tasks[1].fullRows[0].marks.map(\.kind), [.todo])
        XCTAssertEqual(presentation.groups[0].tasks[2].fullRows[0].marks.map(\.kind), [.offClock])
    }

    func testWrongDayDataDropsAllPlanningMarksAndPreservesAgendaMarks() {
        let item = makeItem(
            ledgerLine: 5,
            path: "sase.md",
            blockID: "epic",
            marks: [agentMark(), offClockMark()]
        )
        let agenda = makeAgenda(
            pomodoros: [
                CaptureAgendaPomodoro(line: 4, name: "BUILD", role: .current, items: [item])
            ]
        )
        for badDate in ["2026-11-16", "2026-11-18", nil] as [String?] {
            let walks = WalkAttentionSnapshot(
                date: badDate,
                linkMarks: [
                    WalkAttentionLinkMarks(
                        ledgerLine: 5,
                        path: "sase.md",
                        blockID: "epic",
                        marks: [unblockedMark(), freesMark()]
                    )
                ]
            )
            let presentation = CaptureAgendaPresentation(
                snapshot: agenda,
                today: today,
                now: nil,
                walks: walks
            )
            XCTAssertEqual(
                presentation.groups[0].tasks[0].fullRows[0].marks.map(\.kind),
                [.agent, .offClock],
                "date=\(String(describing: badDate))"
            )
        }
    }

    func testClosedUnresolvedSubtaskAndSnoozedRowsNeverReceivePlanningMarks() {
        let doneItem = makeItem(
            index: 1,
            ledgerLine: 5,
            path: "sase.md",
            blockID: "done",
            statusSymbol: "x",
            statusName: "Done",
            statusType: "DONE"
        )
        let unresolvedItem = makeItem(
            index: 2,
            ledgerLine: 6,
            resolution: .missingBlock,
            path: "sase.md",
            blockID: "missing"
        )
        let parentWithSubtask = makeItem(
            index: 3,
            ledgerLine: 7,
            path: "sase.md",
            blockID: "parent",
            lines: [
                CaptureAgendaLine(
                    text: "Subtask",
                    depth: 1,
                    kind: .task,
                    statusSymbol: " ",
                    marks: [agentMark()]
                )
            ]
        )
        let agenda = makeAgenda(
            pomodoros: [
                CaptureAgendaPomodoro(
                    line: 4,
                    name: "BUILD",
                    role: .current,
                    items: [doneItem, unresolvedItem, parentWithSubtask]
                )
            ],
            snoozed: CaptureAgendaSnoozed(
                rows: [
                    CaptureAgendaSnoozedRow(
                        title: "Snoozed",
                        route: "sase.md",
                        blockID: "parent",
                        target: "1600",
                        marks: [agentMark()]
                    )
                ]
            )
        )
        let walks = WalkAttentionSnapshot(
            date: today,
            linkMarks: [
                WalkAttentionLinkMarks(
                    ledgerLine: 5,
                    path: "sase.md",
                    blockID: "done",
                    marks: [freesMark()]
                ),
                WalkAttentionLinkMarks(
                    ledgerLine: 6,
                    path: "sase.md",
                    blockID: "missing",
                    marks: [unblockedMark()]
                ),
                WalkAttentionLinkMarks(
                    ledgerLine: 7,
                    path: "sase.md",
                    blockID: "parent",
                    marks: [freesMark()]
                ),
            ]
        )
        let presentation = CaptureAgendaPresentation(
            snapshot: agenda,
            today: today,
            now: nil,
            walks: walks
        )
        // Done (.struck) and unresolved (.warning) stay unmarked.
        XCTAssertTrue(presentation.groups[0].tasks[0].fullRows[0].marks.isEmpty)
        XCTAssertTrue(presentation.groups[0].tasks[1].fullRows[0].marks.isEmpty)
        // Parent task receives its planning mark, but its subtask child does not.
        XCTAssertEqual(presentation.groups[0].tasks[2].fullRows[0].marks.map(\.kind), [.frees])
        XCTAssertEqual(presentation.groups[0].tasks[2].fullRows[1].marks.map(\.kind), [.agent])
        // Snoozed row keeps only its agenda marks.
        XCTAssertEqual(presentation.snoozed?.rows.first?.marks.map(\.kind), [.agent])
    }

    func testAgendaPaintsWithoutWalksSnapshot() {
        let item = makeItem(
            ledgerLine: 5,
            path: "sase.md",
            blockID: "epic",
            marks: [agentMark(), todoMark(), offClockMark()]
        )
        let agenda = makeAgenda(
            pomodoros: [
                CaptureAgendaPomodoro(line: 4, name: "BUILD", role: .current, items: [item])
            ]
        )
        let presentation = CaptureAgendaPresentation(
            snapshot: agenda,
            today: today,
            now: nil,
            walks: nil
        )
        XCTAssertEqual(presentation.state, .agenda)
        XCTAssertEqual(
            presentation.groups[0].tasks[0].fullRows[0].marks.map(\.kind),
            [.agent, .todo, .offClock]
        )
    }

    func testPlanningMarkInvalidatesRowMeasurementKeyAndUpdatesNextTransition() throws {
        let now = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-11-17T09:00:00-05:00"))
        let laterAt = "2026-11-17T09:25:00.001-05:00"
        let expectedAt = try XCTUnwrap(CaptureRFC3339Date.date(from: laterAt))
        let item = makeItem(
            ledgerLine: 5,
            path: "sase.md",
            blockID: "epic",
            marks: [agentMark()]
        )
        let agenda = makeAgenda(
            pomodoros: [
                CaptureAgendaPomodoro(line: 4, name: "BUILD", role: .current, items: [item])
            ]
        )
        let plain = CaptureAgendaPresentation(
            snapshot: agenda,
            today: today,
            now: now,
            walks: nil
        )
        let walks = WalkAttentionSnapshot(
            date: today,
            linkMarks: [
                WalkAttentionLinkMarks(
                    ledgerLine: 5,
                    path: "sase.md",
                    blockID: "epic",
                    marks: [
                        unblockedMark(
                            then: CaptureTaskMarkThen(
                                at: laterAt,
                                label: "Updated planning mark"
                            )
                        )
                    ]
                )
            ]
        )
        let merged = CaptureAgendaPresentation(
            snapshot: agenda,
            today: today,
            now: now,
            walks: walks
        )
        XCTAssertNotEqual(
            plain.groups[0].tasks[0].fullRows[0].key,
            merged.groups[0].tasks[0].fullRows[0].key
        )
        XCTAssertNil(plain.nextMarkTransition)
        XCTAssertEqual(merged.nextMarkTransition, expectedAt)
    }
}
