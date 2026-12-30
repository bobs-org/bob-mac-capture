import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Rendered-image review for the idle agenda: one PNG per agenda
/// fixture at full and minimum panel widths, in both appearances.
/// `BOB_MAC_CAPTURE_RENDER_DIR` points at a writable directory; when
/// set, writes the PNGs at scale 2. Inspect the PNGs with an image
/// reader and iterate on spacing, contrast, wrapping, fold rows, and
/// card alignment against the epic plan's visual design. Follows
/// `TaskBlockDesignTests`.
@MainActor
final class CaptureAgendaDesignTests: XCTestCase {
    func testRenderAgendaStatesToPNG() throws {
        guard let renderDir = ProcessInfo.processInfo.environment[
            "BOB_MAC_CAPTURE_RENDER_DIR"
        ], !renderDir.isEmpty else {
            throw XCTSkip(
                "Set BOB_MAC_CAPTURE_RENDER_DIR to render the agenda review images."
            )
        }
        let directory = URL(fileURLWithPath: renderDir, isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        // The heavy fixture renders folded at the 533 pt budget; the
        // rest render unfolded.
        let cases: [(base: String, budget: Double)] = [
            ("agenda-current", 2_000),
            ("agenda-headline", 2_000),
            ("agenda-nothing-running", 2_000),
            ("agenda-heavy", 533),
            ("agenda-empty", 2_000),
            ("agenda-multiple-timed", 2_000),
            ("agenda-lightbulb", 2_000),
            ("agenda-homes", 2_000),
        ]
        for (base, budget) in cases {
            let snapshot = try agendaSnapshot(base + ".json")
            let presentation = CaptureAgendaPresentation(
                snapshot: snapshot,
                today: snapshot.date ?? "",
                now: nil,
                walks: base == "agenda-current" || base == "agenda-headline"
                    ? walkFixture(date: snapshot.date) : nil
            )
            try render(presentation: presentation, base: base, budget: budget)
        }
        let lightbulb = try agendaSnapshot("agenda-lightbulb.json")
        let lightbulbPresentation = CaptureAgendaPresentation(
            snapshot: lightbulb,
            today: lightbulb.date ?? "",
            now: nil
        )
        try render(
            presentation: lightbulbPresentation,
            base: "agenda-lightbulb-folded",
            budget: 180
        )
        var lightbulbExpanded: Set<CaptureAgendaUnitID> = []
        if let first = lightbulbPresentation.groups.first?.tasks.first {
            lightbulbExpanded.insert(first.id)
        }
        try render(
            presentation: lightbulbPresentation,
            base: "agenda-lightbulb-expanded",
            budget: 2_000,
            expanded: lightbulbExpanded
        )
        // The stale marker on the title row's right, and the overdue
        // countdown: the current entry ends 08:30, so 08:38 reads
        // "overdue 8m" in orange.
        let current = try agendaSnapshot("agenda-current.json")
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: current,
                today: current.date ?? "",
                now: nil,
                isStale: true,
                walks: walkFixture(date: current.date)
            ),
            base: "agenda-current-stale",
            budget: 2_000
        )
        let overdueNow = Calendar.current.date(
            from: DateComponents(
                year: 2_026,
                month: 8,
                day: 28,
                hour: 8,
                minute: 38
            )
        )
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: current,
                today: current.date ?? "",
                now: overdueNow,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-current-overdue",
            budget: 2_000
        )

        let calendarSnapshot = try agendaSnapshot("agenda-events.json")
        let calendarNow = Calendar.current.date(
            from: DateComponents(
                year: 2_026,
                month: 8,
                day: 28,
                hour: 8,
                minute: 52
            )
        )
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: calendarSnapshot,
                today: calendarSnapshot.date ?? "",
                now: calendarNow,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-events",
            budget: 2_000
        )
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: calendarSnapshot,
                today: calendarSnapshot.date ?? "",
                now: calendarNow,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-events-high-contrast",
            budget: 2_000,
            contrast: .increased
        )

        // Buffered calendar: now sits in Lunch's −30m lead-in, so the
        // lead-in wing reads active and the row capsule tints.
        let bufferedSnapshot = try agendaSnapshot("agenda-events-buffered.json")
        let bufferedNow = Calendar.current.date(
            from: DateComponents(
                year: 2_026,
                month: 8,
                day: 28,
                hour: 9,
                minute: 20
            )
        )
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: bufferedSnapshot,
                today: bufferedSnapshot.date ?? "",
                now: bufferedNow,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-events-buffered",
            budget: 2_000
        )
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: bufferedSnapshot,
                today: bufferedSnapshot.date ?? "",
                now: bufferedNow,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-events-buffered-high-contrast",
            budget: 2_000,
            contrast: .increased
        )

        let withinCap = try budgetedSnapshot(
            "agenda-current.json",
            links: CapturePlanBudgetMeter(count: 8, cap: 10, over: false)
        )
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: withinCap,
                today: withinCap.date ?? "",
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-current-budget-within",
            budget: 2_000
        )

        let overCap = try budgetedSnapshot(
            "agenda-current.json",
            links: CapturePlanBudgetMeter(count: 11, cap: 10, over: true)
        )
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: overCap,
                today: overCap.date ?? "",
                locale: Locale(identifier: "en_US_POSIX"),
                isStale: true
            ),
            base: "agenda-current-budget-over-stale",
            budget: 2_000
        )

        let empty = try budgetedSnapshot(
            "agenda-empty.json",
            links: CapturePlanBudgetMeter(count: 0, cap: 10, over: false)
        )
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: empty,
                today: empty.date ?? "",
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-empty-budget",
            budget: 2_000
        )

        let snoozedNow = Calendar.current.date(
            from: DateComponents(
                year: 2_026,
                month: 8,
                day: 28,
                hour: 12,
                minute: 0
            )
        )
        let snoozedSnapshot = try agendaSnapshot("agenda-snoozed.json")
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: snoozedSnapshot,
                today: snoozedSnapshot.date ?? "",
                now: snoozedNow,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-snoozed",
            budget: 2_000
        )
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: snoozedSnapshot,
                today: snoozedSnapshot.date ?? "",
                now: snoozedNow,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-snoozed-folded",
            budget: 180
        )
        let snoozedOnlySnapshot = try agendaSnapshot("agenda-snoozed-only.json")
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: snoozedOnlySnapshot,
                today: snoozedOnlySnapshot.date ?? "",
                now: snoozedNow,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-snoozed-only",
            budget: 2_000
        )
        let historySnapshot = try agendaSnapshot("agenda-snoozed-history.json")
        let wokenNow = Calendar.current.date(
            from: DateComponents(
                year: 2_026,
                month: 8,
                day: 28,
                hour: 10,
                minute: 45
            )
        )
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: historySnapshot,
                today: historySnapshot.date ?? "",
                now: wokenNow,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-snoozed-woken",
            budget: 2_000
        )

        // Day ribbon states with pinned clocks: running, open-gap, and
        // partial all paint from same-day fixtures. The layout fixture
        // combines touching sessions, off-clock time, three labelled gaps,
        // a noted label, and the narrow panel width.
        let ribbonClock = Calendar.current.date(
            from: DateComponents(
                year: 2_026,
                month: 8,
                day: 28,
                hour: 9,
                minute: 15
            )
        )
        let runningRibbon = try agendaSnapshot("agenda-day-ribbon-running.json")
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: runningRibbon,
                today: runningRibbon.date ?? "",
                now: ribbonClock,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-day-ribbon-running",
            budget: 2_000
        )
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: runningRibbon,
                today: runningRibbon.date ?? "",
                now: ribbonClock,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-day-ribbon-compact",
            budget: 80
        )
        let openGapRibbon = try agendaSnapshot("agenda-day-ribbon-open-gap.json")
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: openGapRibbon,
                today: openGapRibbon.date ?? "",
                now: ribbonClock,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-day-ribbon-open-gap",
            budget: 2_000
        )
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: openGapRibbon,
                today: openGapRibbon.date ?? "",
                now: ribbonClock,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-day-ribbon-open-gap-high-contrast",
            budget: 2_000,
            contrast: .increased
        )
        let startNowRibbon = try agendaSnapshot("agenda-day-ribbon-start-now.json")
        let startNowAsOf = try XCTUnwrap(
            startNowRibbon.daySpan?.asOf.flatMap(CaptureAgendaDayRibbon.parseAsOf)
        )
        let startNowClock = startNowAsOf.addingTimeInterval(5 * 60)
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: startNowRibbon,
                today: startNowRibbon.date ?? "",
                now: startNowClock,
                ribbonNow: startNowClock,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-day-ribbon-start-now",
            budget: 2_000,
            widths: [533, 760]
        )
        let compactStartNowPresentation = CaptureAgendaPresentation(
            snapshot: startNowRibbon,
            today: startNowRibbon.date ?? "",
            now: startNowClock,
            ribbonNow: startNowClock,
            locale: Locale(identifier: "en_US_POSIX")
        )
        try render(
            presentation: compactStartNowPresentation,
            base: "agenda-day-ribbon-start-now-compact",
            budget: 80
        )
        try render(
            presentation: compactStartNowPresentation,
            base: "agenda-day-ribbon-start-now-compact-high-contrast",
            budget: 80,
            contrast: .increased
        )
        // Long-total/noted ladder: settled 5h with 2 noted gaps plus a
        // +2h40m → 7h40m projection must drop the fill hint, then `now`, at
        // 533 pt while keeping visible settled gaps. The short fixture above
        // fits all words and cannot demonstrate the ladder.
        let startNowLongRibbon = try agendaSnapshot("agenda-day-ribbon-start-now-long.json")
        let startNowLongAsOf = try XCTUnwrap(
            startNowLongRibbon.daySpan?.asOf.flatMap(CaptureAgendaDayRibbon.parseAsOf)
        )
        let startNowLongClock = startNowLongAsOf.addingTimeInterval(5 * 60)
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: startNowLongRibbon,
                today: startNowLongRibbon.date ?? "",
                now: startNowLongClock,
                ribbonNow: startNowLongClock,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-day-ribbon-start-now-long",
            budget: 2_000,
            widths: [533, 760]
        )
        let partialRibbon = try agendaSnapshot("agenda-day-ribbon-partial.json")
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: partialRibbon,
                today: partialRibbon.date ?? "",
                now: ribbonClock,
                locale: Locale(identifier: "en_US_POSIX")
            ),
            base: "agenda-day-ribbon-partial",
            budget: 2_000
        )
        let layoutRibbon = try agendaSnapshot("agenda-day-ribbon-layout.json")
        let layoutPresentation = CaptureAgendaPresentation(
            snapshot: layoutRibbon,
            today: layoutRibbon.date ?? "",
            now: ribbonClock,
            locale: Locale(identifier: "en_US_POSIX")
        )
        try render(
            presentation: layoutPresentation,
            base: "agenda-day-ribbon-layout",
            budget: 2_000
        )
        try render(
            presentation: layoutPresentation,
            base: "agenda-day-ribbon-layout-high-contrast",
            budget: 2_000,
            contrast: .increased
        )
        try render(
            presentation: layoutPresentation,
            base: "agenda-day-ribbon-layout-narrow-533",
            budget: 533,
            widths: [533]
        )
        // Reduce Motion only sets transaction.disablesAnimations in the
        // ribbon view, which static render fixtures cannot observe
        // (accessibilityReduceMotion is a get-only environment value),
        // so no separate fixture covers it.

    }

    func testRenderKeepMarkStatesToPNG() throws {
        // Fresh, stale, and sign-in Keep marks both beside the walk cluster
        // and on their own. Fresh and stale also render counts 1 and 12 so
        // single- and double-digit capsules prove alignment, unclipped
        // glyphs/counts, tint, and title-first truncation. The narrow
        // renders exercise title truncation.
        let keepAgenda = try agendaSnapshot("agenda-current.json")
        for tone in [KeepIndicatorTone.fresh, .stale, .signin] {
            let counts: [Int?] =
                switch tone {
                case .fresh, .stale: [1, 3, 12]
                case .signin: [nil]
                }
            for count in counts {
                for includesWalks in [false, true] {
                    let countSuffix = count.map(String.init) ?? "none"
                    let presentation = CaptureAgendaPresentation(
                        snapshot: keepAgenda,
                        today: keepAgenda.date ?? "",
                        now: nil,
                        walks: includesWalks ? walkFixture(date: keepAgenda.date) : nil,
                        keep: keepFixture(
                            tone: tone, day: keepAgenda.date ?? "", count: count)
                    )
                    try render(
                        presentation: presentation,
                        base: "keep-\(tone.rawValue)-\(countSuffix)-walks-\(includesWalks)",
                        budget: 2_000,
                        widths: [760, 533]
                    )
                }
            }
        }
    }

    func testRenderFourWalkMarksToPNG() throws {
        // `s t w b` with multi-digit counts beside the worked and off-clock
        // summaries, with and without the stale caption and Keep mark, at the
        // panel's full and minimum widths. `today-over` is Bob's own fixture.
        let day = "2026-08-28"
        let cases: [(name: String, isStale: Bool, keep: Int?, contrast: ColorSchemeContrast)] = [
            ("fresh", false, nil, .standard),
            ("stale", true, nil, .standard),
            ("stale-keep", true, 12, .standard),
            ("stale-keep-high-contrast", true, 12, .increased),
        ]
        for (name, isStale, keep, contrast) in cases {
            try render(
                presentation: CaptureAgendaFourMarkFixture.presentation(
                    today: day, isStale: isStale, keepCount: keep),
                base: "walk-marks-four-\(name)",
                budget: 2_000,
                contrast: contrast
            )
        }
        let over = try agendaSnapshot("agenda-today-over.json")
        try render(
            presentation: CaptureAgendaPresentation(
                snapshot: over,
                today: day,
                now: nil,
                walks: CaptureAgendaFourMarkFixture.walks(today: day)
            ),
            base: "today-over",
            budget: 2_000
        )
    }

    func testRenderFiveWalkMarksToPNG() throws {
        // `s t w a b` with two-digit counts beside the worked and off-clock
        // summaries, with and without the stale caption and Keep mark, at the
        // panel's full and minimum widths and in increased contrast.
        let day = "2026-08-28"
        let fresh = CaptureAgendaFourMarkFixture.presentation(
            today: day, isStale: false, agentCount: 15)
        let busiest = CaptureAgendaFourMarkFixture.presentation(
            today: day, keepCount: 12, agentCount: 15)
        try render(presentation: fresh, base: "walk-marks-five-fresh", budget: 2_000)
        try render(presentation: busiest, base: "walk-marks-five-busiest", budget: 2_000)
        try render(
            presentation: busiest,
            base: "walk-marks-five-busiest-high-contrast",
            budget: 2_000,
            contrast: .increased
        )
    }

    func testRenderGmailMarksToPNG() throws {
        // Each envelope alone and both, on a calm title, then after five
        // two-digit walk marks and the Keep mark in the busiest one.
        let day = "2026-08-28"
        let agenda = try agendaSnapshot("agenda-empty.json")
        let news = GmailTasksReport.Pill(count: 1, label: "1 new or replied email task")
        let due = GmailTasksReport.Pill(count: 3, label: "3 email tasks due again")
        for (name, tasks) in [
            ("news", GmailTasksReport(news: news)),
            ("due", GmailTasksReport(due: due)),
            ("both", GmailTasksReport(news: news, due: due)),
        ] {
            try render(
                presentation: CaptureAgendaPresentation(
                    snapshot: agenda, today: day, now: nil,
                    walks: WalkAttentionSnapshot(date: day, gmailTasks: tasks),
                    keep: keepFixture(tone: .fresh, day: day)),
                base: "gmail-marks-\(name)",
                budget: 2_000,
                widths: [620]
            )
        }
        let busiest = CaptureAgendaFourMarkFixture.presentation(
            today: day, keepCount: 12, agentCount: 15, gmailCount: 12)
        try render(presentation: busiest, base: "gmail-marks-busiest", budget: 2_000)
        try render(
            presentation: busiest,
            base: "gmail-marks-busiest-high-contrast",
            budget: 2_000,
            contrast: .increased
        )
    }

    func testRenderTodosToPNG() throws {
        // Bob's own fixture: a requirement, a stamped note, tags and links in
        // a body, a faded nested task, an armed task with a recipe line, a
        // struck task, a wrapping title, a repeat, and a snoozed title. The
        // first group is the Now card. The small budget folds tasks to one
        // line, where a long title truncates and the pill does not. A
        // smaller one scrolls, and a scroll view renders blank here.
        let agenda = try agendaSnapshot("agenda-todos.json")
        let presentation = CaptureAgendaPresentation(
            snapshot: agenda, today: agenda.date ?? "", now: nil,
            locale: Locale(identifier: "en_US_POSIX"))
        for (name, budget) in [("full", 2_000.0), ("folded", 330.0)] {
            try render(presentation: presentation, base: "todos-\(name)", budget: budget)
        }
        try render(
            presentation: presentation,
            base: "todos-high-contrast",
            budget: 2_000,
            contrast: .increased
        )
    }

    func testRenderTaskMarksToPNG() throws {
        // Bob's recorded task-marks fixture covering every agent state, timed
        // transition, unknown machine, manual bind, armed task, armed + TODO,
        // off-clock mark, subtask mark, duplicate row, and Later today row, in
        // light, dark, full, narrow, folded, and increased contrast.
        let agenda = try agendaSnapshot("agenda-task-marks.json")
        let clock = try XCTUnwrap(
            CaptureRFC3339Date.date(from: "2026-08-28T09:10:00-04:00")
        )
        let presentation = CaptureAgendaPresentation(
            snapshot: agenda,
            today: agenda.date ?? "",
            now: clock,
            ribbonNow: clock,
            locale: Locale(identifier: "en_US_POSIX")
        )
        try render(
            presentation: presentation,
            base: "task-marks-full",
            budget: 2_000,
            widths: [760, 620, 440, 300]
        )
        // Fold tasks to one line without crossing into ScrollView overflow
        // (a scroll view renders blank under RenderFixtureWriter).
        try render(
            presentation: presentation,
            base: "task-marks-folded",
            budget: 520,
            widths: [760, 620]
        )
        try render(
            presentation: presentation,
            base: "task-marks-high-contrast",
            budget: 2_000,
            contrast: .increased,
            widths: [760, 620]
        )
        // Same-day `bob walks` planning marks (`🔓` unblocked, `🔑` frees)
        // merged onto matching plain Task Links beside robot, TODO, and off.
        let unblocked = CaptureTaskMark(
            kind: .unblocked,
            place: .after,
            order: 60,
            text: "🔓",
            label: "Unblocked today by ✓ Ship core task marks"
        )
        let freesOne = CaptureTaskMark(
            kind: .frees,
            place: .after,
            order: 70,
            text: "🔑 1",
            label: "Closing this frees 1 task\n• Review the runs · tasks"
        )
        let freesTwo = CaptureTaskMark(
            kind: .frees,
            place: .after,
            order: 70,
            text: "🔑 2",
            label: "Closing this frees 2 tasks\n• Follow up · tasks\n• Land epic · tasks"
        )
        let planningWalks = WalkAttentionSnapshot(
            date: agenda.date,
            linkMarks: [
                WalkAttentionLinkMarks(
                    ledgerLine: 8,
                    path: "tasks.md",
                    blockID: "review",
                    marks: [unblocked]
                ),
                WalkAttentionLinkMarks(
                    ledgerLine: 13,
                    path: "tasks.md",
                    blockID: "fresh",
                    marks: [unblocked, freesTwo]
                ),
                WalkAttentionLinkMarks(
                    ledgerLine: 21,
                    path: "tasks.md",
                    blockID: "settled",
                    marks: [freesOne]
                ),
                WalkAttentionLinkMarks(
                    ledgerLine: 23,
                    path: "tasks.md",
                    blockID: "fresh",
                    marks: [unblocked, freesTwo]
                ),
            ]
        )
        let planningPresentation = CaptureAgendaPresentation(
            snapshot: agenda,
            today: agenda.date ?? "",
            now: clock,
            ribbonNow: clock,
            locale: Locale(identifier: "en_US_POSIX"),
            walks: planningWalks
        )
        try render(
            presentation: planningPresentation,
            base: "task-marks-planning",
            budget: 2_000,
            widths: [760, 620, 440]
        )
        try render(
            presentation: planningPresentation,
            base: "task-marks-planning-high-contrast",
            budget: 2_000,
            contrast: .increased,
            widths: [760, 620]
        )
    }

    func testRenderAgentWalkTiersToPNG() throws {
        // The `a` dot alone in accent, red, and green.
        let day = "2026-08-28"
        let agenda = try agendaSnapshot("agenda-empty.json")
        for (tier, label) in [
            ("needs_you", "Agents: 2 need you"),
            ("failed", "Agents: 2 failed"),
            ("review", "Agents: 2 to review"),
        ] {
            let walks = WalkAttentionSnapshot(
                date: day,
                agentWalk: WalkAttention(
                    family: .agents, name: "agents", available: true, attention: true,
                    tier: tier, label: label, count: 2)
            )
            try render(
                presentation: CaptureAgendaPresentation(
                    snapshot: agenda, today: day, now: nil, walks: walks),
                base: "walk-mark-agents-\(tier)",
                budget: 2_000,
                widths: [620]
            )
        }
    }

    private func render(
        presentation: CaptureAgendaPresentation,
        base: String,
        budget: Double,
        expanded: Set<CaptureAgendaUnitID> = [],
        contrast: ColorSchemeContrast = .standard,
        widths: [CGFloat] = [760, 620]
    ) throws {
        for width in widths {
            let rowsWidth = width - 36
                - 2 * CGFloat(CaptureAgendaLayoutMetrics.panePadding)
            let measurer = CaptureAgendaRowMeasurer()
            let plan = CaptureAgendaHeightResolver.resolve(
                presentation: presentation,
                budget: budget,
                expanded: expanded,
                width: rowsWidth,
                measurer: measurer
            )
            let pane = CaptureAgendaPaneView(
                plan: plan,
                presentation: presentation
            )
            .environment(\._colorSchemeContrast, contrast)
            for appearance in [
                NSAppearance.Name.aqua,
                NSAppearance.Name.darkAqua,
            ] {
                try RenderFixtureWriter.write(
                    pane,
                    name: "agenda-\(base)-\(Int(width))",
                    width: width - 36,
                    appearance: appearance
                )
            }
        }
    }

    private func agendaSnapshot(_ name: String) throws -> CaptureAgendaSnapshot {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent(name)
        return try JSONDecoder().decode(
            CaptureAgendaSnapshot.self,
            from: Data(contentsOf: url)
        )
    }

    private func walkFixture(date: String?) -> WalkAttentionSnapshot {
        WalkAttentionSnapshot(
            date: date,
            walks: [
                WalkAttention(
                    family: .review,
                    name: "review",
                    available: true,
                    attention: true,
                    tier: "next",
                    label: "Review: 16 due · 16 commitments — NEXT first",
                    count: 16
                ),
                WalkAttention(
                    family: .lanes,
                    name: "lanes",
                    available: true,
                    attention: true,
                    tier: "over",
                    label: "Lanes over limit: NEXT 16/15",
                    count: 1
                ),
                WalkAttention(
                    family: .bank,
                    name: "bank",
                    available: true,
                    attention: true,
                    tier: "waiting",
                    label: "Bank: 3 waiting · oldest Tue Nov 3",
                    count: 3
                ),
            ]
        )
    }

    private func keepFixture(
        tone: KeepIndicatorTone, day: String, count override: Int? = nil
    ) -> KeepStatusSnapshot {
        let label: String
        let count: Int?
        let lines: [String]
        switch tone {
        case .fresh:
            count = override ?? 3
            label =
                count == 1
                ? "1 Google Keep note to pull" : "\(count ?? 3) Google Keep notes to pull"
            lines = [
                count == 1
                    ? "Google Keep · 1 note to pull" : "Google Keep · \(count ?? 3) notes to pull",
                "1 new · 1 link → reading queue · 1 archive-only",
                "1 pinned stays in Keep",
            ]
        case .stale:
            count = override ?? 3
            label = "Google Keep · \(count ?? 3) notes to pull, as of 14:02"
            lines = [
                "Google Keep · \(count ?? 3) notes to pull, as of 14:02",
                "Offline since 14:05 · next try about 14:45",
            ]
        case .signin:
            count = nil
            label = "Google Keep sign-in expired"
            lines = [
                "Google Keep sign-in expired",
                "Run bob gkeep login in a terminal",
            ]
        }
        let checkedAt = ISO8601DateFormatter().date(from: "2026-08-28T14:26:00Z")
        return KeepStatusSnapshot(
            configured: true,
            indicator: KeepIndicator(
                show: true,
                tone: tone,
                count: count,
                reason: tone.rawValue,
                label: label,
                lines: lines
            ),
            checkedAt: checkedAt,
            localDay: day,
            readDay: day,
            reason: tone.rawValue
        )
    }

    private func budgetedSnapshot(
        _ name: String,
        links: CapturePlanBudgetMeter
    ) throws -> CaptureAgendaSnapshot {
        let snapshot = try agendaSnapshot(name)
        return CaptureAgendaSnapshot(
            ok: snapshot.ok,
            schemaVersion: snapshot.schemaVersion,
            date: snapshot.date,
            completedSummary: snapshot.completedSummary,
            pomodoros: snapshot.pomodoros,
            warnings: snapshot.warnings,
            planBudget: CapturePlanBudget(
                status: "ok",
                links: links
            ),
            events: snapshot.events,
            maxTaskLinkCount: snapshot.maxTaskLinkCount,
            headline: snapshot.headline,
            snoozed: snapshot.snoozed,
            daySpan: snapshot.daySpan
        )
    }
}
