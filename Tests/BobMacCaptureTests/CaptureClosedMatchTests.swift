import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureClosedMatchTests: XCTestCase {
    private let wikiRange = CaptureRange(start: 0, end: 2)

    private var pickers: [(CapturePickerSource, String, String)] {
        [
            (.taskGoto, "", "task_goto"),
            (
                .wikilinkTask(
                    .init(markerRange: wikiRange, triggerRemovalRange: wikiRange, query: "")),
                "((", "wikilink_task"
            ),
            (.linksTo, "~", "relation_to"),
            (.linkedFrom, "~~", "relation_from"),
        ]
    }

    private func mount(
        _ spec: (CapturePickerSource, String, String),
        omitted: Int? = 1, partial: Bool = false, draftOnly: Bool = false,
        rows: Int = 1
    ) async throws -> GotoPanelFixture {
        let (source, draft, context) = spec
        let range = CaptureRange(start: 0, end: draft.utf8.count)
        let reply = CaptureCompletionResponse(
            ok: true, cursor: range.end, replacement: range, context: context,
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "row", taskRef: "2:old", blockID: "old", text: "History",
                    group: "completed", notePath: "work.md", agentIDs: ["sase-281"])
            ],
            picker: CapturePickerDescriptor(
                kind: context, scope: "vault", scopeToken: source == .taskGoto ? "tasks" : draft,
                markerRange: range, triggerRemovalRange: range))
        let fixture = try GotoPanelFixture(environment: [
            "FAKE_BOB_CLOSED_TASKS_JSON": String(
                decoding: try JSONEncoder().encode(reply), as: UTF8.self)
        ])
        let model = fixture.model
        model.plainDraft = draft
        let open = (0..<rows).map { index in
            CaptureCompletionCandidate(
                replacement: "live", taskRef: "1:live\(index)", text: "Live task",
                group: draftOnly ? "in_draft" : "open", notePath: "work.md",
                inDraft: draftOnly ? .init(item: 1, relation: "above") : nil)
        }
        model.presentPicker(
            source: source, index: .dependency(DependencyPickerIndex(candidates: open)),
            candidates: open, warnings: [], draft: draft, range: range, restoreCursor: range.end,
            query: "", snapshotIsPartial: partial, omittedClosedTasks: omitted)
        await model.waitForPickerPresentationForTests()
        return fixture
    }

    private func reads(_ fixture: GotoPanelFixture) -> [String] {
        fixture.requests.filter { $0.contains("--closed-tasks") }
    }

    func testReadCountsOnlyTheLatestMissAndCachesZeroAndOne() async throws {
        for spec in pickers {
            let fixture = try await mount(spec, rows: 100)
            let model = fixture.model
            let open = model.picker?.candidates
            fixture.arm(.delayClosed)
            await fixture.filter("sase-999")
            await waitForGoto { fixture.used(.delayClosed) }
            await fixture.filter("sase-281")
            await waitForGoto {
                model.pickerPresentation?.emptyState?.message == "⌘X Show Closed · 1 match"
            }
            XCTAssertEqual(model.picker?.candidates, open)
            XCTAssertEqual(model.picker?.includesClosedTasks, false)
            XCTAssertNil(model.picker?.selectedRowID)
            XCTAssertEqual(model.pickerPresentation?.orderedRowIDs, [])
            XCTAssertEqual(model.picker?.filterText, "sase-281")
            await fixture.filter("sase-999")
            await waitForGoto { model.pickerPresentation?.emptyState?.title == "No matches" }
            await fixture.filter("sase-281")
            model.togglePickerClosedTasks()
            await waitForGoto { model.picker?.selectedRowID == "work.md|2:old" }
            XCTAssertEqual(model.picker?.filterText, "sase-281")
            XCTAssertEqual(reads(fixture).count, 1)
            XCTAssertFalse(reads(fixture).contains { $0.contains("sase-") })
        }
    }

    func testToggleJoinsSameUnfilteredRead() async throws {
        for spec in pickers {
            let fixture = try await mount(spec)
            let model = fixture.model
            fixture.arm(.delayClosed)
            await fixture.filter("sase-281")
            await waitForGoto { fixture.used(.delayClosed) }
            model.togglePickerClosedTasks()
            await waitForGoto { model.picker?.selectedRowID == "work.md|2:old" }
            XCTAssertEqual(model.picker?.filterText, "sase-281")
            XCTAssertEqual(model.picker?.includesClosedTasks, true)
            XCTAssertEqual(reads(fixture).count, 1)
        }
    }

    func testFailedReadIsSilentUntilExplicitRetry() async throws {
        for spec in pickers {
            let fixture = try await mount(spec)
            let model = fixture.model
            fixture.arm(.failClosed)
            await fixture.filter("sase-281")
            let miss = model.pickerPresentation
            await waitForGoto { fixture.used(.failClosed) }
            await waitForLateGotoReply()
            XCTAssertEqual(model.pickerPresentation, miss)
            XCTAssertEqual(model.picker?.warnings, [])
            await fixture.filter("sase-28")
            await waitForLateGotoReply()
            XCTAssertEqual(reads(fixture).count, 1)
            model.togglePickerClosedTasks()
            await waitForGoto { model.picker?.selectedRowID == "work.md|2:old" }
            XCTAssertEqual(reads(fixture).count, 2)
        }
    }

    func testTypingThroughCancelsTheDelayAndDropsStaleResults() async throws {
        for spec in pickers {
            let fixture = try await mount(spec)
            let model = fixture.model
            await fixture.filter("sase-281")
            await fixture.filter("Live")
            await waitForLateGotoReply()
            XCTAssertEqual(reads(fixture), [])
            fixture.arm(.delayClosed)
            await fixture.filter("sase-281")
            await waitForGoto { fixture.used(.delayClosed) }
            await fixture.filter("Live")
            let live = model.pickerPresentation
            let selected = model.picker?.selectedRowID
            await waitForLateGotoReply()
            XCTAssertEqual(model.pickerPresentation, live)
            XCTAssertEqual(model.picker?.selectedRowID, selected)
            XCTAssertEqual(model.picker?.includesClosedTasks, false)
            await fixture.filter("sase-281")
            await waitForGoto {
                model.pickerPresentation?.emptyState?.message == "⌘X Show Closed · 1 match"
            }
            XCTAssertEqual(reads(fixture).count, 1)
        }
    }

    func testClosingDuringTheReadRetiresTheSession() async throws {
        for spec in pickers {
            let fixture = try await mount(spec)
            let model = fixture.model
            fixture.arm(.delayClosed)
            await fixture.filter("sase-281")
            await waitForGoto { fixture.used(.delayClosed) }
            model.cancelPicker()
            await waitForLateGotoReply()
            XCTAssertNil(model.picker)
            XCTAssertNil(model.pickerPresentation)
        }
    }

    func testNoHistoryForEmptyPartialOpenOnlyOrDraftOnlyMisses() async throws {
        var fixtures = [try await mount((.dependency, "&", "task_dependency"))]
        for spec in pickers {
            fixtures.append(try await mount(spec, omitted: 0))
            fixtures.append(try await mount(spec, partial: true))
            if spec.0 != .taskGoto {
                fixtures.append(try await mount(spec, draftOnly: true))
            }
        }
        for fixture in fixtures {
            await fixture.filter("^missing")
        }
        await waitForLateGotoReply()
        for fixture in fixtures {
            XCTAssertEqual(reads(fixture), [])
        }
    }
}
