import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Pure height policy for the `%` directive (CAPTURE AS) menu. Bob authors
/// every row; these tests pin the viewport math: the full task-group menu
/// fits on a tall screen, Stage-2 menus fit, short menus stay short, and
/// small screens cap and scroll. Row content, order, tint, and grouping
/// stay Bob's and are covered by the hosted directive tests.
@MainActor
final class CaptureDirectiveMenuLayoutTests: XCTestCase {
    func testLegacyViewportStaysFiveRows() {
        XCTAssertEqual(CapturePanelLayout.completionVisibleRows, 5)
        XCTAssertEqual(CapturePanelLayout.completionRowHeight, 48)
        XCTAssertEqual(CapturePanelLayout.completionViewportHeight, 252)
    }

    func testEstimateForEightRowsAndTwoHeadersExceedsLegacy() {
        let estimate = CaptureDirectiveMenuHeightPolicy.estimatedContentHeight(
            rowCount: 8,
            headerCount: 2
        )
        XCTAssertGreaterThan(estimate, CapturePanelLayout.completionViewportHeight)
    }

    func testOneRowMenuStaysAtOrBelowLegacy() {
        let estimate = CaptureDirectiveMenuHeightPolicy.estimatedContentHeight(
            rowCount: 1,
            headerCount: 0
        )
        XCTAssertLessThanOrEqual(estimate, CapturePanelLayout.completionViewportHeight)
        let policy = CaptureDirectiveMenuHeightPolicy(
            rowCount: 1,
            headerCount: 0,
            measuredContentHeight: nil,
            availableScreenHeight: 800,
            editorHeight: 44,
            footerHeight: 28
        )
        XCTAssertLessThanOrEqual(policy.viewportHeight, CapturePanelLayout.completionViewportHeight)
    }

    func testNaturalHeightUnderCeilingComesBackUnchanged() {
        let policy = CaptureDirectiveMenuHeightPolicy(
            rowCount: 8,
            headerCount: 2,
            measuredContentHeight: 400,
            availableScreenHeight: 900,
            editorHeight: 44,
            footerHeight: 28
        )
        XCTAssertEqual(policy.naturalHeight, 400)
        XCTAssertGreaterThan(policy.ceilingHeight, 400)
        XCTAssertEqual(policy.viewportHeight, 400)
    }

    func testNaturalHeightOverCeilingCapsToCeiling() {
        let policy = CaptureDirectiveMenuHeightPolicy(
            rowCount: 8,
            headerCount: 2,
            measuredContentHeight: 2000,
            availableScreenHeight: 500,
            editorHeight: 44,
            footerHeight: 28
        )
        XCTAssertLessThan(policy.ceilingHeight, 2000)
        XCTAssertGreaterThanOrEqual(
            policy.ceilingHeight,
            CapturePanelLayout.completionViewportHeight
        )
        XCTAssertEqual(policy.viewportHeight, policy.ceilingHeight)
    }

    func testDirectiveTipHeightSharesTheMenuCeiling() throws {
        let response = try decodeCompletion("directive-complete-task-groups.json")
        let tipHeight = CapturePanelLayout.aliasTipHostHeight
        let natural = CaptureDirectiveMenuHeightPolicy.estimatedContentHeight(
            rowCount: response.candidates.count,
            headerCount: headerCount(for: response.candidates)
        )
        let tall = CaptureDirectiveMenuHeightPolicy(
            rowCount: response.candidates.count,
            headerCount: headerCount(for: response.candidates),
            measuredContentHeight: natural,
            availableScreenHeight: 1100,
            editorHeight: 44,
            footerHeight: 28,
            tipHeight: tipHeight
        )
        XCTAssertGreaterThan(tall.ceilingHeight, natural + tipHeight)
        XCTAssertEqual(tall.viewportHeight, natural + tipHeight)

        let short = CaptureDirectiveMenuHeightPolicy(
            rowCount: response.candidates.count,
            headerCount: headerCount(for: response.candidates),
            measuredContentHeight: natural,
            availableScreenHeight: 500,
            editorHeight: 44,
            footerHeight: 28,
            tipHeight: tipHeight
        )
        XCTAssertEqual(short.viewportHeight, short.ceilingHeight)
        XCTAssertLessThanOrEqual(short.viewportHeight, short.ceilingHeight)
    }

    func testAuxiliaryRevealPolicyKeepsCompletionAtTop() {
        XCTAssertEqual(
            revealTarget(completionVisible: true, errorPresent: false),
            .completionTop
        )
        XCTAssertEqual(
            revealTarget(completionVisible: true, errorPresent: true),
            .completionTop
        )
    }

    func testAuxiliaryRevealPolicyRevealsErrorWhenNoMenuOwnsRegion() {
        XCTAssertEqual(
            revealTarget(completionVisible: false, errorPresent: true),
            .errorCenter
        )
        XCTAssertNil(revealTarget(completionVisible: false, errorPresent: false))
    }

    func testAuxiliaryRevealPolicyTreatsPromptsAsReplacingCompletion() {
        for prompt in [AuxiliaryPrompt.taskID, .relationLabel, .pomodoroName] {
            XCTAssertEqual(
                revealTarget(
                    completionVisible: true,
                    errorPresent: true,
                    prompt: prompt
                ),
                .errorCenter
            )
        }
    }

    func testNoScreenFallbackUsesPanelMaximum() {
        let withoutScreen = CaptureDirectiveMenuHeightPolicy(
            rowCount: 8,
            headerCount: 2,
            measuredContentHeight: 2000,
            availableScreenHeight: nil,
            editorHeight: 44,
            footerHeight: 28
        )
        XCTAssertLessThan(withoutScreen.viewportHeight, 2000)
        XCTAssertGreaterThanOrEqual(
            withoutScreen.ceilingHeight,
            CapturePanelLayout.completionViewportHeight
        )
    }

    func testTaskGroupsMenuFitsOnTallScreen() throws {
        let response = try decodeCompletion("directive-complete-task-groups.json")
        XCTAssertEqual(response.candidates.count, 8)
        let headers = headerCount(for: response.candidates)
        XCTAssertEqual(headers, 2)
        let natural = CaptureDirectiveMenuHeightPolicy.estimatedContentHeight(
            rowCount: response.candidates.count,
            headerCount: headers
        )
        let policy = CaptureDirectiveMenuHeightPolicy(
            rowCount: response.candidates.count,
            headerCount: headers,
            measuredContentHeight: natural,
            availableScreenHeight: 900,
            editorHeight: 44,
            footerHeight: 28
        )
        XCTAssertGreaterThanOrEqual(policy.viewportHeight, natural)
    }

    func testNineRowStageTwoScheduleMenuFitsOnTallScreen() {
        let candidates = (["%s", "%s2", "%s3", "%s4", "%s5", "%s6", "%s7", "%s14", "%s30"]).map {
            token in
            CaptureCompletionCandidate(
                replacement: token,
                token: token,
                summary: "Schedule",
                kind: "schedule",
                cursorAfter: token.count,
                name: "Schedule",
                group: "task"
            )
        }
        // One Task header above nine same-group rows.
        XCTAssertEqual(headerCount(for: candidates), 1)
        let natural = CaptureDirectiveMenuHeightPolicy.estimatedContentHeight(
            rowCount: candidates.count,
            headerCount: 1
        )
        let policy = CaptureDirectiveMenuHeightPolicy(
            rowCount: candidates.count,
            headerCount: 1,
            measuredContentHeight: natural,
            availableScreenHeight: 900,
            editorHeight: 44,
            footerHeight: 28
        )
        XCTAssertGreaterThanOrEqual(policy.viewportHeight, natural)
    }

    func testSmallScreenCapsBelowNaturalHeight() throws {
        let response = try decodeCompletion("directive-complete-task-groups.json")
        let headers = headerCount(for: response.candidates)
        let natural = CaptureDirectiveMenuHeightPolicy.estimatedContentHeight(
            rowCount: response.candidates.count,
            headerCount: headers
        )
        let policy = CaptureDirectiveMenuHeightPolicy(
            rowCount: response.candidates.count,
            headerCount: headers,
            measuredContentHeight: natural,
            availableScreenHeight: 400,
            editorHeight: 44,
            footerHeight: 28
        )
        // Capped: the last row stays reachable through scroll-to-selection.
        XCTAssertLessThan(policy.viewportHeight, natural)
        XCTAssertGreaterThanOrEqual(
            policy.viewportHeight,
            CapturePanelLayout.completionViewportHeight
        )
    }

    func testAliasTipBudgetUsesDirectiveHeight() throws {
        let directive = try decodeCompletion("directive-complete-task-groups.json")
        let directiveModel = CapturePanelModel()
        directiveModel.completionResponse = directive
        directiveModel.availableScreenHeight = 500
        // The 8-row directive menu does not fit with a tip on a 500 pt screen.
        XCTAssertFalse(directiveModel.aliasTipFitsPanelBudget)
        let genericModel = CapturePanelModel()
        genericModel.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 1,
            replacement: CaptureRange(start: 0, end: 1),
            context: "task",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "x",
                    text: "Fix sink"
                )
            ],
            query: ""
        )
        genericModel.availableScreenHeight = 500
        // The generic five-row viewport still fits there.
        XCTAssertTrue(genericModel.aliasTipFitsPanelBudget)
    }

    private func headerCount(for candidates: [CaptureCompletionCandidate]) -> Int {
        var count = 0
        var previous: String?
        for candidate in candidates {
            if CaptureDirectiveMenuPresentation.sectionTitle(
                group: candidate.group,
                previousGroup: previous
            ) != nil {
                count += 1
            }
            previous = candidate.group
        }
        return count
    }

    private func decodeCompletion(_ name: String) throws -> CaptureCompletionResponse {
        let data = try Data(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures", isDirectory: true)
                .appendingPathComponent(name)
        )
        return try JSONDecoder().decode(CaptureCompletionResponse.self, from: data)
    }

    private enum AuxiliaryPrompt: Equatable {
        case taskID
        case relationLabel
        case pomodoroName
    }

    private func revealTarget(
        completionVisible: Bool,
        errorPresent: Bool,
        prompt: AuxiliaryPrompt? = nil
    ) -> CaptureAuxiliaryRevealPolicy.Target? {
        CaptureAuxiliaryRevealPolicy(
            completionVisible: completionVisible,
            taskIDPromptVisible: prompt == .taskID,
            relationLabelPromptVisible: prompt == .relationLabel,
            pomodoroNamePromptVisible: prompt == .pomodoroName,
            errorPresent: errorPresent
        ).target
    }
}
