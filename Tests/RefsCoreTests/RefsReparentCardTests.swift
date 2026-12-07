import CaptureCore
import Foundation
import XCTest

@testable import RefsCore

/// The pure Change Parent card: frozen identity, route-tracked selection,
/// latest-wins dry runs, stale consequence retention, single apply, and the
/// move-back offer.
final class RefsReparentCardTests: XCTestCase {
    private let notePath = "ref/papers/live_sase.md"

    private func target(_ route: String, kind: String = "project", parent: String? = nil)
        -> CaptureTarget
    {
        CaptureTarget(
            route: route, name: route, label: "\(route).md", kind: kind,
            relativePath: "\(route).md", parent: parent)
    }

    private var targets: [CaptureTarget] {
        [
            target("mac_inbox", kind: "inbox"),
            target("sase", kind: "area", parent: "root"),
            target("dev", kind: "area", parent: "root"),
            target("bob", parent: "sase"),
            target("notes", kind: "notebook"),
        ]
    }

    private func item(parent: String? = "sase") -> RefItem {
        RefItem(
            id: notePath, link: "[[live_sase]]", rawTitle: "Live Sase", stem: "live_sase",
            kind: .other(raw: nil), state: .unknown, isBlocked: false,
            pdfPath: "lib/live_sase.pdf", parentLabel: parent, parentRoute: parent)
    }

    private func readyCard() -> (RefsReparentCard, RefsReparentPreviewRequest) {
        var card = RefsReparentCard(item: item(), generation: 7)
        guard case .preview(let request) = card.applyTargets(targets, lastUsedRoute: nil) else {
            XCTFail("expected an initial preview")
            return (
                card,
                RefsReparentPreviewRequest(
                    notePath: "", route: "", query: "", revision: 0, cardGeneration: 0)
            )
        }
        return (card, request)
    }

    private func fixture(_ name: String) throws -> RefsReparentResponse {
        try RefsReparentModelsTests.response(name)
    }

    private func previewResponse(route: String) -> RefsReparentResponse {
        RefsReparentResponse(
            ok: true, mode: "dry_run", changed: true, applied: false, committed: false,
            references: [
                RefsReparentReference(
                    path: notePath, title: "Live Sase", outcome: "moved",
                    ownership: "live_task", from: RefsReparentParent(route: "sase"),
                    to: RefsReparentParent(route: route))
            ])
    }

    // MARK: - Freezing and loading

    func testFreezesIdentityFromTheSnapshot() {
        let card = RefsReparentCard(item: item(), generation: 3)
        XCTAssertEqual(card.notePath, notePath)
        XCTAssertEqual(card.frozenItemID, notePath)
        XCTAssertEqual(card.title, "Live Sase")
        XCTAssertEqual(card.currentParent, "sase")
        XCTAssertEqual(card.cardGeneration, 3)
        XCTAssertEqual(card.phase, .loading)
        XCTAssertFalse(card.canApply)
    }

    func testRefItemRecordsTheRawParentRoute() {
        let record = RefRecord(
            path: notePath, link: "[[live_sase]]", title: "Live Sase", parent: "[[obsidian_ref]]",
            sourcePDF: "lib/live_sase.pdf")
        let item = try? XCTUnwrap(RefItem.make(from: record, gitAddedDates: [:]))
        XCTAssertEqual(item?.parentRoute, "obsidian_ref")
        XCTAssertEqual(item?.parentLabel, "obsidian")
        let parentless = RefRecord(
            path: notePath, link: "", title: "x", sourcePDF: "lib/live_sase.pdf")
        XCTAssertNotNil(RefItem.make(from: parentless, gitAddedDates: [:]))
        XCTAssertNil(RefItem.make(from: parentless, gitAddedDates: [:])?.parentRoute)
    }

    func testTargetsOrderAroundTheCurrentParentAndPreviewTheFirstRow() {
        let (card, request) = readyCard()
        XCTAssertEqual(card.phase, .ready)
        // bob (child of sase) leads, then sase's sibling dev; notebooks stay out.
        XCTAssertEqual(card.visibleTargets.map(\.route), ["bob", "dev", "mac_inbox", "sase"])
        XCTAssertEqual(card.selectedRoute, "bob")
        XCTAssertEqual(card.previewState, .pending)
        XCTAssertEqual(request.route, "bob")
        XCTAssertEqual(request.notePath, notePath)
        XCTAssertEqual(request.cardGeneration, 7)
    }

    func testEmptyTargetsLeaveNothingToSubmit() {
        var card = RefsReparentCard(item: item(), generation: 1)
        XCTAssertEqual(card.applyTargets([], lastUsedRoute: nil), .none)
        XCTAssertEqual(card.phase, .ready)
        XCTAssertNil(card.selectedRoute)
        XCTAssertEqual(card.handle(.submit), .none)
        XCTAssertEqual(card.handle(.move(1)), .none)
    }

    func testQueryTypedWhileLoadingAppliesWhenTargetsArrive() {
        var card = RefsReparentCard(item: item(), generation: 1)
        XCTAssertEqual(card.editQuery("de"), .none)
        guard case .preview(let request) = card.applyTargets(targets, lastUsedRoute: nil) else {
            return XCTFail("expected a preview")
        }
        XCTAssertEqual(request.route, "dev")
        XCTAssertEqual(request.query, "de")
    }

    // MARK: - Preview and authorization

    func testMatchingDryRunAuthorizesReturnOnce() {
        var (card, request) = readyCard()
        XCTAssertEqual(card.handle(.submit), .none, "pending preview never authorizes")
        XCTAssertTrue(card.applyPreview(previewResponse(route: "bob"), for: request))
        XCTAssertEqual(card.previewState, .settled)
        XCTAssertTrue(card.canApply)

        guard case .apply(let apply) = card.handle(.submit) else {
            return XCTFail("expected apply")
        }
        XCTAssertEqual(apply.route, "bob")
        XCTAssertEqual(apply.notePath, notePath)
        XCTAssertEqual(card.phase, .applying)
        // Double Return, arrows, edits, and Esc are consumed while applying.
        XCTAssertEqual(card.handle(.submit), .none)
        XCTAssertEqual(card.handle(.move(1)), .none)
        XCTAssertEqual(card.handle(.cancel), .none)
        XCTAssertEqual(card.editQuery("x"), .none)
        XCTAssertEqual(card.dismiss(), .none)
        XCTAssertEqual(card.query, "")
    }

    func testSelectionChangeInvalidatesAuthorizationAndKeepsAStaleConsequence() {
        var (card, request) = readyCard()
        XCTAssertTrue(card.applyPreview(previewResponse(route: "bob"), for: request))
        guard case .preview(let next) = card.handle(.move(1)) else {
            return XCTFail("expected a preview for the next row")
        }
        XCTAssertEqual(next.route, "dev")
        XCTAssertFalse(card.canApply)
        XCTAssertEqual(card.previewState, .pending)
        XCTAssertTrue(card.consequenceIsStale)
        XCTAssertEqual(card.consequenceRoute, "bob")
        XCTAssertEqual(card.handle(.submit), .none)
        // The old response can no longer settle the card.
        XCTAssertFalse(card.applyPreview(previewResponse(route: "bob"), for: request))
        XCTAssertTrue(card.applyPreview(previewResponse(route: "dev"), for: next))
        XCTAssertFalse(card.consequenceIsStale)
        XCTAssertTrue(card.canApply)
    }

    func testQueryEditInvalidatesEvenWhenTheRouteStaysTheSame() {
        var (card, request) = readyCard()
        XCTAssertTrue(card.applyPreview(previewResponse(route: "bob"), for: request))
        guard case .preview(let next) = card.editQuery("b") else {
            return XCTFail("expected a preview")
        }
        XCTAssertEqual(next.route, "bob")
        XCTAssertNotEqual(next.revision, request.revision)
        XCTAssertFalse(card.canApply)
        XCTAssertFalse(card.applyPreview(previewResponse(route: "bob"), for: request))
    }

    func testABAReselectionNeverAcceptsTheFirstAResponse() {
        var (card, first) = readyCard()
        _ = card.handle(.move(1))
        guard case .preview(let again) = card.handle(.move(-1)) else {
            return XCTFail("expected a preview")
        }
        XCTAssertEqual(again.route, first.route)
        XCTAssertFalse(card.applyPreview(previewResponse(route: "bob"), for: first))
        XCTAssertEqual(card.previewState, .pending)
        XCTAssertTrue(card.applyPreview(previewResponse(route: "bob"), for: again))
    }

    func testReselectingTheSettledRowDoesNotRepreview() {
        var (card, request) = readyCard()
        XCTAssertTrue(card.applyPreview(previewResponse(route: "bob"), for: request))
        XCTAssertEqual(card.select(route: "bob"), .none)
        XCTAssertTrue(card.canApply)
        XCTAssertEqual(card.select(route: "notes"), .none, "ineligible routes are not offered")
    }

    func testArrowsAndControlKeysWrapAroundTheVisibleRows() {
        var (card, _) = readyCard()
        _ = card.handle(.move(-1))
        XCTAssertEqual(card.selectedRoute, "sase")
        _ = card.handle(.move(1))
        XCTAssertEqual(card.selectedRoute, "bob")
    }

    func testRefusedPreviewShowsBobsProblemAndBlocksReturn() throws {
        var (card, request) = readyCard()
        let refusal = try fixture("refs-reparent-refusal.json")
        XCTAssertTrue(card.applyPreview(refusal, for: request))
        XCTAssertEqual(card.previewState, .refused(try XCTUnwrap(refusal.error)))
        XCTAssertFalse(card.canApply)
        XCTAssertEqual(card.handle(.submit), .none)
        let strip = try XCTUnwrap(RefsReparentPresentation.consequence(for: card))
        XCTAssertEqual(strip.lines.first?.tone, .problem)
        XCTAssertEqual(strip.lines.last?.text, "run bob ref migrate-tasks first")
    }

    func testPreviewForAnotherNoteOrModeIsInvalid() throws {
        var (card, request) = readyCard()
        let applied = try fixture("refs-reparent-applied.json")
        XCTAssertTrue(card.applyPreview(applied, for: request))
        XCTAssertEqual(card.previewState, .failed(RefsReparentProblemMapping.invalidResponse))
        XCTAssertNil(card.consequence)
        XCTAssertFalse(card.canApply)
    }

    func testTransportFailureRetriesThePreviewOnReturn() {
        var (card, request) = readyCard()
        let problem = RefsReparentFailure(code: "timed_out", message: "slow")
        XCTAssertTrue(card.failPreview(problem, for: request))
        XCTAssertEqual(card.previewState, .failed(problem))
        guard case .preview(let retry) = card.handle(.submit) else {
            return XCTFail("Return re-runs the dry run, never applies")
        }
        XCTAssertEqual(retry.route, "bob")
        XCTAssertFalse(card.failPreview(problem, for: request))
    }

    func testDismissCancelsAndDropsLateResults() {
        var (card, request) = readyCard()
        XCTAssertEqual(card.handle(.cancel), .cancel)
        XCTAssertTrue(card.isDismissed)
        XCTAssertFalse(card.applyPreview(previewResponse(route: "bob"), for: request))
        XCTAssertEqual(card.handle(.submit), .none)
        XCTAssertEqual(card.applyTargets(targets, lastUsedRoute: nil), .none)
        XCTAssertEqual(card.dismiss(), .none)
    }

    func testReopenedCardIgnoresTheOldCardsRequests() {
        let (_, oldRequest) = readyCard()
        var reopened = RefsReparentCard(item: item(), generation: 8)
        guard case .preview(let request) = reopened.applyTargets(targets, lastUsedRoute: nil)
        else {
            return XCTFail("expected a preview")
        }
        XCTAssertNotEqual(request, oldRequest)
        XCTAssertFalse(reopened.applyPreview(previewResponse(route: "bob"), for: oldRequest))
    }

    func testPreviewRejectsADifferentDestination() {
        var (card, request) = readyCard()
        XCTAssertTrue(
            card.applyPreview(previewResponse(route: request.route + "-other"), for: request))
        XCTAssertFalse(card.canApply)
        if case .failed(_) = card.previewState {
        } else {
            XCTFail("expected a destination mismatch to fail the preview")
        }
    }

    func testTargetRefreshKeepsTheSelectedRouteAndItsAuthorization() {
        var (card, request) = readyCard()
        XCTAssertTrue(card.applyPreview(previewResponse(route: "bob"), for: request))
        XCTAssertEqual(card.applyTargets(targets.reversed(), lastUsedRoute: "dev"), .none)
        XCTAssertEqual(card.selectedRoute, "bob")
        XCTAssertTrue(card.canApply)
    }

    func testTargetRefreshThatDropsTheSelectionPreviewsTheNewFirstRow() {
        var (card, request) = readyCard()
        XCTAssertTrue(card.applyPreview(previewResponse(route: "bob"), for: request))
        let withoutBob = targets.filter { $0.route != "bob" }
        guard case .preview(let next) = card.applyTargets(withoutBob, lastUsedRoute: nil) else {
            return XCTFail("expected a preview")
        }
        XCTAssertEqual(next.route, "dev")
        XCTAssertFalse(card.canApply)
    }

    // MARK: - Apply

    private func applyingCard(route: String = "bob") -> (
        RefsReparentCard, RefsReparentApplyRequest
    ) {
        var (card, request) = readyCard()
        if request.route != route {
            guard case .preview(let next) = card.select(route: route) else {
                XCTFail("expected a preview for \(route)")
                return (
                    card,
                    RefsReparentApplyRequest(
                        notePath: "", route: "", revision: 0, cardGeneration: 0)
                )
            }
            request = next
        }
        _ = card.applyPreview(previewResponse(route: route), for: request)
        guard case .apply(let apply) = card.handle(.submit) else {
            XCTFail("expected apply")
            return (
                card,
                RefsReparentApplyRequest(
                    notePath: "", route: "", revision: 0, cardGeneration: 0)
            )
        }
        return (card, apply)
    }

    func testSuccessfulApplyCompletesWithMoveBack() throws {
        var (card, apply) = applyingCard()
        let resolution = card.completeApply(try fixture("refs-reparent-applied.json"), for: apply)
        guard case .completed(let completion) = resolution else {
            return XCTFail("expected completion, got \(resolution)")
        }
        XCTAssertEqual(completion.route, "bob")
        XCTAssertEqual(completion.title, "Live Sase")
        XCTAssertNotNil(completion.moveBack)
        XCTAssertEqual(
            RefsReparentPresentation.completionStatus(completion),
            "Now lives under bob · ⌘Z move back")
        XCTAssertEqual(card.phase, .ready)
        XCTAssertFalse(card.canApply, "a fresh dry run is needed before another write")
        XCTAssertEqual(
            card.completeApply(try fixture("refs-reparent-applied.json"), for: apply),
            .ignored)
    }

    func testRepairAndNoOpCompleteWithoutMoveBack() throws {
        for (fixtureName, route, status) in [
            (
                "refs-reparent-repaired.json", "sase",
                "Already under sase · repaired its parent link"
            ),
            ("refs-reparent-unchanged.json", "bob", "Already lives under bob"),
        ] {
            var (card, apply) = applyingCard(route: route)
            guard
                case .completed(let completion) = card.completeApply(
                    try fixture(fixtureName), for: apply)
            else {
                return XCTFail("expected completion for \(fixtureName)")
            }
            XCTAssertNil(completion.moveBack, fixtureName)
            XCTAssertEqual(RefsReparentPresentation.completionStatus(completion), status)
            XCTAssertNotNil(RefsReparentPresentation.moveBackUnavailableHint(completion))
        }
    }

    func testPartialApplyFailsTruthfullyWithoutRetrying() throws {
        var (card, apply) = applyingCard()
        let partial = try fixture("refs-reparent-partial.json")
        guard case .failed(let problem, let response) = card.completeApply(partial, for: apply)
        else {
            return XCTFail("expected failure")
        }
        XCTAssertEqual(problem.code, "partial_apply")
        XCTAssertEqual(response?.wroteFiles, true)
        XCTAssertEqual(card.phase, .failed(problem))
        XCTAssertFalse(card.canApply)
        let strip = try XCTUnwrap(RefsReparentPresentation.consequence(for: card))
        XCTAssertEqual(
            strip.lines.last?.text,
            "Bob applied 2 files and committed, deferred 1; not retried automatically")
        // Return after a failure re-previews; it never replays the write.
        guard case .preview = card.handle(.submit) else {
            return XCTFail("expected a fresh dry run")
        }
        XCTAssertEqual(card.phase, .ready)
    }

    func testTransportFailureDuringApplyKeepsTheCardOpen() {
        var (card, apply) = applyingCard()
        let problem = RefsReparentFailure(code: "timed_out", message: "slow")
        XCTAssertEqual(card.failApply(problem, for: apply), .failed(problem, response: nil))
        XCTAssertEqual(card.phase, .failed(problem))
        XCTAssertEqual(card.failApply(problem, for: apply), .ignored)
        XCTAssertEqual(card.handle(.cancel), .cancel)
    }

    // MARK: - Move back

    private let scope = RefsReparentMoveBackScope(
        vaultIdentity: "/vault", executableIdentity: "bob-A")

    private func offer() throws -> RefsReparentMoveBackOffer {
        var (card, apply) = applyingCard()
        guard
            case .completed(let completion) = card.completeApply(
                try fixture("refs-reparent-applied.json"), for: apply)
        else {
            throw XCTSkip("no completion")
        }
        return try XCTUnwrap(RefsReparentMoveBackOffer(completion: completion, scope: scope))
    }

    func testMoveBackRunsOncePerTrigger() throws {
        var offer = try offer()
        XCTAssertEqual(offer.route, "bob")
        XCTAssertEqual(
            RefsReparentPresentation.moveBackStatus(offer), "Now lives under bob · ⌘Z move back")
        let command = try XCTUnwrap(offer.trigger())
        XCTAssertEqual(Array(command.arguments.prefix(5)), ["ref", "reparent", "-o", "-f", "json"])
        XCTAssertNil(offer.trigger(), "a second ⌘Z while running does nothing")
        guard
            case .completed(let response) = offer.complete(
                try fixture("refs-reparent-moved-back.json"))
        else {
            return XCTFail("expected completion")
        }
        XCTAssertEqual(RefsReparentPresentation.movedBackStatus(response), "Moved back under sase")
        XCTAssertNil(offer.trigger(), "a completed offer never runs again")
    }

    func testMoveBackFailureStaysVisibleUntilAnExplicitRetry() throws {
        var offer = try offer()
        _ = offer.trigger()
        let refusal = try fixture("refs-reparent-refusal.json")
        guard case .failed(let problem, _) = offer.complete(refusal) else {
            return XCTFail("expected failure")
        }
        XCTAssertEqual(offer.phase, .failed(problem))
        XCTAssertEqual(
            RefsReparentPresentation.moveBackStatus(offer),
            "Move back failed: \(problem.message)")
        XCTAssertTrue(offer.canTrigger)
        XCTAssertNotNil(offer.trigger())
        XCTAssertEqual(
            offer.fail(RefsReparentFailure(code: "transport", message: "gone")),
            .failed(RefsReparentFailure(code: "transport", message: "gone"), response: nil))
    }

    func testMoveBackIsScopedToTheVaultAndExecutable() throws {
        let offer = try offer()
        XCTAssertTrue(offer.isValid(in: scope))
        XCTAssertFalse(
            offer.isValid(
                in: RefsReparentMoveBackScope(vaultIdentity: "/vault", executableIdentity: "bob-B"))
        )
        XCTAssertFalse(
            offer.isValid(
                in: RefsReparentMoveBackScope(vaultIdentity: "/other", executableIdentity: "bob-A"))
        )
    }

    func testNoOfferWithoutBobsReverseCommand() throws {
        var (card, apply) = applyingCard(route: "sase")
        guard
            case .completed(let completion) = card.completeApply(
                try fixture("refs-reparent-repaired.json"), for: apply)
        else {
            return XCTFail("expected completion")
        }
        XCTAssertNil(RefsReparentMoveBackOffer(completion: completion, scope: scope))
    }

    // MARK: - Presentation and keys

    func testConsequenceStripReportsBobsBehavior() throws {
        let live = RefsReparentPresentation.lines(for: try fixture("refs-reparent-preview.json"))
        XCTAssertEqual(
            live.map(\.text),
            [
                "sase → bob",
                "Moves the reading task from sase.md to bob",
                "1 follow-up stays behind",
            ])
        let archived = RefsReparentPresentation.lines(
            for: try fixture("refs-reparent-archived-preview.json"))
        XCTAssertEqual(
            archived[1].text,
            "Moves the closed reading task from done/sase_done.md to done/bob_done.md")
        let frontmatter = RefsReparentPresentation.lines(
            for: try fixture("refs-reparent-frontmatter-preview.json"))
        XCTAssertEqual(
            frontmatter.map(\.text),
            [
                "no parent → bob",
                "Updates parent: only — no reading task moves",
                "The PDF marker follows on the next scan",
            ])
        let repaired = RefsReparentPresentation.lines(
            for: try fixture("refs-reparent-repaired.json"))
        XCTAssertEqual(repaired[1].text, "Already under sase — repairs its parent link and embed")
        let unchanged = RefsReparentPresentation.lines(
            for: try fixture("refs-reparent-unchanged.json"))
        XCTAssertEqual(unchanged[1].text, "Already lives under bob — nothing to change")
    }

    func testStaleConsequenceIsFlagged() {
        var (card, request) = readyCard()
        _ = card.applyPreview(previewResponse(route: "bob"), for: request)
        XCTAssertEqual(RefsReparentPresentation.consequence(for: card)?.isStale, false)
        _ = card.handle(.move(1))
        XCTAssertEqual(RefsReparentPresentation.consequence(for: card)?.isStale, true)
    }

    func testRowDetailMarksTheCurrentParent() {
        XCTAssertEqual(
            RefsReparentPresentation.rowDetail(
                for: target("sase", kind: "area"), currentParent: "Sase"),
            "area · current parent")
        XCTAssertEqual(
            RefsReparentPresentation.rowDetail(for: target("bob"), currentParent: "sase"), "project"
        )
    }

    func testKeyMap() {
        func command(
            _ keyCode: UInt16, _ modifiers: RefsCopyKeyModifiers = [], applying: Bool = false,
            marked: Bool = false, filterFocused: Bool = false
        ) -> RefsReparentKeyCommand? {
            RefsReparentKeyMap.command(
                keyCode: keyCode, modifiers: modifiers, isApplying: applying,
                hasMarkedText: marked, filterIsFocused: filterFocused)
        }
        XCTAssertEqual(command(36), .submit)
        XCTAssertEqual(command(76), .submit)
        XCTAssertEqual(command(36, .capsLock), .submit)
        XCTAssertEqual(command(53), .cancel)
        XCTAssertEqual(command(33, .control), .cancel)
        XCTAssertEqual(command(12, filterFocused: false), .cancel)
        XCTAssertEqual(command(12, [.capsLock], filterFocused: false), .cancel)
        XCTAssertNil(command(12, filterFocused: true), "q types into the filter")
        XCTAssertEqual(command(125), .move(1))
        XCTAssertEqual(command(126), .move(-1))
        XCTAssertEqual(command(45, .control), .move(1))
        XCTAssertEqual(command(35, .control), .move(-1))
        XCTAssertEqual(command(48), .ignore)
        XCTAssertNil(command(48, .control), "Ctrl+Tab reaches the panel")
        XCTAssertNil(command(36, marked: true), "IME composition owns Return")
        XCTAssertNil(command(53, marked: true))
        XCTAssertNil(command(12, marked: true, filterFocused: false), "IME owns q")
        XCTAssertEqual(command(53, applying: true), .ignore)
        XCTAssertEqual(command(12, applying: true), .ignore)
    }
}
