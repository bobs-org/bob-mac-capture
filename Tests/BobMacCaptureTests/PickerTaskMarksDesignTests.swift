import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Rendered review, row-height invariants, and visible-panel timed mark
/// transitions for Obsidian task marks in task pickers and the Similar Tasks
/// band (`bob-cli-1ax.1.7`).
@MainActor
final class PickerTaskMarksDesignTests: XCTestCase {
    private struct Replies: Decodable {
        struct Picker: Decodable {
            let candidates: [CaptureCompletionCandidate]
        }
        let wikilink: Picker
        let wikilinkClosed: Picker
        let pullInTasks: Picker
        let relatedMarked: CaptureRelatedResponse

        enum CodingKeys: String, CodingKey {
            case wikilink
            case wikilinkClosed = "wikilink_closed"
            case pullInTasks = "pull_in_tasks"
            case relatedMarked = "related_marked"
        }
    }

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

        func schedule(
            delay: TimeInterval,
            fire: @escaping @MainActor () -> Void
        ) -> CapturePanelModel.AgendaMarkTimerCancel {
            let index = scheduled.count
            scheduled.append(Scheduled(delay: delay, fire: fire))
            let store = cancelledStore
            return { store.markCancelled(index) }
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

    struct RenderLook {
        let name: String
        let appearance: NSAppearance.Name
        let contrast: ColorSchemeContrast
    }

    static let looks: [RenderLook] = [
        RenderLook(name: "standard", appearance: .aqua, contrast: .standard),
        RenderLook(name: "standard", appearance: .darkAqua, contrast: .standard),
        RenderLook(
            name: "contrast",
            appearance: .accessibilityHighContrastAqua,
            contrast: .increased
        ),
        RenderLook(
            name: "contrast",
            appearance: .accessibilityHighContrastDarkAqua,
            contrast: .increased
        ),
    ]

    private func fixtureNow() throws -> Date {
        try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-11-02T09:30:00Z"))
    }

    private func replies() throws -> Replies {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/picker-task-marks.json")
        return try JSONDecoder().decode(Replies.self, from: Data(contentsOf: url))
    }

    // MARK: - Rendered fixtures

    @available(macOS 26.0, *)
    func testRenderPickerWithAgentMarksAtRestAndOnIDMatch() throws {
        struct RenderCase {
            let name: String
            let candidates: [CaptureCompletionCandidate]
            let filter: String
            let width: CGFloat
            let height: CGFloat
        }
        let replies = try replies()
        let now = try fixtureNow()
        let narrowBlockIDs: Set<String> = [
            "needs-you", "running", "review", "unknown-machine", "armed",
        ]
        let narrowCandidates = replies.wikilink.candidates.filter { candidate in
            candidate.blockID.map { narrowBlockIDs.contains($0) } ?? false
        }
        XCTAssertEqual(narrowCandidates.count, 5)
        let cases: [RenderCase] = [
            RenderCase(
                name: "rest",
                candidates: replies.wikilink.candidates,
                filter: "",
                width: 620,
                height: 540
            ),
            RenderCase(
                name: "match-live",
                candidates: replies.wikilink.candidates,
                filter: "sase-281",
                width: 620,
                height: 540
            ),
            RenderCase(
                name: "match-needs-you",
                candidates: replies.wikilink.candidates,
                filter: "sase-ask",
                width: 620,
                height: 540
            ),
            RenderCase(
                name: "match-logged-live",
                candidates: replies.wikilink.candidates,
                filter: "sase-150",
                width: 620,
                height: 540
            ),
            RenderCase(
                name: "match-logged-only",
                candidates: replies.wikilink.candidates,
                filter: "sase-155",
                width: 620,
                height: 540
            ),
            RenderCase(
                name: "match-closed",
                candidates: replies.wikilinkClosed.candidates,
                filter: "sase-281",
                width: 620,
                height: 540
            ),
            RenderCase(
                name: "narrow",
                candidates: narrowCandidates,
                filter: "",
                width: 320,
                height: 400
            ),
        ]
        for entry in cases {
            for look in Self.looks {
                let model = CapturePanelModel(agendaNow: { now })
                model.installWikilinkTaskPickerForPreviews(
                    candidates: entry.candidates,
                    filter: entry.filter,
                    includesClosedTasks: entry.name == "match-closed",
                    at: now
                )
                try RenderFixtureWriter.writeHosted(
                    CapturePickerCard(model: model)
                        .frame(width: entry.width)
                        .environment(\._colorSchemeContrast, look.contrast),
                    name: "picker-task-marks-\(entry.name)-\(look.name)",
                    size: CGSize(width: entry.width, height: entry.height),
                    appearance: look.appearance
                )
            }
        }
    }

    @available(macOS 26.0, *)
    func testRenderSimilarTasksBandWithAgentMarks() throws {
        let replies = try replies()
        let now = try fixtureNow()
        let state = SimilarTasksBandPolicy.reduce(
            replies.relatedMarked,
            draftItemCount: 1
        )
        let rows = Array(
            replies.relatedMarked.items.compactMap(\.matches.first).enumerated()
        ).map { offset, match in
            SimilarTasksBandRow(itemIndex: 0, rowNumber: offset + 1, match: match)
        }
        XCTAssertGreaterThanOrEqual(rows.count, 3)
        let combined = SimilarTasksBandItem(
            index: 0,
            mode: "task",
            rows: rows,
            showsHeader: true
        )
        let view = VStack(alignment: .leading, spacing: 6) {
            Text("+ sase · end of Tasks · task")
                .foregroundStyle(.secondary)
            Text("- [ ] Answer agent review question")
            Text("sase.md")
                .foregroundStyle(.secondary)
            SimilarTasksBandView(item: combined, now: now)
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(12)

        for width in [760, 620] as [CGFloat] {
            let height = max(180, ceil(hostedHeight(view, width: width)) + 16)
            for look in Self.looks {
                try RenderFixtureWriter.writeHosted(
                    view
                        .frame(width: width)
                        .environment(\._colorSchemeContrast, look.contrast),
                    name: "similar-tasks-marks-\(Int(width))-\(look.name)",
                    size: CGSize(width: width, height: height),
                    appearance: look.appearance
                )
            }
        }
        XCTAssertFalse(state.rows.isEmpty)
    }

    @available(macOS 26.0, *)
    func testRenderPullInTaskBandWithAgentMarks() throws {
        let replies = try replies()
        let now = try fixtureNow()
        let cases: [(name: String, draft: String, candidates: [CaptureCompletionCandidate])] = [
            ("rest", "Blocked ((", replies.pullInTasks.candidates),
            (
                "match",
                "Blocked ((sase-281",
                replies.pullInTasks.candidates.filter { $0.blockID == "running" }
            ),
        ]
        for entry in cases {
            for look in Self.looks {
                let model = CapturePanelModel(agendaNow: { now })
                var link = PullInLinkState()
                let caret = entry.draft.utf8.count
                link.inputChanged(text: entry.draft, cursorUTF8: caret)
                _ = link.receive(
                    text: entry.draft,
                    cursorUTF8: caret,
                    context: .wikilinkTask,
                    replacement: CaptureRange(start: 8, end: caret),
                    candidates: entry.candidates,
                    opensWithoutSelection: false,
                    generation: link.generation
                )
                model.pullInLink = link
                let band = CapturePullInLinkBand(model: model)
                    .padding(10)
                    .background(.thinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .padding(12)
                let height = max(180, ceil(hostedHeight(band, width: 620)) + 16)
                try RenderFixtureWriter.writeHosted(
                    band
                        .frame(width: 620)
                        .environment(\._colorSchemeContrast, look.contrast),
                    name: "pull-in-task-marks-\(entry.name)-\(look.name)",
                    size: CGSize(width: 620, height: height),
                    appearance: look.appearance
                )
            }
        }
    }

    // MARK: - Height invariants

    @available(macOS 26.0, *)
    func testPickerAndSimilarTaskRowHeightsDoNotGrowWithMarks() throws {
        let replies = try replies()
        let unmarkedCandidates = replies.wikilink.candidates.map { candidate in
            CaptureCompletionCandidate(
                replacement: candidate.replacement,
                route: candidate.route,
                taskRef: candidate.taskRef,
                blockID: candidate.blockID,
                statusSymbol: candidate.statusSymbol,
                statusName: candidate.statusName,
                text: candidate.text,
                linkTarget: candidate.linkTarget,
                group: candidate.group,
                notePath: candidate.notePath,
                locator: candidate.locator,
                agentIDs: candidate.agentIDs,
                marks: []
            )
        }
        let markedModel = CapturePanelModel()
        markedModel.installWikilinkTaskPickerForPreviews(
            candidates: replies.wikilink.candidates, filter: "")
        let unmarkedModel = CapturePanelModel()
        unmarkedModel.installWikilinkTaskPickerForPreviews(
            candidates: unmarkedCandidates, filter: "")

        let markedPickerHeight = hostedHeight(
            CapturePickerCard(model: markedModel), width: 620)
        let unmarkedPickerHeight = hostedHeight(
            CapturePickerCard(model: unmarkedModel), width: 620)
        XCTAssertEqual(markedPickerHeight, unmarkedPickerHeight, accuracy: 0.5)
        XCTAssertEqual(CapturePanelLayout.pickerRowHeight, 34)

        // Similar-tasks band with marks keeps the exact 22 pt row height.
        let matches = replies.relatedMarked.items.compactMap(\.matches.first)
        let markedItem = SimilarTasksBandItem(
            index: 0,
            mode: "task",
            rows: matches.enumerated().map {
                SimilarTasksBandRow(itemIndex: 0, rowNumber: $0.offset + 1, match: $0.element)
            },
            showsHeader: true
        )
        let unmarkedItem = SimilarTasksBandItem(
            index: 0,
            mode: "task",
            rows: matches.enumerated().map { offset, match in
                SimilarTasksBandRow(
                    itemIndex: 0,
                    rowNumber: offset + 1,
                    match: CaptureRelatedMatch(
                        key: match.key,
                        band: match.band,
                        title: match.title,
                        matchedRanges: match.matchedRanges,
                        kind: match.kind,
                        statusSymbol: match.statusSymbol,
                        statusName: match.statusName,
                        statusType: match.statusType,
                        closed: match.closed,
                        route: match.route,
                        locator: match.locator,
                        notePath: match.notePath,
                        marks: []
                    )
                )
            },
            showsHeader: true
        )
        let markedBandHeight = hostedHeight(
            SimilarTasksBandView(item: markedItem), width: 620)
        let unmarkedBandHeight = hostedHeight(
            SimilarTasksBandView(item: unmarkedItem), width: 620)
        XCTAssertEqual(markedBandHeight, unmarkedBandHeight, accuracy: 0.5)
        XCTAssertEqual(
            markedBandHeight,
            CGFloat(SimilarTasksBandMetrics.fullHeight(item: markedItem)),
            accuracy: 1.0
        )
        XCTAssertEqual(SimilarTasksBandMetrics.rowHeight, 22)
    }

    // MARK: - Single visible-panel timed mark transition

    func testVisiblePanelTimerTransitionsPickerAndSimilarMarksWithoutBobCalls() throws {
        let replies = try replies()
        let start = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-11-02T09:30:00Z"))
        let transition = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-11-02T09:45:00.001Z"))
        let clock = FakeClock(start)
        let scheduler = FakeMarkTimerScheduler()

        let model = CapturePanelModel(
            agendaNow: { clock.now },
            agendaMarkTimerScheduler: { delay, fire in
                scheduler.schedule(delay: delay, fire: fire)
            }
        )
        model.prepareForPresentation()
        model.installWikilinkTaskPickerForPreviews(
            candidates: replies.wikilink.candidates,
            filter: "sase-281",
            at: start
        )
        let beforeRow = try XCTUnwrap(
            model.pickerPresentation?.orderedRowIDs.first.flatMap {
                model.pickerPresentation?.row(id: $0)
            }
        )
        XCTAssertEqual(beforeRow.blockID, "running")
        XCTAssertEqual(beforeRow.marks.first?.badge, .dot)
        XCTAssertEqual(scheduler.activeCount, 1)

        // Advance clock past `then.at` and fire the single visible-panel timer.
        clock.now = transition
        scheduler.fireLatest()
        let afterRow = try XCTUnwrap(
            model.pickerPresentation?.orderedRowIDs.first.flatMap {
                model.pickerPresentation?.row(id: $0)
            }
        )
        XCTAssertEqual(afterRow.blockID, "running")
        XCTAssertEqual(afterRow.marks.first?.badge, .dashed)
        XCTAssertEqual(model.picker?.filterText, "sase-281")

        // Closing the picker and showing similar tasks hands the timer over.
        model.picker = nil
        let runningMark = try XCTUnwrap(
            replies.wikilink.candidates
                .first(where: { $0.blockID == "running" })?
                .marks.first
        )
        clock.now = start
        let similarRow = SimilarTasksBandRow(
            itemIndex: 0,
            rowNumber: 1,
            match: CaptureRelatedMatch(
                key: "sase.md#running",
                band: .possibleDuplicate,
                title: "Running worker",
                statusSymbol: "/",
                statusName: "In Progress",
                route: "sase",
                locator: "sase",
                notePath: "sase.md",
                marks: [runningMark]
            )
        )
        model.similarTasks = SimilarTasksBandState(
            items: [
                SimilarTasksBandItem(
                    index: 0, mode: "task", rows: [similarRow], showsHeader: true)
            ]
        )
        XCTAssertEqual(scheduler.activeCount, 1)
        XCTAssertEqual(
            SimilarTasksBandPresentation.displayMarks(for: similarRow, at: model.taskMarksNow)
                .first?.badge,
            .dot
        )

        clock.now = transition
        scheduler.fireLatest()
        XCTAssertEqual(
            SimilarTasksBandPresentation.displayMarks(for: similarRow, at: model.taskMarksNow)
                .first?.badge,
            .dashed
        )

        model.prepareForDismissal()
        XCTAssertEqual(scheduler.activeCount, 0)
    }

    // MARK: - Hosting helper

    private func hostedHeight<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        let host = NSHostingView(
            rootView: view.frame(width: width, alignment: .leading)
        )
        host.frame = NSRect(x: 0, y: 0, width: width, height: 1000)
        host.layoutSubtreeIfNeeded()
        return host.fittingSize.height
    }
}
